import SwiftUI

extension Color {
    static let cardFace = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.085, green: 0.18, blue: 0.17, alpha: 1)
            : .white
    })
    static let cardInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.94, green: 0.98, blue: 0.96, alpha: 1)
            : UIColor(red: 0.07, green: 0.21, blue: 0.20, alpha: 1)
    })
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
                            RoundedRectangle(cornerRadius: size * 0.28).fill(Color(white: 0.96))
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

struct CommunicationTileStyle: ButtonStyle {
    var selected = false
    var navigation = false
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: navigation ? 18 : 24, style: .continuous)
        let emphasized = selected || configuration.isPressed
        return configuration.label
            .foregroundStyle(Color.cardInk)
            .background {
                shape.fill(Color.cardFace)
                shape.fill(Color.sayInk.opacity(emphasized ? 0.15 : (navigation ? 0.07 : 0)))
            }
            .overlay {
                shape.strokeBorder(Color.sayInk.opacity(emphasized || contrast == .increased ? 1 : 0.22),
                                   lineWidth: emphasized ? 3.5 : 1.25)
            }
            .contentShape(shape)
    }
}

struct CommunicationLabel: View {
    let item: SayEyeItem
    let size: CGFloat
    let captions: Bool
    var large = false
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 4 : 9) {
            if let choice = item.choice {
                let side = item.picturesOnly ? size * 1.28 : size
                if let data = choice.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(height: side * 1.12).clipShape(RoundedRectangle(cornerRadius: 14))
                } else if choice.symbol == "figure.stand", let site = SaySite.allCases.first(where: { $0.message == choice.label }) {
                    SayBodyMark(site: site).frame(width: side * 0.68, height: side)
                } else {
                    CardArt(symbol: choice.symbol, size: side)
                }
            } else if case .open = item.command {
                CardArt(symbol: item.icon, size: size, cover: true)
            } else {
                Image(systemName: item.icon)
                    .font(.system(size: max(17, size * 0.55), weight: .semibold))
                    .foregroundStyle(Color.sayInk)
            }
            if !item.picturesOnly {
                Text(item.title)
                    .font(.system(large ? .title : (compact ? .subheadline : .title3), design: .rounded, weight: .semibold))
                    .burmeseLineSpacing(relativeTo: compact ? .subheadline : .title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if captions, let gloss = item.choice?.caption ?? SayCaption.english[item.title], !gloss.isEmpty {
                Text(gloss).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title)
    }
}
