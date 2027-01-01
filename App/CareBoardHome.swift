import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    // Keep Iris dark under white labels. Lighten standalone symbols in Dark Mode.
    private static let iris = UIColor(red: 88 / 255, green: 87 / 255, blue: 129 / 255, alpha: 1)
    private static let amber = UIColor(red: 1, green: 206 / 255, blue: 128 / 255, alpha: 1)
    static let sayFill = Color(uiColor: iris)
    static let sayInk = adaptive(
        light: iris,
        dark: UIColor(red: 186 / 255, green: 184 / 255, blue: 229 / 255, alpha: 1)
    )
    static let sayCanvas = adaptive(
        light: UIColor(red: 243 / 255, green: 242 / 255, blue: 249 / 255, alpha: 1),
        dark: UIColor(red: 21 / 255, green: 20 / 255, blue: 32 / 255, alpha: 1)
    )
    static let cardFace = adaptive(
        light: .white,
        dark: UIColor(red: 39 / 255, green: 38 / 255, blue: 56 / 255, alpha: 1)
    )
    static let cardInk = adaptive(
        light: UIColor(red: 39 / 255, green: 38 / 255, blue: 60 / 255, alpha: 1),
        dark: UIColor(red: 248 / 255, green: 247 / 255, blue: 253 / 255, alpha: 1)
    )

    // A delivered message stays warm while focus moves to the next choice.
    static let deliveredFace = adaptive(
        light: amber,
        dark: UIColor(red: 72 / 255, green: 53 / 255, blue: 35 / 255, alpha: 1)
    )
    static let deliveredStroke = adaptive(light: iris, dark: amber)
}

enum SayPreference {
    static let speak = "msay.speak"
    static let last = "board.last"
    static let direct = "msay.direct"
    static let personal = "msay.personal"
    static let awake = "msay.awake"
    static let large = "msay.large"
    static let captions = "msay.captions"
    static let confirm = "msay.confirm"
    static let palette = "board.palette"

    static var phrases: [String] { UserDefaults.standard.stringArray(forKey: personal) ?? [] }
}

extension UTType {
    static let careBoard = UTType(exportedAs: "com.eimg.careboard.board", conformingTo: .json)
}

struct PortableBoard: FileDocument {
    static var readableContentTypes: [UTType] { [.careBoard] }
    let board: BoardDocument

    init(_ board: BoardDocument) { self.board = board }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= BoardDocument.limit
        else { throw BoardError.size }
        board = try BoardDocument.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try board.encoded())
    }
}

struct CareBoardHome: View {
    @AppStorage(SayPreference.last) private var last = ""
    @AppStorage(SayPreference.direct) private var direct = false
    @StateObject private var recent = SayRecentCalibration()
    @State private var boards = [BoardDocument]()
    @State private var opened = false
    @State private var initial: BoardDocument?
    @State private var managing = false
    @State private var busy = false
    @State private var editing: BoardDocument?
    @State private var deleting: BoardDocument?
    @State private var sharing: BoardDocument?
    @State private var incoming: BoardDocument?
    private var libraryVisible: Bool { !busy && editing == nil && !settings }
    @State private var exportCandidate: BoardDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var settings = false
    @State private var templates = [BoardDocument]()
    @State private var issue: String?

    private let store = BoardStore(directory: URL.applicationSupportDirectory.appending(path: "Board Library"))

    private var library: some View {
        Group {
            if managing {
                management
            } else if opened {
                BoardPlayer(boards: boards, initial: initial, busy: $busy) {
                    initial = nil
                    managing = true
                }
                .environmentObject(recent)
            } else {
                Button("Open library", action: start)
            }
        }
        .tint(.sayInk)
    }

    var body: some View {
        library.onAppear(perform: start)
        .sheet(isPresented: $settings) { BoardSettings() }
        .sheet(item: $editing) { draft in
            BoardEditor(board: draft, save: save).environmentObject(recent)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.careBoard, .json]) { result in
            do { receive(try result.get()) } catch { issue = error.localizedDescription }
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            // Don't disrupt a conversation or discard an editor draft.
            receive(url)
        }
        .fileExporter(isPresented: $exporting, document: sharing.map { PortableBoard($0) },
                      contentType: .careBoard, defaultFilename: sharing?.name) { result in
            if case .failure(let error) = result { issue = error.localizedDescription }
            sharing = nil
        }
        .alert("Export board?", isPresented: showing($exportCandidate), presenting: exportCandidate) { board in
            Button("Export") { sharing = board; exporting = true }
            Button("Cancel", role: .cancel) { sharing = nil }
        } message: { _ in Text("The file includes every page, personal message, photo and recording. Share it only with people you trust.") }
        .alert("Delete board?", isPresented: showing($deleting), presenting: deleting) { board in
            Button("Delete", role: .destructive) {
                do {
                    try store.delete(board)
                    boards.removeAll { $0.id == board.id }
                    if last == board.id.uuidString { last = "" }
                } catch { issue = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("“\($0.name)” and its media will be removed from this device.") }
        .alert("Import board?", isPresented: showing($incoming, enabled: libraryVisible), presenting: incoming) { board in
            Button("Import") { add(board) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Add “\($0.name)” as a new board? Review its choices and audio before use.") }
        .alert("Board library", isPresented: showing($issue, enabled: libraryVisible)) {
            Button("OK", role: .cancel) {}
        } message: { Text(issue ?? "") }
    }

    private var management: some View {
        NavigationStack {
            List {
                Section {
                    Button { editing = BoardDocument(name: "") } label: {
                        Label("Create board", systemImage: "plus.circle.fill")
                    }.accessibilityIdentifier("create-board")
                    Button { importing = true } label: { Label("Import board", systemImage: "square.and.arrow.down") }
                    Menu {
                        ForEach(templates) { template in
                            Button { add(template) } label: {
                                Text(template.name).burmeseLineSpacing(template.name)
                            }
                        }
                    } label: { Label("Add starter board", systemImage: "square.stack") }
                    Button { settings = true } label: { Label("Settings", systemImage: "slider.horizontal.3") }
                        .accessibilityIdentifier("msay-settings")
                }
                Section {
                    ForEach(boards) { board in
                        HStack {
                            Button { editing = board } label: {
                                HStack(spacing: 12) {
                                    if board.illustratedCover {
                                        CardArt(symbol: board.symbol, size: 44, cover: true)
                                    } else {
                                        ColorSwatch(color: board.coverColor ?? .white).frame(width: 44)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(board.name).font(.headline).foregroundStyle(.primary)
                                            .burmeseLineSpacing(board.name, relativeTo: .headline)
                                        Text(board.pages.count == 1 ? "1 page" : "\(board.pages.count) pages")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Menu {
                                Button { editing = board } label: { Label("Edit", systemImage: "pencil") }
                                Button { add(board) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                Button { exportCandidate = board } label: { Label("Export", systemImage: "square.and.arrow.up") }
                                Divider()
                                Button(role: .destructive) { deleting = board } label: { Label("Delete", systemImage: "trash") }
                            } label: {
                                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 48, height: 48)
                            }.buttonStyle(.borderless).accessibilityLabel("Manage " + board.name)
                        }
                    }
                } header: { Text("Edit boards") } footer: {
                    Text("Messages are for people nearby. Help cannot call staff.")
                }
            }
            .navigationTitle("Manage")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { managing = false }.accessibilityIdentifier("close-manage")
                }
            }
        }
    }

    private func start() {
        guard !opened else { return }
        do {
            templates = try BoardDocument.templates()
            let previous = SayPreference.phrases
            let snapshot = try store.load(phrases: previous, templates: templates)
            boards = snapshot.boards
            if !previous.isEmpty, boards.contains(where: {
                $0.name == "My phrases" && $0.pages.first?.choices.map(\.output) == previous
            }) {
                // Retire the old copy only after every original phrase is safely on disk.
                UserDefaults.standard.removeObject(forKey: SayPreference.personal)
            }
            opened = true
            if snapshot.unreadable > 0 {
                issue = "\(snapshot.unreadable) unreadable board files were kept on disk."
            } else if direct && incoming == nil { initial = boards.first { $0.id.uuidString == last } }
        } catch { issue = error.localizedDescription }
    }

    private func save(_ board: BoardDocument) throws {
        try store.save(board)
        if let i = boards.firstIndex(where: { $0.id == board.id }) { boards[i] = board }
        else { boards.insert(board, at: 0) }
    }

    private func add(_ source: BoardDocument) {
        var name = source.name
        var n = 1
        while boards.contains(where: { $0.name == name }) {
            n += 1
            name = String(source.name.prefix(110)) + " (\(n))"
        }
        do { try save(source.copy(named: name)) } catch { issue = error.localizedDescription }
    }

    private func receive(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let board = try BoardDocument.read(url)
            try board.checkMedia()
            incoming = board
        } catch { issue = error.localizedDescription }
    }
}

func showing<T>(_ value: Binding<T?>, enabled: Bool = true) -> Binding<Bool> {
    Binding(get: { enabled && value.wrappedValue != nil }, set: { if !$0 && enabled { value.wrappedValue = nil } })
}

struct BoardSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SayPreference.direct) private var direct = false
    @AppStorage(SayPreference.awake) private var awake = false
    @AppStorage(SayPreference.large) private var large = false
    @AppStorage(SayPreference.confirm) private var confirm = false
    @AppStorage(SayPreference.speak) private var speak = true
    @AppStorage(SayPreference.captions) private var captions = false
    @AppStorage(SayPreference.palette) private var palette = CardPalette.soft

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Speak messages", isOn: $speak)
                    Toggle("Confirm selections", isOn: $confirm)
                    Toggle("Show captions", isOn: $captions)
                    Toggle("Extra large tiles", isOn: $large)
                    Toggle("Open last board at launch", isOn: $direct)
                    Toggle("Keep screen awake on boards", isOn: $awake)
                } footer: {
                    Text("With confirmation and sound on, others can hear the preview. Turn off speech to use boards silently.")
                }
                Section {
                    Picker("Card colors", selection: $palette) {
                        ForEach(CardPalette.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }.accessibilityIdentifier("card-palette")
                } footer: {
                    Text("Soft colors shows the colors saved on each board. Iris only and High contrast change how cards look on this device. Amber always marks a delivered message.")
                }
                Section {
                    NavigationLink("Read Aloud") { ReadingVoicesView() }.accessibilityIdentifier("careboard-voices")
                } footer: {
                    Text("Starter messages include Burmese speech. Download a voice for other Burmese text, or record a choice in any language.")
                }
                NavigationLink("Credits and licenses") { CreditsView() }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(.sayInk)
    }
}
