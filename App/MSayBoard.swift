import CryptoKit
import SwiftUI

/// The library and its open board share one lifetime, including the camera.
struct BoardPlayer: View {
    let boards: [BoardDocument]
    @State private var session: CommunicationSession
    @Binding private var busy: Bool
    private let manage: () -> Void
    @State private var eyeControl = false
    @State private var notice: String?
    @State private var wasAwake = false
    @StateObject private var speech = BoardSpeech()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SayPreference.last) private var last = ""
    @AppStorage(SayPreference.speak) private var speak = true
    @AppStorage(SayPreference.awake) private var awake = false
    @AppStorage(SayPreference.large) private var large = false
    @AppStorage(SayPreference.confirm) private var confirm = false
    @AppStorage(SayPreference.captions) private var captions = false
    @AppStorage(SayPreference.palette) private var palette = CardPalette.soft

    init(boards: [BoardDocument], initial: BoardDocument?, busy: Binding<Bool>, manage: @escaping () -> Void) {
        self.boards = boards
        self.manage = manage
        _busy = busy
        _session = State(initialValue: CommunicationSession(initial: initial))
    }

    init(board: BoardDocument) {
        boards = [board]
        manage = {}
        _busy = .constant(false)
        _session = State(initialValue: CommunicationSession(initial: board, preview: true))
    }

    private var occupied: Bool { session.board != nil || eyeControl || session.overlay != .none }
    private var deck: SayEyeDeck { SayEyeDeck(session: session, boards: boards, captions: captions, speak: speak) }

    var body: some View {
        Group {
            if eyeControl {
                MSayEyePanel(speak: speak, deck: deck, palette: palette, playbackIssue: notice ?? speech.playbackError,
                             onStop: stop, onCommand: run, onGrid: { session.useLayout(.gaze($0)) })
            } else if session.overlay == .paused {
                paused
            } else {
                VStack(spacing: 8) {
                    header
                    if let pending = session.board?.pending { review(pending) }
                    else if boards.isEmpty { emptyLibrary }
                    else { surface }
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
        .frame(maxWidth: eyeControl ? .infinity : 1100, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background(Color.sayCanvas.ignoresSafeArea()).tint(.sayInk)
        .foregroundStyle(Color.cardInk)
        .interactiveDismissDisabled().privacySensitive()
        .onAppear {
            busy = occupied
            wasAwake = UIApplication.shared.isIdleTimerDisabled
            if awake { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onChange(of: occupied) { busy = $0 }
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

    private static let toolWidth: CGFloat = 46

    private func tool(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.semibold))
                .frame(width: Self.toolWidth, height: 48).contentShape(Rectangle())
        }.accessibilityLabel(title)
    }

    private var backButton: some View {
        Button { run(SayEyeItem.back.command) } label: {
            BoardBackLabel()
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(Color.sayInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .accessibilityLabel(SayEyeItem.back.title).accessibilityIdentifier("msay-back")
    }

    private var header: some View {
        HStack(spacing: 3) {
            if let board = session.board {
                backButton
                let title = board.path.count == 1 ? board.board.name : board.page.title
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(2).multilineTextAlignment(.center)
                    .burmeseLineSpacing(title, relativeTo: .headline)
                    .frame(maxWidth: .infinity)
                tool(speak ? "Mute" : "Sound on", speak ? "speaker.wave.2.fill" : "speaker.slash.fill") { run(.mute) }
            } else {
                HStack(spacing: 9) {
                    Image("CareBoardMark").resizable().scaledToFit().frame(width: 32)
                        .foregroundStyle(Color.sayInk).accessibilityHidden(true)
                    Text("CareBoard").font(.system(.title2, design: .rounded, weight: .bold))
                }.accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: manage) {
                    ViewThatFits(in: .horizontal) {
                        Label("Manage", systemImage: "slider.horizontal.3").fixedSize()
                        Image(systemName: "slider.horizontal.3")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
                }.accessibilityLabel("Manage").accessibilityIdentifier("manage")
            }
            if session.board?.pending == nil && !boards.isEmpty {
                tool("Eye Control", "eye") {
                    stop()
                    eyeControl = true
                }.accessibilityIdentifier("start-eyes")
            }
        }
        .padding(.top, 4).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var emptyLibrary: some View {
        VStack(spacing: 18) {
            Spacer()
            CardArt(symbol: "square.grid.2x2.fill", size: 92)
            Text("Your library is empty").font(.title2.bold())
            Button("Add a board", action: manage).buttonStyle(.borderedProminent).tint(.sayFill)
            Spacer()
        }
    }

    private var paused: some View {
        VStack(spacing: 26) {
            CardArt(symbol: "moon.fill", size: 126)
            Text("Paused").font(.largeTitle.bold())
            Button { run(.resume) } label: {
                Label("Resume", systemImage: "play.fill").font(.title2.bold())
                    .frame(maxWidth: 280, minHeight: 88)
            }.buttonStyle(CommunicationTileStyle())
        }
    }

    private var surface: some View {
        GeometryReader { proxy in
            let space = proxy.size
            let library = session.board == nil
            let items = deck.items
            let maxColumns = typeSize.isAccessibilitySize || space.width < 295 ? 1 :
                (space.width >= 590 && !large && space.width > space.height * 0.8 ? 3 : 2)
            let maxRows = typeSize.isAccessibilitySize ? 2 :
                (space.height < 350 ? 1 : (space.height < 570 || large || maxColumns == 3 ? 2 : 3))
            let capacity = maxColumns * maxRows
            let pages = max(1, (items.count + capacity - 1) / capacity)
            let index = session.slice % pages
            let columns = max(1, min(maxColumns, items.count))
            let rows = max(1, min(maxRows, (items.count + columns - 1) / columns))
            VStack(spacing: 10) {
                if let board = session.board {
                    messageBand(board).frame(height: min(126, max(66, space.height * 0.15)))
                }
                touchTiles(items: Array(items.dropFirst(index * capacity).prefix(capacity)),
                           columns: columns, rows: rows, library: library)
                footer(index: index, pages: pages, library: library)
            }
            .onAppear { session.useLayout(.touch(capacity)) }
            .onChange(of: capacity) { session.useLayout(.touch($0)) }
        }
    }

    private func touchTiles(items: [SayEyeItem], columns: Int, rows: Int, library: Bool) -> some View {
        GeometryReader { proxy in
            let gap: CGFloat = proxy.size.height < 390 ? 9 : 14
            let height = max(102, (proxy.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            let width = (proxy.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let compact = height < 146 || width < 146
            let art = min(width * 0.58, max(40, min(128, height * (library ? 0.52 : 0.45))))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
                    ForEach(items.indices, id: \.self) { i in
                        let item = items[i]
                        let selected = item.choice != nil && item.choice?.id == session.board?.delivered?.id
                        Button { run(item.command) } label: {
                            CommunicationLabel(item: item, size: art, captions: captions, large: large, compact: compact)
                                .padding(.horizontal, compact ? 7 : 11)
                                .padding(.vertical, item.presentation == .text && !library ? 24 : (compact ? 7 : 11))
                                .frame(maxWidth: .infinity, minHeight: height)
                                .overlay(alignment: .topTrailing) {
                                    CardIndicator(item: item, selected: selected)
                                }
                        }
                        .buttonStyle(CommunicationTileStyle(selected: selected, color: item.color, palette: palette))
                        .accessibilityLabel(item.title).accessibilityHint(item.cardHint)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .id(items.first?.command)
        }
    }

    private func messageBand(_ board: BoardSession) -> some View {
        HStack(spacing: 0) {
            if let choice = board.delivered {
                // Keep the same space on both sides when Repeat is unavailable.
                if speak { tool("Repeat", "speaker.wave.2.fill") { run(.act(.replay)) } }
                else { Color.clear.frame(width: Self.toolWidth) }
                MessageReadout {
                    if choice.action == .messageAndLink && !board.page.prompt.isEmpty {
                        Text(choice.output).font(.headline).foregroundStyle(Color.sayInk)
                            .burmeseLineSpacing(choice.output, relativeTo: .headline)
                            .accessibilityIdentifier("board-output")
                        if captions && !choice.caption.isEmpty {
                            Text(choice.caption).font(.subheadline)
                                .burmeseLineSpacing(choice.caption, relativeTo: .subheadline)
                        }
                        Text(board.page.prompt).font(.title3.bold())
                            .burmeseLineSpacing(board.page.prompt, relativeTo: .title3)
                            .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    } else {
                        output(choice)
                    }
                    playbackInfo
                }.id(choice.id)
                tool("Clear message", "xmark.circle") { run(.act(.clear)) }
            } else if !board.page.prompt.isEmpty {
                MessageReadout {
                    Text(board.page.prompt).font(.title2.bold())
                        .burmeseLineSpacing(board.page.prompt, relativeTo: .title2)
                        .accessibilityAddTraits(.isHeader)
                }.id(board.page.id)
            } else {
                Label("Choose a message", systemImage: "bubble.left")
                    .font(.headline).foregroundStyle(Color.sayInk)
            }
        }
        .padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(board.delivered == nil ? Color.sayInk.opacity(0.06) : Color.deliveredFace.opacity(0.60),
                    in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func footerLabel(_ title: String, icon: String, compact: Bool) -> some View {
        if compact {
            Image(systemName: icon).font(.title3.weight(.semibold))
                .frame(width: Self.toolWidth, height: 48).contentShape(Rectangle())
        } else {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: icon).fixedSize()
                VStack(spacing: 4) {
                    Image(systemName: icon)
                    Text(title).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
        }
    }

    private func footerAction(_ title: String, icon: String, command: SayEyeItem.Command, compact: Bool) -> some View {
        Button { run(command) } label: {
            footerLabel(title, icon: icon, compact: compact)
        }.accessibilityLabel(title)
    }

    private func navigationMenu(compact: Bool) -> some View {
        Menu {
            ForEach([SayEyeItem.library, .start], id: \.command) { item in
                Button { run(item.command) } label: { Label(item.title, systemImage: item.icon) }
            }
        } label: {
            footerLabel(SayEyeItem.controls.title, icon: SayEyeItem.controls.icon, compact: compact)
        }
        .accessibilityLabel(SayEyeItem.controls.title).accessibilityIdentifier("board-controls")
    }

    private func footer(index: Int, pages: Int, library: Bool) -> some View {
        HStack(spacing: 6) {
            footerAction("Pause", icon: "pause.fill", command: .pause, compact: pages > 1)
            if library {
                footerAction(speak ? "Mute" : "Sound on", icon: speak ? "speaker.wave.2.fill" : "speaker.slash.fill",
                             command: .mute, compact: pages > 1)
            } else if !session.preview && (session.board?.path.count ?? 0) > 1 {
                navigationMenu(compact: pages > 1)
            }
            footerAction("Captions", icon: captions ? "captions.bubble.fill" : "captions.bubble",
                         command: .captions, compact: pages > 1)
            if pages > 1 {
                Spacer(minLength: 0)
                tool("Previous", "chevron.left") { run(.previous, pages) }.disabled(index == 0)
                Text("\(index + 1)/\(pages)").font(.subheadline.monospacedDigit().bold()).lineLimit(1)
                    .minimumScaleFactor(0.65)
                tool(index + 1 == pages ? "First" : "Next", index + 1 == pages ? "arrow.uturn.backward" : "chevron.right") {
                    run(.next, pages)
                }
            }
        }
        .frame(minHeight: 50).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func review(_ choice: BoardChoice) -> some View {
        VStack(spacing: 14) {
            ScrollView {
                VStack(spacing: 16) {
                    Text("Confirm message").font(.headline).foregroundStyle(Color.sayInk)
                    if session.board?.page.presentation != .text {
                        ChoicePicture(choice: choice, side: 106)
                    }
                    output(choice)
                    if speak {
                        Button { run(.act(.replay)) } label: {
                            Label("Listen again", systemImage: "speaker.wave.2.fill").padding(14)
                        }.buttonStyle(CommunicationTileStyle(navigation: true))
                    }
                    playbackInfo
                }.padding(20)
            }
            .background(Color.cardFace, in: RoundedRectangle(cornerRadius: 26))
            HStack(spacing: 12) {
                Button { run(.act(.cancel)) } label: {
                    let cancel = captions ? "Cancel" : "မလုပ်တော့ဘူး"
                    Label(cancel, systemImage: "xmark")
                        .burmeseLineSpacing(cancel, relativeTo: .headline)
                        .frame(maxWidth: .infinity, minHeight: 82)
                }.buttonStyle(CommunicationTileStyle()).accessibilityIdentifier("cancel-choice")
                Button { run(.act(.confirm)) } label: {
                    let confirm = captions ? "Confirm" : "အတည်ပြုမယ်"
                    Label(confirm, systemImage: "checkmark")
                        .burmeseLineSpacing(confirm, relativeTo: .headline)
                        .frame(maxWidth: .infinity, minHeight: 82)
                        .foregroundStyle(.white).background(Color.sayFill, in: RoundedRectangle(cornerRadius: 24))
                }.buttonStyle(.plain).accessibilityIdentifier("confirm-choice")
            }.font(.headline).multilineTextAlignment(.center)
        }
    }

    private func output(_ choice: BoardChoice) -> some View {
        VStack {
            Text(choice.output).font(.title.bold()).burmeseLineSpacing(choice.output, relativeTo: .title)
                .accessibilityIdentifier("board-output")
            if captions && !choice.caption.isEmpty {
                Text(choice.caption).font(.title3).burmeseLineSpacing(choice.caption, relativeTo: .title3)
            }
        }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    @ViewBuilder private var playbackInfo: some View {
        if let error = notice ?? speech.playbackError {
            Text(error).font(.footnote).burmeseLineSpacing(error, relativeTo: .footnote)
        } else { SayVoiceStatus(voice: speech.voice) }
    }

    private func stop() {
        speech.close()
        notice = nil
        session.interrupt()
    }

    private func run(_ command: SayEyeItem.Command, _ count: Int = 1) {
        if session.overlay == .paused && command != .resume && command != .touch { return }
        if command == .next || command == .previous || command == .controls || command == .closeControls {
            session.perform(command, boards: boards, confirm: confirm, count: count)
            return
        }
        speech.leaveSource()
        notice = nil
        let result = session.perform(command, boards: boards, confirm: confirm, count: count)
        switch command {
        case .open(let id):
            if !session.preview && session.board?.board.id == id { last = id.uuidString }
        case .mute: speak.toggle()
        case .captions: captions.toggle()
        case .touch: stop(); eyeControl = false
        default: break
        }
        switch result {
        case .none: break
        case .closePreview: dismiss()
        case .preview(let choice):
            guard speak else { return }
            if let bytes = choice.recording { speech.playRecording(bytes) }
            else { play(choice.label) }
        case .speak(let choice):
            guard speak else { return }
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
            notice = "For custom speech, record this choice or download a voice in Manage → Settings → Read Aloud."
        }
    }
}

private struct SayVoiceStatus: View {
    @ObservedObject var voice: ReadAloud
    var body: some View {
        if !voice.status.isEmpty {
            Text(voice.status).font(.subheadline).burmeseLineSpacing(voice.status, relativeTo: .subheadline)
        }
    }
}

/// Paired markers on limbs avoid implying that the user picked a side.
struct SayBodyMark: View {
    let site: SaySite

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
            let ink = Color.sayInk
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
