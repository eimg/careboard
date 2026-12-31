import CryptoKit
import SwiftUI

struct BoardPlayer: View {
    @State private var session: BoardSession
    @State private var eyeControl = false
    @State private var notice: String?
    @State private var wasAwake = false
    @State private var settings = false
    @StateObject private var speech = BoardSpeech()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SayPreference.speak) private var speak = true
    @AppStorage(SayPreference.awake) private var awake = false
    @AppStorage(SayPreference.large) private var large = false
    @AppStorage(SayPreference.confirm) private var confirm = false
    @AppStorage(SayPreference.captions) private var captions = false

    init(board: BoardDocument) {
        _session = State(initialValue: BoardSession(board: board))
    }

    var body: some View {
        VStack(spacing: 10) {
            if eyeControl {
                MSayEyePanel(speak: speak, deck: SayEyeDeck(session: session, captions: captions),
                             playbackIssue: notice ?? speech.playbackError, onStop: stop,
                             onCommand: eyeCommand)
            } else {
                header
                if let pending = session.pending { review(pending) }
                else { choices }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10)
        .frame(maxWidth: eyeControl ? .infinity : 1050).frame(maxWidth: .infinity)
        .background(Color.sayCanvas.ignoresSafeArea()).tint(.sayInk)
        .interactiveDismissDisabled().privacySensitive()
        .sheet(isPresented: $settings) { BoardSettings() }
        .onAppear {
            wasAwake = UIApplication.shared.isIdleTimerDisabled
            if awake { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onChange(of: awake) { UIApplication.shared.isIdleTimerDisabled = $0 || wasAwake }
        .onDisappear {
            speech.close()
            UIApplication.shared.isIdleTimerDisabled = wasAwake
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if awake { UIApplication.shared.isIdleTimerDisabled = wasAwake }
            stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if awake { UIApplication.shared.isIdleTimerDisabled = true }
        }
    }

    private func tool(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.bold()).frame(width: 44, height: 48).contentShape(Rectangle())
        }.accessibilityLabel(title)
    }

    private var header: some View {
        HStack(spacing: 2) {
            tool("Close board", "xmark") { dismiss() }.accessibilityIdentifier("msay-exit")
            if session.path.count > 1 && session.pending == nil {
                tool("Back", "chevron.backward") { perform(.back) }
                if session.path.count > 2 { tool("Start page", "house") { perform(.home) } }
            }
            Text(session.path.count == 1 ? session.board.name : session.page.title)
                .font(.headline).lineLimit(1).frame(maxWidth: .infinity)
            tool(speak ? "Mute" : "Speak messages", speak ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                speech.leaveSource()
                notice = nil
                speak.toggle()
            }
            if session.pending == nil {
                tool("Eye Control", "eye") { stop(); eyeControl = true }.accessibilityIdentifier("start-eyes")
                tool("Settings", "slider.horizontal.3") { stop(); settings = true }
            }
        }.padding(.top, 4)
    }

    private var choices: some View {
        GeometryReader { proxy in
            let page = session.page
            let count = page.choices.count
            let maxColumns = typeSize.isAccessibilitySize || proxy.size.width < 310 ? 1 :
                (proxy.size.width >= 640 && !large ? 3 : 2)
            let columns = min(count, maxColumns)
            let rows = (count + columns - 1) / columns
            let reserve: CGFloat = page.prompt.isEmpty ? 0 : 65
            // Keep tiles in place after an answer. A new readout must not move the next target.
            let outputHeight = min(144, max(78, proxy.size.height * 0.19))
            let height = max(large ? 175 : 126, (proxy.size.height - reserve - outputHeight - 8) / CGFloat(rows) - 14)
            VStack(spacing: 8) {
                ScrollView {
                    VStack(spacing: 12) {
                        if !page.prompt.isEmpty {
                            Text(page.prompt).font(.title2.bold()).burmeseLineSpacing()
                                .multilineTextAlignment(.center).padding(.vertical, 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                            ForEach(page.choices) { choice in
                                tile(choice, height: height, page: page)
                            }
                        }
                    }
                }.id(page.id)
                if let delivered = session.delivered {
                    readout(delivered).frame(height: outputHeight).id(delivered.id)
                }
            }
        }
    }

    private func tile(_ choice: BoardChoice, height: CGFloat, page: BoardPage) -> some View {
        let selected = session.delivered?.id == choice.id
        return Button { perform(.choose(choice.id)) } label: {
            ChoiceLabel(choice: choice, picturesOnly: page.picturesOnly, captions: captions,
                        symbolSize: large ? 54 : 40, large: large)
                .padding(12).frame(maxWidth: .infinity, minHeight: height)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
                .overlay {
                    if selected { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.sayInk, lineWidth: 4) }
                }
                .overlay(alignment: .topTrailing) {
                    if choice.destination != nil {
                        Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.secondary).padding(12)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(choice.label)
    }

    private func readout(_ choice: BoardChoice) -> some View {
        HStack {
            if speak { tool("Repeat", "speaker.wave.2.fill") { perform(.replay) } }
            ScrollView {
                output(choice)
                playbackInfo
            }
            tool("Clear message", "xmark.circle") { perform(.clear) }
        }.padding(8).background(Color.sayInk.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
    }

    private func review(_ choice: BoardChoice) -> some View {
        VStack(spacing: 18) {
            ScrollView {
                Text("Preview").font(.headline).foregroundStyle(.secondary)
                output(choice).padding(.vertical, 20)
                if speak {
                    Button { perform(.replay) } label: { Label("Listen again", systemImage: "speaker.wave.2.fill") }
                        .buttonStyle(.bordered).controlSize(.large)
                }
                playbackInfo
            }
            HStack {
                Button { perform(.cancel) } label: {
                    Label(captions ? "Cancel" : "မလုပ်တော့ဘူး", systemImage: "xmark").frame(maxWidth: .infinity, minHeight: 64)
                }.buttonStyle(.bordered).accessibilityIdentifier("cancel-choice")
                Button { perform(.confirm) } label: {
                    Label(captions ? "Confirm" : "အတည်ပြုမယ်", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 64)
                }.buttonStyle(.borderedProminent).tint(.sayFill).accessibilityIdentifier("confirm-choice")
            }.font(.headline)
        }
    }

    private func output(_ choice: BoardChoice) -> some View {
        VStack {
            Text(choice.output).font(.title.bold()).burmeseLineSpacing(relativeTo: .title)
                .accessibilityIdentifier("board-output")
            if captions && !choice.caption.isEmpty { Text(choice.caption).font(.title3) }
        }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    @ViewBuilder private var playbackInfo: some View {
        if let error = notice ?? speech.playbackError { Text(error).font(.footnote) }
        else { SayVoiceStatus(voice: speech.voice) }
    }

    private func stop() {
        speech.close()
        notice = nil
        session.perform(.cancel, confirm: confirm)
    }

    private func eyeCommand(_ command: SayEyeItem.Command) {
        switch command {
        case .act(let action): perform(action)
        case .mute: speech.leaveSource(); notice = nil; speak.toggle()
        case .touch: stop(); eyeControl = false
        case .next, .previous: break
        }
    }

    private func perform(_ action: BoardSession.Action) {
        speech.leaveSource()
        notice = nil
        let result = session.perform(action, confirm: confirm)
        guard speak else { return }
        switch result {
        case .none: break
        case .preview(let choice):
            if let bytes = choice.recording { speech.playRecording(bytes) }
            else { play(choice.label) }
        case .speak(let choice):
            if let bytes = choice.recording { speech.playRecording(bytes) }
            else { play(choice.output) }
        }
    }

    private func play(_ text: String) {
        let key = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        if let clip = Bundle.main.url(forResource: key, withExtension: "m4a", subdirectory: "MSayAudio") {
            speech.playFile(clip)
        } else if ReadingVoice.selected != nil {
            speech.play(text)
        } else {
            notice = "For custom speech, record this choice or download a voice in Settings → Read Aloud."
        }
    }
}

struct ChoiceLabel: View {
    let choice: BoardChoice
    let picturesOnly: Bool
    let captions: Bool
    let symbolSize: CGFloat
    var compact = false
    var large = false

    private var ink: Color {
        switch choice.symbol {
        case "xmark.circle.fill", "stop.circle.fill", "bolt.heart.fill": return .red
        case "hand.raised.fill": return .orange
        default: return .sayInk
        }
    }

    var body: some View {
        VStack(spacing: compact ? 4 : 10) {
            let side = picturesOnly ? symbolSize * 1.6 : symbolSize
            if let bytes = choice.photo, let image = UIImage(data: bytes) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(height: symbolSize * 2.1).clipShape(RoundedRectangle(cornerRadius: 12))
            } else if choice.symbol == "figure.stand", let site = SaySite.allCases.first(where: { $0.message == choice.label }) {
                SayBodyMark(site: site).frame(width: side, height: side * 1.5)
            } else {
                Image(systemName: UIImage(systemName: choice.symbol) == nil ? "bubble.left.fill" : choice.symbol)
                    .font(.system(size: side, weight: .medium)).foregroundStyle(ink)
            }
            if !picturesOnly {
                Text(choice.label).font(compact ? .subheadline.bold() : (large ? .title.bold() : .title3.bold()))
                    .burmeseLineSpacing().fixedSize(horizontal: false, vertical: true)
            }
            if captions && !choice.caption.isEmpty {
                Text(choice.caption).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
        }.multilineTextAlignment(.center).accessibilityElement(children: .ignore).accessibilityLabel(choice.label)
    }
}

private struct SayVoiceStatus: View {
    @ObservedObject var voice: ReadAloud
    var body: some View {
        if !voice.status.isEmpty {
            Text(voice.status).font(.subheadline).burmeseLineSpacing(relativeTo: .subheadline)
        }
    }
}

/// Paired markers on limbs avoid implying that the user picked a side.
struct SayBodyMark: View {
    let site: SaySite
    @Environment(\.colorScheme) private var scheme

    private var points: [CGPoint] {
        switch site {
        case .head: return [CGPoint(x: 30, y: 9)]
        case .throat: return [CGPoint(x: 30, y: 19)]
        case .chest: return [CGPoint(x: 30, y: 28)]
        case .stomach: return [CGPoint(x: 30, y: 41)]
        case .back: return [CGPoint(x: 30, y: 33)]
        case .waist: return [CGPoint(x: 30, y: 43)]
        case .hand: return [CGPoint(x: 8, y: 51), CGPoint(x: 52, y: 51)]
        case .foot: return [CGPoint(x: 19, y: 82), CGPoint(x: 41, y: 82)]
        }
    }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 60, y: size.height / 90)
            let ink: Color = scheme == .dark ? Color(white: 0.82) : Color(red: 0.24, green: 0.36, blue: 0.48)
            let body = Path(roundedRect: CGRect(x: 20, y: 20, width: 20, height: 34), cornerRadius: 7)
            context.fill(body, with: .color(ink))
            context.fill(Path(ellipseIn: CGRect(x: 22, y: 1, width: 16, height: 17)), with: .color(ink))
            var limbs = Path()
            limbs.move(to: CGPoint(x: 30, y: 15))
            limbs.addLine(to: CGPoint(x: 30, y: 24))
            for x in [CGFloat(1), -1] {
                limbs.move(to: CGPoint(x: 30, y: 24))
                limbs.addLine(to: CGPoint(x: 30 + x * 13, y: 25))
                limbs.addLine(to: CGPoint(x: 30 + x * 22, y: 51))
                limbs.move(to: CGPoint(x: 30 + x * 5, y: 48))
                limbs.addLine(to: CGPoint(x: 30 + x * 9, y: 82))
                limbs.addLine(to: CGPoint(x: 30 + x * 13, y: 82))
            }
            context.stroke(limbs, with: .color(ink), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            if site == .back || site == .waist {
                var spine = Path()
                spine.move(to: CGPoint(x: 30, y: 23))
                spine.addLine(to: CGPoint(x: 30, y: 48))
                context.stroke(spine, with: .color(.white), style: StrokeStyle(lineWidth: 2, dash: [2, 2]))
            }
            for point in points {
                let spot = Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
                context.fill(spot, with: .color(Color(red: 0.89, green: 0.13, blue: 0.18)))
                context.stroke(spot, with: .color(.white), lineWidth: 2)
            }
        }.accessibilityHidden(true)
    }
}
