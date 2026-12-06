import SwiftUI
import PocketPeekCore

/// One category limit while the plan is being edited. A limit of 0 is not set yet (or was stored as zero).
private struct PlanShareDraft: Identifiable, Equatable {
    let id = UUID()
    var category: String
    var limit: Int64
}

private enum PlanEditorPage: Identifiable {
    case newMoney, carried, addCategory
    case share(UUID)

    var id: String {
        switch self {
        case .newMoney: "new-money"
        case .carried: "carried"
        case .addCategory: "add"
        case let .share(id): id.uuidString
        }
    }
}

/// What stops the plan from being saved, in the order it is shown. Mirrors `Finance.validate(MonthPlanInput)`.
private enum PlanIssue: Equatable {
    case noTotal            // new money and carried over are both zero, nothing typed yet
    case badTotal           // zero after an edit, or above the supported range
    case tooManyShares
    case duplicate
    case limits(over: Int64?)  // a limit is zero, or the limits pass the total by `over`
}

/// 17 Plan editor. A sheet that edits the plan of a `yyyy-MM` month (`store.startingPlan(for:)`,
/// `store.savePlan(month:newMoney:carriedOver:shares:)`). `startingCategory` opens on that category.
struct PlanEditorSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    let month: String
    let startingCategory: String?

    @State private var owner: String?
    @State private var newMoney: Int64 = 0
    @State private var carried: Int64 = 0
    @State private var shares: [PlanShareDraft] = []
    @State private var customCategories: Set<String> = []
    @State private var baseline = MonthPlanInput(newMoney: 0, carriedOver: 0)
    @State private var loading = false
    @State private var loaded = false
    @State private var baselinePlan: MonthPlan?
    @State private var planChanged = false
    @State private var editedTotal = false
    @State private var saving = false
    @State private var problem: String?
    @State private var page: PlanEditorPage?
    @State private var confirmDiscard = false

    init(month: String, startingCategory: String? = nil) {
        self.month = month
        self.startingCategory = startingCategory
    }

    // MARK: Derived values

    private var existing: MonthPlan? { store.monthPlans.first { $0.month == month } }
    private var previous: MonthPlan? { store.monthPlans.first { $0.month == BudgetMonth.before(month) } }
    private var previousCash: Int64? { previous?.endCheck.flatMap { Finance.roundedKyat($0.onHand) } }
    private var carriedAtStart: Bool { existing.map { $0.carriedOver > 0 } ?? false }
    /// Carried over is offered when last month was checked, or the plan already carries money.
    private var showsCarried: Bool { previousCash != nil || carried > 0 || carriedAtStart }

    private var total: Int64? { newMoney <= Finance.maxKyat - carried ? newMoney + carried : nil }

    private var split: Int64? {
        var sum: Int64 = 0
        for share in shares {
            guard share.limit <= Finance.maxKyat - sum else { return nil }
            sum += share.limit
        }
        return sum
    }

    private var remaining: Int64? {
        guard let total, let split else { return nil }
        return total - split
    }

    private var input: MonthPlanInput {
        MonthPlanInput(newMoney: newMoney, carriedOver: carried, shares: shares.map { MonthShare(category: $0.category, limit: $0.limit) })
    }

    private var valid: Bool { (try? Finance.validate(input)) != nil }
    private var canSave: Bool { loaded && valid && !saving && !planChanged }
    private var dirty: Bool { loaded && input != baseline }

    private var duplicates: Set<String> {
        var seen = Set<String>()
        return Set(shares.map(\.category).filter { !seen.insert($0).inserted })
    }

    private var issue: PlanIssue? {
        guard let total else { return .badTotal }
        if total == 0 { return editedTotal || existing != nil ? .badTotal : .noTotal }
        if shares.count > 50 { return .tooManyShares }
        if !duplicates.isEmpty { return .duplicate }
        guard let split else { return .limits(over: nil) }
        if split > total { return .limits(over: split - total) }
        if shares.contains(where: { $0.limit <= 0 }) { return .limits(over: nil) }
        return valid ? nil : .limits(over: nil)
    }

    private var unusedCategories: [String] {
        let used = Set(shares.map(\.category))
        return Set(store.categories).union(customCategories).filter { $0 != "Income" && !used.contains($0) }.sorted()
    }

    private var recommendations: [MonthShare] {
        let used = Set(shares.map(\.category))
        return (previous?.shares ?? []).compactMap { share in
            guard share.category != "Income", !used.contains(share.category),
                  let limit = Finance.roundedKyat(share.limit), limit > 0 else { return nil }
            return MonthShare(category: share.category, limit: limit)
        }
    }

    // MARK: Body

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if loaded { editor } else { lookup }
                }
                .ppScrollBottomPadding()
            }
            .disabled(saving)
            .onChange(of: problem) { _, value in
                if value != nil { withAnimation { proxy.scrollTo("problem", anchor: .top) } }
            }
        }
        .ppSheetNavBar(store.budgetMonthName(month) + store.text(" plan", " အစီအစဉ်"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ"),
                       onCancel: cancel) { if loaded { saveButton } }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving || dirty)
        .confirmationDialog(store.text("Discard your changes to this plan?", "ဒီအစီအစဉ်မှာ ပြင်ထားတာတွေကို ဖျက်မလား"),
                            isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(store.text("Discard", "ဖျက်မည်"), role: .destructive) { dismiss() }
            Button(store.text("Keep editing", "ဆက်ပြင်မည်"), role: .cancel) {}
        }
        .sheet(item: $page) { page in
            pageContent(page)
                .environmentObject(store)
                .ppErrorBanner()
                .presentationBackground(PP.Color.paper)
        }
        .task { await load() }
        .onChange(of: store.session?.user.id) { _, next in if next != owner { dismiss() } }
    }

    private var editor: some View {
        Group {
            figures
            VStack(alignment: .leading, spacing: PP.Space.xl) {
                if let problem {
                    BudgetNotice(.error, title: problem, systemImage: "exclamationmark.triangle")
                        .id("problem")
                        .accessibilityIdentifier("budget.error")
                }
                sharesCard
                previousBudget
                recentSpending
            }
            .padding(.horizontal, PP.Space.screen)
        }
    }

    @ViewBuilder private var lookup: some View {
        if let problem {
            VStack(spacing: PP.Space.m) {
                BudgetNotice(.error, title: problem, systemImage: "exclamationmark.triangle")
                    .accessibilityIdentifier("budget.error")
                TextButton(store.text("Try again", "ထပ်စမ်းမည်")) { Task { await load() } }
            }
            .padding(PP.Space.screen)
        } else {
            HStack(spacing: PP.Space.m) {
                ProgressView().tint(PP.Color.forest)
                Text(store.text("Checking this month’s budget…", "ဒီလရဲ့ ဘတ်ဂျက်ကို စစ်နေပါတယ်…")).ppText(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .accessibilityElement(children: .combine)
        }
    }

    private var saveButton: some View {
        Button(action: save) {
            Text(problem == nil ? store.text("Save", "သိမ်းမည်") : store.text("Try again", "ထပ်စမ်းမည်"))
                .ppText(.bodyStrong, color: canSave ? PP.Color.forest : PP.Color.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .opacity(saving ? 0 : 1)
                .overlay(alignment: .trailing) {
                    if saving {
                        ProgressView().tint(PP.Color.forest)
                            .accessibilityLabel(store.text("Saving plan", "အစီအစဉ် သိမ်းနေသည်"))
                    }
                }
                .frame(minWidth: PP.Size.touch, maxWidth: 96, minHeight: PP.Size.touch, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
        .padding(.trailing, PP.Space.xs)
        .accessibilityIdentifier("budget.save")
    }

    // MARK: Total

    private var figures: some View {
        VStack(alignment: .leading, spacing: PP.Space.l) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: PP.Space.l) { figureColumns }
                } else {
                    HStack(alignment: .top, spacing: PP.Space.l) { figureColumns }
                }
            }
            if showsCarried {
                VStack(alignment: .leading, spacing: PP.Space.xxs) {
                    if let total {
                        Text(store.budgetTitle(month) + ": " + store.money(total)).ppText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let previousCash {
                        Text(store.text("Checked balance: ", "စစ်ပြီး လက်ကျန်ငွေ: ") + store.money(previousCash)).ppText(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            statusBox
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.l)
        .padding(.bottom, PP.Space.xl)
    }

    @ViewBuilder private var figureColumns: some View {
        PlanFigureButton(label: monthlyAmountLabel, amount: store.money(newMoney)) { page = .newMoney }
            .accessibilityIdentifier("budget.newmoney")
        if showsCarried {
            PlanFigureButton(label: store.text("Carried over", "သယ်လာတဲ့ လက်ကျန်ငွေ"), amount: store.money(carried)) { page = .carried }
                .accessibilityIdentifier("budget.carried")
        } else {
            VStack(alignment: .leading, spacing: PP.Space.xs) {
                MonoLabel(store.text("Category limits", "ကဏ္ဍ သတ်မှတ်ငွေများ"))
                MoneyText(split.map { store.money($0) } ?? "–")
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.touch, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private var monthlyAmountLabel: String {
        showsCarried ? store.text("New money", "အသစ်ဝင်ငွေ") : store.text("Monthly budget", "လစဉ်ဘတ်ဂျက်")
    }

    /// The designed inline message: what is left for "Everything else", or why the plan cannot be saved yet.
    @ViewBuilder private var statusBox: some View {
        switch issue {
        case .noTotal:
            BudgetNotice(.info, title: store.text("Set monthly total", "လစဉ်ဘတ်ဂျက် သတ်မှတ်မည်"),
                         message: store.text("Enter what you can spend this month.", "ဒီလ သုံးနိုင်တဲ့ငွေကို ထည့်ပါ။"))
        case .badTotal:
            BudgetNotice(.error, title: store.text("Enter whole kyat. The monthly total must be greater than zero and within the supported range.",
                                                   "ကျပ်ပြည့်ငွေ ဖြည့်ပါ။ လစဉ်ဘတ်ဂျက်သည် သုညထက်များပြီး ခွင့်ပြုငွေ အတွင်းရှိရပါမည်။"),
                         systemImage: "exclamationmark.circle")
        case .tooManyShares:
            BudgetNotice(.error, title: store.text("A plan can have up to 50 categories. Remove some to save.", "အစီအစဉ်တစ်ခုမှာ ကဏ္ဍ ၅၀ အထိသာ ထည့်နိုင်ပါတယ်။ သိမ်းရန် အချို့ကို ဖယ်ရှားပါ။"),
                         systemImage: "exclamationmark.circle")
        case .duplicate:
            BudgetNotice(.error, title: store.text("A category is listed twice. Remove one of them to save.", "ကဏ္ဍတစ်ခု နှစ်ခါ ပါနေပါတယ်။ သိမ်းရန် တစ်ခုကို ဖယ်ရှားပါ။"),
                         systemImage: "exclamationmark.circle")
        case let .limits(over):
            BudgetNotice(.error,
                         title: over.map { store.text(store.money($0) + " overallocated", "ကျော်နေသည့် ခွဲငွေ " + store.money($0)) },
                         message: store.text("Enter a positive whole-kyat limit for each category. The limits must fit your budget.",
                                             "ကဏ္ဍတိုင်းအတွက် သုညထက်များသော ကျပ်ပြည့်ငွေ ဖြည့်ပါ။ စုစုပေါင်းက ဘတ်ဂျက်ထက် မကျော်ရပါ။"),
                         systemImage: "exclamationmark.circle")
                .accessibilityIdentifier("budget.overallocated")
        case nil:
            BudgetNotice(.info, title: store.text(store.money(max(0, remaining ?? 0)) + " unallocated",
                                                   "မခွဲဝေရသေးသောငွေ " + store.money(max(0, remaining ?? 0))),
                         message: store.text("Category limits are optional.", "ကဏ္ဍသတ်မှတ်ငွေများကို ထည့်ရန် မလိုအပ်ပါ။"))
        }
    }

    // MARK: Categories

    private var sharesCard: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            Text(store.text("This month", "ဒီလ"))
                .ppText(.bodyStrong)
                .padding(.horizontal, PP.Space.xs)
                .accessibilityAddTraits(.isHeader)
            PPCard {
                ForEach(Array(shares.enumerated()), id: \.element.id) { index, share in
                    shareRow(share)
                    if shares.count < 50 || index < shares.count - 1 { PPDivider() }
                }
                if shares.count < 50 {
                    Button { page = .addCategory } label: {
                        HStack(spacing: PP.Space.s) {
                            Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(PP.Color.forest)
                                .accessibilityHidden(true)
                            Text(store.text("Add category", "ကဏ္ဍ ထပ်ထည့်မည်")).ppText(.bodyMedium, color: PP.Color.forest)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, PP.Space.s)
                        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("budget.category.open")
                }
            }
        }
    }

    private func shareRow(_ share: PlanShareDraft) -> some View {
        let name = store.categoryTitle(share.category)
        let repeated = duplicates.contains(share.category)
        return AdaptivePairRow(spacing: PP.Space.s) {
            Button { page = .share(share.id) } label: {
                AdaptivePairRow(spacing: PP.Space.s) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil).lineLimit(2)
                        if repeated {
                            Text(store.text("Listed twice", "နှစ်ခါ ပါနေသည်")).ppText(.secondaryMedium, color: PP.Color.clay)
                        }
                    }
                } trailing: {
                    if share.limit > 0 {
                        MoneyText(store.money(share.limit))
                    } else {
                        Text(store.text("Set a limit", "သတ်မှတ်ငွေ ထည့်ပါ")).ppText(.secondaryMedium, color: PP.Color.clay)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: PP.Size.touch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(store.text("Edit limit", "သတ်မှတ်ငွေ ပြင်မည်"))
        } trailing: {
            TextButton(store.text("Remove", "ဖယ်ရှားမည်"), style: .secondaryMedium) {
                shares.removeAll { $0.id == share.id }
            }
            .accessibilityLabel(store.text("Remove " + name, name + " ဖယ်ရှားမည်"))
            .accessibilityIdentifier("budget.category.remove.\(share.category)")
        }
        .frame(minHeight: 54)
    }

    @ViewBuilder private var previousBudget: some View {
        if let previous {
            let name = store.budgetMonthName(previous.month)
            let suggestions = recommendations
            VStack(alignment: .leading, spacing: PP.Space.s) {
                AdaptivePairRow(spacing: PP.Space.s) {
                    Text(store.text("From " + name, name + " မှ"))
                        .ppText(.bodyStrong)
                        .accessibilityAddTraits(.isHeader)
                } trailing: {
                    let total = store.money(store.budgetTotal(previous))
                    Text(store.text("Budgeted " + total, "ဘတ်ဂျက် " + total)).ppText(.secondary, color: PP.Color.muted)
                }
                .padding(.horizontal, PP.Space.xs)

                if !suggestions.isEmpty {
                    PPCard {
                        ForEach(Array(suggestions.enumerated()), id: \.element.category) { index, share in
                            recommendationRow(share)
                            if index < suggestions.count - 1 { PPDivider() }
                        }
                    }
                }
            }
        }
    }

    private func recommendationRow(_ share: MonthShare) -> some View {
        let name = store.categoryTitle(share.category)
        return AdaptivePairRow(spacing: PP.Space.s) {
            Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil)
        } trailing: {
            HStack(spacing: PP.Space.s) {
                MoneyText(store.money(share.limit))
                Button { addShare(share) } label: {
                    Text(store.text("Add", "ထည့်မည်"))
                        .ppText(.secondaryStrong, color: shares.count < 50 ? PP.Color.forest : PP.Color.muted)
                        .padding(.horizontal, PP.Space.m)
                        .frame(minWidth: 54, minHeight: PP.Size.touch)
                        .background(PP.Color.mintSoft, in: RoundedRectangle(cornerRadius: PP.Radius.cardSmall))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(shares.count >= 50)
                .accessibilityLabel(store.text("Add " + name, name + " ထည့်မည်"))
                .accessibilityIdentifier("budget.recommendation.add.\(share.category)")
            }
        }
        .frame(minHeight: 54)
    }

    @ViewBuilder private var recentSpending: some View {
        let prior = BudgetMonth.before(month)
        let history = [prior, BudgetMonth.before(prior)].map { ($0, store.budgetSpent(in: $0)) }.filter { $0.1 > 0 }
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: PP.Space.s) {
                MonoLabel(store.text("Recent spending", "ပြီးခဲ့သော လများ၏ အသုံးစရိတ်")).padding(.horizontal, PP.Space.xs)
                    .accessibilityAddTraits(.isHeader)
                PPCard {
                    ForEach(Array(history.enumerated()), id: \.element.0) { index, item in
                        BudgetFigureRow(title: store.budgetMonthName(item.0), amount: store.money(item.1),
                                        showsDivider: index < history.count - 1)
                    }
                }
            }
            .padding(.top, PP.Space.m)
        }
    }

    // MARK: Pages

    @ViewBuilder private func pageContent(_ page: PlanEditorPage) -> some View {
        switch page {
        case .newMoney:
            ChooseAmountSheet(title: monthlyAmountLabel, initial: newMoney > 0 ? newMoney : nil,
                              allowZero: carried > 0, maximum: Finance.maxKyat - carried,
                              options: ChooseAmountOptions(
                                caption: store.monthTitle(month),
                                detail: store.text("Setting a budget does not create an income entry.", "ဘတ်ဂျက်သတ်မှတ်ခြင်းက ဝင်ငွေစာရင်း ထပ်မထည့်ပါ။"),
                                quickPicks: [Int64(10), 15, 20, 25].map { (lakh($0 * 100_000), $0 * 100_000) })) { value in
                newMoney = value
                editedTotal = true
            }
        case .carried:
            ChooseAmountSheet(title: store.text("Carried over", "သယ်လာတဲ့ လက်ကျန်ငွေ"), initial: carried > 0 ? carried : nil,
                              suggestion: previousCash, allowZero: true, maximum: Finance.maxKyat - newMoney,
                              options: ChooseAmountOptions(
                                caption: store.text("Carry over last month’s balance", "ပြီးခဲ့တဲ့လ လက်ကျန်ငွေ ထည့်မည်"),
                                quickPicks: [],
                                suggestionTitle: store.text("Checked balance: ", "စစ်ပြီး လက်ကျန်ငွေ: "))) { value in
                carried = value
                editedTotal = true
            }
        case .addCategory:
            AddCategorySheet(month: month, available: unusedCategories, allocated: shares.map(\.category),
                             leftToAllocate: remaining.map { max($0, 0) }, onAdd: addShare)
        case let .share(id):
            if let draft = shares.first(where: { $0.id == id }) {
                PlanShareSheet(month: month, original: draft.category, limit: draft.limit,
                               choices: Array(Set(unusedCategories + [draft.category])).sorted(),
                               leftToAllocate: remaining.map { max($0 + draft.limit, 0) }) { category, limit in
                    guard let index = shares.firstIndex(where: { $0.id == id }) else { return }
                    shares[index].category = category
                    shares[index].limit = limit
                } onRemove: {
                    shares.removeAll { $0.id == id }
                }
            }
        }
    }

    /// "10 lakh" for the quick picks of New money, as the old amount list showed them.
    private func lakh(_ kyat: Int64) -> String {
        let value = (Double(kyat) / 100_000).formatted(.number.precision(.fractionLength(0...2)).locale(store.displayLocale))
        return value + store.text(" lakh", " သိန်း")
    }

    // MARK: Actions

    private func load() async {
        guard !loaded, !loading, let owner = store.session?.user.id else { return }
        self.owner = owner
        loading = true
        problem = nil
        defer { loading = false }
        let plan: MonthPlan?
        do {
            plan = try await store.refreshMonthPlan(for: month)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, owner == store.session?.user.id else { return }
            problem = store.budgetOffline
                ? store.text("Go online to check this month’s budget.", "ဒီလရဲ့ ဘတ်ဂျက်ကို စစ်ဖို့ အင်တာနက် ချိတ်ဆက်ပါ။")
                : error.localizedDescription
            return
        }
        let priorMonth = BudgetMonth.before(month)
        if !store.isDemo, store.snapshot?.confirmedPlanRanges.contains(where: { $0.contains(priorMonth) }) != true {
            // A month outside the rolling sync window can still have an older saved plan to suggest.
            _ = try? await store.refreshMonthPlan(for: priorMonth)
        }
        guard !Task.isCancelled, owner == store.session?.user.id else { return }
        baselinePlan = plan
        loaded = true
        if let plan {
            newMoney = Finance.roundedKyat(plan.newMoney) ?? 0
            carried = Finance.roundedKyat(plan.carriedOver) ?? 0
            shares = plan.shares.map { PlanShareDraft(category: $0.category, limit: Finance.roundedKyat($0.limit) ?? 0) }
        } else {
            let start = store.startingPlan(for: month)
            newMoney = start.newMoney
            carried = start.carriedOver
            shares = []
        }
        baseline = input
        #if DEBUG
        switch BudgetDebug.state {
        case "plan-editor-over":
            newMoney = 100_000; carried = 0; editedTotal = true
        case "plan-editor-error":
            problem = "The server sent an unreadable reply. Your saved entries are kept."
        case "plan-editor-zero":
            newMoney = 0; carried = 0; editedTotal = true
        default: break
        }
        #endif
        if let startingCategory, let draft = shares.first(where: { $0.category == startingCategory }) {
            page = .share(draft.id)
        }
    }

    private func addShare(_ share: MonthShare) {
        guard shares.count < 50, !shares.contains(where: { $0.category == share.category }) else { return }
        if !store.categories.contains(share.category) { customCategories.insert(share.category) }
        shares.append(PlanShareDraft(category: share.category, limit: share.limit))
    }

    private func cancel() {
        guard !saving else { return }
        if dirty { confirmDiscard = true } else { dismiss() }
    }

    private func save() {
        guard canSave, let owner, owner == store.session?.user.id else { return }
        let plan = input
        let customNames = plan.shares.map(\.category).filter { customCategories.contains($0) && !store.categories.contains($0) }.sorted()
        let creating = baselinePlan == nil
        saving = true
        problem = nil
        Task {
            guard store.session?.user.id == owner else { return }
            do {
                if let baselinePlan, try await store.refreshMonthPlan(for: month) != baselinePlan {
                    planChanged = true
                    problem = store.text("This plan changed. Close this draft to open the saved plan.",
                                         "အစီအစဉ် ပြောင်းလဲသွားပါပြီ။ သိမ်းထားတဲ့ အစီအစဉ်ကို ဖွင့်ဖို့ ဒီမူကြမ်းကို ပိတ်ပါ။")
                    saving = false
                    return
                }
                guard store.session?.user.id == owner else { return }
                try await store.savePlan(month: month, newMoney: plan.newMoney, carriedOver: plan.carriedOver,
                                         shares: plan.shares, creating: creating, newCategories: customNames)
                dismiss()
            } catch let error as APIError where creating && error.statusCode == 412 {
                planChanged = true
                problem = store.text("A plan already exists for this month. Close this draft to open the saved plan.",
                                     "ဒီလအတွက် အစီအစဉ် ရှိပြီးသားပါ။ သိမ်းထားတဲ့ အစီအစဉ်ကို ဖွင့်ဖို့ ဒီမူကြမ်းကို ပိတ်ပါ။")
                saving = false
                if existing == nil { _ = try? await store.refreshMonthPlan(for: month) }
            } catch {
                problem = error.localizedDescription
                saving = false
            }
        }
    }
}

/// One of the two figures at the top of the plan: a mono label over a tappable amount.
private struct PlanFigureButton: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let label: String
    let amount: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: PP.Space.xs) {
                HStack(spacing: 6) {
                    MonoLabel(label)
                    Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(PP.Color.forest)
                        .accessibilityHidden(true)
                }
                figure
            }
            .frame(maxWidth: .infinity, minHeight: PP.Size.touch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// The design's 24pt figure with a 17pt unit: between the row and the large money sizes.
    private var figure: some View {
        let parts = MoneyText.split(amount)
        let burmese = parts.number.hasMyanmarScript
        let number = Text(parts.number)
            .font(PP.Font.font(.sectionHeading, burmese: burmese, typeSize: typeSize))
            .tracking(burmese ? 0 : PP.TextStyle.sectionHeading.tracking)
            .foregroundStyle(PP.Color.ink)
        let unit = Text(parts.unit.isEmpty ? "" : "\u{00A0}" + parts.unit)
            .font(PP.Font.font(.inlineMoney, typeSize: typeSize))
            .foregroundStyle(PP.Color.muted)
        return Text("\(number)\(unit)")
            .lineLimit(1)
            .minimumScaleFactor(0.4)
    }
}

/// The amount chooser for one category limit: recent average, last month's spending, moving the limit to
/// another unused category, and removing it.
private struct PlanShareSheet: View {
    @EnvironmentObject private var store: AppStore
    let month: String
    let limit: Int64
    let choices: [String]
    let leftToAllocate: Int64?
    let onDone: (String, Int64) -> Void
    let onRemove: () -> Void
    @State private var category: String

    init(month: String, original: String, limit: Int64, choices: [String], leftToAllocate: Int64?,
         onDone: @escaping (String, Int64) -> Void, onRemove: @escaping () -> Void) {
        self.month = month
        self.limit = limit
        self.choices = choices
        self.leftToAllocate = leftToAllocate
        self.onDone = onDone
        self.onRemove = onRemove
        _category = State(initialValue: original)
    }

    var body: some View {
        let prior = BudgetMonth.before(month)
        let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(prior) && $0.category == category }, type: .expense)
        ChooseAmountSheet(title: store.categoryTitle(category), initial: limit > 0 ? limit : nil,
                          suggestion: store.averageCategorySpending(category, before: month),
                          options: ChooseAmountOptions(
                            caption: store.text("Spending limit", "သတ်မှတ်ငွေ"),
                            detail: store.text("Spent in " + store.budgetMonthName(prior), store.budgetMonthName(prior) + " သုံးငွေ") + ": " + store.money(spent),
                            softLimit: leftToAllocate,
                            onRemove: onRemove,
                            categoryMenu: (category, choices, { category = $0 }))) { amount in
            onDone(category, amount)
        }
    }
}
