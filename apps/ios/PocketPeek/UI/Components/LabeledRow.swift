import SwiftUI

/// A card row with a mono label in a fixed 72pt slot and content beside it, closed by a hairline.
struct LabeledRow<Content: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let label: String
    private let showsDivider: Bool
    private let content: Content
    private let trailing: Trailing

    /// - Parameters:
    ///   - showsDivider: pass `false` for the last row of a card.
    ///   - trailing: an optional accessory such as a calendar or chevron icon.
    init(_ label: String, showsDivider: Bool = true,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.label = label
        self.showsDivider = showsDivider
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Large text: the label moves above the value so neither is squeezed.
                    VStack(alignment: .leading, spacing: 4) {
                        MonoLabel(label)
                        HStack(spacing: 8) { content.frame(maxWidth: .infinity, alignment: .leading); trailing }
                    }
                    .padding(.vertical, 12)
                } else {
                    HStack(spacing: 0) {
                        MonoLabel(label).frame(width: PP.Size.labelSlot, alignment: .leading)
                        content.frame(maxWidth: .infinity, alignment: .leading)
                        trailing.padding(.leading, 8)
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
            if showsDivider { PPDivider() }
        }
    }
}

extension LabeledRow where Trailing == EmptyView {
    init(_ label: String, showsDivider: Bool = true, @ViewBuilder content: () -> Content) {
        self.init(label, showsDivider: showsDivider, content: content, trailing: { EmptyView() })
    }
}

#Preview {
    PPCard {
        LabeledRow("For") { Text("Lunch at Shwe Li").ppText(.body) }
        LabeledRow("When", showsDivider: false) {
            Text("Today, 3 Dec").ppText(.body)
        } trailing: {
            Image(systemName: "calendar").foregroundStyle(PP.Color.muted)
        }
    }
    .padding(16)
    .background(PP.Color.paper)
}
