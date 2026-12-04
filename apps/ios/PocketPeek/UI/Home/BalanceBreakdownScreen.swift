import SwiftUI
import PocketPeekCore

/// 08 Balance breakdown for a `yyyy-MM` month (`store.ledgerBalance(in:)`). Pushed.
struct BalanceBreakdownScreen: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let month: String
    @State private var revision = 0
    @State private var cache = HomeCache<Key, MonthSummary>()
    @State private var showsAllCategories = false
    @State private var retrying = false

    private struct Key: Equatable {
        let month: String
        let revision: Int
        let today: String
    }

    private static let collapsedCount = 6

    var body: some View {
        let summary = cache.value(for: Key(month: month, revision: revision, today: Finance.date())) {
            store.monthSummary(for: month, recentLimit: 0)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel(store.monthTitle(month))
                    Text(summary.carryConfirmed ? store.text("How we get to what’s left", "လက်ကျန်ငွေ တွက်ပုံ")
                                                : store.text("Income minus spending", "ဝင်ငွေထဲမှ သုံးငွေ နုတ်ပြီး"))
                        .ppText(.sectionHeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, PP.Space.screenText)
                .padding(.vertical, PP.Space.l)

                ledger(summary).padding(.horizontal, PP.Space.screen)
                notes(summary)
                whereItWent(summary)
            }
            .ppScrollBottomPadding()
        }
        .refreshable { await store.sync() }
        .ppPushedNavBar(store.text("Balance", "လက်ကျန်ငွေ"))
        .onReceive(store.$snapshot) { _ in revision &+= 1 }
        .task(id: month + (store.isOffline ? "-offline" : "-online")) { await store.refreshLedgerCarry(for: month) }
    }

    // MARK: The sum

    private func ledger(_ summary: MonthSummary) -> some View {
        let previous = store.monthTitle(HomeMath.month(month, adding: -1), includeYear: false)
        return PPCard {
            HomeValueRow {
                Text(store.text("Carried over from \(previous)", "\(previous)မှ သယ်လာတဲ့ လက်ကျန်ငွေ")).ppText(.body)
            } value: {
                if let carry = summary.carry {
                    MoneyText(store.money(carry))
                } else {
                    // Unknown is not zero: say so instead of showing a figure.
                    Text(store.text("Not confirmed yet", "အတည်မပြုရသေးပါ")).ppText(.secondary)
                }
            }
            HomeValueRow {
                Text(store.text("Income", "ဝင်ငွေ")).ppText(.body)
            } value: {
                MoneyText(store.money(summary.income), role: summary.income > 0 ? .income : .ink)
            }
            HomeValueRow(showsDivider: false) {
                Text(store.text("Spent", "သုံးငွေ")).ppText(.body)
            } value: {
                MoneyText(store.money(-summary.spent))
            }
            Rectangle().fill(PP.Color.ink).frame(height: 1.5).accessibilityHidden(true)
            HomeValueRow(minHeight: 68, showsDivider: false) {
                Text(totalLabel(summary)).ppText(.bodyStrong)
            } value: {
                TotalMoney(formatted: store.money(summary.left), over: summary.overspent)
            }
        }
    }

    private func totalLabel(_ summary: MonthSummary) -> String {
        if !summary.carryConfirmed { return store.text("Net activity", "အသားတင်ငွေ") }
        // An overspent month keeps the label and shows the honest negative figure in Clay.
        return store.text("Left", "လက်ကျန်ငွေ")
    }

    @ViewBuilder private func notes(_ summary: MonthSummary) -> some View {
        VStack(alignment: .leading, spacing: PP.Space.xs) {
            if !summary.carryConfirmed {
                Text(store.text("Carried over is not confirmed yet. Showing income minus spending.",
                                "သယ်လာငွေကို အတည်မပြုရသေးပါ။ ဝင်ငွေထဲမှ သုံးငွေနုတ်ထားသော ပမာဏကို ပြထားပါသည်။"))
                    .ppText(.secondary).fixedSize(horizontal: false, vertical: true)
                if !store.isOffline {
                    TextButton(store.text("Retry carryover lookup", "သယ်လာငွေကို ပြန်ယူမည်"), style: .secondaryMedium) {
                        guard !retrying else { return }
                        retrying = true
                        Task { await store.refreshLedgerCarry(for: month); retrying = false }
                    }
                    .disabled(retrying)
                }
            } else if summary.overspent {
                Text(store.text("Spending is above your balance", "အသုံးစရိတ်သည် လက်ကျန်ထက် များနေသည်"))
                    .ppText(.secondary, color: PP.Color.clay).fixedSize(horizontal: false, vertical: true)
            }
            if let plan = summary.plan {
                let newMoney = store.money(Finance.roundedKyat(plan.newMoney) ?? 0)
                let carried = store.money(Finance.roundedKyat(plan.carriedOver) ?? 0)
                Text(store.text("This month’s plan: \(newMoney) new money and \(carried) carried over.",
                                "ဒီလ အစီအစဉ်: အသစ်ဝင်ငွေ \(newMoney) နှင့် သယ်လာတဲ့ လက်ကျန်ငွေ \(carried)။"))
                    .ppText(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.m)
    }

    // MARK: Where it went

    @ViewBuilder private func whereItWent(_ summary: MonthSummary) -> some View {
        let spent = store.money(summary.spent)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: PP.Space.m) {
                Text(store.text("Where it went", "ဘယ်မှာ သုံးခဲ့လဲ")).ppText(.sectionHeading).fixedSize()
                Spacer(minLength: 0)
                Text(store.text("\(spent) spent", "\(spent) သုံးပြီး")).ppText(.secondary).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(store.text("Where it went", "ဘယ်မှာ သုံးခဲ့လဲ")).ppText(.sectionHeading)
                Text(store.text("\(spent) spent", "\(spent) သုံးပြီး")).ppText(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, 28)
        .padding(.bottom, PP.Space.m)

        if summary.categories.isEmpty {
            PPCard(verticalPadding: PP.Space.l) {
                Text(store.text("No expenses in this month.", "ဒီလတွင် အသုံးစရိတ် မရှိပါ။")).ppText(.secondary)
            }
            .padding(.horizontal, PP.Space.screen)
        } else {
            let largest = max(1, summary.categories.first?.amount ?? 1)
            let shown = showsAllCategories ? summary.categories[...] : summary.categories.prefix(Self.collapsedCount)
            let expandable = summary.categories.count > Self.collapsedCount
            LazyVStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.name) { index, item in
                    categoryRow(item.name, amount: item.amount, share: Double(item.amount) / Double(largest),
                                showsDivider: index < shown.count - 1 || expandable)
                        .homeCardSlice(.at(index, of: shown.count + (expandable ? 1 : 0)))
                }
                if expandable {
                    TextButton(showsAllCategories ? store.text("Show less", "လျှော့ပြရန်") : store.text("All categories", "အမျိုးအစားအားလုံး")) {
                        showsAllCategories.toggle()
                    }
                    .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
                    .homeCardSlice(.bottom)
                }
            }
            .padding(.horizontal, PP.Space.screen)
        }
    }

    /// Name and amount on one line, the share bar beneath: real category names and amounts are too long for
    /// the fixed three-column row.
    private func categoryRow(_ name: String, amount: Int64, share: Double, showsDivider: Bool) -> some View {
        let title = store.categoryTitle(name)
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                if typeSize.isAccessibilitySize {
                    Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil).lineLimit(3)
                    MoneyText(store.money(amount))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: PP.Space.m) {
                        Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil).lineLimit(1)
                            .frame(minWidth: 84, maxWidth: .infinity, alignment: .leading)
                        MoneyText(store.money(amount)).layoutPriority(1)
                    }
                }
                ProgressBar(value: share, over: false).accessibilityHidden(true)
            }
            .padding(.vertical, PP.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsDivider { PPDivider() }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The 24pt total of the breakdown. One line; shrinks for very large amounts.
private struct TotalMoney: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    let formatted: String
    let over: Bool

    var body: some View {
        let parts = MoneyText.split(formatted)
        let burmese = parts.number.hasMyanmarScript
        let number = Text(parts.number)
            .font(PP.Font.font(.sectionHeading, burmese: burmese, typeSize: typeSize))
            .tracking(burmese ? 0 : PP.TextStyle.sectionHeading.tracking)
            .foregroundStyle(over ? PP.Color.clay : PP.Color.ink)
        let unit = Text(parts.unit.isEmpty ? "" : "\u{00A0}" + parts.unit)
            .font(PP.Font.font(.inlineMoney, typeSize: typeSize))
            .foregroundStyle(PP.Color.muted)
        Text("\(number)\(unit)")
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .accessibilityLabel(parts.number + " " + (locale.isBurmese ? "ကျပ်" : "kyat"))
    }
}
