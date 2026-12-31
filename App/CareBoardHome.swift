import SwiftUI
import UniformTypeIdentifiers

extension Color {
    // White labels need a dark fill even in Dark Mode. Standalone symbols need a lighter tint there.
    private static let deepTeal = UIColor(red: 0.02, green: 0.42, blue: 0.39, alpha: 1)
    static let sayFill = Color(uiColor: deepTeal)
    static let sayInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.38, green: 0.86, blue: 0.77, alpha: 1)
            : deepTeal
    })
    static let sayCanvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .systemGroupedBackground
            : UIColor(red: 0.94, green: 0.97, blue: 0.965, alpha: 1)
    })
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
    @State private var playing: BoardDocument?
    @State private var editing: BoardDocument?
    @State private var deleting: BoardDocument?
    @State private var sharing: BoardDocument?
    @State private var incoming: BoardDocument?
    private var libraryVisible: Bool { playing == nil && editing == nil && !settings }
    @State private var exportCandidate: BoardDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var settings = false
    @State private var templates = [BoardDocument]()
    @State private var issue: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private let store = BoardStore(directory: URL.applicationSupportDirectory.appending(path: "Board Library"))

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("My boards").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Menu {
                            Button { importing = true } label: { Label("Import board", systemImage: "square.and.arrow.down") }
                            Menu("Add starter board") {
                                ForEach(templates) { template in
                                    Button(template.name) { add(template) }
                                }
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.down").font(.title2).frame(width: 44, height: 44)
                        }.accessibilityLabel("Import or add starter board")
                    }
                    Button { editing = BoardDocument(name: "") } label: {
                        Label("Create board", systemImage: "plus").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Color.sayFill, in: RoundedRectangle(cornerRadius: 18))
                            .foregroundStyle(.white).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("create-board")
                    LazyVGrid(columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                        ForEach(boards) { board in card(board) }
                    }
                    Text("Works offline. Messages are for people nearby. Help cannot call staff.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(20).frame(maxWidth: 1024).frame(maxWidth: .infinity)
            }
            .background(Color.sayCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack {
                        Image("CareBoardMark").foregroundStyle(Color.sayInk).accessibilityHidden(true)
                        Text("CareBoard").font(.title3.bold())
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { settings = true } label: { Label("Settings", systemImage: "slider.horizontal.3") }
                        .accessibilityIdentifier("msay-settings")
                }
            }
        }
        .tint(.sayInk)
        .onAppear(perform: start)
        .fullScreenCover(item: $playing) { BoardPlayer(board: $0).environmentObject(recent) }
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

    private func card(_ board: BoardDocument) -> some View {
        HStack(spacing: 0) {
            Button {
                last = board.id.uuidString
                playing = board
            } label: {
                HStack(spacing: 15) {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: board.symbol).font(.title2.bold())
                            .foregroundStyle(Color.sayInk).frame(width: 54, height: 54)
                            .background(Color.sayInk.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(board.name).font(.title3.bold()).burmeseLineSpacing()
                        Text(board.pages.count == 1 ? "1 page" : "\(board.pages.count) pages")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).padding(.leading, 16).padding(.vertical, 15)
                .frame(maxWidth: .infinity, minHeight: 94).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(board.name)
            Menu {
                Button { editing = board } label: { Label("Edit", systemImage: "pencil") }
                Button { add(board) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button { exportCandidate = board } label: { Label("Export", systemImage: "square.and.arrow.up") }
                Divider()
                Button(role: .destructive) { deleting = board } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 52, height: 52)
            }.accessibilityLabel("Manage " + board.name)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private func start() {
        guard !opened else { return }
        do {
            templates = try BoardDocument.templates()
            let previous = SayPreference.phrases
            let snapshot = try store.load(phrases: previous)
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
            } else if direct && incoming == nil { playing = boards.first { $0.id.uuidString == last } }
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
