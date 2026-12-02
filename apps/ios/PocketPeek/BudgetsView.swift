import SwiftUI
import PocketPeekCore

private enum BudgetCategory: Hashable {
    case named(String)
    case everythingElse

    @MainActor func title(in store: AppStore) -> String {
        switch self {
        case .named(let category): return store.categoryTitle(category)
        case .everythingElse: return store.text("Everything else", "အခြားအသုံးစရိတ်များ")
        }
    }
}

private struct BudgetAllocation: Identifiable {
    let id: BudgetCategory
    let limit: Int64
    let spent: Int64
    var left: Int64 { limit - spent }
}

private struct BudgetMonthRoute: Identifiable {
    let month: String
    var category: String?
    var id: String { month }
}

struct BudgetsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedMonth = Finance.month()
    @State private var planSheet: BudgetMonthRoute?
    @State private var checkSheet: BudgetMonthRoute?
    @State private var selectedCategory: BudgetCategory?
    @State private var compactDetail: BudgetCategory?
    @State private var choosingMonth = false
    var openSettings: (() -> Void)? = nil

    private var plan: MonthPlan? { store.monthPlans.first { $0.month == selectedMonth } }
    private var months: [String] { Array(Set(store.monthPlans.map(\.month) + [selectedMonth, Finance.month(), budgetMonthBefore(Finance.month())])).sorted(by: >) }

    var body: some View {
        GeometryReader { geo in
            let wide = sizeClass == .regular && geo.size.width >= 790 && !typeSize.isAccessibilitySize
            let expenses = store.transactions.filter { $0.type == .expense && $0.date.hasPrefix(selectedMonth) }
            let allocations = allocations(for: plan, expenses: expenses)
            let selected = allocations.first { $0.id == selectedCategory } ?? allocations.first
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(wide: wide)
                        if let plan {
                            BudgetBalancePanel(title: store.budgetTitle(selectedMonth), limit: Finance.roundedKyat(plan.total) ?? 0,
                                               spent: store.amount(expenses, type: .expense), chooseMonth: { choosingMonth = true })
                            offlineNotice
                            if selectedMonth < Finance.month() { reviewMonth(plan) }
                            previousCheck
                            sectionHeading(store.text("Category limits", "ကဏ္ဍအလိုက် သတ်မှတ်ငွေ")) {
                                Button(store.text("Edit plan", "အစီအစဉ် ပြင်မည်")) { planSheet = BudgetMonthRoute(month: selectedMonth) }
                            }
                            VStack(spacing: 0) {
                                ForEach(allocations) { entry in
                                    Button {
                                        selectedCategory = entry.id
                                        if !wide { compactDetail = entry.id }
                                    } label: {
                                        BudgetCategoryRow(entry: entry, selected: wide && entry.id == selected?.id)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else {
                            monthButton
                            offlineNotice
                            emptyPlan(spent: store.amount(expenses, type: .expense))
                            previousCheck
                        }
                    }
                    .padding(.horizontal, wide ? 28 : 20).padding(.top, 8).padding(.bottom, 24)
                    .frame(maxWidth: 660).frame(maxWidth: .infinity)
                }
                .refreshable { await store.sync() }
                .frame(width: wide ? min(480, geo.size.width * 0.40) : nil)
                if wide {
                    Divider()
                    if let selected {
                        BudgetCategoryEntries(month: selectedMonth, entry: selected, expenses: expenses,
                                              selectedNames: Set(plan?.shares.map(\.category) ?? []), embedded: true, edit: editLimit)
                    } else {
                        ContentUnavailableView(store.text("No category limits yet", "ကဏ္ဍအတွက် သတ်မှတ်ငွေ မရှိသေးပါ"),
                                               systemImage: "chart.bar").frame(maxWidth: .infinity)
                    }
                }
            }
            .onChange(of: wide) { wasWide, isWide in
                if isWide, let compactDetail { selectedCategory = compactDetail; self.compactDetail = nil }
                else if wasWide, selectedCategory != nil { compactDetail = selected?.id }
            }
        }
        .foregroundStyle(PeekTheme.ink)
        .background(PeekTheme.ground)
        .navigationTitle(store.text("Budgets", "ဘတ်ဂျက်"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $compactDetail) { key in
            let expenses = store.transactions.filter { $0.type == .expense && $0.date.hasPrefix(selectedMonth) }
            if let entry = allocations(for: plan, expenses: expenses).first(where: { $0.id == key }) {
                BudgetCategoryEntries(month: selectedMonth, entry: entry, expenses: expenses,
                                      selectedNames: Set(plan?.shares.map(\.category) ?? []), embedded: false, edit: editLimit)
            } else {
                ContentUnavailableView(store.text("Category unavailable", "ကဏ္ဍ မရရှိနိုင်ပါ"), systemImage: "tray")
            }
        }
        .sheet(isPresented: $choosingMonth) {
            NavigationStack {
                List(months, id: \.self) { month in
                    Button {
                        selectedMonth = month
                        choosingMonth = false
                    } label: {
                        HStack {
                            Text(store.monthTitle(month)); Spacer()
                            if selectedMonth == month { Image(systemName: "checkmark").foregroundStyle(PeekTheme.accent) }
                        }.frame(minHeight: 42).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selectedMonth == month ? .isSelected : [])
                }
                .listStyle(.plain).navigationTitle(store.text("Choose month", "လ ရွေးမည်"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(store.text("Cancel", "မလုပ်တော့ပါ")) { choosingMonth = false } } }
            }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(item: $planSheet) { route in BudgetPlanEditor(month: route.month, startingCategory: route.category).presentationDragIndicator(.visible) }
        .sheet(item: $checkSheet) { route in BudgetEndCheck(month: route.month).presentationDragIndicator(.visible) }
        .task { consumeReminderMonth() }
        .onChange(of: store.reminderMonth) { _, _ in consumeReminderMonth() }
        .onChange(of: selectedMonth) { _, _ in selectedCategory = nil; compactDetail = nil }
        .onChange(of: store.session?.user.id) { _, _ in planSheet = nil; checkSheet = nil; choosingMonth = false; selectedCategory = nil; compactDetail = nil }
    }

    private func header(wide: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(store.text("Budgets", "ဘတ်ဂျက်")).font(store.journalFont(.largeTitle, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            if !wide {
                HStack(spacing: 8) {
                    Button {
                        if store.requiresSignIn || store.failedCount > 0 { openSettings?() }
                        else { Task { await store.sync() } }
                    } label: {
                        if store.syncing { ProgressView() }
                        else {
                            Text(store.isOffline ? store.text("Offline", "အင်တာနက် မရှိပါ") :
                                    store.requiresSignIn ? store.text("Sign in", "အကောင့်ဝင်ရန်") :
                                    store.failedCount > 0 ? store.text("Sync issue", "ချိတ်ဆက်မှု ပြဿနာ") :
                                    store.pendingCount > 0 ? store.text("Pending", "ချိတ်ဆက်ရန် ကျန်") :
                                    store.isDemo ? store.text("Demo", "နမူနာ") : store.text("Synced", "ချိတ်ဆက်ပြီး"))
                                .font(.caption.weight(.semibold)).foregroundStyle(PeekTheme.muted)
                        }
                    }.frame(minHeight: 44).disabled(store.syncing)
                    if let openSettings {
                        Button(action: openSettings) {
                            Image(systemName: "slider.horizontal.3").frame(width: 40, height: 40)
                                .background(PeekTheme.raised, in: Circle()).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(store.text("Settings", "ဆက်တင်"))
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var monthButton: some View {
        Button { choosingMonth = true } label: {
            Label(store.monthTitle(selectedMonth), systemImage: "calendar")
        }.accessibilityIdentifier("budget.month")
    }

    @ViewBuilder private var offlineNotice: some View {
        if store.isOffline {
            NoticeView(message: store.text("Offline. Showing the limits and entries saved on this device.",
                                           "အင်တာနက် မရှိပါ။ စက်ပေါ်ရှိ သတ်မှတ်ငွေနှင့် ငွေစာရင်းများကို ပြထားပါတယ်။"))
        }
    }

    @ViewBuilder private func emptyPlan(spent: Int64) -> some View {
        let prior = budgetMonthBefore(selectedMonth)
        let priorSpent = store.amount(store.transactions.filter { $0.date.hasPrefix(prior) }, type: .expense)
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "wallet.bifold").font(.title2).foregroundStyle(PeekTheme.accent)
                .frame(width: 56, height: 56).background(PeekTheme.raised, in: Circle()).accessibilityHidden(true)
            Text(store.text("Set a monthly budget", "လစဉ် ဘတ်ဂျက် သတ်မှတ်ပါ"))
                .font(store.journalFont(.title, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(store.text("Choose what you can spend this month, then set limits for the categories you track.",
                            "ဒီလအတွက် သုံးနိုင်တဲ့ငွေကို သတ်မှတ်ပြီး ကဏ္ဍအလိုက် အသုံးစရိတ်ခွဲထားပါ။"))
                .foregroundStyle(PeekTheme.muted)
            Button(store.text("Create budget", "ဘတ်ဂျက် ဖန်တီးမည်")) { planSheet = BudgetMonthRoute(month: selectedMonth) }
                .buttonStyle(PeekButtonStyle())
        }
        if spent > 0 || priorSpent > 0 {
            Text(store.text("Spending so far", "သုံးစွဲပြီးငွေ")).font(.title3.bold())
            LabeledContent(store.budgetMonthName(selectedMonth), value: store.money(spent))
            if priorSpent > 0 { LabeledContent(store.budgetMonthName(prior), value: store.money(priorSpent)) }
        }
    }

    private func editLimit(_ key: BudgetCategory) {
        if case let .named(category) = key { planSheet = BudgetMonthRoute(month: selectedMonth, category: category) }
        else { planSheet = BudgetMonthRoute(month: selectedMonth) }
    }

    @ViewBuilder private var previousCheck: some View {
        if selectedMonth == Finance.month(), let previous = store.monthPlans.first(where: { $0.month == budgetMonthBefore(selectedMonth) && $0.endCheck == nil }) {
            reviewMonth(previous)
        }
    }

    private func sectionHeading<Content: View>(_ title: String, @ViewBuilder trailing: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).font(store.journalFont(.title2, weight: .bold)); Spacer(); trailing().fixedSize().foregroundStyle(PeekTheme.accent) }
            VStack(alignment: .leading, spacing: 6) { Text(title).font(.title2.bold()); trailing().foregroundStyle(PeekTheme.accent) }
        }.font(.subheadline.weight(.semibold))
    }

    private func reviewMonth(_ plan: MonthPlan) -> some View {
        let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(plan.month) }, type: .expense)
        let left = (Finance.roundedKyat(plan.total) ?? 0) - spent
        let checked = plan.endCheck.flatMap { Finance.roundedKyat($0.onHand) }
        return Button { checkSheet = BudgetMonthRoute(month: plan.month) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(checked == nil ? store.text("Check month-end balance", "လကုန် လက်ကျန် စစ်မည်") : store.text("Review month-end check", "လကုန်စာရင်း ပြန်စစ်မည်"))
                        .font(.headline).foregroundStyle(PeekTheme.accent)
                    Text(store.monthTitle(plan.month) + " · " + (checked.map { store.money($0) + store.text(" checked", " စစ်ပြီး") } ??
                        (store.money(abs(left)) + store.text(left < 0 ? " over budget" : " left", left < 0 ? " ကျော်သုံးထား" : " ကျန်"))))
                        .font(.subheadline).foregroundStyle(PeekTheme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(PeekTheme.muted)
            }.padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(store.syncing)
    }

    private func consumeReminderMonth() {
        guard let month = store.reminderMonth, Finance.validMonth(month) else { return }
        selectedMonth = month; store.reminderMonth = nil
        if store.monthPlans.contains(where: { $0.month == month && $0.endCheck == nil }) { checkSheet = BudgetMonthRoute(month: month) }
    }

    private func allocations(for plan: MonthPlan?, expenses: [TransactionDTO]) -> [BudgetAllocation] {
        guard let plan else { return [] }
        let shared = Set(plan.shares.map(\.category))
        let byCategory = Dictionary(grouping: expenses, by: \.category).mapValues { store.amount($0, type: .expense) }
        var values = plan.shares.map { BudgetAllocation(id: .named($0.category), limit: Finance.roundedKyat($0.limit) ?? 0, spent: byCategory[$0.category, default: 0]) }
        let allocated = values.reduce(Int64(0)) { $0 + $1.limit }
        values.sort { a, b in a.left < 0 && b.left >= 0 || ((a.left < 0) == (b.left < 0) && a.spent > b.spent) }
        let remaining = max(0, (Finance.roundedKyat(plan.total) ?? 0) - allocated)
        let otherSpent = store.amount(expenses.filter { !shared.contains($0.category) }, type: .expense)
        if remaining > 0 || otherSpent > 0 { values.append(BudgetAllocation(id: .everythingElse, limit: remaining, spent: otherSpent)) }
        return values
    }
}

private struct BudgetCategoryRow: View {
    @EnvironmentObject private var store: AppStore
    let entry: BudgetAllocation
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            if case let .named(category) = entry.id { PeekCategoryBadge(category: category) }
            else {
                Image(systemName: "wallet.bifold").foregroundStyle(PeekTheme.accent)
                    .frame(width: 38, height: 38).background(PeekTheme.raised, in: Circle()).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text(entry.id.title(in: store)).font(.headline); Spacer(); Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true) }
                BudgetProgress(spent: entry.spent, limit: entry.limit)
                ViewThatFits(in: .horizontal) {
                    HStack { left.fixedSize(); Spacer(minLength: 5); amounts.fixedSize() }
                    VStack(alignment: .leading, spacing: 3) { left; amounts }
                }.font(.caption)
            }
        }
        .padding(.horizontal, selected ? 8 : 0).padding(.vertical, 9)
        .background(selected ? PeekTheme.wash : .clear, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottom) { if !selected { Divider() } }
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var left: some View {
        Text(store.money(abs(entry.left)) + store.text(entry.left < 0 ? " over" : " left", entry.left < 0 ? " ကျော်သုံးထား" : " ကျန်"))
            .foregroundStyle(entry.left < 0 ? PeekTheme.coralText : PeekTheme.muted)
    }
    private var amounts: some View { Text(store.budgetSpent(entry.spent, of: entry.limit)).foregroundStyle(PeekTheme.muted) }
}

private struct BudgetProgress: View {
    let spent: Int64
    let limit: Int64
    var body: some View {
        let value = limit > 0 ? min(1, Double(spent) / Double(limit)) : spent > 0 ? 1.0 : 0
        ProgressView(value: value).tint(spent > limit ? PeekTheme.coralText : PeekTheme.accent).accessibilityHidden(true)
    }
}

private struct BudgetBalancePanel: View {
    @EnvironmentObject private var store: AppStore
    let title: String
    let limit: Int64
    let spent: Int64
    var chooseMonth: (() -> Void)? = nil

    var body: some View {
        let left = limit - spent
        VStack(alignment: .leading, spacing: 10) {
            if let chooseMonth {
                Button(action: chooseMonth) {
                    HStack { Text(title); Spacer(); Image(systemName: "calendar") }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("budget.month")
            } else { Text(title) }
            (Text(store.budgetNumber(abs(left))).font(store.ledgerFont(size: 39, weight: .bold, relativeTo: .largeTitle))
              + Text(" " + store.text(left < 0 ? "Ks over" : "Ks left", left < 0 ? "ကျပ် ကျော်သုံး" : "ကျပ် ကျန်")).font(.headline))
                .foregroundStyle(left < 0 ? PeekTheme.coralText : PeekTheme.ink).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("budget.balance")
            BudgetProgress(spent: spent, limit: limit)
            Text(store.budgetSpent(spent, of: limit) + store.text(" spent", " သုံးပြီး"))
                .font(.subheadline).foregroundStyle(PeekTheme.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(PeekTheme.line) }
        .foregroundStyle(PeekTheme.muted)
    }
}

private struct BudgetCategoryEntries: View {
    @EnvironmentObject private var store: AppStore
    let month: String
    let entry: BudgetAllocation
    let expenses: [TransactionDTO]
    let selectedNames: Set<String>
    let embedded: Bool
    let edit: (BudgetCategory) -> Void

    var body: some View {
        let rows = expenses.filter { row in
            switch entry.id {
            case .named(let name): return name == row.category
            case .everythingElse: return !selectedNames.contains(row.category)
            }
        }
        let days = Dictionary(grouping: rows, by: \.date)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if embedded {
                    Text(entry.id.title(in: store)).font(store.journalFont(.largeTitle, weight: .bold)).accessibilityAddTraits(.isHeader)
                }
                BudgetBalancePanel(title: store.monthTitle(month), limit: entry.limit, spent: entry.spent)
                Button { edit(entry.id) } label: {
                    Label(store.text(entry.id == .everythingElse ? "Edit plan" : "Edit category limit",
                                     entry.id == .everythingElse ? "အစီအစဉ် ပြင်မည်" : "သတ်မှတ်ငွေ ပြင်မည်"), systemImage: "pencil")
                        .frame(minHeight: 44)
                }.font(.subheadline.weight(.semibold))
                if rows.isEmpty {
                    ContentUnavailableView(store.text("No spending yet", "သုံးငွေ မရှိသေးပါ"), systemImage: "tray")
                }
                ForEach(days.keys.sorted(by: >), id: \.self) { day in
                    Text(day).font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted).accessibilityAddTraits(.isHeader)
                    ForEach(days[day] ?? []) { row in
                        NavigationLink { TransactionEditor(transaction: row) } label: {
                            ViewThatFits(in: .horizontal) {
                                HStack { entryDescription(row); Spacer(); Text(store.money(row.amountKyat)).fixedSize() }
                                VStack(alignment: .leading) { entryDescription(row); Text(store.money(row.amountKyat)) }
                            }.font(.headline).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }.padding(embedded ? 28 : 20)
        }
        .frame(maxWidth: .infinity).background(PeekTheme.ground).foregroundStyle(PeekTheme.ink)
        .navigationTitle(embedded ? store.text("Budgets", "ဘတ်ဂျက်") : entry.id.title(in: store))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(embedded ? .hidden : .visible, for: .navigationBar)
        .refreshable { await store.sync() }
    }

    private func entryDescription(_ row: TransactionDTO) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.description)
            Text(store.categoryTitle(row.category)).font(.footnote).foregroundStyle(PeekTheme.muted)
        }
    }
}

private struct BudgetShareDraft: Identifiable {
    let id = UUID()
    var category: String
    var amount: String
}

private enum BudgetEditorPage: Hashable {
    case amounts, split, addCategory, editShare(UUID)
}

private struct BudgetPlanEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let month: String
    var startingCategory: String? = nil
    @State private var owner: String?
    @State private var newMoney = ""
    @State private var carry = ""
    @State private var useCarry = false
    @State private var shares: [BudgetShareDraft] = []
    @State private var loaded = false
    @State private var saving = false
    @State private var problem: String?

    private var previous: MonthPlan? { store.monthPlans.first { $0.month == budgetMonthBefore(month) } }
    private var previousCash: Int64? { previous?.endCheck.flatMap { Finance.roundedKyat($0.onHand) } }
    private var money: Int64? { Finance.parseKyat(newMoney, allowZero: true) }
    private var carried: Int64? { useCarry ? Finance.parseKyat(carry, allowZero: true) : 0 }
    private var inputs: [MonthShare]? {
        var result: [MonthShare] = []
        for share in shares {
            guard !share.category.isEmpty, let amount = Finance.parseKyat(share.amount) else { return nil }
            result.append(MonthShare(category: share.category, limit: amount))
        }
        return result
    }
    private var planInput: MonthPlanInput? {
        guard let money, let carried, let inputs else { return nil }
        let input = MonthPlanInput(newMoney: money, carriedOver: carried, shares: inputs)
        guard (try? Finance.validate(input)) != nil else { return nil }
        return input
    }
    private var availableCategories: [String] {
        Array(Set(store.categories.filter { $0 != "Income" } + shares.map(\.category))).sorted()
    }
    private var remaining: Int64? {
        guard let money, let carried, money <= Finance.maxKyat - carried else { return nil }
        var split: Int64 = 0
        for share in shares {
            guard let amount = Finance.parseKyat(share.amount), amount <= Finance.maxKyat - split else { return nil }
            split += amount
        }
        return money + carried - split
    }

    @State private var path: [BudgetEditorPage] = []
    @State private var editing: BudgetShareDraft?
    @State private var originalCategory: String?
    private var monthlyTotal: Int64? {
        guard let money, let carried, money <= Finance.maxKyat - carried else { return nil }
        return money + carried
    }

    var body: some View {
        NavigationStack(path: $path) {
            editorPage(title: store.text("Set monthly total", "လစဉ်ဘတ်ဂျက် သတ်မှတ်မည်"),
                       action: store.text("Next", "ရှေ့သို့"), enabled: (monthlyTotal ?? 0) > 0,
                       perform: { path.append(.split) }) { totalStep }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() }
                    }
                }
                .navigationDestination(for: BudgetEditorPage.self) { page in
                    switch page {
                    case .amounts: amountChoices
                    case .split:
                        editorPage(title: store.text("Category limits", "ကဏ္ဍအလိုက် သတ်မှတ်ငွေ"),
                                   action: problem == nil ? store.text("Save plan", "အစီအစဉ် သိမ်းမည်") : store.text("Try again", "ထပ်စမ်းမည်"),
                                   enabled: planInput != nil && !saving, perform: save, actionID: "budget.save") { splitStep }
                            .navigationBarBackButtonHidden(saving)
                    case .addCategory: categoryChoices
                    case .editShare:
                        if let draft = editing {
                            editorPage(title: store.categoryTitle(draft.category),
                                       action: store.text("Done", "ပြီးပါပြီ"), enabled: Finance.parseKyat(draft.amount) != nil,
                                       perform: acceptShare) { editShareStep(draft) }
                        }
                    }
                }
        }
        .interactiveDismissDisabled(saving)
        .onAppear { load() }
        .onChange(of: store.session?.user.id) { _, next in if loaded && next != owner { dismiss() } }
    }

    private func editorPage<Content: View>(title: String, action: String, enabled: Bool, perform: @escaping () -> Void,
                                           actionID: String = "budget.next", @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content() }
                .frame(maxWidth: 620, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .disabled(saving).scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(action: perform) {
                if saving { ProgressView().tint(.white).accessibilityLabel(store.text("Saving plan", "အစီအစဉ် သိမ်းနေသည်")) }
                else { Text(action) }
            }
            .buttonStyle(PeekButtonStyle()).disabled(!enabled)
            .accessibilityIdentifier(actionID)
            .frame(maxWidth: 620).padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: .infinity).background(PeekTheme.ground)
        }
        .background(PeekTheme.ground).foregroundStyle(PeekTheme.ink)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }

    private func stepHeader(_ step: String) -> some View {
        LabeledContent(store.monthTitle(month), value: step)
            .font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted)
    }

    @ViewBuilder private var totalStep: some View {
        stepHeader(store.text("1 of 2", "၁ / ၂"))
        largeField(store.text("New money", "အသစ်ဝင်ငွေ"), text: $newMoney)
        Button { path.append(.amounts) } label: {
            Label(store.text("Choose an amount", "ငွေပမာဏ ရွေးမည်"), systemImage: "list.bullet").frame(minHeight: 44)
        }
        if !newMoney.isEmpty && (money == nil || monthlyTotal == nil || monthlyTotal == 0) {
            BudgetWarning(text: store.text("Enter whole kyat. The monthly total must be greater than zero and within the supported range.",
                                           "ကျပ်ပြည့်ငွေ ဖြည့်ပါ။ လစဉ်ဘတ်ဂျက်သည် သုညထက်များပြီး ခွင့်ပြုငွေ အတွင်းရှိရပါမည်။"))
        }
        Text(store.text("Setting a budget does not create an income entry.", "ဘတ်ဂျက်သတ်မှတ်ခြင်းက ဝင်ငွေစာရင်း ထပ်မထည့်ပါ။"))
            .font(.subheadline).foregroundStyle(PeekTheme.muted)
        if previousCash != nil || useCarry || carriedAtStart {
            Toggle(store.text("Carry over last month’s balance", "ပြီးခဲ့တဲ့လ လက်ကျန်ငွေ ထည့်မည်"), isOn: $useCarry)
                .font(.headline).tint(PeekTheme.accent)
            if useCarry { amountField(store.text("Carried over", "သယ်လာတဲ့ လက်ကျန်ငွေ"), text: $carry) }
            if let previousCash {
                Text(store.text("Checked balance: ", "စစ်ပြီး လက်ကျန်ငွေ: ") + store.money(previousCash))
                    .font(.subheadline).foregroundStyle(PeekTheme.muted)
            }
            if let monthlyTotal {
                LabeledContent(store.budgetTitle(month), value: store.money(monthlyTotal)).font(.headline)
            }
        }
        let prior = budgetMonthBefore(month)
        let history = [prior, budgetMonthBefore(prior)].map { previous in
            (previous, store.amount(store.transactions.filter { $0.date.hasPrefix(previous) }, type: .expense))
        }.filter { $0.1 > 0 }
        if !history.isEmpty {
            Text(store.text("Recent spending", "ပြီးခဲ့သော လများ၏ အသုံးစရိတ်")).font(.title3.bold())
            ForEach(history, id: \.0) { item in
                LabeledContent(store.budgetMonthName(item.0), value: store.money(item.1))
                Divider()
            }
        }
    }

    private var carriedAtStart: Bool { store.monthPlans.first(where: { $0.month == month }).map { $0.carriedOver > 0 } ?? false }

    private var amountChoices: some View {
        List([Int64(10), 15, 20, 25], id: \.self) { lakh in
            let amount = lakh * 100_000
            Button {
                newMoney = store.budgetNumber(amount)
                path.removeLast()
            } label: { LabeledContent(shortAmount(amount), value: store.money(amount)).frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(PeekTheme.ground)
        .navigationTitle(store.text("Choose an amount", "ငွေပမာဏ ရွေးမည်"))
    }

    @ViewBuilder private var splitStep: some View {
        stepHeader(store.text("2 of 2", "၂ / ၂"))
        if let total = monthlyTotal, let remaining {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.text(remaining < 0 ? "Overallocated" : "Available to allocate",
                                remaining < 0 ? "ကျော်နေသည့် ခွဲငွေ" : "ခွဲဝေနိုင်သည့်ငွေ")).font(.subheadline)
                Text(store.money(abs(remaining))).font(store.ledgerFont(size: 39, weight: .bold, relativeTo: .largeTitle))
                    .foregroundStyle(remaining < 0 ? PeekTheme.coralText : PeekTheme.ink)
                BudgetProgress(spent: total - remaining, limit: total)
                Text(store.budgetSpent(total - remaining, of: total) + store.text(" allocated", " ခွဲထားပြီး"))
                    .font(.caption).foregroundStyle(PeekTheme.muted)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 19))
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(PeekTheme.line) }
        }
        VStack(spacing: 0) {
            ForEach(shares) { share in
                Button {
                    edit(share)
                } label: {
                    HStack {
                        Text(store.categoryTitle(share.category)).font(.headline)
                        Spacer()
                        Text(Finance.parseKyat(share.amount).map(store.money) ?? share.amount)
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(.vertical, 15).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
        }
        if !unusedCategories.isEmpty, shares.count < 50 {
            Button { path.append(.addCategory) } label: { Label(store.text("Add category", "ကဏ္ဍ ထပ်ထည့်မည်"), systemImage: "plus").frame(minHeight: 44) }
        }
        if let previous, !previous.shares.isEmpty {
            Button(store.text("Use last month’s split", "ပြီးခဲ့တဲ့လအတိုင်း ခွဲမည်")) {
                shares = previous.shares.map { BudgetShareDraft(category: $0.category, amount: store.budgetNumber(Finance.roundedKyat($0.limit) ?? 0)) }
            }.frame(minHeight: 44)
        }
        if let remaining, remaining >= 0 {
            Text(store.text("Unallocated money covers Everything else.", "မခွဲထားသောငွေကို အခြားအသုံးစရိတ်များအတွက် သုံးနိုင်ပါတယ်။"))
                .font(.subheadline).foregroundStyle(PeekTheme.muted)
        } else {
            BudgetWarning(text: store.text("Enter a positive whole-kyat limit for each category. The limits must fit your budget.",
                                           "ကဏ္ဍတိုင်းအတွက် သုညထက်များသော ကျပ်ပြည့်ငွေ ဖြည့်ပါ။ စုစုပေါင်းက ဘတ်ဂျက်ထက် မကျော်ရပါ။"))
        }
        if let problem { BudgetWarning(text: problem).accessibilityIdentifier("budget.error") }
    }

    private var unusedCategories: [String] { availableCategories.filter { name in !shares.contains { $0.category == name } } }

    private var categoryChoices: some View {
        List(unusedCategories, id: \.self) { name in
            Button {
                edit(BudgetShareDraft(category: name, amount: ""))
            } label: { HStack { Text(store.categoryTitle(name)); Spacer(); Image(systemName: "chevron.right") }.frame(minHeight: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }.listStyle(.plain).scrollContentBackground(.hidden).background(PeekTheme.ground)
            .navigationTitle(store.text("Add category", "ကဏ္ဍ ထပ်ထည့်မည်"))
    }

    private func edit(_ draft: BudgetShareDraft) {
        originalCategory = shares.first { $0.id == draft.id }?.category
        editing = draft
        path.append(.editShare(draft.id))
    }

    private func acceptShare() {
        guard let editing, Finance.parseKyat(editing.amount) != nil else { return }
        if let index = shares.firstIndex(where: { $0.id == editing.id }) { shares[index] = editing }
        else { shares.append(editing) }
        path = [.split]
    }

    @ViewBuilder private func editShareStep(_ draft: BudgetShareDraft) -> some View {
        stepHeader(store.text("Category limit", "ကဏ္ဍ သတ်မှတ်ငွေ"))
        let amount = Binding(get: { editing?.amount ?? "" }, set: { editing?.amount = $0 })
        largeField(store.text("Spending limit", "သတ်မှတ်ငွေ"), text: amount)
        if !draft.amount.isEmpty && Finance.parseKyat(draft.amount) == nil {
            BudgetWarning(text: store.text("Enter a whole-kyat amount greater than zero.", "သုညထက်များသော ကျပ်ပြည့်ငွေကို ဖြည့်ပါ။"))
        }
        if originalCategory != nil {
            Picker(store.text("Category", "ကဏ္ဍ"), selection: Binding(get: { draft.category }, set: { editing?.category = $0 })) {
                ForEach(Array(Set(unusedCategories + [draft.category] + [originalCategory].compactMap { $0 })).sorted(), id: \.self) {
                    Text(store.categoryTitle($0)).tag($0)
                }
            }.pickerStyle(.menu)
        }
        LabeledContent(store.budgetMonthName(budgetMonthBefore(month)), value: store.money(pastSpend(category: draft.category)))
        if let average = averageSpend(category: draft.category) {
            Button(store.text("Use recent average: ", "လတ်တလော ပျမ်းမျှငွေ သုံးမည်: ") + store.money(average)) { editing?.amount = store.budgetNumber(average) }
                .frame(minHeight: 44)
        }
        if originalCategory != nil {
            Button(store.text("Remove category", "ကဏ္ဍ ဖယ်ရှားမည်"), role: .destructive) {
                shares.removeAll { $0.id == draft.id }
                path = [.split]
            }.frame(minHeight: 44)
        }
    }

    private func largeField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                TextField("0", text: text).font(store.ledgerFont(size: 42, weight: .bold, relativeTo: .largeTitle))
                    .monospacedDigit().keyboardType(.numberPad).accessibilityLabel(label)
                Text(store.text("Ks", "ကျပ်")).font(.headline).foregroundStyle(PeekTheme.muted)
            }
            Rectangle().fill(PeekTheme.accent).frame(height: 2)
        }
    }

    private func shortAmount(_ kyat: Int64) -> String {
        guard kyat >= 100_000 else { return store.money(kyat) }
        let lakh = (Double(kyat) / 100_000).formatted(.number.precision(.fractionLength(0...2)).locale(store.displayLocale))
        return lakh + store.text(" lakh", " သိန်း")
    }

    private func amountField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 4)
            TextField("0", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(minWidth: 70)
                .accessibilityLabel(title)
            Text(store.text("Ks", "ကျပ်")).foregroundStyle(PeekTheme.muted)
        }
    }
    private func pastSpend(category: String) -> Int64 {
        store.amount(store.transactions.filter { $0.date.hasPrefix(budgetMonthBefore(month)) && $0.category == category }, type: .expense)
    }
    private func load() {
        guard !loaded else { return }; loaded = true; owner = store.session?.user.id
        if let plan = store.monthPlans.first(where: { $0.month == month }) {
            newMoney = store.budgetNumber(Finance.roundedKyat(plan.newMoney) ?? 0)
            carry = store.budgetNumber(Finance.roundedKyat(plan.carriedOver) ?? 0); useCarry = (Finance.roundedKyat(plan.carriedOver) ?? 0) > 0
            shares = plan.shares.map { BudgetShareDraft(category: $0.category, amount: store.budgetNumber(Finance.roundedKyat($0.limit) ?? 0)) }
        } else {
            if let previous { newMoney = store.budgetNumber(Finance.roundedKyat(previous.newMoney) ?? 0) }
            carry = String(previousCash ?? 0); useCarry = (previousCash ?? 0) > 0
            let startingSplit = previous?.shares ?? store.snapshot?.budgets ?? []
            shares = startingSplit.filter { $0.category != "Income" && $0.limit > 0 }
                .map { BudgetShareDraft(category: $0.category, amount: store.budgetNumber(Finance.roundedKyat($0.limit) ?? 0)) }
        }
        if let startingCategory, let draft = shares.first(where: { $0.category == startingCategory }) {
            path = [.split]
            edit(draft)
        }
    }
    private func averageSpend(category: String) -> Int64? {
        var prior = month
        var active: [String] = []
        for _ in 0..<3 {
            prior = budgetMonthBefore(prior)
            if store.transactions.contains(where: { $0.type == .expense && $0.date.hasPrefix(prior) }) { active.append(prior) }
        }
        guard active.count >= 2 else { return nil }
        let sum = store.amount(store.transactions.filter { row in row.category == category && active.contains { row.date.hasPrefix($0) } }, type: .expense)
        guard sum > 0 else { return nil }
        let mean = (sum + Int64(active.count / 2)) / Int64(active.count)
        return mean >= 1_000 ? (mean + 500) / 1_000 * 1_000 : mean
    }
    private func save() {
        guard !saving, let input = planInput, let owner, owner == store.session?.user.id else { return }
        saving = true; problem = nil
        Task {
            guard store.session?.user.id == owner else { return }
            do {
                try await store.savePlan(month: month, newMoney: input.newMoney, carriedOver: input.carriedOver, shares: input.shares)
                dismiss()
            } catch { problem = error.localizedDescription; saving = false }
        }
    }
}

private struct BudgetWarning: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle")
            .font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.coralText)
            .frame(maxWidth: .infinity, alignment: .leading).padding(13)
            .background(PeekTheme.chartCoral.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct BudgetEndCheck: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let month: String
    @State private var owner: String?
    @State private var checkedLedger = false
    @State private var loadedPreviousCheck = false
    @State private var loading = false
    @State private var saving = false
    @State private var sameCash = true
    @State private var onHand = ""
    @State private var recordMissing = true
    @State private var problem: String?
    private var plan: MonthPlan? { store.monthPlans.first { $0.month == month } }
    private var expected: Int64 {
        let total = plan.flatMap { Finance.roundedKyat($0.total) } ?? 0
        let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(month) }, type: .expense)
        return max(0, total - spent)
    }
    private var actual: Int64? { sameCash ? expected : Finance.parseKyat(onHand, allowZero: true) }
    private var gap: Int64 { max(0, expected - (actual ?? expected)) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(store.monthTitle(month)).font(.subheadline.weight(.semibold)).foregroundStyle(PeekTheme.muted)
                    if loading {
                        ProgressView(store.text("Refreshing entries…", "စာရင်းများ ပြန်ယူနေသည်…"))
                    } else if checkedLedger, let plan {
                        details(plan)
                    }
                    if let problem { BudgetWarning(text: problem) }
                }
                .frame(maxWidth: 620, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively).disabled(saving)
            .safeAreaInset(edge: .bottom) {
                if !loading {
                    Button {
                        if checkedLedger { save() }
                        else { Task { await refresh() } }
                    } label: {
                        if saving { ProgressView().tint(.white) }
                        else {
                            Text(checkedLedger ? store.text("Save check", "စစ်ပြီးလက်ကျန် သိမ်းမည်") :
                                    store.text("Refresh and try again", "ပြန်ယူပြီး ထပ်စမ်းမည်"))
                        }
                    }
                    .buttonStyle(PeekButtonStyle())
                    .disabled(saving || (checkedLedger && (plan == nil || actual == nil || month >= Finance.month())))
                    .accessibilityIdentifier(checkedLedger ? "budget.endcheck.save" : "budget.endcheck.refresh")
                    .frame(maxWidth: 620).padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: .infinity)
                    .background(PeekTheme.ground)
                }
            }
            .background(PeekTheme.ground).foregroundStyle(PeekTheme.ink)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(store.text("Month-end check", "လကုန်စာရင်း စစ်မည်"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.text("Cancel", "မလုပ်တော့ပါ")) { dismiss() }.disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .task { owner = store.session?.user.id; await refresh() }
            .onChange(of: store.session?.user.id) { _, next in if next != owner { dismiss() } }
        }
    }

    @ViewBuilder private func details(_ plan: MonthPlan) -> some View {
        let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(month) }, type: .expense)
        if sameCash {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.text("Expected cash on hand", "မျှော်မှန်းထားသော လက်ကျန်ငွေ")).font(.subheadline).foregroundStyle(PeekTheme.muted)
                Text(store.money(expected)).font(store.journalFont(.largeTitle, weight: .bold)).monospacedDigit()
                BudgetProgress(spent: spent, limit: Finance.roundedKyat(plan.total) ?? 0)
                Text(store.budgetSpent(spent, of: Finance.roundedKyat(plan.total) ?? 0) + store.text(" spent", " သုံးပြီး"))
                    .font(.caption).foregroundStyle(PeekTheme.muted)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(PeekTheme.surface, in: RoundedRectangle(cornerRadius: 19))
                .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(PeekTheme.line) }
        } else {
            LabeledContent(store.text("Expected balance", "မျှော်မှန်း လက်ကျန်ငွေ"), value: store.money(expected))
        }
        Text(store.text("How much did you have?", "လက်ထဲမှာ ဘယ်လောက်ရှိခဲ့သလဲ။")).font(.title3.bold())
        VStack(spacing: 0) {
            cashChoice(store.text("About ", "ခန့်မှန်း ") + store.money(expected), matches: true)
            cashChoice(store.text("A different amount", "မတူသော ငွေပမာဏ"), matches: false)
        }
        if !sameCash {
            VStack(alignment: .leading, spacing: 7) {
                Text(store.text("Actual cash on hand", "လက်ထဲရှိငွေ အမှန်")).font(.subheadline).foregroundStyle(PeekTheme.muted)
                HStack {
                    TextField("0", text: $onHand).keyboardType(.numberPad)
                        .font(store.journalFont(.largeTitle, weight: .bold)).monospacedDigit()
                        .accessibilityLabel(store.text("Actual balance, Ks", "လက်ရှိ လက်ကျန်ငွေ၊ ကျပ်"))
                    Text(store.text("Ks", "ကျပ်")).font(.headline)
                }
                Rectangle().fill(PeekTheme.accent).frame(height: 2)
            }
            if gap > 0 {
                BudgetWarning(text: store.money(gap) + store.text(" less than expected.", " မျှော်မှန်းငွေထက် လျော့နေပါသည်။"))
                Toggle(store.text("Record missing spending", "မမှတ်ရသေးသော သုံးငွေကို မှတ်မည်"), isOn: $recordMissing)
                    .font(.headline).tint(PeekTheme.accent)
                Text(recordMissing
                     ? store.text("Adds an Other expense on the last day of the month: ", "လရဲ့နောက်ဆုံးနေ့မှာ Other အသုံးစရိတ်အဖြစ် ထည့်မည့်ငွေ: ") + store.money(gap)
                     : store.text("Save the checked balance without adding an expense.", "အသုံးစရိတ် ထပ်မထည့်ဘဲ စစ်ပြီးသည့်လက်ကျန်ကို သိမ်းမည်။"))
                    .font(.subheadline).foregroundStyle(PeekTheme.muted)
            } else if let actual, actual > expected {
                Text(store.money(actual - expected) + store.text(" more than expected. This check will save your actual balance.",
                                                                 " မျှော်မှန်းငွေထက် ပိုနေပါသည်။ အမှန်တကယ်ရှိသည့် လက်ကျန်ကို သိမ်းမည်။"))
                    .foregroundStyle(PeekTheme.muted)
            } else if !onHand.isEmpty, actual == nil {
                BudgetWarning(text: store.text("Enter a whole-kyat balance of zero or more.", "သုည သို့မဟုတ် သုညထက်များသော ကျပ်ပြည့်ငွေ ဖြည့်ပါ။"))
            }
        }
        Text(store.text("Include cash, KPay and bank balances.", "လက်ထဲရှိငွေ၊ KPay နဲ့ ဘဏ်လက်ကျန်များကို ထည့်တွက်ပါ။"))
            .font(.subheadline).foregroundStyle(PeekTheme.muted)
    }

    private func cashChoice(_ title: String, matches: Bool) -> some View {
        Button { sameCash = matches } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: sameCash == matches ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(sameCash == matches ? PeekTheme.accent : PeekTheme.muted)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(sameCash == matches ? .isSelected : [])
        .overlay(alignment: .bottom) { Divider() }
    }

    private func refresh() async {
        guard !loading else { return }; loading = true; checkedLedger = false; problem = nil
        do {
            try await store.refreshRequired()
            guard owner == store.session?.user.id else { dismiss(); return }
            guard let plan else {
                problem = store.text("No plan was found for this month.", "ဒီလအတွက် အစီအစဉ် မတွေ့ပါ။")
                loading = false
                return
            }
            if !loadedPreviousCheck, let checked = plan.endCheck.flatMap({ Finance.roundedKyat($0.onHand) }) {
                sameCash = checked == expected
                onHand = store.budgetNumber(checked)
                recordMissing = false
            }
            loadedPreviousCheck = true
            checkedLedger = true
        } catch { problem = error.localizedDescription }
        loading = false
    }
    private func save() {
        guard !saving, let actual, checkedLedger, let owner, owner == store.session?.user.id else { return }
        let shouldRecordMissing = !sameCash && recordMissing
        saving = true; problem = nil
        Task {
            guard store.session?.user.id == owner else { return }
            do { try await store.endCheck(month: month, onHand: actual, recordMissing: shouldRecordMissing); dismiss() }
            catch { problem = error.localizedDescription; saving = false; checkedLedger = false }
        }
    }
}

private func budgetMonthBefore(_ month: String) -> String {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let components = month.split(separator: "-").compactMap { Int($0) }
    guard components.count == 2, let date = calendar.date(from: DateComponents(year: components[0], month: components[1], day: 1)), let before = calendar.date(byAdding: .month, value: -1, to: date) else { return month }
    let parts = calendar.dateComponents([.year, .month], from: before)
    return String(format: "%04d-%02d", parts.year ?? 2000, parts.month ?? 1)
}

private extension AppStore {
    func budgetNumber(_ value: Int64) -> String { value.formatted(.number.locale(displayLocale)) }

    func budgetSpent(_ spent: Int64, of limit: Int64) -> String {
        text(budgetNumber(spent) + " of " + money(limit), money(limit) + " အနက် " + money(spent))
    }

    func budgetMonthName(_ month: String) -> String { monthTitle(month, includeYear: false) }

    func budgetTitle(_ month: String) -> String { budgetMonthName(month) + text(" budget", " ဘတ်ဂျက်") }
}
