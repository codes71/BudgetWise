import SwiftUI
import PocketPeekCore

/// A ledger row: icon tile, title over subtitle, money at the end. Long titles truncate; huge amounts shrink.
struct EntryRow<Icon: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let title: String
    private let subtitle: String?
    private let amount: String?
    private let role: MoneyText.Role
    private let showsDivider: Bool
    private let icon: Icon

    /// - Parameters:
    ///   - amount: the output of `store.money(_:)`; `nil` leaves the trailing slot empty.
    ///   - role: `.income` draws Forest with a leading "+", `.clay` marks over budget.
    ///   - showsDivider: pass `false` for the last row of a card.
    init(title: String, subtitle: String? = nil, amount: String? = nil, role: MoneyText.Role = .ink,
         showsDivider: Bool = true, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.subtitle = subtitle
        self.amount = amount
        self.role = role
        self.showsDivider = showsDivider
        self.icon = icon()
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Large text: the amount drops below the title, and the title may wrap.
                    HStack(alignment: .top, spacing: 12) {
                        icon
                        VStack(alignment: .leading, spacing: 2) {
                            titleText.lineLimit(3)
                            if let subtitle { subtitleText(subtitle).lineLimit(2) }
                            if let amount { MoneyText(amount, role: role) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 10)
                } else {
                    HStack(spacing: 12) {
                        icon
                        VStack(alignment: .leading, spacing: 0) {
                            titleText.lineLimit(1)
                            if let subtitle { subtitleText(subtitle).lineLimit(1) }
                        }
                        // The title keeps a readable minimum; the amount takes what it needs from the rest.
                        .frame(minWidth: 96, maxWidth: .infinity, alignment: .leading)
                        if let amount {
                            MoneyText(amount, role: role).layoutPriority(1)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.entryRow, alignment: .leading)
            if showsDivider { PPDivider() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleText: some View {
        Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil).truncationMode(.tail)
    }

    private func subtitleText(_ text: String) -> some View {
        Text(text).ppText(.secondary, burmese: text.hasMyanmarScript ? true : nil).truncationMode(.tail)
    }
}

extension EntryRow where Icon == CategoryIconTile {
    /// The common case: the icon comes from the category name.
    init(category: String, income: Bool = false, title: String, subtitle: String? = nil, amount: String? = nil,
         role: MoneyText.Role? = nil, showsDivider: Bool = true) {
        self.init(title: title, subtitle: subtitle, amount: amount, role: role ?? (income ? .income : .ink),
                  showsDivider: showsDivider) { CategoryIconTile(category: category, income: income) }
    }
}

#Preview {
    PPCard {
        EntryRow(category: "Food", title: "Lunch at Shwe Li", subtitle: "Food · Today", amount: "3,500 Ks")
        EntryRow(title: "City Mart receipt", subtitle: "5 items · Today", amount: "24,800 Ks") {
            CategoryIconTile(systemImage: CategoryIcon.receipt)
        }
        EntryRow(category: "Other", title: String(repeating: "မိသားစုအတွက် အိမ်သုံးပစ္စည်းများ ", count: 4),
                 subtitle: "Other · Today", amount: Finance.formatKyat(Finance.maxKyat))
        EntryRow(category: "Income", income: true, title: "Salary", subtitle: "Income · 1 Dec",
                 amount: "1,250,000 Ks", showsDivider: false)
    }
    .padding(16)
    .background(PP.Color.paper)
}
