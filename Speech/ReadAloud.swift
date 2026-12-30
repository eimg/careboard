import AVFoundation
import Combine
import os

@MainActor protocol SpeechRendering: AnyObject {
    var failed: Bool { get }
    func next(_ text: String?, wide: Bool) async throws -> SpeechRenderer.Window?
    func stopStream(discardReplay: Bool)
    func close()
}

enum SpeechRenderer {
    enum Failure: Error { case generation }
    struct Window {
        let pcm: Data
        let phraseEnd: Bool
        let sentenceEnd: Bool
        let renderSeconds: Double
    }

    // Larger windows amortize overlapping context once the player has audio.
    static var wideWindows: Bool {
        let info = ProcessInfo.processInfo
        let temperature = info.thermalState
        return (temperature == .nominal || temperature == .fair) && info.physicalMemory >= 4 * 1024 * 1024 * 1024
    }

}

/// A single voice owns this cache. Rate is applied downstream of these samples.
/// The native stream stays positioned just beyond the last cached window.
struct SpeechReplay {
    let limit: Int
    private var text: String?
    private var windows = [SpeechRenderer.Window]()
    private var bytes = 0
    private var cursor = 0
    private(set) var complete = false

    init(limit: Int) { self.limit = limit }

    mutating func clear() { self = Self(limit: limit) }

    var hasPartialStream: Bool { !complete && !windows.isEmpty }

    private func matches(_ input: String) -> Bool { text?.utf8.elementsEqual(input.utf8) == true }

    func canReplay(_ input: String) -> Bool { complete && matches(input) }

    func audio(for input: String) -> [Data]? {
        canReplay(input) ? windows.map { $0.pcm } : nil
    }

    mutating func begin(_ input: String) {
        if !matches(input) {
            clear()
            text = input
        }
        cursor = 0
    }

    mutating func take() -> SpeechRenderer.Window? {
        guard cursor < windows.count else { return nil }
        let window = windows[cursor]
        cursor += 1
        return .init(pcm: window.pcm, phraseEnd: window.phraseEnd,
                     sentenceEnd: window.sentenceEnd, renderSeconds: 0)
    }

    mutating func append(_ window: SpeechRenderer.Window?) {
        guard text != nil else { return }
        guard let window else {
            complete = !windows.isEmpty
            return
        }
        guard window.pcm.count <= limit - bytes else { clear(); return }
        bytes += window.pcm.count
        windows.append(window)
        cursor = windows.count
    }
}

/// Output only. Schedule contiguous 24 kHz mono buffers on one playback timeline.
/// Keep at most two converted buffers on the player while rendering the next.
@MainActor private final class SpeechOutput {
    private let engine = AVAudioEngine()
    private let source = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private(set) var queued = 0
    var onSpace: (() -> Void)?
    var rate: Float {
        get { pitch.rate }
        set { pitch.rate = newValue }
    }

    init(rate: Float) throws {
        engine.attach(source)
        engine.attach(pitch)
        engine.connect(source, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)
        pitch.rate = rate
        try engine.start()
    }

    func enqueue(_ data: Data, paused: Bool) throws {
        let frames = AVAudioFrameCount(data.count / 2)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0], engine.isRunning else {
            throw SpeechRenderer.Failure.generation
        }
        buffer.frameLength = frames
        data.withUnsafeBytes { bytes in
            for i in 0..<Int(frames) {
                samples[i] = Float(bytes.loadUnaligned(fromByteOffset: i*2, as: Int16.self)) / 32768
            }
        }
        queued += 1
        source.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                self?.queued -= 1
                self?.onSpace?()
            }
        }
        if !paused && !source.isPlaying { source.play() }
    }

    func setPaused(_ value: Bool) {
        if value { source.pause() }
        else if queued > 0 && engine.isRunning { source.play() }
    }

    func stop() {
        source.stop()
        engine.stop()
    }
}


@MainActor final class ReadAloud: ObservableObject {
    private let rate: Float = 1
    private let idleTimeout: Duration = .seconds(120)
    private var selected: ReadingVoice?
    @Published private(set) var status = ""
    @Published private(set) var active = false
    private var renderer: SpeechRendering?
    private var output: SpeechOutput?
    private var idle: Task<Void, Never>?
    private var task: Task<Void, Never>?
    private var synthesis: Task<Void, Never>?
    private var spaceGate: CheckedContinuation<Void, Never>?

    private func wakeProducer() {
        spaceGate?.resume()
        spaceGate = nil
    }

    private var ownsSession = false
    private var interruption: NSObjectProtocol?
    private var route: NSObjectProtocol?
    private var initialOutputs = Set<String>()

    static let preparing = "ခဏစောင့်ပါ..."
    static let reading = "အသံထွက်ဖတ်နေသည်"
    private var available: Int? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return Int(os_proc_available_memory())
        #endif
    }

    // Let scheduled buffers finish under pressure before deciding whether
    // another allocation is safe. Never abandon a partial sentence to play it.
    private func makeRoom(for bytes: Int) async throws -> Bool {
        while true {
            try Task.checkCancellation()
            switch SpeechMemory.decision(available: available, needed: bytes, queued: output?.queued ?? 0) {
            case .proceed: return true
            case .drain: try await Task.sleep(nanoseconds: 50_000_000)
            case .stop:
                malloc_zone_pressure_relief(nil, 0)
                if SpeechMemory.decision(available: available, needed: bytes, queued: 0) == .proceed { return true }
                close("Low memory. Try again.")
                return false
            }
        }
    }

    private func releaseWhenIdle() {
        idle?.cancel()
        guard !active, renderer != nil else { return }
        idle = Task { [weak self, idleTimeout] in
            try? await Task.sleep(for: idleTimeout)
            guard !Task.isCancelled, let self, !active else { return }
            close(status)
        }
    }


    func start(_ text: String) {
        let choice = ReadingVoice.selected
        if choice != selected || renderer?.failed == true { close(); selected = choice }
        guard let folder = choice?.folder else { close("Choose a Read Aloud voice first."); return }
        guard SpeechText.writtenCount(text, limit: 10000, byteLimit: 256 << 10) != nil,
              let parts = try? (SpeechText.oversized(text) ? SpeechText.sections(text, limit: 1500, forSpeech: true) : [text]),
              !parts.isEmpty else {
            status = "စာလုံးရေ ၁၀၀၀၀ သို့မဟုတ် 256 KiB ထက် မကျော်ရပါ။"
            return
        }
        if renderer == nil { renderer = NativeSpeechRenderer(folder: folder) }
        idle?.cancel()
        active = true
        status = Self.preparing
        observeAudioChanges()
        render(parts)
    }

    private func render(_ parts: [String]) {
        task = Task { [weak self] in
            guard let self, !Task.isCancelled, let renderer else { return }
            // Synthesis and the player advance independently. Coalesce wakeups,
            // never audio. Only the main actor touches the reserve and player.
            let (changes, signal) = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
            var reserve = SpeechReserve()
            var finished = false
            synthesis = Task { @MainActor [self] in
                do {
                    var producedAudio = false
                    for (index, part) in parts.enumerated() {
                        var input: String? = part
                        while true {
                            // A short thermal budget must still allow startup and recovery.
                            while (reserve.full(seconds: self.lookAheadSeconds) &&
                                reserve.ready(rate: self.rate, playing: (self.output?.queued ?? 0) > 0)) {
                                try Task.checkCancellation()
                                await withCheckedContinuation { self.spaceGate = $0 }
                                try Task.checkCancellation()
                            }
                            let wide = (self.output?.queued ?? 0) > 0 && SpeechRenderer.wideWindows &&
                                SpeechMemory.decision(available: self.available, needed: 2 * SpeechMemory.window,
                                                      queued: 0) == .proceed
                            guard try await self.makeRoom(for: SpeechMemory.window * (wide ? 2 : 1)) else { return }
                            let window = try await renderer.next(input, wide: wide)
                            try Task.checkCancellation()
                            if let window {
                                input = nil
                                producedAudio = true
                                reserve.append(window.pcm, phraseEnd: window.phraseEnd,
                                               sentenceEnd: window.sentenceEnd, renderSeconds: window.renderSeconds)
                            } else {
                                reserve.finish()
                                if index == parts.count - 1 && !producedAudio {
                                    self.stop(self.active ? "Enter Burmese or English text." : "")
                                    return
                                }
                            }
                            signal.yield()
                            if window == nil { break }
                        }
                    }
                    finished = true
                    signal.yield()
                } catch { signal.finish(throwing: error) }
            }
            defer { signal.finish() }
            do {
                for try await _ in changes {
                    try Task.checkCancellation()
                    while (output?.queued ?? 0) < 2 {
                        let playing = (output?.queued ?? 0) > 0
                        if finished && !reserve.hasSentence {
                            if !playing { stop(); return }
                            break
                        }
                        guard finished || reserve.ready(rate: rate, playing: playing) else {
                            if !playing {
                                status = Self.preparing
                                wakeProducer()
                            }
                            break
                        }
                        let conversion = reserve.conversionBytes
                        if !ownsSession {
                            guard try await makeRoom(for: conversion + SpeechMemory.engine) else { return }
                            try await beginSession()
                            try Task.checkCancellation()
                            output = try SpeechOutput(rate: rate)
                            output?.onSpace = { signal.yield() }
                        }
                        guard try await makeRoom(for: conversion) else { return }
                        try output?.enqueue(reserve.take(), paused: false)
                        wakeProducer()
                        status = Self.reading
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                close(active ? "Couldn’t play speech. Try again." : "")
            }
        }
    }


    private var lookAheadSeconds: Int {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return 5
        default: return 30
        }
    }

    private func beginSession() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            // Stop can arrive while activation is in flight. Submit deactivation
            // from Stop in tap order, never from a late activation callback.
            ownsSession = true
            guard try await session.activate(options: []) else { throw SpeechRenderer.Failure.generation }
        } else {
            try session.setActive(true)
            ownsSession = true
        }
        #else
        try session.setActive(true)
        ownsSession = true
        #endif
        // An inactive session may have missed the route change notification.
        let outputs = Set(session.currentRoute.outputs.map(\.uid))
        guard initialOutputs.isEmpty || initialOutputs.isSubset(of: outputs) else {
            throw SpeechRenderer.Failure.generation
        }
    }

    // The user can disconnect headphones during the initial render, before
    // we activate the playback session. Never let that read start on speaker.
    private func observeAudioChanges() {
        let session = AVAudioSession.sharedInstance()
        initialOutputs = Set(session.currentRoute.outputs.map(\.uid))
        let center = NotificationCenter.default
        interruption = center.addObserver(forName: AVAudioSession.interruptionNotification,
                                          object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        route = center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                   object: session, queue: .main) { [weak self] note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                MainActor.assumeIsolated { self?.stop() }
            }
        }
    }

    func close(_ message: String = "") {
        idle?.cancel()
        idle = nil
        renderer?.close()
        renderer = nil
        stop(message)
    }

    func stop(_ message: String = "") {
        synthesis?.cancel()
        synthesis = nil
        wakeProducer()
        task?.cancel()
        task = nil
        renderer?.stopStream(discardReplay: true)
        output?.stop()
        output = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        if let route { NotificationCenter.default.removeObserver(route) }
        interruption = nil
        route = nil
        initialOutputs.removeAll()
        if ownsSession { endSession() }
        active = false
        status = message
        releaseWhenIdle()
    }

    private func endSession() {
        ownsSession = false
        let session = AVAudioSession.sharedInstance()
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            session.deactivate(options: [.notifyOthersOnDeactivation]) { _, _ in }
            return
        }
        #endif
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
