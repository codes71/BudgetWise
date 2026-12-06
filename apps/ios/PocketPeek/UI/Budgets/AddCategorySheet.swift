import SwiftUI
import PocketPeekCore

/// 19 Add category. Stages a category and limit in the plan editor.
struct AddCategorySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    let month: String
    let available: [String]
    let allocated: [String]
    /// The most the new limit may be.
    let maximum: Int64
    /// What is left of the plan total. A limit above it gets a warning but can still be added.
    let leftToAllocate: Int64?
    let onAdd: (MonthShare) -> Void

    @State private var category: String?
    @State private var limit: Int64 = 0
    @State private var creatingCategory = false
    @State private var customName = ""
    @State private var amountTarget: AmountTarget?

    private struct AmountTarget: Identifiable {
        let name: String
        var id: String { name }
    }

    init(month: String, available: [String], allocated: [String] = [], maximum: Int64 = Finance.maxKyat, leftToAllocate: Int64? = nil,
         onAdd: @escaping (MonthShare) -> Void) {
        self.month = month
        self.available = available
        self.allocated = allocated
        self.maximum = min(max(maximum, 0), Finance.maxKyat)
        self.leftToAllocate = leftToAllocate
        self.onAdd = onAdd
        #if DEBUG
        if BudgetDebug.state == "add-category-picked", let first = available.first {
            _category = State(initialValue: first)
            _limit = State(initialValue: 50_000)
        }
        #endif
    }

    private var trimmedName: String { customName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var nameIssue: String? {
        guard creatingCategory, !trimmedName.isEmpty else { return nil }
        if trimmedName.utf16.count > 60 {
            return store.text("Use a shorter category name.", "ကဏ္ဍအမည်ကို တိုအောင် ရေးပါ။")
        }
        if trimmedName.unicodeScalars.contains(where: CharacterSet.controlCharacters.union(.newlines).contains) {
            return store.text("Use a single line for the name.", "အမည်ကို တစ်ကြောင်းတည်း ရေးပါ။")
        }
        let names = store.categories + available + allocated + ["Income", "Everything else", "Other"]
        if names.contains(where: { $0.caseInsensitiveCompare(trimmedName) == .orderedSame }) {
            return store.text("Choose a different name or pick an existing category.", "အခြားအမည် ရေးပါ သို့မဟုတ် ရှိပြီးသားကဏ္ဍကို ရွေးပါ။")
        }
        return nil
    }

    private var selectedName: String? {
        guard creatingCategory else { return category }
        return trimmedName.isEmpty || nameIssue != nil ? nil : trimmedName
    }

    private var valid: Bool { selectedName != nil && limit > 0 && limit <= maximum }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PP.Space.xl) {
                VStack(alignment: .leading, spacing: PP.Space.s) {
                    fields
                    if let nameIssue {
                        BudgetNotice(.error, title: nameIssue, systemImage: "exclamationmark.circle")
                    }
                    if let left = leftToAllocate, limit > max(left, 0) {
                        BudgetNotice(.error, title: store.money(limit - max(left, 0)) + store.text(" more than is left to allocate.", " ခွဲဝေနိုင်သည့်ငွေထက် ပိုနေပါသည်။"),
                                     systemImage: "exclamationmark.circle")
                    }
                }
                if !creatingCategory { createButton }
                if !available.isEmpty { categoryChoices }
            }
            .padding(.horizontal, PP.Space.screen)
            .padding(.top, PP.Space.m)
            .ppScrollBottomPadding()
        }
        .scrollDismissesKeyboard(.interactively)
        .ppSheetNavBar(store.text("Add category", "ကဏ္ဍ ထပ်ထည့်မည်"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ")) {
            Button {
                guard valid, let selectedName else { return }
                onAdd(MonthShare(category: selectedName, limit: limit))
                dismiss()
            } label: {
                Text(store.text("Add", "ထည့်မည်"))
                    .ppText(.bodyStrong, color: valid ? PP.Color.forest : PP.Color.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(minWidth: PP.Size.touch, maxWidth: 96, minHeight: PP.Size.touch, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!valid)
            .padding(.trailing, PP.Space.xs)
            .accessibilityIdentifier("budget.category.add")
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $amountTarget) { target in
            let prior = BudgetMonth.before(month)
            let category = target.name
            let previous = store.monthPlans.first { $0.month == prior }?.shares.first { $0.category == category }
            let priorLimit = previous.flatMap { Finance.roundedKyat($0.limit) }.flatMap { $0 > 0 ? $0 : nil }
            let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(prior) && $0.category == category }, type: .expense)
            ChooseAmountSheet(title: store.categoryTitle(category), initial: limit > 0 ? limit : nil,
                              suggestion: priorLimit ?? store.averageCategorySpending(category, before: month), maximum: maximum,
                              options: ChooseAmountOptions(
                                caption: store.text("Spending limit", "သတ်မှတ်ငွေ"),
                                detail: store.text("Spent in " + store.budgetMonthName(prior), store.budgetMonthName(prior) + " သုံးငွေ") + ": " + store.money(spent),
                                suggestionTitle: priorLimit.map { _ in store.text("Use last month's limit: ", "ပြီးခဲ့တဲ့လ သတ်မှတ်ငွေကို သုံးမည် - ") },
                                softLimit: leftToAllocate)) { limit = $0 }
                .environmentObject(store)
                .ppErrorBanner()
                .presentationBackground(PP.Color.paper)
        }
    }

    private var createButton: some View {
        PPCard {
            Button {
                creatingCategory = true
                limit = 0
                nameFocused = true
            } label: {
                Label(store.text("Create a category", "ကဏ္ဍအသစ် ဖန်တီးမည်"), systemImage: "plus")
                    .ppText(.bodyMedium, color: PP.Color.forest)
                    .frame(maxWidth: .infinity, minHeight: PP.Size.touch, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("budget.category.create")
        }
    }

    private var categoryChoices: some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            MonoLabel(store.text("Available categories", "ရွေးချယ်နိုင်သော ကဏ္ဍများ"))
                .padding(.horizontal, PP.Space.xs)
                .accessibilityAddTraits(.isHeader)
            ChipFlow(spacing: PP.Space.s) {
                ForEach(available, id: \.self) { name in
                    Chip(store.categoryTitle(name), systemImage: CategoryIcon.symbol(for: name),
                         isSelected: !creatingCategory && category == name) { pick(name) }
                }
            }
        }
    }

    /// The designed card: the category (with the icon its name maps to) and its limit.
    private var fields: some View {
        PPCard {
            LabeledRow(store.text("Name", "အမည်")) {
                if creatingCategory {
                    TextField(store.text("Category name", "ကဏ္ဍအမည်"), text: $customName)
                        .ppFieldText(.body, burmese: customName.hasMyanmarScript ? true : nil)
                        .focused($nameFocused)
                        .submitLabel(.next)
                        .onSubmit(chooseAmount)
                        .accessibilityIdentifier("budget.category.name")
                } else if let category {
                    let name = store.categoryTitle(category)
                    Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(store.text("Choose a category below", "အောက်မှာ ကဏ္ဍတစ်ခု ရွေးပါ")).ppText(.body, color: PP.Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } trailing: {
                if !creatingCategory, let category { CategoryIconTile(category: category) }
            }
            Button(action: chooseAmount) {
                LabeledRow(store.text("Limit", "သတ်မှတ်ငွေ"), showsDivider: false) {
                    if limit > 0 {
                        MoneyText(store.money(limit))
                    } else {
                        Text(store.text("Set a limit", "သတ်မှတ်ငွေ ထည့်ပါ")).ppText(.body, color: selectedName == nil ? PP.Color.muted : PP.Color.forest)
                    }
                } trailing: {
                    BudgetChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(selectedName == nil)
            .accessibilityIdentifier("budget.category.limit")
        }
    }

    /// Picking a category goes straight to its limit the first time, as the old flow did.
    private func pick(_ name: String) {
        if creatingCategory || category != name { limit = 0 }
        creatingCategory = false
        category = name
        if limit == 0 { chooseAmount() }
    }

    private func chooseAmount() {
        guard let selectedName else { return }
        nameFocused = false
        amountTarget = AmountTarget(name: selectedName)
    }
}
