import SwiftUI
import UIKit

// The system font's Myanmar fallback has marks above and below the Latin line box.
// Apply spacing to the view so the text itself stays intact for editing and copying.
extension View {
    func burmeseLineSpacing(relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(BurmeseLineSpacing(style: style))
    }
}

private struct BurmeseLineSpacing: ViewModifier {
    @ScaledMetric private var spacing: CGFloat

    init(style: Font.TextStyle) {
        _spacing = ScaledMetric(wrappedValue: MyanmarTypography.proseSpacing, relativeTo: style)
    }

    func body(content: Content) -> some View {
        content.lineSpacing(spacing)
    }
}

enum MyanmarTypography {
    static let proseSpacing: CGFloat = 8
}
