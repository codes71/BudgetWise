import SwiftUI

/// The white card: radius 20, a 1pt Line border, 16pt side padding. Rows inside bring their own height.
struct PPCard<Content: View>: View {
    private let radius: CGFloat
    private let horizontalPadding: CGFloat
    private let verticalPadding: CGFloat
    private let content: Content

    /// - Parameters:
    ///   - radius: 20 by default; pass `PP.Radius.cardSmall` (16) for small stat tiles.
    ///   - verticalPadding: 0 for cards made of rows, 14 to 16 for free content.
    init(radius: CGFloat = PP.Radius.card, horizontalPadding: CGFloat = PP.Space.card,
         verticalPadding: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.radius = radius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PP.Color.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(PP.Color.line, lineWidth: 1) }
    }
}

/// The 1pt hairline between rows inside a card.
struct PPDivider: View {
    var body: some View {
        Rectangle().fill(PP.Color.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

extension View {
    /// Card look for content that is not built with `PPCard` (for example a `Button` label).
    func ppCardBackground(radius: CGFloat = PP.Radius.card) -> some View {
        background(PP.Color.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(PP.Color.line, lineWidth: 1) }
    }
}

#Preview {
    VStack(spacing: 12) {
        PPCard {
            LabeledRow("For") { Text("Lunch at Shwe Li").ppText(.body) }
            LabeledRow("When", showsDivider: false) { Text("Today, 3 Dec").ppText(.body) }
        }
        PPCard(radius: PP.Radius.cardSmall, verticalPadding: 14) {
            MonoLabel("Spent")
            MoneyText("837,500 Ks")
        }
    }
    .padding(16)
    .background(PP.Color.paper)
}
