import SwiftUI
import PhotosUI

struct BoardEditor: View {
    @State private var board: BoardDocument
    @State private var pageIndex = 0
    @State private var editing: BoardChoice?
    @State private var preview = false
    @State private var deleting = false
    @State private var discard = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var recent: SayRecentCalibration
    private let original: BoardDocument
    private let save: (BoardDocument) throws -> Void

    init(board: BoardDocument, save: @escaping (BoardDocument) throws -> Void) {
        _board = State(initialValue: board)
        original = board
        self.save = save
    }

    private var page: BoardPage { board.pages[pageIndex] }

    var body: some View {
        NavigationStack {
            Form {
                Section("Board") {
                    TextField("Board name", text: $board.name)
                        .burmeseLineSpacing(board.name).accessibilityIdentifier("board-name")
                    DisclosureGroup("Library cover") {
                        TextField("Description (optional)", text: Binding(
                            get: { board.coverSubtitle ?? "" },
                            set: { board.coverSubtitle = $0.isEmpty ? nil : $0 }
                        ), axis: .vertical).burmeseLineSpacing(board.coverSubtitle ?? "")
                        CardColorPicker(title: "Cover color", selection: $board.coverColor)
                        Toggle("Show artwork", isOn: $board.illustratedCover)
                        if board.illustratedCover {
                            HStack {
                                SymbolMenu(symbol: $board.symbol)
                                Text("Cover symbol")
                            }
                        }
                    }
                    Button {
                        check { preview = true }
                    } label: { Label("Preview board", systemImage: "play.circle") }
                }
                pageControls
                choices
            }
            .navigationTitle(original.name.isEmpty ? "Create board" : "Edit board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if board == original { dismiss() } else { discard = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        check { try save(board); dismiss() }
                    }.accessibilityIdentifier("save-board")
                }
            }
        }
        .interactiveDismissDisabled(board != original)
        .tint(.sayInk)
        .sheet(item: $editing) { choice in
            ChoiceEditor(choice: choice, pages: board.pages, presentation: page.presentation) { updated in
                if let index = page.choices.firstIndex(where: { $0.id == updated.id }) {
                    board.pages[pageIndex].choices[index] = updated
                } else { board.pages[pageIndex].choices.append(updated) }
            }
        }
        .fullScreenCover(isPresented: $preview) { BoardPlayer(board: board).environmentObject(recent) }
        .alert("Check this board", isPresented: showing($issue)) {
            Button("OK", role: .cancel) {}
        } message: { Text(issue ?? "") }
        .alert("Discard changes?", isPresented: $discard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("Delete this page and its choices?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                let old = pageIndex
                pageIndex = 0
                board.pages.remove(at: old)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func check(_ perform: () throws -> Void) {
        do {
            board.name = board.name.trimmed
            try board.validate()
            try perform()
        } catch { issue = error.localizedDescription }
    }

    private var pageControls: some View {
        Section {
            HStack {
                Picker("Page", selection: $pageIndex) {
                    ForEach(board.pages.indices, id: \.self) { i in
                        Text("\(i + 1). " + board.pages[i].title)
                            .burmeseLineSpacing(board.pages[i].title).tag(i)
                    }
                }
                Menu {
                    Button {
                        board.pages.append(BoardPage(title: "Page \(board.pages.count + 1)"))
                        pageIndex = board.pages.count - 1
                    } label: { Label("Add page", systemImage: "plus") }
                    if pageIndex > 0 {
                        Button {
                            board.pages.swapAt(0, pageIndex)
                            pageIndex = 0
                        } label: { Label("Make start page", systemImage: "house") }
                        Button(role: .destructive) {
                            if let source = board.pages.first(where: { p in
                                p.id != page.id && p.choices.contains(where: { $0.destination == page.id })
                            }) {
                                issue = "Remove the link from “\(source.title)” first."
                            } else { deleting = true }
                        } label: { Label("Delete page", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Page options")
            }
            TextField("Page name", text: $board.pages[pageIndex].title)
                .burmeseLineSpacing(page.title)
            TextField("Question or heading (optional)", text: $board.pages[pageIndex].prompt, axis: .vertical)
                .burmeseLineSpacing(page.prompt)
            Picker("Card style", selection: $board.pages[pageIndex].presentation) {
                Text("Text").tag(CardPresentation.text)
                Text("Text + Picture").tag(CardPresentation.textAndPicture)
                Text("Picture").tag(CardPresentation.picture)
            }.accessibilityIdentifier("page-presentation")
        } header: { Text(pageIndex == 0 ? "Start page" : "Page \(pageIndex + 1)") }
        footer: { Text("Use Page options to add a page. Link to it from a choice on another page.") }
    }

    private var choices: some View {
        Section {
            ForEach(page.choices) { choice in
                Button { editing = choice } label: {
                    HStack(spacing: 12) {
                        if page.presentation == .text {
                            ColorSwatch(color: choice.color ?? .white)
                        } else {
                            ChoicePicture(choice: choice, side: 40).frame(width: 44)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(choice.label).font(.headline).foregroundStyle(.primary)
                                .burmeseLineSpacing(choice.label, relativeTo: .headline)
                            if let dest = board.pages.first(where: { $0.id == choice.destination }) {
                                Label(dest.title, systemImage: "arrow.turn.down.right").font(.caption)
                                    .burmeseLineSpacing(dest.title, relativeTo: .caption)
                            } else if !choice.message.isEmpty {
                                Text(choice.message).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                    .burmeseLineSpacing(choice.message, relativeTo: .subheadline)
                            }
                        }
                        Spacer()
                        if choice.recording != nil { Image(systemName: "waveform") }
                        Image(systemName: "chevron.forward").foregroundStyle(.secondary).font(.footnote)
                    }.frame(minHeight: 44)
                }
            }
            .onDelete { board.pages[pageIndex].choices.remove(atOffsets: $0) }
            .onMove { board.pages[pageIndex].choices.move(fromOffsets: $0, toOffset: $1) }
            Button { editing = BoardChoice(label: "") } label: {
                Label("Add choice", systemImage: "plus.circle.fill").frame(minHeight: 44)
            }.accessibilityIdentifier("add-choice")
        } header: {
            HStack {
                Text("Choices")
                Spacer()
                if !page.choices.isEmpty { EditButton().textCase(nil) }
            }
        }
    }
}

private struct ChoiceEditor: View {
    @State var choice: BoardChoice
    let pages: [BoardPage]
    let presentation: CardPresentation
    let save: (BoardChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var loading = false
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Label", text: $choice.label, axis: .vertical)
                        .burmeseLineSpacing(choice.label).accessibilityIdentifier("choice-label")
                    TextField("Caption (optional)", text: $choice.caption, axis: .vertical)
                        .burmeseLineSpacing(choice.caption)
                    CardColorPicker(title: "Card color", selection: $choice.color)
                } footer: { Text("The label is also used by VoiceOver and for spoken previews.") }
                Section("Picture") {
                    if presentation == .text {
                        Text("This page uses text. To display photos or symbols, change Card style to Text + Picture or Picture in the board editor.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack {
                        if let bytes = choice.photo, let image = UIImage(data: bytes) {
                            Image(uiImage: image).resizable().scaledToFit().frame(width: 80, height: 80)
                            Button("Remove photo", role: .destructive) { choice.photo = nil; photo = nil }
                                .buttonStyle(.borderless)
                        } else {
                            SymbolMenu(symbol: $choice.symbol)
                            Text("Symbol").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if loading { ProgressView() }
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Photo", systemImage: "photo")
                        }.buttonStyle(.borderless).disabled(loading)
                    }
                }
                Section("When selected") {
                    Picker("Action", selection: $choice.action) {
                        Text("Message").tag(BoardChoice.Action.message)
                        Text("Open page").tag(BoardChoice.Action.link)
                        Text("Message and open page").tag(BoardChoice.Action.messageAndLink)
                    }
                    if choice.action != .message {
                        Picker("Destination", selection: $choice.destination) {
                            Text("Choose a page").tag(UUID?.none)
                            ForEach(pages) { page in
                                Text(page.title).burmeseLineSpacing(page.title).tag(Optional(page.id))
                            }
                        }
                    }
                    if choice.action != .link {
                        TextField("Full message (defaults to label)", text: $choice.message, axis: .vertical)
                            .burmeseLineSpacing(choice.message)
                    }
                }
                if choice.action != .link { RecordingControls(recording: $choice.recording) }
            }
            .navigationTitle("Choice").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        choice.label = choice.label.trimmed
                        choice.message = choice.message.trimmed
                        if choice.action == .message { choice.destination = nil }
                        if choice.action == .link { choice.recording = nil; choice.message = "" }
                        save(choice)
                        dismiss()
                    }
                    .accessibilityIdentifier("save-choice")
                    .disabled(loading || choice.label.trimmed.isEmpty || (choice.action != .message && choice.destination == nil))
                }
            }
        }
        .tint(.sayInk)
        .interactiveDismissDisabled()
        .task(id: photo) {
            guard let photo else { return }
            loading = true
            defer { loading = false }
            do {
                guard let bytes = try await photo.loadTransferable(type: Data.self),
                      let image = BoardImage.thumbnail(bytes) else { throw BoardError.media }
                choice.photo = image
            } catch { issue = error.localizedDescription }
        }
        .alert("Photo unavailable", isPresented: showing($issue)) {
            Button("OK", role: .cancel) {}
        } message: { Text(issue ?? "") }
    }
}

struct ColorSwatch: View {
    let color: CardColor

    var body: some View {
        RoundedRectangle(cornerRadius: 7).fill(color.fill)
            .frame(width: 32, height: 26)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.25)))
            .accessibilityHidden(true)
    }
}

private struct CardColorPicker: View {
    let title: String
    @Binding var selection: CardColor?
    @State private var choosing = false

    var body: some View {
        Button { choosing = true } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                ColorSwatch(color: selection ?? .white)
                Text((selection ?? .white).title)
                Image(systemName: "chevron.forward").font(.footnote)
            }
        }
        .accessibilityLabel(title).accessibilityValue((selection ?? .white).title)
        .sheet(isPresented: $choosing) {
            NavigationStack {
                List(CardColor.allCases, id: \.self) { color in
                    Button {
                        selection = color
                        choosing = false
                    } label: {
                        HStack(spacing: 14) {
                            ColorSwatch(color: color)
                            Text(color.title).foregroundStyle(.primary)
                            Spacer()
                            if (selection ?? .white) == color {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }.frame(minHeight: 44)
                    }
                    .accessibilityAddTraits((selection ?? .white) == color ? .isSelected : [])
                }
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } } }
            }.tint(.sayInk)
        }
    }
}

private struct SymbolMenu: View {
    @Binding var symbol: String
    static let symbols = [
        "square.grid.2x2.fill", "checkmark.bubble.fill", "bubble.left.fill", "heart.fill",
        "star.fill", "checkmark.circle.fill", "xmark.circle.fill", "questionmark.circle.fill",
        "hand.raised.fill", "stop.circle.fill", "arrow.counterclockwise", "clock.fill",
        "bolt.heart.fill", "lungs.fill", "bed.double.fill", "figure.stand",
        "drop.fill", "fork.knife", "toilet.fill", "pills.fill",
        "sun.max.fill", "snowflake", "moon.fill", "lightbulb.fill",
        "person.fill", "person.2.fill", "phone.fill", "house.fill",
        "face.smiling", "eye.fill", "ear.fill", "eyeglasses",
        "arrow.left.circle.fill", "arrow.right.circle.fill", "photo.fill", "music.note"
    ]
    @State private var choosing = false

    var body: some View {
        Button { choosing = true } label: {
            CardArt(symbol: symbol, size: 48)
        }.accessibilityLabel("Choose symbol").buttonStyle(.borderless)
        .sheet(isPresented: $choosing) {
            NavigationStack {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 60))]) {
                        ForEach(Self.symbols, id: \.self) { item in
                            Button { symbol = item; choosing = false } label: {
                                CardArt(symbol: item, size: 48).frame(width: 60, height: 60)
                                    .background(Color.sayInk.opacity(item == symbol ? 0.14 : 0), in: Circle())
                            }.accessibilityLabel(item.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                        }
                    }.padding()
                }
                .navigationTitle("Choose symbol").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } } }
            }.tint(.sayInk)
        }
    }
}
