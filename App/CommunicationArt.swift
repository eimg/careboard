import SwiftUI

/// Centre short messages in the viewport. Keep the insets inside the scroll
/// content so Myanmar marks have clearance even on the first and last lines.
struct MessageReadout<Content: View>: View {
    private let content: Content
    @ScaledMetric(relativeTo: .title) private var inset: CGFloat = 8

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 6) { content }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
                    .padding(.vertical, inset)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
            }
        }
    }
}

/// The portable file keeps the SF Symbol name. The same choice has an
/// illustration on newer clients and an ordinary symbol on older clients.
struct CardArt: View {
    let symbol: String
    let size: CGFloat
    var cover = false
    @Environment(\.colorScheme) private var scheme

    private static let drawings = [
        "checkmark.bubble.fill": "answers", "sun.max.fill": "day", "bolt.heart.fill": "pain",
        "heart.fill": "heart", "bubble.left.and.bubble.right.fill": "talk", "photo.fill": "pictures",
        "drop.fill": "water", "fork.knife": "food", "moon.fill": "moon", "moon.zzz.fill": "moon",
        "snowflake": "cold", "person.2.fill": "people", "bed.double.fill": "bed", "lungs.fill": "lungs",
        "hand.raised.fill": "help", "square.grid.2x2.fill": "more", "checkmark.circle.fill": "yes",
        "xmark.circle.fill": "no", "toilet.fill": "toilet", "phone.fill": "phone"
    ]

    var body: some View {
        Group {
            if let drawing = cover && symbol == "heart.fill" ? "comfort" : Self.drawings[symbol] {
                Image("Card-" + drawing).renderingMode(.original).resizable().scaledToFit()
                    .padding(scheme == .dark ? size * 0.055 : 0)
                    .background {
                        if scheme == .dark {
                            RoundedRectangle(cornerRadius: size * 0.28).fill(Color.cardInk)
                        }
                    }
            } else {
                Image(systemName: UIImage(systemName: symbol) == nil ? "bubble.left.fill" : symbol)
                    .font(.system(size: size * 0.66, weight: .medium)).foregroundStyle(Color.sayInk)
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension CardColor {
    var title: String {
        switch self {
        case .white: return "White"
        case .lavender: return "Lavender"
        case .mistBlue: return "Mist blue"
        case .sage: return "Sage"
        case .dustyRose: return "Dusty rose"
        case .iris: return "Iris"
        }
    }

    var fill: Color {
        func pair(_ light: UInt32, _ dark: UInt32) -> Color {
            func rgb(_ value: UInt32) -> UIColor {
                UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                        blue: CGFloat(value & 255) / 255, alpha: 1)
            }
            return .adaptive(light: rgb(light), dark: rgb(dark))
        }
        switch self {
        case .white: return .cardFace
        case .lavender: return pair(0xE1DCFA, 0x383456)
        case .mistBlue: return pair(0xD9EBFA, 0x203F56)
        case .sage: return pair(0xDCEEDF, 0x203D33)
        case .dustyRose: return pair(0xF8DFE5, 0x52303F)
        case .iris: return .sayFill
        }
    }
}

enum CardPalette: String, CaseIterable {
    case soft, iris, contrast

    var title: String {
        switch self {
        case .soft: return "Soft colors"
        case .iris: return "Iris only"
        case .contrast: return "High contrast"
        }
    }
}

struct CommunicationTileStyle: ButtonStyle {
    var selected = false
    var navigation = false
    var focused = false
    var color = CardColor.white
    var palette = CardPalette.soft
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: navigation ? 18 : 24, style: .continuous)
        let engaged = configuration.isPressed || focused
        let emphasized = selected || engaged
        let strong = palette == .contrast
        let inverse = color == .iris
        let ink: Color = strong ? Color(uiColor: inverse ? .systemBackground : .label)
            : (inverse ? .white : .cardInk)
        let face: Color = strong ? Color(uiColor: inverse ? .label : .systemBackground)
            : (palette == .iris && !inverse ? .cardFace : color.fill)
        return configuration.label
            .foregroundStyle(selected ? Color.cardInk : ink)
            .background {
                shape.fill(selected ? Color.deliveredFace : face)
                if !selected {
                    shape.fill(ink.opacity(engaged ? 0.10 : (navigation && !strong ? 0.07 : 0)))
                }
            }
            .overlay {
                let stroke = selected ? Color.deliveredStroke : (inverse || strong ? ink : Color.sayInk)
                shape.strokeBorder(stroke.opacity(emphasized || strong || contrast == .increased ? 1 : 0.25),
                                   lineWidth: emphasized ? 3.5 : (strong ? 2 : 1.25))
            }
            .contentShape(shape)
    }
}

extension SayEyeItem {
    var cardHint: String {
        switch choice?.action {
        case .link: return "Opens another page."
        case .messageAndLink: return "Delivers a message and opens another page."
        default: return subtitle ?? ""
        }
    }
}

struct CardIndicator: View {
    let item: SayEyeItem
    let selected: Bool

    var body: some View {
        Group {
            if selected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.deliveredStroke)
            } else if item.choice?.destination != nil {
                Image(systemName: item.choice?.action == .link ? "chevron.forward" : "arrow.turn.down.right")
            }
        }
        .font(.system(size: 15, weight: .bold))
        .padding(10).accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct BoardBackLabel: View {
    var body: some View {
        let back = SayEyeItem.back
        HStack(spacing: 5) {
            Image(systemName: back.icon)
            Text(back.title).burmeseLineSpacing(back.title, relativeTo: .headline)
        }
        .font(.headline.bold()).foregroundStyle(Color.sayInk)
        .accessibilityElement(children: .ignore).accessibilityLabel(back.title)
    }
}

struct CommunicationLabel: View {
    let item: SayEyeItem
    let size: CGFloat
    let captions: Bool
    var large = false
    var compact = false

    private var titleStyle: Font.TextStyle {
        if item.presentation == .text {
            return large ? .largeTitle : (compact ? .title2 : .title)
        }
        return large ? .title : (compact ? .subheadline : .title3)
    }

    @ViewBuilder private var art: some View {
        if let choice = item.choice {
            ChoicePicture(choice: choice, side: item.presentation == .picture ? size * 1.28 : size)
        } else if case .open = item.command {
            CardArt(symbol: item.icon, size: size, cover: true)
        } else {
            Image(systemName: item.icon)
                .font(.system(size: max(17, size * 0.55), weight: .semibold))
                .foregroundStyle(Color.sayInk)
        }
    }

    var body: some View {
        if item.command == SayEyeItem.back.command {
            BoardBackLabel()
        } else {
            card
        }
    }

    private var card: some View {
        VStack(spacing: compact ? 4 : 8) {
            if item.presentation != .text {
                art.background(item.color == .iris ? Color.cardFace : .clear, in: RoundedRectangle(cornerRadius: 14))
            }
            if item.presentation != .picture {
                Text(item.title)
                    .font(.system(titleStyle, weight: item.presentation == .text ? .bold : .semibold))
                    .burmeseLineSpacing(item.title, relativeTo: titleStyle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let subtitle = item.subtitle, !subtitle.trimmed.isEmpty {
                Text(subtitle).font(.body).burmeseLineSpacing(subtitle).fixedSize(horizontal: false, vertical: true)
            } else if captions, let gloss = item.choice?.caption ?? SayCaption.english[item.title], !gloss.isEmpty {
                Text(gloss).font(.subheadline.weight(.medium)).burmeseLineSpacing(gloss, relativeTo: .subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title)
    }
}

struct ChoicePicture: View {
    let choice: BoardChoice
    let side: CGFloat

    var body: some View {
        if let data = choice.photo, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(height: side * 1.12).clipShape(RoundedRectangle(cornerRadius: 14))
        } else if choice.symbol == "figure.stand", let site = SaySite.allCases.first(where: { $0.message == choice.label }) {
            SayBodyMark(site: site).frame(width: side * 0.68, height: side)
        } else {
            CardArt(symbol: choice.symbol, size: side)
        }
    }
}
