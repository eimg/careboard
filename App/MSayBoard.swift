import CryptoKit
import SwiftUI

struct MSayBoard: View {
    @State private var eyeControl: Bool
    @State private var eyeBoards: Bool
    @State private var eyePending: SayChoice.Action?
    @State private var tools = false
    @ScaledMetric(relativeTo: .title) private var answerHeight: CGFloat = 132
    @State private var lastReply: TimeInterval?
    @AppStorage(SayPreference.captions) private var captions = false
    @State private var session: SaySession
    @State private var editor = false
    @State private var clearing = false
    @State private var review: String?
    @State private var notice: String?
    @State private var wasAwake = false
    @State private var personal = SayPreference.phrases
    @StateObject private var speech = BoardSpeech()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SayPreference.speak) private var speak = true
    @AppStorage(SayPreference.awake) private var awake = false
    @AppStorage(SayPreference.large) private var large = false
    @AppStorage(SayPreference.confirm) private var confirm = false

    init(mode: SayMode) {
        _eyeControl = State(initialValue: mode == .eyes)
        _eyeBoards = State(initialValue: mode == .eyes)
        var initial = SaySession()
        if mode == .answers { initial.apply(.open(.answers)) }
        if mode == .free { initial.apply(.open(.write)) }
        _session = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 10) {
            if eyeControl {
                MSayEyePanel(speak: speak,
                             deck: SayEyeDeck(session: session, personal: personal, boards: eyeBoards,
                                              pending: eyePending, speak: speak, captions: captions),
                             playbackIssue: notice ?? speech.playbackError,
                             onStop: { speech.close(); eyePending = nil },
                             onCommand: eyeCommand)
            } else {
                header
                if let review {
                    confirmation(review)
                } else if session.page == .answers {
                    replies
                } else if let message = session.message {
                    output(message)
                } else {
                    board
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10)
        .frame(maxWidth: eyeControl ? .infinity : 1050).frame(maxWidth: .infinity)
        .background(Color.sayCanvas.ignoresSafeArea())
        .tint(.sayInk)
        .interactiveDismissDisabled()
        .privacySensitive()
        .onAppear {
            wasAwake = UIApplication.shared.isIdleTimerDisabled
            if awake { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onDisappear {
            speech.close()
            if awake { UIApplication.shared.isIdleTimerDisabled = wasAwake }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if awake { UIApplication.shared.isIdleTimerDisabled = wasAwake }
            speech.close()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if awake { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .sheet(isPresented: $tools) {
            sessionTools
        }
        .sheet(isPresented: $editor) {
            SayEditor(text: session.draft) { session.edit($0) }
        }
        .alert("Clear this draft?", isPresented: $clearing) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { session.apply(.clear) }
        }
    }

    private func eyeCommand(_ command: SayEyeItem.Command) {
        switch command {
        case .boards:
            speech.close()
            eyePending = nil
            notice = nil
            eyeBoards = true
        case .resume: eyeBoards = false
        case .board(let page):
            perform(.home)
            if page != .home { session.apply(.open(page)) }
            eyeBoards = false
        case .touch:
            speech.close()
            eyePending = nil
            eyeControl = false
        case .captions: captions.toggle()
        case .mute:
            speak.toggle()
            if !speak { speech.close() }
        case .replay:
            if let message = session.message { play(message) }
        case .select(let action):
            if case .say = action, confirm { eyePending = action }
            else if action == .clear { eyePending = action }
            else { perform(action) }
        case .confirm(let action):
            guard eyePending == action else { return }
            eyePending = nil
            perform(action)
        case .cancel: eyePending = nil
        case .next, .previous: break // Handled locally without touching the session.
        }
    }

    private func startEyes() {
        speech.close()
        review = nil
        eyeBoards = false
        eyeControl = true
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                speech.close()
                dismiss()
            } label: {
                Image(systemName: "xmark").frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("End session").accessibilityHint("Closes the board and clears this session’s text.")
            .accessibilityIdentifier("msay-exit")
            Spacer(minLength: 0)
            Text(session.page.title)
                .font(.headline).burmeseLineSpacing(relativeTo: .headline)
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: startEyes) {
                Image(systemName: "eye.fill").frame(width: 44, height: 48).contentShape(Rectangle())
            }.accessibilityLabel("Eye Control").accessibilityIdentifier("msay-use-eyes")
            Button {
                speak.toggle()
                if !speak { speech.close() }
            } label: {
                Image(systemName: speak ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }.accessibilityLabel(speak ? "Mute messages" : "Speak messages")
            Button {
                speech.leaveSource()
                tools = true
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 48, height: 48).contentShape(Rectangle())
            }.accessibilityLabel("Session controls").accessibilityIdentifier("msay-tools")
        }
        .font(.title3.weight(.semibold)).foregroundStyle(.primary)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.top, 4)
    }

    private var sessionTools: some View {
        NavigationStack {
            List {
                Section("Go to") {
                    toolLink("Yes / No", icon: "checkmark.bubble.fill", page: .answers)
                    toolLink("Quick Talk", icon: "square.grid.2x2.fill", page: .home)
                    toolLink("Free Talk", icon: "text.cursor", page: .write)
                    toolLink("Communication", icon: "bubble.left.and.bubble.right.fill", page: .clarify)
                    if !personal.isEmpty { toolLink("My phrases", icon: "star.fill", page: .personal) }
                }
                Section {
                    Toggle("Speak messages", isOn: $speak)
                    Toggle("English captions", isOn: $captions)
                } footer: {
                    Text("Captions are available for built-in messages. The voice speaks Burmese.")
                }
            }
            .navigationTitle("Session controls").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { tools = false } } }
        }
    }

    private func toolLink(_ title: String, icon: String, page: SayPage) -> some View {
        Button {
            review = nil
            perform(.home)
            if page != .home { session.apply(.open(page)) }
            tools = false
        } label: { Label(title, systemImage: icon) }
        .accessibilityIdentifier("msay-go-" + title)
    }

    @ViewBuilder private func caption(_ text: String, prominent: Bool = false) -> some View {
        if captions, let value = SayCaption.english[text] {
            Text(value).font(prominent ? .title3.weight(.semibold) : .subheadline.weight(.medium))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
        }
    }

    /// Repeated questions keep every target still, even when the same answer is given twice.
    private var replies: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > 610
            let columns = typeSize.isAccessibilitySize ? 1 : (wide ? 3 : 2)
            let rows = 6 / columns
            let displayHeight = min(answerHeight, max(100, geometry.size.height * 0.36))
            let height = max(large ? 174 : 126, (geometry.size.height - displayHeight - 8) / CGFloat(rows) - 12)
            let items = session.page.choices(draft: "", personal: [])
            VStack(spacing: 12) {
                ScrollView {
                    replyReadout.frame(minHeight: displayHeight)
                }
                .frame(height: displayHeight)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
                .id(session.answerNumber)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                        ForEach(items.indices, id: \.self) { index in
                            tile(items[index], height: height, index: index)
                        }
                    }
                }
            }
        }
    }

    private var replyReadout: some View {
        HStack(spacing: 4) {
            if let message = session.message {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Last answer · \(session.answerNumber)").font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary).accessibilityIdentifier("msay-answerNumber")
                    Text(message).font(.title.bold()).burmeseLineSpacing(relativeTo: .title)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("msay-message")
                    caption(message)
                    if notice != nil || speech.playbackError != nil { playbackInfo }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { play(message) } label: {
                    Image(systemName: "speaker.wave.2.fill").frame(width: 50, height: 54).contentShape(Rectangle())
                }.accessibilityLabel("Repeat answer").accessibilityIdentifier("msay-repeat")
                Button { perform(.backToChoices) } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 46, height: 54).contentShape(Rectangle())
                }.accessibilityLabel("Clear answer").accessibilityIdentifier("msay-clearAnswer")
            } else {
                VStack(spacing: 7) {
                    Text("အဖြေကို ရွေးပါ").font(.title3.bold()).burmeseLineSpacing(relativeTo: .title3)
                    Text("Choose an answer").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
            }
        }
        .font(.title2).tint(.primary).padding(.horizontal, 16).padding(.vertical, 10)
    }

    @ViewBuilder private var board: some View {
        GeometryReader { proxy in
            let count = typeSize.isAccessibilitySize || proxy.size.width < 315 ? 1 :
                (proxy.size.width > 680 ? (large ? 2 : 3) : (large ? 1 : 2))
            let items = session.page.choices(draft: session.draft, personal: personal)
            let rows = max(1, (items.count + count - 1) / count)
            let room = proxy.size.height - (session.writing ? 100 : 0)
            let height = max(large ? 145 : 100, min(200, (room + 6) / CGFloat(rows) - 12))
            ScrollView {
                VStack(spacing: 14) {
                    if session.writing {
                        Button { editor = true } label: {
                            HStack {
                                Text(session.draft.isEmpty ? "စာရေးရန်" : session.draft)
                                    .font(.title2.bold()).burmeseLineSpacing(relativeTo: .title2)
                                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "keyboard").font(.title2)
                            }
                            .padding(18).frame(minHeight: 86)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                        }.accessibilityIdentifier("msay-draft")
                        if session.page == .write {
                            Text(session.draft.isEmpty ? "Start with a word or topic" : "Choose what comes next or speak your draft")
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if items.isEmpty {
                        Text("Add personal phrases in CareBoard → Caregiver settings.")
                            .font(.title3).multilineTextAlignment(.center).padding()
                    }
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(0..<rows, id: \.self) { row in
                            GridRow {
                                ForEach(0..<count, id: \.self) { column in
                                    let index = row * count + column
                                    if index < items.count {
                                        tile(items[index], height: height, index: index)
                                    } else {
                                        Color.clear.gridCellUnsizedAxes([.vertical, .horizontal])
                                    }
                                }
                            }
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                }.padding(.vertical, 2)
            }.id(String(describing: session.page) + (session.writing ? session.draft : ""))
        }
        if session.page != .home {
            HStack {
                actionButton("နောက်သို့", icon: "arrow.backward", id: "back") { session.apply(.back) }
                actionButton("အစသို့", icon: "house.fill", id: "home") { session.apply(.home) }
            }
        }
    }

    private func tile(_ item: SayChoice, height: CGFloat, index: Int) -> some View {
        let accent: Color = switch item.icon {
        case "checkmark.circle.fill", "speaker.wave.2.fill": .sayFill
        case "xmark.circle.fill", "stop.circle.fill", "bolt.heart.fill": .red
        case "hand.raised.fill": .orange
        case "lungs.fill": .purple
        default: .sayInk
        }
        let strong = item.icon == "checkmark.circle.fill" || item.icon == "xmark.circle.fill" || item.icon == "speaker.wave.2.fill"
        return Button {
            if session.page == .answers {
                let now = ProcessInfo.processInfo.systemUptime
                guard lastReply.map({ now - $0 >= 0.55 }) ?? true else { return }
                lastReply = now
            }
            if case .say(let message) = item.action, confirm { review = message }
            else if item.action == .clear { clearing = true }
            else { perform(item.action) }
        } label: {
            VStack(spacing: 8) {
                if session.page == .pain, SaySite.allCases.indices.contains(index) {
                    SayBodyMark(site: SaySite.allCases[index]).frame(width: 55, height: 70)
                } else if case .intensity = session.page {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(0..<3, id: \.self) { bar in
                            Capsule().fill(bar <= index ? Color.red : Color.secondary.opacity(0.2))
                                .frame(width: 14, height: CGFloat(14 + bar * 10))
                        }
                    }.accessibilityHidden(true)
                } else {
                    Image(systemName: item.icon)
                        .font(.system(size: large || session.page == .answers ? 38 : 29, weight: .medium))
                        .foregroundStyle(strong ? .white : accent).accessibilityHidden(true)
                }
                Text(item.title)
                    .font(large ? .title.bold() : (session.page == .answers ? .title2.bold() : .title3.bold()))
                    .burmeseLineSpacing(relativeTo: large ? .title : .title2)
                    .foregroundStyle(strong ? Color.white : .primary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if captions, let gloss = SayCaption.english[item.title] {
                    Text(gloss).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                        .foregroundStyle(strong ? Color.white.opacity(0.95) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
            .background(strong ? (accent == .red ? Color(red: 0.73, green: 0.15, blue: 0.22) : accent)
                        : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
            .overlay {
                if case .open = item.action {
                    Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("msay-tile-\(index)")
    }

    private func actionButton(_ title: String, icon: String, id: String, primary: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline).burmeseLineSpacing(relativeTo: .headline)
                .multilineTextAlignment(.center).padding(10)
                .frame(maxWidth: .infinity, minHeight: 64)
                .foregroundStyle(primary ? Color.white : .primary)
                .background(primary ? Color.sayFill : Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 18))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("msay-" + id)
    }

    private func confirmation(_ text: String) -> some View {
        ScrollView {
            Text("Confirm message").font(.headline).foregroundStyle(.secondary).padding()
            largeText(text)
            caption(text, prominent: true).padding(.bottom)
            actionButton("အတည်ပြုမယ်", icon: "checkmark.circle.fill", id: "confirm", primary: true) {
                review = nil
                lastReply = ProcessInfo.processInfo.systemUptime
                perform(.say(text))
            }
            actionButton("မပြောတော့ဘူး", icon: "xmark.circle.fill", id: "cancel") { review = nil }
        }
    }

    private func largeText(_ text: String) -> some View {
        Text(text).font(.system(.largeTitle, design: .rounded, weight: .bold))
            .burmeseLineSpacing(relativeTo: .largeTitle).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal).padding(.vertical, 32)
            .frame(maxWidth: .infinity)
    }

    private func output(_ message: String) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 8) {
                        Image(systemName: "quote.bubble.fill").font(.system(size: 50)).foregroundStyle(Color.sayInk)
                        largeText(message).accessibilityIdentifier("msay-message")
                        caption(message, prominent: true)
                        playbackInfo
                    }
                    .padding(.vertical, 20).frame(minHeight: proxy.size.height * 0.48)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 28))
                    if let follow = session.followUp {
                        actionButton(follow.title, icon: follow.icon, id: "pain", primary: true) { perform(follow.action) }
                        caption(follow.title)
                    }
                    actionButton("ထပ်ပြောမယ်", icon: "speaker.wave.2.fill", id: "repeat", primary: session.followUp == nil) {
                        play(message)
                    }
                    actionButton("နောက်သို့", icon: "arrow.backward", id: "back") { perform(.backToChoices) }
                    if session.page != .home {
                        actionButton("အစသို့", icon: "house.fill", id: "home") { perform(.home) }
                    }
                }
            }
        }
    }

    private var playbackInfo: some View {
        Group {
            if let error = notice ?? speech.playbackError {
                Text(error).font(.subheadline).burmeseLineSpacing(relativeTo: .subheadline)
            } else if speech.playingClip {
                Image(systemName: "waveform").accessibilityLabel("Speaking")
            } else {
                SayVoiceStatus(voice: speech.voice)
            }
        }
        .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
    }

    private func perform(_ action: SayChoice.Action) {
        speech.leaveSource()
        notice = nil
        session.apply(action)
        if case .say(let text) = action, speak { play(text) }
    }

    private func play(_ text: String) {
        speech.leaveSource()
        notice = nil
        let key = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        if let clip = Bundle.main.url(forResource: key, withExtension: "m4a", subdirectory: "MSayAudio") {
            speech.playFile(clip)
        } else if ReadingVoice.selected != nil {
            speech.play(text)
        } else {
            notice = "For custom speech, choose a voice in CareBoard → Caregiver settings → Read Aloud."
        }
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
