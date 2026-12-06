import SwiftUI

/// A 36pt choice pill: Mint with Forest text when selected, a Line border otherwise. The tap area is 44pt.
struct Chip: View {
    private let title: String
    private let systemImage: String?
    private let isSelected: Bool
    private let action: () -> Void

    init(_ title: String, systemImage: String? = nil, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? PP.Color.forest : PP.Color.ink)
                }
                Text(title)
                    .ppText(isSelected ? .secondaryStrong : .secondary,
                            color: isSelected ? PP.Color.forest : PP.Color.ink,
                            burmese: title.hasMyanmarScript ? true : nil)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: PP.Size.chip)
            .background(isSelected ? PP.Color.mint : .clear, in: Capsule())
            .overlay { if !isSelected { Capsule().strokeBorder(PP.Color.line, lineWidth: 1) } }
            // 36pt drawn, 44pt tappable.
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Lays chips out left to right and wraps to a new line when a row is full. A chip wider than the row is squeezed.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(width: width, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: width.isFinite ? width : used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y + (row.height - item.size.height) / 2),
                    proposal: ProposedViewSize(item.size))
            }
        }
    }

    private struct Row {
        var y: CGFloat
        var height: CGFloat = 0
        var width: CGFloat = 0
        var items: [(index: Int, x: CGFloat, size: CGSize)] = []
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row(y: 0)
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > width { size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            let x = row.items.isEmpty ? 0 : row.width + spacing
            if !row.items.isEmpty, x + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + lineSpacing)
                row.items.append((index, 0, size)); row.width = size.width
            } else {
                row.items.append((index, x, size)); row.width = x + size.width
            }
            row.height = max(row.height, size.height)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

#Preview {
    let names = ["Food", "Transport", "Bills", "Fun", "Health", "Home", "မိသားစုအတွက်လစဉ်အသုံးစရိတ်နှင့်အိမ်သုံးပစ္စည်းဝယ်ယူမှုများ"]
    return ChipFlow {
        ForEach(names, id: \.self) { Chip($0, isSelected: $0 == "Food") {} }
    }
    .padding(16)
    .background(PP.Color.card)
}
