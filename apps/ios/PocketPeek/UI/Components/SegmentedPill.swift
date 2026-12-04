import SwiftUI

/// A pill switch between a few options (Expense / Income; By category / Each item / As one).
struct SegmentedPill<Option: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    @Binding private var selection: Option
    private let options: [(value: Option, title: String)]

    /// - Parameter options: each value with its visible title, in display order.
    init(selection: Binding<Option>, options: [(value: Option, title: String)]) {
        _selection = selection
        self.options = options
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .ppText(selected ? .secondaryStrong : .secondaryMedium, color: selected ? .white : PP.Color.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: PP.Size.chip)
                        .background {
                            if selected {
                                Capsule().fill(PP.Color.forest).matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(PP.Color.paperDeep, in: Capsule())
    }
}

#Preview {
    struct Demo: View {
        @State private var type = "expense"
        @State private var grouping = 0
        var body: some View {
            VStack(spacing: 16) {
                SegmentedPill(selection: $type, options: [("expense", "Expense"), ("income", "Income")])
                    .frame(width: 232)
                SegmentedPill(selection: $grouping, options: [(0, "By category"), (1, "Each item"), (2, "As one")])
            }
            .padding(16)
            .background(PP.Color.paper)
        }
    }
    return Demo()
}
