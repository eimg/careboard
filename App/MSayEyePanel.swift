import ARKit
import AVFoundation
import SwiftUI

/// Scoped to CareBoard. Never retain the AR session, face anchors, raw
/// samples, or previous messages when the camera stops.
@MainActor
final class SayRecentCalibration: ObservableObject {
    struct Layout: Equatable {
        let orientation: UIInterfaceOrientation
        let size: CGSize
        var key: String { "\(orientation.rawValue)-\(size.width)x\(size.height)" }

        @MainActor static var current: Layout? {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
                  let window = scene.keyWindow else { return nil }
            let orientation = scene.effectiveGeometry.interfaceOrientation
            guard orientation != .unknown else { return nil }
            return Layout(orientation: orientation, size: window.bounds.size)
        }
    }

    private static var file: URL {
        let folder = URL.applicationSupportDirectory.appending(path: "CareBoard", directoryHint: .isDirectory)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-msay-test-board") {
            return folder.appending(path: "test-v1.json")
        }
        #endif
        return folder.appending(path: "calibration-v1.json")
    }

    @Published private var saved: [String: SayCalibration.Profile] = [:]
    @Published private(set) var warning = ""
    var hasSaved: Bool { !saved.isEmpty }

    init() {
        if let data = try? Data(contentsOf: Self.file),
           let stored = try? JSONDecoder().decode([String: SayCalibration.Profile].self, from: data) {
            saved = stored.filter { $0.value.mapping != nil }
        }
    }

    func available(grid: SayGrid) -> SayCalibration? {
        guard let layout = Layout.current, let profile = saved[layout.key],
              grid == .pair || profile.planar else { return nil }
        return profile.mapping
    }

    func remember(_ map: SayCalibration, layout: Layout) {
        saved[layout.key] = map.profile
        persist()
    }

    func forget(_ layout: Layout? = nil) {
        if let layout { saved[layout.key] = nil } else { saved.removeAll() }
        persist()
    }

    private func persist() {
        let file = Self.file
        var directory = file.deletingLastPathComponent()
        let manager = FileManager.default
        warning = ""
        do {
            if saved.isEmpty {
                if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
                return
            }
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try JSONEncoder().encode(saved).write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            warning = "Couldn’t update saved calibration on this device. Please try again."
        }
    }
}

/// Frames stay on the main delegate queue.
@MainActor
final class SayEyeTracker: NSObject, ObservableObject, @preconcurrency ARSessionDelegate {
    enum Phase { case setup, calibrating, practice, result, talking }
    @Published private(set) var phase = Phase.setup
    @Published private(set) var status = ""
    @Published private(set) var waiting = false
    @Published private(set) var denied = false
    @Published private(set) var sequence = 0
    private(set) var answer: Int?
    private(set) var tracked = false
    private(set) var gaze = SayGaze(grid: .pair, method: .blink, duration: 0.4)
    private(set) var dot = 0
    private(set) var progress = 0.0
    private(set) var correct = 0
    private(set) var missed = 0
    private(set) var trial = 0
    private(set) var feedback = ""
    private var targets: [Int] = []
    var target: Int? { targets.indices.contains(trial) ? targets[trial] : nil }
    private var session: ARSession?
    private var faceID: UUID?
    private var recovery = SayRecovery()
    private(set) var guidance = "Face the camera"
    private var disabledIdleTimer = false
    private weak var recent: SayRecentCalibration?
    private var layout: SayRecentCalibration.Layout?
    private(set) var checkingCenter = false
    private var calibration: SayCalibration?
    private var centers: [SayPoint] = []
    private var samples: [SayPoint] = []
    private var started: TimeInterval?
    private var lastFrame: TimeInterval?
    private var practice = false
    private var readyAt = 0.0
    private var origin: SIMD3<Float>?
    private var request: Task<Void, Never>?

    func start(grid: SayGrid, method: SayGaze.Method, duration: Double, practice: Bool,
               recent: SayRecentCalibration, recalibrate: Bool) {
        guard session == nil, !waiting else { return }
        self.recent = recent
        gaze = SayGaze(grid: grid, method: method, duration: duration)
        self.practice = practice
        #if DEBUG && targetEnvironment(simulator)
        // Exercise the same board actions via touch in simulator UI tests.
        if !practice, ProcessInfo.processInfo.arguments.contains("-msay-test-board") {
            prepare(recalibrate: recalibrate)
            tracked = true
            if phase == .calibrating, !recalibrate, let layout,
               let map = SayCalibration(SayCalibration.dots, planar: true) {
                recent.remember(map, layout: layout)
                finishCalibration(map, time: 0)
            }
            return
        }
        #endif
        guard ARFaceTrackingConfiguration.isSupported else {
            status = "Face tracking is unavailable here. Use a supported iPhone or iPad."
            return
        }
        status = ""
        denied = false
        waiting = true
        request = Task { [weak self] in
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
            }
            guard !Task.isCancelled, let self else { return }
            self.waiting = false
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                self.denied = true
                self.status = "Camera access is off. Allow camera access for CareBoard in Settings and try again."
                return
            }
            guard UIApplication.shared.applicationState == .active else {
                self.status = "Tap again when ready."
                return
            }
            self.begin(recalibrate: recalibrate)
        }
    }

    private func prepare(recalibrate: Bool) {
        layout = .current
        if recalibrate, let layout { recent?.forget(layout) }
        calibration = recent?.available(grid: gaze.grid)
        if calibration == nil { phase = .calibrating }
        else if practice { startPractice() }
        else { phase = .talking }
    }

    private func begin(recalibrate: Bool) {
        let config = ARFaceTrackingConfiguration()
        config.providesAudioData = false
        config.maximumNumberOfTrackedFaces = min(2, ARFaceTrackingConfiguration.supportedNumberOfTrackedFaces)
        let camera = ARSession()
        camera.delegateQueue = .main
        camera.delegate = self
        session = camera
        prepare(recalibrate: recalibrate)
        // Gaze input doesn't reset the system's touch-based idle timer.
        disabledIdleTimer = !UIApplication.shared.isIdleTimerDisabled
        if disabledIdleTimer { UIApplication.shared.isIdleTimerDisabled = true }
        camera.run(config)
    }

    func stop(_ reason: String = "") {
        if disabledIdleTimer { UIApplication.shared.isIdleTimerDisabled = false }
        disabledIdleTimer = false
        layout = nil
        checkingCenter = false
        recovery = SayRecovery()
        guidance = "Face the camera"
        request?.cancel()
        request = nil
        waiting = false
        session?.delegate = nil
        session?.pause()
        session = nil
        tracked = false
        faceID = nil
        calibration = nil
        centers = []
        origin = nil
        lastFrame = nil
        resetSamples()
        gaze.interrupt()
        dot = 0
        answer = nil
        sequence = 0
        phase = .setup
        status = reason
    }

    private func resetSamples() {
        started = nil
        samples = []
        progress = 0
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        guard session === self.session else { return }
        stop("Camera unavailable. Close other camera features and try again.")
    }

    func sessionWasInterrupted(_ session: ARSession) {
        guard session === self.session else { return }
        stop("Camera interrupted. Start again when ready.")
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard session === self.session, phase != .result, UIApplication.shared.applicationState == .active else { return }
        guard layout == .current else {
            stop("Screen layout changed. Start again when ready.")
            return
        }
        let time = frame.timestamp
        let faces = frame.anchors.compactMap { $0 as? ARFaceAnchor }.filter(\.isTracked)
        guard faces.count == 1, let face = faces.first,
              let left = face.blendShapes[.eyeBlinkLeft]?.doubleValue,
              let right = face.blendShapes[.eyeBlinkRight]?.doubleValue else {
            lostSignal(at: time, multiple: faces.count > 1)
            return
        }
        // Intersect the gaze ray with the camera plane. Calibration learns
        // rotation, mirroring, scale and bias in the current device position.
        let transform = frame.camera.transform.inverse * face.transform
        let eyes = (face.leftEyeTransform.columns.3 + face.rightEyeTransform.columns.3) * 0.5
        let eye = transform * eyes
        let ray = transform * SIMD4<Float>(face.lookAtPoint, 1) - eye
        let position = SIMD3<Float>(eye.x, eye.y, eye.z)
        guard abs(ray.z) > 0.0001 else { lostSignal(at: time); return }
        let point = SayPoint(Double(eye.x - ray.x * eye.z / ray.z), Double(eye.y - ray.y * eye.z / ray.z))
        guard point.x.isFinite, point.y.isFinite else { lostSignal(at: time); return }

        let displaced = origin.map { simd_distance($0, position) > 0.065 } ?? false
        let changed = faceID.map { $0 != face.identifier } ?? false
        faceID = face.identifier
        let state = recovery.update(visible: true, displaced: displaced, changed: changed, at: time)
        switch state {
        case .expired:
            stop("Tracking paused for five minutes. Start again when ready.")
            return
        case .waiting, .settling:
            suspendSelection(state == .waiting ? "Keep your head still" : "Hold still to resume")
            return
        case .checkAlignment:
            // A reacquired AR anchor can have a different ID. Verify alignment
            // hands-free before accepting another selection on this board.
            suspendSelection("Checking alignment")
            dot = 0
            centers = []
            origin = nil
            checkingCenter = calibration != nil
            phase = .calibrating
        case .ready: break
        }
        lastFrame = time
        objectWillChange.send()
        tracked = true
        if origin == nil {
            origin = position
            readyAt = time + 1
        }
        if phase == .calibrating {
            calibrate(point, open: max(left, right) < 0.42, time: time)
        } else if let calibration, time >= readyAt {
            let selected = gaze.update(calibration.project(point), left: left, right: right, at: time)
            if gaze.resting { resetSamples(); return }
            if phase == .practice {
                if started == nil { started = time }
                progress = (time - (started ?? time)) / 10
                if selected != nil || progress >= 1 { score(selected, time: time) }
            } else if phase == .talking, let selected {
                answer = selected
                sequence += 1
            }
        }
    }

    private func lostSignal(at time: Double, multiple: Bool = false) {
        if recovery.update(visible: false, changed: multiple, at: time) == .expired {
            stop("No single face for five minutes. Start again when ready.")
            return
        }
        suspendSelection(multiple ? "Keep one face in view" : "Face the camera")
    }

    private func suspendSelection(_ prompt: String) {
        if tracked || guidance != prompt { objectWillChange.send() }
        tracked = false
        guidance = prompt
        resetSamples()
        gaze.interrupt()
    }

    private func calibrate(_ point: SayPoint, open: Bool, time: Double) {
        if started == nil { started = time }
        let elapsed = time - (started ?? time)
        // Allow time for the eyes to move to the new dot before sampling.
        guard elapsed > 0.65 else { return }
        if open { samples.append(point) }
        progress = min(1, (elapsed - 0.65) / 0.85)
        guard elapsed < 4 else { resetSamples(); return }
        guard progress >= 1, samples.count >= 10 else { return }
        if checkingCenter {
            checkingCenter = false
            if let map = calibration, map.acceptsCenter(samples) {
                finishCalibration(map, time: time)
                return
            }
            // This reading already supplies the first of the five dots.
            calibration = nil
            if let layout { recent?.forget(layout) }
        }
        let mid = samples.count / 2
        centers.append([samples.map(\.x).sorted()[mid], samples.map(\.y).sorted()[mid]])
        resetSamples()
        if centers.count < SayCalibration.dots.count { dot += 1; return }
        let planar = SayCalibration(centers, planar: true)
        guard let map = planar ?? (gaze.grid == .pair ? SayCalibration(centers, planar: false) : nil) else {
            stop(gaze.grid != .pair ? "Couldn’t separate rows. Try one choice per page or calibrate again."
                 : "Couldn’t separate left and right. Hold still and follow each dot again.")
            return
        }
        if !practice, let layout { recent?.remember(map, layout: layout) }
        finishCalibration(map, time: time)
    }

    private func finishCalibration(_ map: SayCalibration, time: Double) {
        resetSamples()
        centers = []
        calibration = map
        readyAt = time + 1
        if practice { startPractice() } else { phase = .talking }
    }

    private func startPractice() {
        switch gaze.grid {
        case .pair: targets = [0, 1, 0, 1]
        case .classic: targets = [0, 3, 1, 2]
        case .compact: targets = [0, 5, 2, 3]
        case .standard: targets = [0, 8, 4, 6]
        case .extended: targets = [1, 10, 6, 8]
        }
        trial = 0
        correct = 0
        missed = 0
        feedback = ""
        phase = .practice
    }

    private func score(_ index: Int?, time: Double) {
        if index == nil { missed += 1; feedback = "Time up" }
        else if index == target { correct += 1; feedback = "On target" }
        else { feedback = "Different choice" }
        trial += 1
        gaze.interrupt()
        readyAt = time + 1
        resetSamples()
        if trial == targets.count {
            if correct == targets.count, let calibration, let layout {
                recent?.remember(calibration, layout: layout)
            }
            phase = .result
            session?.pause()
        }
    }

    func resetFocus() {
        gaze.interrupt()
        readyAt = (lastFrame ?? 0) + 0.45
    }

    func useBoard() {
        guard phase == .result, let session, let configuration = session.configuration else { return }
        if let calibration, let layout { recent?.remember(calibration, layout: layout) }
        lastFrame = nil
        faceID = nil
        recovery = SayRecovery()
        tracked = false
        phase = .talking
        session.run(configuration)
    }
}

struct MSayEyePanel: View {
    let speak: Bool
    let deck: SayEyeDeck
    let palette: CardPalette
    let playbackIssue: String?
    let onStop: () -> Void
    let onCommand: (SayEyeItem.Command, Int) -> Void
    let onGrid: (SayGrid) -> Void
    @StateObject private var tracker = SayEyeTracker()
    @EnvironmentObject private var recent: SayRecentCalibration
    @AppStorage("msay.eye.method") private var method = SayGaze.Method.blink
    @AppStorage("msay.eye.choices") private var grid: SayGrid =
        UserDefaults.standard.object(forKey: "msay.eye.four") as? Bool == false
            ? .pair : (UIDevice.current.userInterfaceIdiom == .pad ? .standard : .compact)
    @AppStorage("msay.eye.blink") private var blink = 0.4
    @AppStorage("msay.eye.dwell") private var dwell = 1.5
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SayPreference.captions) private var captions = false
    private var visible: [SayEyeItem?] {
        if tracker.phase == .practice {
            return (0..<grid.count).map { SayEyeItem(String($0 + 1), "circle", .act(.cancel)) }
        }
        return deck.page(deck.pageIndex, grid: grid)
    }

    private var layoutHint: String {
        switch grid {
        case .pair: return "Select on the left. Next is on the right. Open Controls to go back. Controls or Return appears after every two choices."
        case .classic, .compact: return "Choose Controls at lower left to go back, pause or change sound. Next is at lower right."
        case .standard, .extended: return "On a board, Back is between Controls and Next in the bottom row. Choose Controls for shortcuts, pause or sound."
        }
    }

    private func send(_ command: SayEyeItem.Command) {
        tracker.resetFocus()
        onCommand(command, deck.pageCount(grid: grid))
    }

    private func select(_ index: Int) {
        guard tracker.phase == .talking, visible.indices.contains(index), let item = visible[index] else { return }
        send(item.command)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Button {
                    tracker.stop()
                    send(.touch)
                } label: {
                    Label("Touch", systemImage: "hand.tap.fill").frame(minHeight: 46)
                }.accessibilityIdentifier("msay-use-touch")
                Spacer()
                Image(systemName: "eye.fill").foregroundStyle(Color.sayInk)
                Text("Eye Control").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if tracker.phase == .setup {
                    Button { send(.mute) } label: {
                        Image(systemName: speak ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .frame(width: 48, height: 46)
                    }.accessibilityLabel(speak ? "Mute messages" : "Speak messages")
                } else {
                    Button { tracker.stop() } label: {
                        Image(systemName: "video.slash.fill").frame(width: 48, height: 46)
                    }.accessibilityLabel("Stop camera").accessibilityIdentifier("msay-eye-stop")
                }
            }
            .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            switch tracker.phase {
            case .setup: setup
            case .result: result
            default: active
            }
        }
        .onAppear { onGrid(grid) }
        .onChange(of: grid) { onGrid($0) }
        .onChange(of: tracker.sequence) { value in
            if value > 0, tracker.tracked, let index = tracker.answer { select(index) }
        }
        .onChange(of: tracker.tracked) { tracked in
            if !tracked && deck.reviewing { send(.act(.cancel)) }
        }
        .onChange(of: tracker.phase) { phase in
            if phase == .setup { onStop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if tracker.phase != .setup { tracker.stop("Paused. Start again when ready.") }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            tracker.stop()
        }
        .onDisappear { tracker.stop() }
    }

    private var hint: String {
        method == .blink
            ? "Look at a tile. When the ring fills, close both eyes briefly, then reopen."
            : "Look at a tile until the ring fills. Look away before repeating."
    }

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let resume = recent.available(grid: grid) != nil
                Label(resume ? "Ready to resume" : "Set up Eye Control", systemImage: "eye.fill")
                    .font(.title2.bold()).foregroundStyle(Color.sayInk)
                Text(resume
                     ? "Resume without dots in the same position. Recalibrate if the device moved or someone else is using it."
                     : "Rest your device at eye level. Follow five dots once for this screen layout. Calibration is saved on this device.")
                if !tracker.status.isEmpty {
                    Text(tracker.status).font(.headline).accessibilityIdentifier("msay-eye-status")
                    if tracker.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { openURL(url) }
                    }
                }
                control(resume ? "Resume eye control" : "Start Eye Control", icon: "eye.fill", primary: true) { begin(false) }
                    .disabled(tracker.waiting)
                    .accessibilityIdentifier("msay-eye-start")
                if recent.hasSaved {
                    HStack {
                        if resume {
                            Button("Recalibrate") { begin(false, recalibrate: true) }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityIdentifier("msay-eye-recalibrate")
                        }
                        Button("Forget calibration") { recent.forget() }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("msay-eye-forget")
                    }.disabled(tracker.waiting)
                }
                if !recent.warning.isEmpty { Text(recent.warning).font(.footnote) }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Choices per page").font(.headline)
                    Picker("Choices per page", selection: $grid) {
                        ForEach(SayGrid.allCases, id: \.self) { choice in
                            Text(String(choice.rawValue)).tag(choice)
                        }
                    }.pickerStyle(.segmented)
                    Text(layoutHint).font(.subheadline).foregroundStyle(.secondary)
                    Text("Select with").font(.headline).padding(.top, 4)
                    Picker("Select with", selection: $method) {
                        ForEach(SayGaze.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if method == .blink {
                        Stepper(value: $blink, in: 0.3...0.9, step: 0.1) {
                            Text("Blink for \(blink, specifier: "%.1f") s").monospacedDigit()
                        }
                    } else {
                        Stepper(value: $dwell, in: 0.8...3, step: 0.1) {
                            Text("Hold for \(dwell, specifier: "%.1f") s").monospacedDigit()
                        }
                    }
                    Text(hint).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(18)
                .background(Color.cardFace, in: RoundedRectangle(cornerRadius: 22))
                .disabled(tracker.waiting)
                control("Practice silently", icon: "scope") { begin(true) }
                    .disabled(tracker.waiting)
                    .accessibilityIdentifier("msay-eye-practice")
                Text("Eye Control is experimental. Check for unintended selections. Practice is optional. The screen stays awake during tracking. Pause keeps the camera on for hands-free resume. Stop camera ends tracking. The camera stops after five minutes without a face. Forget calibration clears all saved layouts. Help cannot call staff.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6).padding(.bottom)
        }.frame(maxWidth: 620)
    }

    private func begin(_ practice: Bool, recalibrate: Bool = false) {
        tracker.start(grid: grid, method: method, duration: method == .blink ? blink : dwell, practice: practice, recent: recent, recalibrate: recalibrate)
    }

    private func control(_ title: String, icon: String, primary: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline).padding(12)
                .frame(maxWidth: .infinity, minHeight: 58)
                .foregroundStyle(primary ? Color.white : .sayInk)
                .background(primary ? Color.sayFill : Color.cardFace,
                            in: RoundedRectangle(cornerRadius: 18))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var result: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "scope").font(.system(size: 54)).foregroundStyle(Color.sayInk)
                Text("Practice complete").font(.title2.bold())
                Text("\(tracker.correct) of 4 on target").font(.largeTitle.bold())
                Text("\(4 - tracker.correct - tracker.missed) different choices · \(tracker.missed) missed")
                Text("Check for unintended selections. If the device moved or results were inconsistent, recalibrate before talking.")
                control("Use this calibration", icon: "bubble.left.fill", primary: true) { tracker.useBoard() }
                control("Back to setup", icon: "arrow.backward") { tracker.stop() }
            }.multilineTextAlignment(.center).padding(.top, 32)
        }.frame(maxWidth: 600)
    }

    private var active: some View {
        GeometryReader { proxy in
            let size = proxy.size
            VStack(spacing: 10) {
                MessageReadout { status }
                    .id(deck.text)
                    .frame(height: min(140, max(58, size.height * 0.22)))
                    .background {
                        if tracker.phase == .talking && tracker.tracked && deck.selected != nil && !deck.paused && !deck.reviewing {
                            RoundedRectangle(cornerRadius: 18).fill(Color.deliveredFace.opacity(0.60))
                        }
                    }
                GeometryReader { field in
                    ZStack {
                        if tracker.phase == .calibrating {
                            RoundedRectangle(cornerRadius: 24).fill(Color.cardFace)
                            let dot = SayCalibration.dots[tracker.dot]
                            ring(tracker.progress, size: min(60, min(field.size.width, field.size.height) * 0.18))
                                .position(location(dot, in: field.size))
                        } else {
                            board
                        }
                    }
                }
            }
            .onChange(of: size) { _ in
                tracker.stop("Screen size changed. Start again when ready.")
                onStop()
            }
        }
    }

    private func location(_ point: SayPoint, in size: CGSize) -> CGPoint {
        func offset(_ x: Double, _ length: CGFloat) -> CGFloat {
            length * (0.5 + x * SayGrid.dotScale)
        }
        return CGPoint(x: offset(point.x, size.width), y: offset(point.y, size.height))
    }

    @ViewBuilder private var status: some View {
        VStack(spacing: 5) {
            if !tracker.tracked {
                Label(tracker.guidance, systemImage: "face.dashed").font(.title3.bold())
            } else if tracker.phase == .calibrating {
                Text("Look at the dot").font(.title2.bold())
                Text(tracker.checkingCenter ? "Checking alignment" : "Calibration · \(tracker.dot + 1) of 5").foregroundStyle(.secondary)
            } else if tracker.gaze.resting {
                Label("Resting", systemImage: "moon.fill").font(.title3.bold())
                Text("Open your eyes to resume.").foregroundStyle(.secondary)
            } else if tracker.phase == .practice {
                Text("Select the star · \(tracker.trial + 1) of 4").font(.headline)
                Text(tracker.feedback.isEmpty ? "Silent practice" : tracker.feedback)
                ProgressView(value: max(0, 1 - tracker.progress)).tint(.sayInk)
            } else {
                let pages = deck.pageCount(grid: grid)
                Text(deck.title + (pages > 1 ? "  ·  \(deck.pageIndex % pages + 1) / \(pages)" : ""))
                    .font(.headline).burmeseLineSpacing(deck.title, relativeTo: .headline)
                    .foregroundStyle(Color.sayInk).accessibilityIdentifier("msay-eye-page")
                if !deck.text.isEmpty {
                    Text(deck.text).font(.title3.bold()).burmeseLineSpacing(deck.text, relativeTo: .title3)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("msay-eye-text")
                }
                if let playbackIssue {
                    Text(playbackIssue).font(.footnote).burmeseLineSpacing(playbackIssue, relativeTo: .footnote)
                }
            }
        }.multilineTextAlignment(.center)
    }

    private var board: some View {
        let items = visible
        let gap: CGFloat = grid.rows == 3 ? 8 : 12
        return VStack(spacing: gap) {
            ForEach(0..<grid.rows, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(grid.indices(in: row), id: \.self) { index in
                        if let item = items[index] {
                            tile(index, item)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func isCover(_ item: SayEyeItem) -> Bool {
        if case .open = item.command { return true }
        return false
    }

    private func tile(_ index: Int, _ item: SayEyeItem) -> some View {
        let active = tracker.tracked && tracker.gaze.focus == index
        let goal = tracker.phase == .practice && tracker.target == index
        let navigation = item.choice == nil && !deck.reviewing && !goal && !isCover(item)
        let selected = item.choice != nil && item.choice?.id == deck.selected
        return GeometryReader { proxy in
            let compact = proxy.size.width < 150 || proxy.size.height < 155
            let size = min(proxy.size.width * 0.58, min(124, max(28, proxy.size.height * 0.45)))
            ScrollView {
                Button { select(index) } label: {
                    CommunicationLabel(item: goal ? SayEyeItem(item.title, "star.fill", item.command) : item,
                                       size: size, captions: captions, compact: compact)
                        .padding(.horizontal, compact ? 5 : 10)
                        .padding(.vertical, item.presentation == .text ? (compact ? 24 : 30) : (compact ? 5 : 10))
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height).contentShape(Rectangle())
                        .overlay(alignment: .topTrailing) {
                            if !active { CardIndicator(item: item, selected: selected) }
                        }
                }
                .buttonStyle(CommunicationTileStyle(selected: selected, navigation: navigation, focused: active,
                                                    color: item.color, palette: palette))
                .accessibilityLabel(item.title).accessibilityHint(item.cardHint)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("msay-eye-tile-\(index)")
            }
            .id(item.command)
            .clipShape(RoundedRectangle(cornerRadius: navigation ? 18 : 24))
            .overlay {
                let frame = RoundedRectangle(cornerRadius: navigation ? 18 : 24, style: .continuous)
                frame.strokeBorder(Color.cardFace, lineWidth: 7)
                    .overlay(frame.strokeBorder(Color.sayInk, lineWidth: 4))
                    .opacity(active ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: active)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                if active {
                    ring(tracker.gaze.progress, size: compact ? 16 : 23)
                        .padding(4).background(Color.cardFace, in: Circle())
                        .padding(6).allowsHitTesting(false)
                }
            }
        }
    }

    private func ring(_ progress: Double, size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(Color.sayInk.opacity(0.18), lineWidth: 5)
            Circle().trim(from: 0, to: progress).stroke(Color.sayInk, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(Color.sayInk).padding(size * 0.32)
        }.frame(width: size, height: size)
    }
}
