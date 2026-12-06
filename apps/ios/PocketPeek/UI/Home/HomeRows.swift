import SwiftUI
import PocketPeekCore

/// Where a row sits in a card that is drawn row by row (so long lists stay lazy).
enum CardPosition {
    case single, top, middle, bottom

    static func at(_ index: Int, of count: Int) -> CardPosition {
        if count <= 1 { return .single }
        if index == 0 { return .top }
        return index == count - 1 ? .bottom : .middle
    }

    var isLast: Bool { self == .single || self == .bottom }
}

/// The 1pt Line border of one slice of a card: the sides, plus the rounded top or bottom where the card ends.
private struct CardSliceBorder: Shape {
    let position: CardPosition
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: 0.5, dy: 0)
        var path = Path()
        switch position {
        case .single:
            path.addRoundedRect(in: rect.insetBy(dx: 0.5, dy: 0.5), cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        case .top:
            path.move(to: CGPoint(x: box.minX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.minY + 0.5 + radius))
            path.addArc(tangent1End: CGPoint(x: box.minX, y: box.minY + 0.5), tangent2End: CGPoint(x: box.minX + radius, y: box.minY + 0.5), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX - radius, y: box.minY + 0.5))
            path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.minY + 0.5), tangent2End: CGPoint(x: box.maxX, y: box.minY + 0.5 + radius), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        case .middle:
            path.move(to: CGPoint(x: box.minX, y: box.minY)); path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            path.move(to: CGPoint(x: box.maxX, y: box.minY)); path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        case .bottom:
            path.move(to: CGPoint(x: box.minX, y: box.minY))
            path.addLine(to: CGPoint(x: box.minX, y: box.maxY - 0.5 - radius))
            path.addArc(tangent1End: CGPoint(x: box.minX, y: box.maxY - 0.5), tangent2End: CGPoint(x: box.minX + radius, y: box.maxY - 0.5), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX - radius, y: box.maxY - 0.5))
            path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.maxY - 0.5), tangent2End: CGPoint(x: box.maxX, y: box.maxY - 0.5 - radius), radius: radius)
            path.addLine(to: CGPoint(x: box.maxX, y: box.minY))
        }
        return path
    }
}

extension View {
    /// Draws this row as one slice of a `PPCard`-looking card. Stack the slices with no spacing.
    func homeCardSlice(_ position: CardPosition, radius: CGFloat = PP.Radius.card) -> some View {
        let top = position == .single || position == .top ? radius : 0
        let bottom = position.isLast ? radius : 0
        return padding(.horizontal, PP.Space.card)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PP.Color.card, in: UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                                                  bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous))
            .overlay { CardSliceBorder(position: position, radius: radius).stroke(PP.Color.line, lineWidth: 1) }
    }
}

/// An entry or a receipt as a ledger row. Wrap it in a `Button`; `open(_:router:)` is the tap.
struct ActivityRow: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let group: ActivityGroup
    /// "Today" or "3 Dec" after the category, for lists without day headers.
    var day: String?
    var showsDivider = true

    var body: some View {
        if let row = group.first {
            let receipt = group.receiptID != nil
            let income = receipt ? (group.expense == 0 && group.income > 0) : row.type == .income
            let amount = store.money(receipt ? (income ? group.income : group.expense) : row.amountKyat)
            let title = receipt ? store.receiptTitle(group) : store.entryTitle(row)
            let detail = subtitle(receipt ? store.receiptDetail(group) : store.categoryTitle(row.category))
            if amount.count > Self.wideAmount {
                // A figure this long would squeeze the title to a few letters: give it a line of its own.
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        tile(row, receipt: receipt, income: income)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            Text(detail).ppText(.secondary, burmese: detail.hasMyanmarScript ? true : nil)
                                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            // The figure stops growing at the first accessibility size, so all of it stays on the line.
                            MoneyText(amount, role: income ? .income : .ink).padding(.top, 2)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: PP.Size.entryRow, alignment: .leading)
                    if showsDivider { PPDivider() }
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            } else {
                EntryRow(title: title, subtitle: detail, amount: amount, role: income ? .income : .ink,
                         showsDivider: showsDivider) { tile(row, receipt: receipt, income: income) }
            }
        }
    }

    /// Amounts from 100 billion kyat up ("100,000,000,000 Ks") take their own line.
    private static let wideAmount = 17

    @ViewBuilder private func tile(_ row: TransactionDTO, receipt: Bool, income: Bool) -> some View {
        if receipt { CategoryIconTile(systemImage: CategoryIcon.receipt) }
        else { CategoryIconTile(category: row.category, income: income) }
    }

    /// The sync badge leads, so a long category can never push it out of the single line.
    private func subtitle(_ detail: String) -> String {
        ([store.syncBadge(group.state), detail, day].compactMap { $0 }).joined(separator: " · ")
    }

    /// Receipts open the receipt; a single entry opens the editor.
    @MainActor static func open(_ group: ActivityGroup, router: AppRouter) {
        if let receipt = group.receiptID { router.push(.receipt(id: receipt)) } else { router.edit(group.rows) }
    }
}

/// A label on the left and a value on the right that stack when they do not fit side by side.
struct HomeValueRow<Label: View, Value: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let minHeight: CGFloat
    private let showsDivider: Bool
    private let label: Label
    private let value: Value

    init(minHeight: CGFloat = PP.Size.labeledRow, showsDivider: Bool = true,
         @ViewBuilder label: () -> Label, @ViewBuilder value: () -> Value) {
        self.minHeight = minHeight
        self.showsDivider = showsDivider
        self.label = label()
        self.value = value()
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { label; value }.padding(.vertical, 10)
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        label.frame(maxWidth: .infinity, alignment: .leading)
                        value.layoutPriority(1)
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            if showsDivider { PPDivider() }
        }
        .accessibilityElement(children: .combine)
    }
}
