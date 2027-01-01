import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var containsMyanmar: Bool {
        unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x1000...0x109F, 0xA9E0...0xA9FF, 0xAA60...0xAA7F, 0x116D0...0x116E3: return true
            default: return false
            }
        }
    }
}

enum CardColor: String, Codable, CaseIterable {
    case white, lavender, mistBlue, sage, dustyRose, iris
}

enum CardPresentation: CaseIterable {
    case text, textAndPicture, picture
}

struct BoardChoice: Codable, Identifiable, Equatable {
    enum Action: String, Codable {
        case message, link, messageAndLink
    }

    var id = UUID()
    var label: String
    static let defaultSymbol = "bubble.left.fill"
    var symbol = BoardChoice.defaultSymbol
    var caption = ""
    var message = ""
    var action = Action.message
    var destination: UUID?
    var photo: Data?
    var recording: Data?
    var color: CardColor?

    var output: String { message.trimmed.isEmpty ? label : message }
}

struct BoardPage: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var prompt = ""
    var picturesOnly = false
    // Synthesized decoding leaves absent optional keys nil on older boards.
    var textOnly: Bool? = true
    var choices: [BoardChoice] = []

    var presentation: CardPresentation {
        get {
            if picturesOnly { return .picture }
            return textOnly == true ? .text : .textAndPicture
        }
        set {
            picturesOnly = newValue == .picture
            textOnly = newValue == .text
        }
    }
}

enum BoardError: LocalizedError {
    case version, invalid, duplicate, missingLink, unreachable, size, media
    var errorDescription: String? {
        switch self {
        case .version: return "This board needs a different version of CareBoard."
        case .invalid: return "Name the board and each page. Add at least one labeled choice to every page."
        case .duplicate: return "This board contains duplicate page or choice identifiers."
        case .missingLink: return "Choose a destination for each link before saving."
        case .unreachable: return "Link every page from the start page, directly or through another page."
        case .size: return "Board too large. Use shorter text, fewer choices or smaller photos and recordings."
        case .media: return "A photo or recording could not be read."
        }
    }
}

/// The first page is the entry point. All links are scoped to this document.
struct BoardDocument: Codable, Identifiable, Equatable {
    static let limit = 24 * 1024 * 1024
    var version = 1
    var id = UUID()
    var name: String
    var symbol = "square.grid.2x2.fill"
    var coverColor: CardColor?
    var coverSubtitle: String?
    var showCoverArt: Bool? = false
    var pages = [BoardPage(title: "Home")]

    var illustratedCover: Bool {
        get { showCoverArt ?? true }
        set { showCoverArt = newValue }
    }

    func copy(named name: String) -> Self {
        var result = self
        result.id = UUID()
        result.name = name
        return result
    }

    // Only fill missing appearance fields on the original starter. Never replace
    // pages or choices from the bundle, even if the user has removed some.
    fileprivate mutating func applyStarterAppearance(_ starter: Self) {
        // Original releases had English names alone, then English above Burmese.
        // Picture Board had no subtitle in either release. Respect custom pairs
        // and subtitles deliberately cleared in the cover editor.
        if let english = starter.coverSubtitle, name == english {
            let noOldSubtitle = coverSubtitle == nil && (showCoverArt == nil || english == "Picture Board")
            if coverSubtitle == starter.name || noOldSubtitle {
                name = starter.name
                coverSubtitle = english
            }
        }
        if showCoverArt == nil {
            showCoverArt = symbol == starter.symbol ? starter.showCoverArt : true
            if coverColor == nil { coverColor = starter.coverColor }
        }

        for i in pages.indices {
            guard let source = starter.pages.first(where: { $0.id == pages[i].id }),
                  source.presentation == .text else { continue }
            let originals = Dictionary(uniqueKeysWithValues: source.choices.map { ($0.id, $0) })
            if pages[i].textOnly == nil && !pages[i].picturesOnly {
                // Keep intentional artwork visible on legacy illustrated pages.
                let hasCustomArt = pages[i].choices.contains { choice in
                    let symbol = originals[choice.id]?.symbol ?? BoardChoice.defaultSymbol
                    return choice.photo != nil || choice.symbol != symbol
                }
                pages[i].textOnly = !hasCustomArt
            }
            for j in pages[i].choices.indices {
                let choice = pages[i].choices[j]
                // A repurposed card (for example Yes changed to No) must not
                // inherit the meaning of the old card's color.
                guard choice.color == nil, let old = originals[choice.id], let color = old.color,
                      choice.label == old.label, choice.output == old.output,
                      choice.action == old.action, choice.destination == old.destination else { continue }
                pages[i].choices[j].color = color
            }
        }
    }

    func validate() throws {
        guard version == 1 else { throw BoardError.version }
        guard !name.trimmed.isEmpty, let start = pages.first else { throw BoardError.invalid }
        let ids = Set(pages.map(\.id))
        guard ids.count == pages.count else { throw BoardError.duplicate }
        guard pages.count <= 256, name.count <= 120, symbol.count <= 100,
              (coverSubtitle?.count ?? 0) <= 120 else { throw BoardError.size }
        var choices = Set<UUID>()
        for page in pages {
            guard !page.title.trimmed.isEmpty, !page.choices.isEmpty else { throw BoardError.invalid }
            guard page.title.count <= 120, page.prompt.count <= 500, page.choices.count <= 256 else { throw BoardError.size }
            for choice in page.choices {
                guard choices.insert(choice.id).inserted else { throw BoardError.duplicate }
                guard !choice.label.trimmed.isEmpty else { throw BoardError.invalid }
                guard choices.count <= 4096, choice.label.count <= 500, choice.symbol.count <= 100,
                      choice.caption.count <= 500,
                      (choice.photo?.count ?? 0) <= 1_000_000, (choice.recording?.count ?? 0) <= 2_000_000
                else { throw BoardError.size }
                if choice.action == .message {
                    guard choice.destination == nil else { throw BoardError.missingLink }
                } else {
                    guard let next = choice.destination, ids.contains(next) else { throw BoardError.missingLink }
                }
            }
        }
        var reached = Set<UUID>()
        var stack = [start.id]
        while let id = stack.popLast() {
            guard reached.insert(id).inserted, let page = pages.first(where: { $0.id == id }) else { continue }
            stack += page.choices.compactMap(\.destination)
        }
        guard reached == ids else { throw BoardError.unreachable }
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.limit else { throw BoardError.size }
        return bytes
    }

    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= limit else { throw BoardError.size }
        let board = try JSONDecoder().decode(Self.self, from: bytes)
        try board.validate()
        return board
    }

    static func read(_ url: URL) throws -> Self {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: limit + 1) ?? Data())
    }

    static func templates() throws -> [Self] {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        let files = bundle.urls(forResourcesWithExtension: "careboard", subdirectory: "Boards") ?? []
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        return try files.map { $0 as URL }.sorted { $0.lastPathComponent < $1.lastPathComponent }.map(read)
    }
}

/// Files are independent. Imports get a new local identity even if the original is still here.
struct BoardStore {
    let directory: URL

    func save(_ board: BoardDocument) throws {
        let bytes = try board.encoded()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: url(board.id), options: [.atomic, .completeFileProtection])
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("careboard")
    }

    func delete(_ board: BoardDocument) throws {
        try FileManager.default.removeItem(at: url(board.id))
    }

    func load(phrases: [String], templates: [BoardDocument]? = nil) throws -> (boards: [BoardDocument], unreadable: Int) {
        let fm = FileManager.default
        let marker = directory.appendingPathComponent("initialized")
        let starters = try templates ?? BoardDocument.templates()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "careboard" }
        let hasMarker = fm.fileExists(atPath: marker.path)
        if !hasMarker && urls.isEmpty {
            var initial = starters
            let personal = phrases.filter { !$0.trimmed.isEmpty }
            if !personal.isEmpty {
                var board = BoardDocument(name: "My phrases", symbol: "star.fill")
                board.pages[0].choices = personal.map {
                    if $0.count <= 500 { return BoardChoice(label: $0, symbol: "star.fill") }
                    return BoardChoice(label: String($0.prefix(80)) + "…", symbol: "star.fill", message: $0)
                }
                initial.insert(board, at: 0)
            }
            for board in initial { try save(board) }
            try JSONEncoder().encode(initial.map(\.id)).write(to: marker, options: .atomic)
            return (initial, 0)
        }
        // An incomplete restore may have board files but no initialization
        // marker. Recover the starter order without reseeding over those files.
        let initialIDs = (try? JSONDecoder().decode([UUID].self, from: Data(contentsOf: marker)))
            ?? starters.map(\.id)
        if !hasMarker {
            try? JSONEncoder().encode(initialIDs).write(to: marker, options: .atomic)
        }
        var boards = [BoardDocument]()
        for file in urls {
            if var board = try? BoardDocument.read(file), file.lastPathComponent == url(board.id).lastPathComponent {
                // Apply in memory. A normal save or export carries the appearance
                // forward without rewriting any files during library startup.
                if initialIDs.contains(board.id), let starter = starters.first(where: { $0.id == board.id }) {
                    board.applyStarterAppearance(starter)
                }
                boards.append(board)
            }
        }
        boards.sort {
            let a = initialIDs.firstIndex(of: $0.id) ?? -1
            let b = initialIDs.firstIndex(of: $1.id) ?? -1
            return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a < b
        }
        return (boards, urls.count - boards.count)
    }
}

/// Touch and gaze send the same actions. A pending choice never navigates or delivers a message.
struct BoardSession {
    let board: BoardDocument
    private(set) var path = [0]
    private(set) var pending: BoardChoice?
    private(set) var delivered: BoardChoice?
    var page: BoardPage { board.pages[path.last ?? 0] }

    init(board: BoardDocument) { self.board = board }

    enum Action: Hashable {
        case choose(UUID), confirm, cancel, back, home, replay, clear
    }

    enum Feedback: Equatable {
        case none, preview(BoardChoice), speak(BoardChoice), closePreview
    }

    @discardableResult
    mutating func perform(_ action: Action, confirm: Bool) -> Feedback {
        switch action {
        case .choose(let id):
            guard pending == nil, let choice = page.choices.first(where: { $0.id == id }) else { return .none }
            if confirm && choice.action != .link {
                pending = choice
                return .preview(choice)
            }
            return commit(choice)
        case .confirm:
            guard let choice = pending else { return .none }
            pending = nil
            return commit(choice)
        case .cancel: pending = nil
        case .back where pending != nil:
            // Leave the confirmation without clearing the last delivered answer.
            pending = nil
        case .replay:
            if let pending { return .preview(pending) }
            if let delivered { return .speak(delivered) }
        case .clear: delivered = nil
        case .back, .home:
            pending = nil
            delivered = nil
            if action == .home { path = [0] }
            else if path.count > 1 { path.removeLast() }
        }
        return .none
    }

    private mutating func commit(_ choice: BoardChoice) -> Feedback {
        if let destination = choice.destination,
           let index = board.pages.firstIndex(where: { $0.id == destination }) {
            // Following a link back to an ancestor closes that loop.
            if let earlier = path.firstIndex(of: index) { path = Array(path.prefix(through: earlier)) }
            else { path.append(index) }
        }
        delivered = choice.action == .link ? nil : choice
        return delivered == nil ? .none : .speak(choice)
    }
}
