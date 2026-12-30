import SwiftUI

enum SayMode: String, CaseIterable, Identifiable {
    case answers = "Yes / No"
    case quick = "Quick Talk"
    case free = "Free Talk"
    case eyes = "Eye Control"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .answers: return "checkmark.bubble.fill"
        case .quick: return "square.grid.2x2.fill"
        case .eyes: return "eye.fill"
        case .free: return "text.cursor"
        }
    }
    var detail: String {
        switch self {
        case .answers: return "ဟုတ် / မဟုတ် ဖြေမယ်"
        case .quick: return "ပုံကိုနှိပ်ပြီး ပြောပါ"
        case .eyes: return "မျက်လုံးဖြင့် ရွေးပါ"
        case .free: return "စကားလုံးရွေးပြီး စာရေးပါ"
        }
    }
}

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
    static let last = "msay.mode"
    static let direct = "msay.direct"
    static let personal = "msay.personal"
    static let awake = "msay.awake"
    static let large = "msay.large"
    static let captions = "msay.captions"
    static let confirm = "msay.confirm"

    static var phrases: [String] { UserDefaults.standard.stringArray(forKey: personal) ?? [] }
}

struct CareBoardHome: View {
    @AppStorage(SayPreference.captions) private var captions = false
    @StateObject private var recent = SayRecentCalibration()
    @State private var opened = false
    @State private var mode: SayMode?
    @State private var settings = false
    @AppStorage(SayPreference.last) private var last = SayMode.quick.rawValue
    @AppStorage(SayPreference.direct) private var direct = false
    @AppStorage(SayPreference.speak) private var speak = true
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("ဘယ်လိုပြောချင်ပါသလဲ")
                        .font(.title2.bold()).burmeseLineSpacing(relativeTo: .title2)
                        .padding(.vertical, 6).accessibilityAddTraits(.isHeader)
                    ForEach(SayMode.allCases) { item in
                        Button {
                            last = item.rawValue
                            mode = item
                        } label: {
                            card(item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("msay-" + item.rawValue)
                    }
                    VStack(spacing: 12) {
                        Toggle(isOn: $speak) {
                            Label("Speak messages", systemImage: speak ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        }.accessibilityIdentifier("msay-speak")
                        Divider()
                        Toggle(isOn: $captions) {
                            Label("English captions", systemImage: "captions.bubble.fill")
                        }.accessibilityIdentifier("msay-captions")
                    }
                    .font(.body.weight(.medium)).tint(.sayFill)
                    .padding(.vertical, 14).padding(.horizontal, 18)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                    Text("Works offline. Help cannot call a nurse.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color.sayCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if #available(iOS 26.0, *) {
                    header.sharedBackgroundVisibility(.hidden)
                } else {
                    header
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { settings = true } label: { Label("Caregiver settings", systemImage: "slider.horizontal.3") }
                        .accessibilityIdentifier("msay-settings")
                }
            }
        }
        .tint(.sayInk)
        .sheet(isPresented: $settings) { SaySettings() }
        .fullScreenCover(item: $mode) { MSayBoard(mode: $0).environmentObject(recent) }
        .onAppear {
            guard !opened else { return }
            opened = true
            if direct { mode = SayMode(rawValue: last) }
        }
    }

    private var header: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            HStack(spacing: 9) {
                Image("CareBoardMark")
                    .foregroundStyle(Color.sayInk)
                    .accessibilityHidden(true)
                Text("CareBoard").font(.system(size: 20, weight: .bold))
            }.fixedSize().accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
        }
    }

    private func card(_ item: SayMode) -> some View {
        let featured = item == .answers
        return HStack(spacing: 16) {
            if !size.isAccessibilitySize {
                Image(systemName: item.icon)
                    .font(.system(size: featured ? 29 : 25, weight: .semibold))
                    .foregroundStyle(featured ? Color.white : .sayInk)
                    .frame(width: 54, height: 54)
                    .background(featured ? Color.white.opacity(0.18) : Color.sayInk.opacity(0.11),
                                in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(item.rawValue).font(featured ? .title2.bold() : .title3.bold())
                Text(item.detail).font(.body).burmeseLineSpacing().fixedSize(horizontal: false, vertical: true)
                if item == .eyes {
                    Text("All boards · Experimental").font(.caption.bold()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.headline).opacity(0.7)
        }
        .foregroundStyle(featured ? Color.white : .primary)
        .padding(.horizontal, 18).padding(.vertical, 14).frame(minHeight: featured ? 108 : 90)
        .background(featured ? Color.sayFill : Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
    }
}

private struct SaySettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SayPreference.direct) private var direct = false
    @AppStorage(SayPreference.awake) private var awake = false
    @AppStorage(SayPreference.large) private var large = false
    @AppStorage(SayPreference.confirm) private var confirm = false
    @State private var phrases = SayPreference.phrases
    @State private var editing: Int?
    @State private var editor = false
    @State private var installed = ReadingVoice.selected?.name

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Extra large tiles", isOn: $large)
                    Toggle("Confirm message selections", isOn: $confirm)
                    Toggle("Open last mode at launch", isOn: $direct)
                    Toggle("Keep screen awake in sessions", isOn: $awake)
                } footer: {
                    Text("Open the last board when CareBoard starts. End the session before sharing the device. Messages and drafts disappear when you exit.")
                }
                Section {
                    NavigationLink {
                        ReadingVoicesView()
                    } label: {
                        LabeledContent("Read Aloud", value: installed ?? "Choose voice")
                    }.accessibilityIdentifier("careboard-voices")
                } footer: {
                    Text("Preset messages use the included Htet Myat clips. Download a voice for other text. Without a voice, messages still appear in large type.")
                }
                Section {
                    ForEach(phrases.indices, id: \.self) { index in
                        Button {
                            editing = index
                            editor = true
                        } label: {
                            Text(phrases[index]).burmeseLineSpacing().padding(.vertical, 5)
                        }
                    }
                    .onDelete { indices in
                        phrases.remove(atOffsets: indices)
                        save()
                    }
                    .onMove { from, to in
                        phrases.move(fromOffsets: from, toOffset: to)
                        save()
                    }
                    if phrases.count < 16 {
                        Button { editing = nil; editor = true } label: {
                            Label("Add phrase", systemImage: "plus.circle")
                        }.accessibilityIdentifier("msay-add")
                    }
                } header: { Text("Personal phrases") } footer: {
                    Text("Open the session menu and choose My phrases. Only phrases you save here are kept in CareBoard on this device. Swipe left to delete.")
                        .burmeseLineSpacing(relativeTo: .footnote)
                }
            }
            .navigationTitle("Caregiver settings").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if !phrases.isEmpty { ToolbarItem(placement: .cancellationAction) { EditButton() } }
            }
            .onAppear { installed = ReadingVoice.selected?.name }
            .sheet(isPresented: $editor) {
                SayEditor(text: editing.map { phrases[$0] } ?? "", personal: true) { text in
                    if let editing { phrases[editing] = text } else { phrases.append(text) }
                    save()
                }
            }
        }
    }

    private func save() { UserDefaults.standard.set(phrases, forKey: SayPreference.personal) }
}

struct SayEditor: View {
    @State var text: String
    var personal = false
    var submit: (String) -> Void
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextEditor(text: $text).focused($focused)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .font(.title2).burmeseLineSpacing(relativeTo: .title2).padding()
                .accessibilityLabel("Message").accessibilityIdentifier("msay-editor")
                .navigationTitle(personal ? "Personal phrase" : "Free Talk")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(personal ? "Save" : "Done") { submit(text); dismiss() }
                            .disabled(personal && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .onAppear { focused = true }
        }
    }
}
