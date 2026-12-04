import SwiftUI
import PocketPeekCore

/// 19 Add category. A sheet that picks one of the categories not yet in the plan and sets its limit.
struct AddCategorySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let month: String
    /// The categories the plan does not use yet (from `store.categories`, without "Income").
    let available: [String]
    /// The most the new limit may be.
    let maximum: Int64
    /// What is left of the plan total. A limit above it gets a warning but can still be added.
    let leftToAllocate: Int64?
    let onAdd: (MonthShare) -> Void

    @State private var category: String?
    @State private var limit: Int64 = 0
    @State private var choosingAmount = false

    init(month: String, available: [String], maximum: Int64 = Finance.maxKyat, leftToAllocate: Int64? = nil,
         onAdd: @escaping (MonthShare) -> Void) {
        self.month = month
        self.available = available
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

    private var valid: Bool { category != nil && limit > 0 && limit <= maximum }

    var body: some View {
        ScrollView {
            if available.isEmpty {
                EmptyState(systemImage: "checkmark.circle",
                           title: store.text("Every category is in this plan", "ကဏ္ဍအားလုံး ဒီအစီအစဉ်ထဲမှာ ရှိပြီးပါပြီ"))
                    .padding(.top, PP.Space.xxxl)
            } else {
                VStack(alignment: .leading, spacing: PP.Space.xxl) {
                    VStack(alignment: .leading, spacing: PP.Space.s) {
                        fields
                        if let left = leftToAllocate, limit > max(left, 0) {
                            BudgetNotice(.error, title: store.money(limit - max(left, 0)) + store.text(" more than is left to allocate.", " ခွဲဝေနိုင်သည့်ငွေထက် ပိုနေပါသည်။"),
                                         systemImage: "exclamationmark.circle")
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        MonoLabel(store.text("Categories", "ကဏ္ဍများ")).padding(.horizontal, PP.Space.xs)
                            .accessibilityAddTraits(.isHeader)
                        ChipFlow(spacing: PP.Space.s) {
                            ForEach(available, id: \.self) { name in
                                Chip(store.categoryTitle(name), systemImage: CategoryIcon.symbol(for: name), isSelected: category == name) {
                                    pick(name)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, PP.Space.screen)
                .padding(.top, PP.Space.m)
                .ppScrollBottomPadding()
            }
        }
        .ppSheetNavBar(store.text("Add category", "ကဏ္ဍ ထပ်ထည့်မည်"), cancelTitle: store.text("Cancel", "မလုပ်တော့ပါ")) {
            Button {
                guard valid, let category else { return }
                onAdd(MonthShare(category: category, limit: limit))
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
        .sheet(isPresented: $choosingAmount) {
            if let category {
                let prior = BudgetMonth.before(month)
                let spent = store.amount(store.transactions.filter { $0.date.hasPrefix(prior) && $0.category == category }, type: .expense)
                ChooseAmountSheet(title: store.categoryTitle(category), initial: limit > 0 ? limit : nil,
                                  suggestion: store.averageCategorySpending(category, before: month), maximum: maximum,
                                  options: ChooseAmountOptions(
                                    caption: store.text("Spending limit", "သတ်မှတ်ငွေ"),
                                    detail: store.text("Spent in " + store.budgetMonthName(prior), store.budgetMonthName(prior) + " သုံးငွေ") + ": " + store.money(spent),
                                    softLimit: leftToAllocate)) { limit = $0 }
                    .environmentObject(store)
                    .ppErrorBanner()
                    .presentationBackground(PP.Color.paper)
            }
        }
    }

    /// The designed card: the category (with the icon its name maps to) and its limit.
    private var fields: some View {
        PPCard {
            LabeledRow(store.text("Name", "အမည်")) {
                if let category {
                    let name = store.categoryTitle(category)
                    Text(name).ppText(.body, burmese: name.hasMyanmarScript ? true : nil)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(store.text("Choose a category below", "အောက်မှာ ကဏ္ဍတစ်ခု ရွေးပါ")).ppText(.body, color: PP.Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } trailing: {
                if let category { CategoryIconTile(category: category) }
            }
            Button { choosingAmount = true } label: {
                LabeledRow(store.text("Limit", "သတ်မှတ်ငွေ"), showsDivider: false) {
                    if limit > 0 {
                        MoneyText(store.money(limit))
                    } else {
                        Text(store.text("Set a limit", "သတ်မှတ်ငွေ ထည့်ပါ")).ppText(.body, color: category == nil ? PP.Color.muted : PP.Color.forest)
                    }
                } trailing: {
                    BudgetChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(category == nil)
            .accessibilityIdentifier("budget.category.limit")
        }
    }

    /// Picking a category goes straight to its limit the first time, as the old flow did.
    private func pick(_ name: String) {
        category = name
        if limit == 0 { choosingAmount = true }
    }
}
