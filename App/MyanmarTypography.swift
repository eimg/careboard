import SwiftUI

// The system font's Myanmar fallback has marks above and below the Latin line box.
// Apply spacing to the view so the text itself stays intact for editing and copying.
extension View {
    func burmeseLineSpacing(_ text: String, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(BurmeseLineSpacing(enabled: text.containsMyanmar, style: style))
    }
}

private struct BurmeseLineSpacing: ViewModifier {
    let enabled: Bool
    @ScaledMetric private var spacing: CGFloat

    init(enabled: Bool, style: Font.TextStyle) {
        self.enabled = enabled
        let gap: CGFloat
        switch style {
        case .largeTitle: gap = 20
        case .title: gap = 16
        case .title2: gap = 14
        case .title3: gap = 12
        case .caption, .caption2, .footnote: gap = 9
        default: gap = 11
        }
        _spacing = ScaledMetric(wrappedValue: gap, relativeTo: style)
    }

    func body(content: Content) -> some View {
        // Line spacing only separates wrapped lines. Reserve room for marks
        // on the first and last line too, including single-line labels.
        content.lineSpacing(enabled ? spacing : 0)
            .padding(.vertical, enabled ? spacing / 4 : 0)
    }
}
