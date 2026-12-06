import SwiftUI
import PocketPeekCore

/// 15 Budgets. The Budgets tab's top-level screen: it shows `router.budgetsMonth`.
struct BudgetsScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var failedLookupMonth: String?

    private var month: String { router.budgetsMonth }
    private var plan: MonthPlan? { store.monthPlans.first { $0.month == month } }
    private var lookupMonth: String? { router.tab == .budgets && !store.budgetOffline ? month : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                titleRow
                VStack(alignment: .leading, spacing: PP.Space.cardGap) {
                    if let plan {
                        summaryCard(plan)
                        offlineNote
                        if month < Finance.month() { monthEndRow(plan) }
                        previousCheck
                        categoriesCard(plan)
                    } else {
                        if failedLookupMonth != month, store.canOfferPlanCreation(for: month) {
                            emptyPlan
                        } else {
                            unknownPlan
                        }
                        previousCheck
                        spendingSoFar
                    }
                }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.xs)
            }
            .ppScrollBottomPadding()
        }
        .task(id: lookupMonth) {
            if let lookupMonth { await checkPlan(lookupMonth, force: failedLookupMonth == lookupMonth) }
        }
        .refreshable {
            let selected = month
            await store.sync()
            await checkPlan(selected, force: true)
        }
        .safeAreaInset(edge: .top, spacing: 0) { monthBar }
        .ppScreenBackground()
    }

    // MARK: Header

    /// The pinned row: the month (opens Choose month) and the gear (pushes Settings).
    private var monthBar: some View {
        HStack(spacing: PP.Space.s) {
            Button { router.present(.chooseMonth(.budgets)) } label: {
                HStack(spacing: 6) {
                    MonoLabel(store.monthTitle(month))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PP.Color.muted)
                }
                .frame(minHeight: PP.Size.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.monthTitle(month))
            .accessibilityHint(store.text("Choose month", "လ ရွေးမည်"))
            .accessibilityIdentifier("budget.month")
            Spacer(minLength: PP.Space.s)
            IconCircleButton(.gear, label: store.text("Settings", "ဆက်တင်")) { router.push(.settings) }
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.s)
        .background(PP.Color.paper)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var titleRow: some View {
        let title = Text(store.text("Budgets", "ဘတ်ဂျက်")).ppText(.largeTitle)
            .accessibilityAddTraits(.isHeader)
        let edit = TextButton(store.text("Edit plan", "အစီအစဉ် ပြင်မည်")) {
            router.present(.planEditor(month: month, startingCategory: nil))
        }
        return Group {
            if plan == nil {
                title.frame(maxWidth: .infinity, alignment: .leading)
            } else if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { title; edit }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: PP.Space.m); edit.fixedSize() }
                    VStack(alignment: .leading, spacing: 0) { title; edit }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.xxs)
        .padding(.bottom, PP.Space.m)
    }

    // MARK: Plan

    private func summaryCard(_ plan: MonthPlan) -> some View {
        let total = store.budgetTotal(plan)
        let spent = store.budgetSpent(in: month)
        let left = total - spent
        let carried = Finance.roundedKyat(plan.carriedOver) ?? 0
        let spentText = store.money(spent) + store.text(" spent", " သုံးပြီး")
        let leftText = store.money(abs(left)) + store.text(left < 0 ? " over budget" : " left", left < 0 ? " ကျော်သုံးထား" : " ကျန်")
        return PPCard(verticalPadding: PP.Space.l) {
            VStack(alignment: .leading, spacing: PP.Space.m) {
                VStack(alignment: .leading, spacing: PP.Space.xxs) {
                    MonoLabel(store.budgetTitle(month))
                    MoneyText(store.money(total), variant: .large)
                        .accessibilityIdentifier("budget.total")
                }
                ProgressBar(spent: spent, limit: total).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        Text(spentText + " · ").ppText(.secondary).fixedSize()
                        Text(leftText).ppText(left < 0 ? .secondaryStrong : .secondary, color: left < 0 ? PP.Color.clay : PP.Color.muted)
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: PP.Space.xxs) {
                        Text(spentText).ppText(.secondary)
                        Text(leftText).ppText(left < 0 ? .secondaryStrong : .secondary, color: left < 0 ? PP.Color.clay : PP.Color.muted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("budget.balance")
                if carried > 0 {
                    Text(store.text("Carried over", "သယ်လာတဲ့ လက်ကျန်ငွေ") + ": " + store.money(carried)).ppText(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var offlineNote: some View {
        if store.budgetOffline {
            HStack(alignment: .firstTextBaseline, spacing: PP.Space.s) {
                Image(systemName: "wifi.slash").font(.system(size: 14, weight: .medium)).foregroundStyle(PP.Color.muted)
                    .accessibilityHidden(true)
                Text(store.text("Offline. Showing the limits and entries saved on this device.",
                                "အင်တာနက် မရှိပါ။ စက်ပေါ်ရှိ သတ်မှတ်ငွေနှင့် ငွေစာရင်းများကို ပြထားပါတယ်။"))
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, PP.Space.xs)
            .accessibilityElement(children: .combine)
        }
    }

    /// The month before the current one still waits for its month-end check.
    @ViewBuilder private var previousCheck: some View {
        if month == Finance.month(),
           let previous = store.monthPlans.first(where: { $0.month == BudgetMonth.before(month) && $0.endCheck == nil }) {
            monthEndRow(previous)
        }
    }

    private func monthEndRow(_ plan: MonthPlan) -> some View {
        let left = store.budgetTotal(plan) - store.budgetSpent(in: plan.month)
        let checked = plan.endCheck.flatMap { Finance.roundedKyat($0.onHand) }
        let title = checked == nil ? store.text("Check month-end balance", "လကုန် လက်ကျန် စစ်မည်")
                                   : store.text("Review month-end check", "လကုန်စာရင်း ပြန်စစ်မည်")
        let detail = store.monthTitle(plan.month) + " · " + (checked.map { store.money($0) + store.text(" checked", " စစ်ပြီး") }
            ?? (store.money(abs(left)) + store.text(left < 0 ? " over budget" : " left", left < 0 ? " ကျော်သုံးထား" : " ကျန်")))
        return Button { router.present(.monthEndCheck(month: plan.month)) } label: {
            HStack(spacing: PP.Space.m) {
                Image(systemName: checked == nil ? "checklist" : "checkmark.circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PP.Color.forest)
                    .frame(width: PP.Size.iconTile, height: PP.Size.iconTile)
                    .background(PP.Color.mintSoft, in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: PP.Space.xxs) {
                    Text(title).ppText(.bodyStrong, color: PP.Color.forest)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail).ppText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                BudgetChevron()
            }
            .padding(.horizontal, PP.Space.card)
            .padding(.vertical, PP.Space.m)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .ppCardBackground()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.syncing)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("budget.endcheck.open")
    }

    private func categoriesCard(_ plan: MonthPlan) -> some View {
        let allocations = store.categoryAllocations(for: plan)
        return PPCard {
            LazyVStack(spacing: 0) {
                ForEach(Array(allocations.enumerated()), id: \.element.category) { index, allocation in
                    Button { router.push(.categoryEntries(month: month, category: allocation.category)) } label: {
                        BudgetCategoryRow(allocation: allocation, showsDivider: index < allocations.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: No plan

    @ViewBuilder private var unknownPlan: some View {
        if store.budgetOffline {
            BudgetNotice(.info, title: store.text("Go online to check this month’s budget.",
                                                  "ဒီလရဲ့ ဘတ်ဂျက်ကို စစ်ဖို့ အင်တာနက် ချိတ်ဆက်ပါ။"), systemImage: "wifi.slash")
        } else if failedLookupMonth == month {
            BudgetNotice(.error, title: store.text("Couldn’t check this month’s budget.", "ဒီလရဲ့ ဘတ်ဂျက်ကို စစ်လို့ မရပါ။"),
                         systemImage: "exclamationmark.triangle")
            TextButton(store.text("Try again", "ထပ်စမ်းမည်")) {
                let selected = month
                Task { await checkPlan(selected, force: true) }
            }
        } else {
            HStack(spacing: PP.Space.m) {
                ProgressView().tint(PP.Color.forest)
                Text(store.text("Checking this month’s budget…", "ဒီလရဲ့ ဘတ်ဂျက်ကို စစ်နေပါတယ်…")).ppText(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .accessibilityElement(children: .combine)
        }
    }

    private func checkPlan(_ selected: String, force: Bool = false) async {
        guard !store.isDemo, !store.budgetOffline, selected == month else { return }
        guard force || (plan == nil && !store.canOfferPlanCreation(for: selected)) else { return }
        do {
            try await store.refreshMonthPlan(for: selected)
            if !Task.isCancelled, selected == month { failedLookupMonth = nil }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, selected == month { failedLookupMonth = selected }
        }
    }

    private var emptyPlan: some View {
        PPCard(verticalPadding: PP.Space.xl) {
            VStack(alignment: .leading, spacing: PP.Space.m) {
                Image(systemName: "chart.pie")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(PP.Color.forest)
                    .frame(width: 60, height: 60)
                    .background(PP.Color.mintSoft, in: Circle())
                    .accessibilityHidden(true)
                Text(store.text("Set a monthly budget", "လစဉ် ဘတ်ဂျက် သတ်မှတ်ပါ")).ppText(.sectionHeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(store.text("Choose what you can spend this month, then set limits for the categories you track.",
                                "ဒီလအတွက် သုံးနိုင်တဲ့ငွေကို သတ်မှတ်ပြီး ကဏ္ဍအလိုက် အသုံးစရိတ်ခွဲထားပါ။"))
                    .ppText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(store.text("Create budget", "ဘတ်ဂျက် ဖန်တီးမည်")) {
                    router.present(.planEditor(month: month, startingCategory: nil))
                }
                .padding(.top, PP.Space.xs)
                .accessibilityIdentifier("budget.create")
            }
        }
    }

    @ViewBuilder private var spendingSoFar: some View {
        let prior = BudgetMonth.before(month)
        let spent = store.budgetSpent(in: month)
        let priorSpent = store.budgetSpent(in: prior)
        if spent > 0 || priorSpent > 0 {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                MonoLabel(store.text("Spending so far", "သုံးစွဲပြီးငွေ")).padding(.horizontal, PP.Space.xs)
                    .accessibilityAddTraits(.isHeader)
                PPCard {
                    BudgetFigureRow(title: store.budgetMonthName(month), amount: store.money(spent), showsDivider: priorSpent > 0)
                    if priorSpent > 0 {
                        BudgetFigureRow(title: store.budgetMonthName(prior), amount: store.money(priorSpent), showsDivider: false)
                    }
                }
            }
            .padding(.top, PP.Space.s)
        }
    }
}

/// One category of the plan: name, "spent of limit", what is left or over, and the bar.
struct BudgetCategoryRow: View {
    @EnvironmentObject private var store: AppStore
    let allocation: BudgetAllocation
    let showsDivider: Bool

    var body: some View {
        let title = store.budgetCategoryTitle(allocation.category)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                AdaptivePairRow {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).ppText(.body, burmese: title.hasMyanmarScript ? true : nil)
                            .lineLimit(2)
                            .truncationMode(.tail)
                        Text(store.budgetSpentText(allocation.spent, of: allocation.limit)).ppText(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                } trailing: {
                    BudgetLeftLabel(left: allocation.left)
                }
                ProgressBar(spent: allocation.spent, limit: allocation.limit).accessibilityHidden(true)
            }
            .padding(.vertical, PP.Space.m)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            if showsDivider { PPDivider() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A plain card row: a title and a money figure.
struct BudgetFigureRow: View {
    let title: String
    let amount: String
    var role: MoneyText.Role = .ink
    var strong = false
    var showsDivider = true

    var body: some View {
        VStack(spacing: 0) {
            AdaptivePairRow {
                Text(title)
                    .ppText(strong ? .bodyStrong : .body, color: role == .income ? PP.Color.forest : nil,
                            burmese: title.hasMyanmarScript ? true : nil)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                MoneyText(amount, role: role, plus: false)
            }
            .padding(.vertical, PP.Space.s)
            .frame(maxWidth: .infinity, minHeight: PP.Size.labeledRow, alignment: .leading)
            if showsDivider { PPDivider() }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    PPCard {
        BudgetFigureRow(title: "December", amount: "837,500 Ks")
        BudgetFigureRow(title: "November", amount: Finance.formatKyat(Finance.maxKyat), showsDivider: false)
    }
    .padding(16)
    .background(PP.Color.paper)
}
