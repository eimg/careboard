import Foundation

/// Each selection previews the resulting phrase. Only explicitly selected
/// alternatives can change existing text, e.g. ရေသောက် → ရေမသောက်ချင်ဘူး.
enum SayTopic: String, CaseIterable {
    case people = "လူများ", drink = "သောက်စရာ", food = "စားစရာ", body = "ခန္ဓာကိုယ်"
    case feeling = "ခံစားချက်", action = "လုပ်ဆောင်ချက်", thing = "ပစ္စည်းများ"
    case place = "နေရာ", time = "အချိန်", subject = "နာမ်စား"

    var label: (String, String) {
        switch self {
        case .people: return ("People", "person.2.fill")
        case .drink: return ("Drinks", "cup.and.saucer.fill")
        case .food: return ("Food", "fork.knife")
        case .body: return ("Body", "figure.stand")
        case .feeling: return ("Feelings", "heart.fill")
        case .action: return ("Actions", "figure.walk")
        case .thing: return ("Things", "bag.fill")
        case .place: return ("Places", "mappin.and.ellipse")
        case .time: return ("Time", "clock.fill")
        case .subject: return ("Pronouns", "person.fill")
        }
    }

    var terms: [String] {
        let list: String
        switch self {
        case .people:
            list = "အမေ အဖေ ဆရာဝန် သူနာပြု သား သမီး အစ်ကို အစ်မ ညီ ညီမ အဘိုး အဘွား သူငယ်ချင်း မိသားစု ဆရာ ဆရာမ"
        case .drink:
            list = "ရေ ရေနွေး ရေအေး နို့ လက်ဖက်ရည် ကော်ဖီ သစ်သီးဖျော်ရည် ဆေး"
        case .food:
            list = "ထမင်း မုန့် ဆန်ပြုတ် ခေါက်ဆွဲ ပေါင်မုန့် ကြက်ဥ ဟင်း ဟင်းချို သစ်သီး ငှက်ပျောသီး ပန်းသီး ငါး"
        case .body:
            list = "ခေါင်း ရင်ဘတ် ဗိုက် ကျော လည်ချောင်း ခါး လက် ခြေထောက် မျက်စိ နား ပါးစပ် ပခုံး လည်ပင်း ဒူး သွား လက်မောင်း"
        case .feeling:
            list = "ကြောက် စိုးရိမ် မော မူး ပျော် ဝမ်းနည်း ပူ ချမ်း ပင်ပန်း အိပ်ငိုက် စိတ်ပူ စိတ်မကောင်း"
        case .action:
            list = "ထိုင် အိပ် လှဲ စား သောက် အနားယူ လမ်းလျှောက် စကားပြော ဖုန်းဆက် ပြန် ထ နေ ရေချိုး မျက်နှာသစ် ကြည့် တွေ့ ဖတ် ရေး"
        case .thing:
            list = "ဖုန်း ခေါင်းအုံး စောင် မျက်မှန် ပန်ကာ မီး ရုပ်မြင်သံကြား တံခါး ပြတင်းပေါက် စာအုပ် ဘောပင် အဝတ်အစား မျက်နှာသုတ်ပဝါ ကုလားထိုင်"
        case .place:
            list = "အိမ် အိမ်သာ ဆေးရုံ အခန်း အပြင် ဆေးခန်း စျေး ကျောင်း ရုံး ဘုရား"
        case .time:
            list = "အခု ဒီနေ့ မနက်ဖြန် ဒီည မနေ့က မနက် နေ့လယ် ညနေ နောက်မှ ခဏနေ"
        case .subject:
            list = "ကျွန်တော် ကျွန်မ ကိုယ် သူ သူတို့ ကျွန်တော်တို့ ကျွန်မတို့"
        }
        return list.split(separator: " ").map(String.init)
    }

    var choice: SayChoice { SayChoice(rawValue, label.1, .open(.topic(self))) }
}

enum SayGrammar {
    // Limit suggestions to the combinations below. Keep verb boundaries explicit
    // so that negation precedes the verb even with an object or a case marker.
    private static let rules: [String: [String]] = {
        var result = [String: [String]]()
        func add(_ key: String, _ options: [String]) {
            for text in options where !result[key, default: []].contains(text) {
                result[key, default: []].append(text)
            }
        }
        func action(_ key: String, _ prefix: String, _ verb: String, request: Bool = true) {
            let stem = prefix + verb
            if stem != key { add(key, [stem]) }
            var forms = [stem + "ချင်တယ်", prefix + "မ" + verb + "ချင်ဘူး", stem + "လို့ရလား"]
            if request { forms.append(stem + "ပေးပါ") }
            forms += [stem + "ပြီးပြီ", stem + "မယ်", stem + "မလား", prefix + "မ" + verb + "ရသေးဘူး"]
            add(stem, forms)
        }
        for topic in SayTopic.allCases {
            for word in topic.terms {
                switch topic {
                case .drink, .food:
                    let verb = topic == .drink ? "သောက်" : "စား"
                    add(word, [word + verb + "ချင်တယ်"])
                    action(word, word, verb, request: false)
                    add(word, [word + "ယူပေးပါ", word + "ရှိလား"])
                    if word == "ရေ" { add(word, ["ရေဆာတယ်", "ရေချိုးချင်တယ်", "ရေနွေး", "ရေအေး"]) }
                case .people:
                    let object = word + (["အမေ", "အဖေ"].contains(word) ? "့ကို " : "ကို ")
                    add(word, [object + "တွေ့ချင်တယ်", object + "ခေါ်ပေးပါ", word + " ဘယ်မှာလဲ"])
                    action(word, object, "တွေ့", request: false)
                    action(word, object, "ခေါ်")
                    action(word, word + "နဲ့ ", "စကားပြော", request: false)
                    add(word, [word + " လာပြီးပြီလား", word + " နေကောင်းလား"])
                case .body:
                    add(word, [word + "နာတယ်", word + "အရမ်းနာတယ်", word + "နည်းနည်းနာတယ်",
                               word + "မနာဘူး", word + " သက်သာလာပြီ"])
                    if word == "ဗိုက်" { add(word, ["ဗိုက်ဆာတယ်", "ဗိုက်ပြည့်ပြီ", "ဗိုက်အောင့်တယ်"]) }
                case .feeling:
                    let ending: String
                    switch word {
                    case "စိတ်မကောင်း": ending = "ဘူး"
                    case "မော", "မူး", "ပင်ပန်း", "စိတ်ပူ", "စိုးရိမ်": ending = "နေတယ်"
                    default: ending = "တယ်"
                    }
                    add(word, [word + ending, "အရမ်း" + word + ending, "နည်းနည်း" + word + ending])
                case .action:
                    action(word, "", word, request: ["ထိုင်", "နေ", "ဖုန်းဆက်", "ကြည့်", "ဖတ်", "ရေး"].contains(word))
                case .thing:
                    let verbs: [String]
                    switch word {
                    case "မီး", "ပန်ကာ", "ရုပ်မြင်သံကြား", "တံခါး", "ပြတင်းပေါက်": verbs = ["ဖွင့်", "ပိတ်"]
                    case "ခေါင်းအုံး", "စောင်": verbs = ["ပြင်", "ယူ"]
                    default: verbs = ["ယူ", "ရှာ"]
                    }
                    add(word, verbs.map { word + " " + $0 + "ပေးပါ" } + [word + " ဘယ်မှာလဲ"])
                    for verb in verbs { action(word, word + " ", verb) }
                case .place:
                    let verb = word == "အိမ်" ? "ပြန်" : "သွား"
                    add(word, [word + verb + "ချင်တယ်"])
                    action(word, word, verb, request: false)
                    add(word, [word + "ကို ပို့ပေးပါ", word + " ရောက်ပြီလား"])
                case .time:
                    let verbs = word == "မနေ့က" ? ["ဘာဖြစ်ခဲ့လဲ", "ပြန်လာတယ်"] : ["ပြန်မယ်", "အိမ်ပြန်ချင်တယ်", "ဖုန်းဆက်မယ်"]
                    add(word, verbs.map { word + " " + $0 })
                case .subject:
                    add(word, ["ရေ", "ထမင်း", "အိမ်", "အမေ", "အိပ်"].map { word + " " + $0 })
                }
            }
        }
        return result
    }()

    /// Match the current concept, including two-word stems such as အမေ့ကို တွေ့.
    /// Never change earlier text, spaces, or the user's choice of subject.
    static func suggestions(_ draft: String) -> [SayChoice] {
        guard !draft.isEmpty, draft.last?.isWhitespace == false else { return [] }
        let words = draft.split(whereSeparator: \.isWhitespace)
        var candidates = [SayChoice]()
        for count in [2, 1] where words.count >= count {
            let index = words[words.count - count].startIndex
            let key = String(draft[index...])
            guard let options = rules[key] else { continue }
            for text in options {
                let icon = rules[text] == nil ? "text.append" : "arrow.right.circle"
                if text.unicodeScalars.starts(with: key.unicodeScalars) {
                    let tail = String(text.unicodeScalars.dropFirst(key.unicodeScalars.count))
                    candidates.append(.init(text, icon, .add(tail)))
                } else {
                    candidates.append(.init(text, icon, .revise(key, text)))
                }
            }
            break
        }
        return candidates
    }
}
