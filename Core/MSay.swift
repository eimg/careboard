import Foundation

/// All access methods use the same deterministic choices. Only .say delivers a message.
struct SayChoice: Equatable {
    enum Action: Equatable {
        case say(String), open(SayPage), add(String), revise(String, String), undo, back, backToChoices, home, clear
    }
    let title: String
    let icon: String
    let action: Action

    init(_ title: String, _ icon: String, _ action: Action? = nil) {
        self.title = title
        self.icon = icon
        self.action = action ?? .say(title)
    }
}

/// The location and the degree are independent, explicit selections.
enum SaySite: String, CaseIterable {
    case head = "ခေါင်း", chest = "ရင်ဘတ်", stomach = "ဗိုက်", back = "ကျော"
    case throat = "လည်ချောင်း", waist = "ခါး", hand = "လက်", foot = "ခြေထောက်"

    var english: String {
        switch self {
        case .head: return "head"
        case .chest: return "chest"
        case .stomach: return "stomach"
        case .back: return "back"
        case .throat: return "throat"
        case .waist: return "lower back"
        case .hand: return "hand"
        case .foot: return "foot"
        }
    }

    var message: String { rawValue + "နာတယ်" }
    var degrees: [SayChoice] {
        ["နည်းနည်းနာတယ်", "အသင့်အတင့်နာတယ်", "အရမ်းနာတယ်"].map { label in
            SayChoice(rawValue + " " + label, "circle.fill")
        }
    }
}

enum SayPage: Equatable {
    case answers, clarify, intensity(SaySite)
    case home, pain, needs, comfort, feelings, family, more, daily, personal
    case write, topics, topic(SayTopic), words, letters, group(Int)

    var title: String {
        switch self {
        case .answers: return "Yes / No"
        case .clarify: return "ပြောဆိုဆက်သွယ်ရန်"
        case .intensity(let site): return site.rawValue + " ဘယ်လောက်နာလဲ"
        case .home: return "Quick Talk"
        case .pain: return "နာတဲ့နေရာ"
        case .needs: return "လိုအပ်တာများ"
        case .comfort: return "နေရာပြောင်းရန်"
        case .feelings: return "ခံစားချက်"
        case .family: return "မိသားစု"
        case .more: return "အခြား"
        case .daily: return "နေ့စဉ်သုံး"
        case .personal: return "ကိုယ်ပိုင်စကားများ"
        case .write: return "Free Talk"
        case .topics: return "အကြောင်းအရာ"
        case .topic(let topic): return topic.rawValue
        case .words: return "စကားလုံးများ"
        case .letters: return "အက္ခရာများ"
        case .group(let index): return Self.groups[index].0
        }
    }

    static let groups: [(String, [String])] = [
        ("က – ည", Array("ကခဂဃငစဆဇဈဉည").map(String.init)),
        ("ဋ – န", Array("ဋဌဍဎဏတထဒဓန").map(String.init)),
        ("ပ – အ", Array("ပဖဗဘမယရလဝသဟဠအ").map(String.init)),
        ("သရ", ["ာ", "ါ", "ိ", "ီ", "ု", "ူ", "ေ", "ဲ", "ံ", "့", "း", "်"]),
        ("ဗျည်းတွဲ", ["ျ", "ြ", "ွ", "ှ", "္", "င်္", "ဣ", "ဤ", "ဥ", "ဦ", "ဧ", "ဩ", "ဪ"]),
        ("၀ – ၉", Array("၀၁၂၃၄၅၆၇၈၉").map(String.init)),
        ("သင်္ကေတ", [" ", "၊", "။", "?", "!", "၏", "၍", "၌", "၎င်း"])
    ]

    static let starters = ["အမေ", "အဖေ", "အိမ်", "ဗိုက်", "ဒီနေ့", "ရေ"]
    static let endings: [String: [String]] = [
        "အမေ": ["့ကို တွေ့ချင်တယ်", "့ကို ခေါ်ပေးပါ", "နဲ့ စကားပြောချင်တယ်", " နေကောင်းလား"],
        "အဖေ": ["့ကို တွေ့ချင်တယ်", "့ကို ခေါ်ပေးပါ", "နဲ့ စကားပြောချင်တယ်", " နေကောင်းလား"],
        "အိမ်": ["ပြန်ချင်တယ်", "ကို ဖုန်းဆက်ပေးပါ", "ရောက်ပြီ"],
        "ဗိုက်": ["နာတယ်", "ဆာတယ်", "ပြည့်ပြီ", "အောင့်တယ်"],
        "ဒီနေ့": [" ဘာနေ့လဲ", " နေကောင်းတယ်", " အိမ်ပြန်ချင်တယ်"],
        "ရေ": ["ဆာတယ်", "သောက်ချင်တယ်", "ချိုးချင်တယ်"]
    ]

    static let yes = SayChoice("ဟုတ်တယ်", "checkmark.circle.fill")
    static let no = SayChoice("မဟုတ်ဘူး", "xmark.circle.fill")
    static let help = SayChoice("ကူညီပါ", "hand.raised.fill")
    static let stop = SayChoice("ရပ်ပါ", "stop.circle.fill")
    static let unsure = SayChoice("မသေချာဘူး", "questionmark.circle.fill")
    static let again = SayChoice("ပြန်ပြောပေးပါ", "arrow.counterclockwise")

    /// Voice assets cover every fixed utterance and the exact starter completions.
    static let phrases: [String] = {
        let pages: [Self] = [.home, .answers, .pain, .needs, .comfort, .feelings, .family, .more, .daily, .clarify]
            + SaySite.allCases.map(Self.intensity)
        let fixed = pages.flatMap { $0.choices(draft: "", personal: []) }.compactMap { item -> String? in
            if case .say(let value) = item.action { return value }
            return nil
        }
        return Set(fixed + endings.flatMap { prefix, suffixes in suffixes.map { prefix + $0 } }).sorted()
    }()

    private static func languageLines(_ name: String, _ ext: String) -> [String] {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let file = bundle.url(forResource: name, withExtension: ext),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }

    private static let ranked = languageLines("BurmeseRanked", "txt")
    private static let continuations: [String: [String]] = {
        var table: [String: [String]] = [:]
        for line in languageLines("BurmeseNextWords", "tsv") {
            let words = line.split(separator: "\t").map(String.init)
            if let first = words.first { table[first] = Array(words.dropFirst()) }
        }
        return table
    }()

    // A typed consonant can be only part of the first grapheme of a completion.
    // Match exact scalars so the user keeps all marks, even when adding to a stack.
    static func completions(_ draft: String, personal: [String] = []) -> [SayChoice] {
        guard !draft.isEmpty else { return [] }
        if let suffixes = endings[draft] {
            return suffixes.map { .init(draft + $0, "text.append", .add($0)) }
        }
        var matches = [SayChoice]()
        func suggest(_ candidates: [String], prefix: String) {
            guard !prefix.isEmpty, matches.count < 4 else { return }
            for text in candidates where text.unicodeScalars.starts(with: prefix.unicodeScalars) {
                let tail = String(text.unicodeScalars.dropFirst(prefix.unicodeScalars.count))
                let choice = SayChoice(text, "text.append", .add(tail))
                guard !tail.isEmpty, !matches.contains(where: { $0.action == choice.action }) else { continue }
                matches.append(choice)
                if matches.count == 4 { break }
            }
        }
        suggest(starters, prefix: draft)
        suggest(personal, prefix: draft)
        suggest(phrases, prefix: draft)
        let suffix = draft.suffix(64)
        let word = String(suffix.reversed().prefix(while: { !$0.isWhitespace }).reversed())
        guard word.count < 64 else { return matches }
        if word != draft {
            suggest(personal, prefix: word)
            suggest(phrases, prefix: word)
        }
        suggest(ranked, prefix: word)
        return matches
    }

    func choices(draft: String, personal: [String]) -> [SayChoice] {
        switch self {
        case .answers:
            return [Self.yes, Self.no, Self.unsure, Self.again, Self.help, Self.stop]
        case .home:
            return [
                Self.yes, Self.no, Self.help, Self.stop,
                .init("အသက်ရှူရခက်တယ်", "lungs.fill"),
                .init("နာတယ်", "bolt.heart.fill"),
                .init("လိုအပ်တာများ", "cup.and.saucer.fill", .open(.needs)),
                .init("အခြား", "square.grid.2x2.fill", .open(.more)),
                .init("နားမလည်ဘူး", "questionmark.bubble.fill"), Self.unsure
            ]
        case .pain:
            return SaySite.allCases.map { SayChoice($0.message, "figure.stand") }
                + [.init("အရမ်းနာတယ်", "bolt.fill"), .init("နည်းနည်းနာတယ်", "minus.circle.fill")]
        case .intensity(let site):
            return site.degrees
        case .clarify:
            return [.init("မကြားရဘူး", "ear.trianglebadge.exclamationmark"),
                    .init("မမြင်ရဘူး", "eye.slash.fill"),
                    .init("ဖြည်းဖြည်းပြောပါ", "tortoise.fill"), .init("စာရေးပြပါ", "square.and.pencil"),
                    .init("မျက်မှန် တပ်ပေးပါ", "eyeglasses"), .init("ဘာဖြစ်နေလဲ", "questionmark.bubble.fill"),
                    .init("မှားနှိပ်မိတယ်", "arrow.uturn.backward.circle.fill"),
                    .init("အနားယူချင်တယ်", "moon.fill"),
                    .init("ခဏစောင့်ပါ", "clock.fill"), Self.again]
        case .needs:
            return [.init("ရေဆာတယ်", "drop.fill"), .init("ပါးစပ်ခြောက်တယ်", "mouth.fill"),
                    .init("အိမ်သာသွားချင်တယ်", "toilet.fill"), .init("အန်ချင်တယ်", "face.dashed"),
                    .init("ချမ်းတယ်", "snowflake"), .init("ပူတယ်", "sun.max.fill"),
                    .init("နေရာပြောင်းရန်", "bed.double.fill", .open(.comfort)),
                    .init("သူနာပြု ခေါ်ပေးပါ", "person.crop.circle.badge.plus"),
                    .init("ဆရာဝန် ခေါ်ပေးပါ", "stethoscope"), .init("ဗိုက်ဆာတယ်", "fork.knife")]
        case .comfort:
            return [.init("ဘယ်ဘက် စောင်းချင်တယ်", "arrow.left.circle.fill"),
                    .init("ညာဘက် စောင်းချင်တယ်", "arrow.right.circle.fill"),
                    .init("ထိုင်ချင်တယ်", "chair.fill"), .init("လှဲချင်တယ်", "bed.double.fill"),
                    .init("ခေါင်းအုံး ပြင်ပေးပါ", "rectangle.fill"), .init("စောင်ခြုံပေးပါ", "square.stack.fill"),
                    .init("မီးပိတ်ပေးပါ", "lightbulb.slash.fill"), .init("မီးဖွင့်ပေးပါ", "lightbulb.fill")]
        case .more:
            return [.init("နာတဲ့နေရာ", "bolt.heart.fill", .open(.pain)),
                    .init("မိသားစု", "person.2.fill", .open(.family)),
                    .init("ခံစားချက်", "heart.fill", .open(.feelings)),
                    .init("နေ့စဉ်သုံး", "sun.max.fill", .open(.daily)),
                    .init("ကိုယ်ပိုင်စကားများ", "star.fill", .open(.personal)),
                    .init("စာရေးမယ်", "pencil.line", .open(.write)),
                    Self.again, .init("အဲဒီလို မဟုတ်ဘူး", "xmark.bubble.fill"),
                    .init("ပြောဆိုဆက်သွယ်ရန်", "bubble.left.and.bubble.right.fill", .open(.clarify)),
                    .init("ဟုတ် / မဟုတ်", "checkmark.bubble.fill", .open(.answers))]
        case .feelings:
            return [.init("ကြောက်တယ်", "exclamationmark.triangle.fill"), .init("စိုးရိမ်တယ်", "cloud.fill"),
                    .init("စိတ်မကောင်းဘူး", "cloud.rain.fill"), .init("အဆင်ပြေတယ်", "hand.thumbsup.fill"),
                    .init("အိပ်ချင်တယ်", "moon.zzz.fill"), .init("မောတယ်", "wind"),
                    .init("မူးတယ်", "tornado"), .init("တစ်ယောက်တည်း မနေချင်ဘူး", "person.2.fill")]
        case .family:
            return [.init("မိသားစုကို ခေါ်ပေးပါ", "phone.fill"), .init("အနားမှာ နေပေးပါ", "person.2.fill"),
                    .init("အမေ့ကို တွေ့ချင်တယ်", "person.fill"), .init("အဖေ့ကို တွေ့ချင်တယ်", "person.fill"),
                    .init("သားကို ခေါ်ပေးပါ", "phone.fill"), .init("သမီးကို ခေါ်ပေးပါ", "phone.fill"),
                    .init("လက်ကိုင်ထားပေးပါ", "hands.sparkles.fill"), .init("ချစ်တယ်", "heart.fill")]
        case .daily:
            return [.init("မင်္ဂလာပါ", "hand.wave.fill"), .init("ကျေးဇူးတင်ပါတယ်", "heart.fill"),
                    .init("နေကောင်းလား", "face.smiling"), .init("စားပြီးပြီလား", "fork.knife"),
                    .init("ခဏစောင့်ပါ", "clock.fill"), .init("ဖုန်းဆက်ပေးပါ", "phone.fill"),
                    .init("ဘယ်နှနာရီရှိပြီလဲ", "clock.fill"), .init("အိမ်ပြန်ချင်တယ်", "house.fill")]
        case .personal:
            return personal.map { SayChoice($0, "star.fill") }
        case .topics:
            return SayTopic.allCases.map(\.choice)
        case .topic(let topic):
            let gap = draft.last?.isWhitespace == false ? " " : ""
            return topic.terms.map { .init($0, topic.label.1, .add(gap + $0)) }
        case .write:
            var items = [SayChoice]()
            if !draft.isEmpty {
                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    items.append(.init("ပြောမယ်", "speaker.wave.2.fill", .say(draft)))
                }
                items.append(.init("ပြန်ဖျက်", "delete.left.fill", .undo))
                items += SayGrammar.suggestions(draft)
                if let word = draft.split(whereSeparator: \.isWhitespace).last,
                   let next = Self.continuations[String(word)] {
                    let gap = draft.last?.isWhitespace == false ? " " : ""
                    for token in next {
                        let option = SayChoice(token, "text.append", .add(gap + token))
                        if !items.contains(where: { $0.action == option.action }) { items.append(option) }
                    }
                }
                for option in Self.completions(draft, personal: personal)
                    where !items.contains(where: { $0.action == option.action }) {
                    items.append(option)
                }
                items.append(.init("အကြောင်းအရာ", "square.grid.2x2.fill", .open(.topics)))
            } else {
                items += ["အမေ", "ရေ"].map { .init($0, "plus.circle", .add($0)) }
                items += SayTopic.allCases.map(\.choice)
            }
            items += [.init("စကားလုံးများ", "text.word.spacing", .open(.words)),
                      .init("အက္ခရာများ", "character.cursor.ibeam", .open(.letters))]
            if !draft.isEmpty {
                items += [.init("နေရာလွတ်", "space", .add(" ")), .init("ရှင်းမယ်", "trash", .clear)]
            }
            return items
        case .words:
            return (Self.starters + ["ကျွန်တော်", "ကျွန်မ", "မင်း", "သား", "သမီး", "မနက်ဖြန်", "အခု", "သွား",
                                     "လာ", "စား", "သောက်", "တွေ့", "ချင်", "မ", "တယ်", "ဘူး", "လား", "ပါ"])
                .map { .init($0, "plus.circle", .add($0)) }
        case .letters:
            return Self.groups.enumerated().map { .init($1.0, "character", .open(.group($0))) }
        case .group(let index):
            return Self.groups[index].1.map { scalar in
                let mark = scalar.unicodeScalars.first?.properties.generalCategory
                let needsBase = mark == .nonspacingMark || mark == .spacingMark
                let label = scalar == " " ? "နေရာလွတ်" : (needsBase ? "◌" + scalar : scalar)
                return .init(label, "plus.circle", .add(scalar))
            }
        }
    }
}

struct SaySession {
    private(set) var path: [SayPage] = []
    private struct Edit {
        let inserted: Int
        let removed: String
    }
    private var edits: [Edit] = []
    private(set) var draft = ""
    var page: SayPage { path.last ?? .home }
    var writing: Bool { path.contains(.write) }
    private(set) var message: String?
    private(set) var answerNumber = 0

    var followUp: SayChoice? {
        guard let message else { return nil }
        if message == "နာတယ်" {
            return .init("နာတဲ့နေရာ", "figure.stand", .open(.pain))
        }
        if let site = SaySite.allCases.first(where: { $0.message == message }) {
            let page = SayPage.intensity(site)
            return .init(page.title, "chart.bar.fill", .open(page))
        }
        return nil
    }

    mutating func edit(_ text: String) {
        guard text.unicodeScalars.elementsEqual(draft.unicodeScalars) == false else { return }
        draft = text
        edits.removeAll()
    }

    mutating func apply(_ action: SayChoice.Action) {
        message = nil
        switch action {
        case .say(let text):
            message = text
            if page == .answers { answerNumber += 1 }
        case .open(let destination): path.append(destination)
        case .backToChoices: break
        case .home: path.removeAll()
        case .back: _ = path.popLast()
        case .add(let part):
            edits.append(Edit(inserted: part.unicodeScalars.count, removed: ""))
            draft += part
            while writing && page != .write { path.removeLast() }
        case .revise(let old, let new):
            let count = old.unicodeScalars.count
            guard draft.unicodeScalars.suffix(count).elementsEqual(old.unicodeScalars) else { return }
            edits.append(Edit(inserted: new.unicodeScalars.count, removed: old))
            draft.unicodeScalars.removeLast(count)
            draft += new
        case .undo:
            if let edit = edits.popLast() {
                draft.unicodeScalars.removeLast(edit.inserted)
                draft += edit.removed
            } else if !draft.isEmpty {
                draft.unicodeScalars.removeLast()
            }
        case .clear:
            draft = ""
            edits.removeAll()
        }
    }
}

/// Curated reading aid for a partner. No machine translation or fallback guesses.
enum SayCaption {
    static let english: [String: String] = {
        var captions = [
            "ဟုတ်တယ်": "Yes", "မဟုတ်ဘူး": "No", "မသေချာဘူး": "I’m not sure",
            "ကူညီပါ": "Help me", "ရပ်ပါ": "Stop", "ပြန်ပြောပေးပါ": "Please repeat",
            "နားမလည်ဘူး": "I don’t understand", "အသက်ရှူရခက်တယ်": "It’s hard to breathe",
            "နာတယ်": "I’m in pain", "နာတဲ့နေရာ": "Where it hurts", "အရမ်းနာတယ်": "It hurts a lot",
            "နည်းနည်းနာတယ်": "It hurts a little", "လိုအပ်တာများ": "Needs", "အခြား": "More",
            "ရေဆာတယ်": "I’m thirsty", "ပါးစပ်ခြောက်တယ်": "My mouth is dry",
            "အိမ်သာသွားချင်တယ်": "I need the toilet", "အန်ချင်တယ်": "I feel like vomiting",
            "ချမ်းတယ်": "I’m cold", "ပူတယ်": "I’m hot", "နေရာပြောင်းရန်": "Position & comfort",
            "သူနာပြု ခေါ်ပေးပါ": "Please get a nurse", "ဆရာဝန် ခေါ်ပေးပါ": "Please get a doctor",
            "ဗိုက်ဆာတယ်": "I’m hungry", "ဘယ်ဘက် စောင်းချင်တယ်": "Turn me onto my left side",
            "ညာဘက် စောင်းချင်တယ်": "Turn me onto my right side", "ထိုင်ချင်တယ်": "I want to sit up",
            "လှဲချင်တယ်": "I want to lie down", "ခေါင်းအုံး ပြင်ပေးပါ": "Adjust my pillow",
            "စောင်ခြုံပေးပါ": "Cover me with a blanket", "မီးပိတ်ပေးပါ": "Turn off the light",
            "မီးဖွင့်ပေးပါ": "Turn on the light", "မိသားစု": "Family", "ခံစားချက်": "Feelings",
            "နေ့စဉ်သုံး": "Everyday", "ကိုယ်ပိုင်စကားများ": "My phrases", "စာရေးမယ်": "Write",
            "အဲဒီလို မဟုတ်ဘူး": "That’s not what I meant", "ပြောဆိုဆက်သွယ်ရန်": "Communication",
            "ဟုတ် / မဟုတ်": "Yes / No", "မကြားရဘူး": "I can’t hear", "မမြင်ရဘူး": "I can’t see",
            "ဖြည်းဖြည်းပြောပါ": "Speak slowly", "စာရေးပြပါ": "Please write it down",
            "မျက်မှန် တပ်ပေးပါ": "Help me put on my glasses", "ဘာဖြစ်နေလဲ": "What’s happening?",
            "မှားနှိပ်မိတယ်": "I pressed the wrong button", "အနားယူချင်တယ်": "I want to rest",
            "ကြောက်တယ်": "I’m afraid", "စိုးရိမ်တယ်": "I’m worried", "စိတ်မကောင်းဘူး": "I’m sad",
            "အဆင်ပြေတယ်": "I’m OK", "အိပ်ချင်တယ်": "I want to sleep", "မောတယ်": "I feel winded",
            "မူးတယ်": "I’m dizzy", "တစ်ယောက်တည်း မနေချင်ဘူး": "I don’t want to be alone",
            "မိသားစုကို ခေါ်ပေးပါ": "Call my family", "အနားမှာ နေပေးပါ": "Stay with me",
            "သားကို ခေါ်ပေးပါ": "Call my son", "သမီးကို ခေါ်ပေးပါ": "Call my daughter",
            "လက်ကိုင်ထားပေးပါ": "Hold my hand", "ချစ်တယ်": "I love you", "မင်္ဂလာပါ": "Hello",
            "ကျေးဇူးတင်ပါတယ်": "Thank you", "နေကောင်းလား": "How are you?",
            "စားပြီးပြီလား": "Have you eaten?", "ခဏစောင့်ပါ": "Please wait", "ဖုန်းဆက်ပေးပါ": "Please call",
            "ဘယ်နှနာရီရှိပြီလဲ": "What time is it?", "အိမ်ပြန်ချင်တယ်": "I want to go home",
            "အိမ်ကို ဖုန်းဆက်ပေးပါ": "Please call home", "အိမ်ရောက်ပြီ": "I’m home",
            "ဗိုက်ပြည့်ပြီ": "I’m full", "ဗိုက်အောင့်တယ်": "I have stomach cramps",
            "ဒီနေ့ ဘာနေ့လဲ": "What day is it today?", "ဒီနေ့ နေကောင်းတယ်": "I feel well today",
            "ဒီနေ့ အိမ်ပြန်ချင်တယ်": "I want to go home today", "ရေသောက်ချင်တယ်": "I want to drink water",
            "ရေချိုးချင်တယ်": "I want to bathe", "အမေ": "Mother", "အဖေ": "Father",
            "အိမ်": "Home", "ဗိုက်": "Stomach", "ဒီနေ့": "Today", "ရေ": "Water",
            "ပြောမယ်": "Say this", "ပြန်ဖျက်": "Undo", "ရှင်းမယ်": "Clear", "နေရာလွတ်": "Space",
            "အတည်ပြုမယ်": "Confirm", "မလုပ်တော့ဘူး": "Cancel", "နောက်သို့": "Back", "အစသို့": "Home",
            "စကားလုံးများ": "Words", "အက္ခရာများ": "Letters", "ထပ်ပြောမယ်": "Repeat message"
        ]
        for (name, relation) in [("အမေ", "Mom"), ("အဖေ", "Dad")] {
            captions[name + "့ကို တွေ့ချင်တယ်"] = "I want to see " + relation
            captions[name + "့ကို ခေါ်ပေးပါ"] = "Please call " + relation
            captions[name + "နဲ့ စကားပြောချင်တယ်"] = "I want to talk to " + relation
            captions[name + " နေကောင်းလား"] = relation + ", how are you?"
        }
        for site in SaySite.allCases {
            captions[site.message] = "My " + site.english + " hurts"
            captions[SayPage.intensity(site).title] = "How much does it hurt?"
            for (item, degree) in zip(site.degrees, ["Mild", "Moderate", "Severe"]) {
                captions[item.title] = degree + " pain in my " + site.english
            }
        }
        for topic in SayTopic.allCases { captions[topic.rawValue] = topic.label.0 }
        captions["အကြောင်းအရာ"] = "Topics"
        captions["နောက်ထပ်"] = "Next page"
        captions["ပထမစာမျက်နှာ"] = "First page"
        return captions
    }()
}
