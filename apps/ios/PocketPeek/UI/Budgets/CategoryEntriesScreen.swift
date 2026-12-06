import SwiftUI
import PocketPeekCore

/// 16 Category entries. Pushed. One plan category (or "everything else") in a `yyyy-MM` month.
struct CategoryEntriesScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize
    let month: String
    let category: BudgetCategory

    private var plan: MonthPlan? { store.monthPlans.first { $0.month == month } }

    private var allocation: BudgetAllocation? {
        plan.flatMap { plan in store.categoryAllocations(for: plan).first { $0.category == category } }
    }

    /// This month's expenses in the category; "everything else" is every expense outside the plan's categories.
    private var rows: [TransactionDTO] {
        let expenses = store.transactions.filter { $0.type == .expense && $0.date.hasPrefix(month) }
        switch category {
        case let .named(name):
            return expenses.filter { $0.category == name }
        case .everythingElse:
            let planned = Set(plan?.shares.map(\.category) ?? [])
            return expenses.filter { !planned.contains($0.category) }
        }
    }

    var body: some View {
        ScrollView {
            if let allocation {
                let rows = rows
                let days = Dictionary(grouping: rows, by: \.date)
                LazyVStack(alignment: .leading, spacing: PP.Space.l) {
                    hero(allocation)
                    if rows.isEmpty {
                        EmptyState(systemImage: "tray", title: store.text("No spending yet", "သုံးငွေ မရှိသေးပါ"))
                    }
                    ForEach(days.keys.sorted(by: >), id: \.self) { day in
                        daySection(day, rows: days[day] ?? [])
                    }
                }
                .ppScrollBottomPadding()
            } else {
                EmptyState(systemImage: "tray", title: store.text("Category unavailable", "ကဏ္ဍ မရရှိနိုင်ပါ"))
                    .padding(.top, PP.Space.xxxl)
            }
        }
        .refreshable { await store.sync() }
        .ppPushedNavBar(store.budgetCategoryTitle(category)) {
            if plan != nil { editButton }
        }
    }

    /// "Edit plan" in the bar. For a named category the editor opens on that category's limit.
    private var editButton: some View {
        Button {
            if case let .named(name) = category {
                router.present(.planEditor(month: month, startingCategory: name))
            } else {
                router.present(.planEditor(month: month, startingCategory: nil))
            }
        } label: {
            Text(store.text("Edit plan", "အစီအစဉ် ပြင်မည်"))
                .ppText(.bodyMedium, color: PP.Color.forest)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 96, minHeight: PP.Size.touch, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category == .everythingElse ? store.text("Edit plan", "အစီအစဉ် ပြင်မည်")
                                                        : store.text("Edit category limit", "သတ်မှတ်ငွေ ပြင်မည်"))
    }

    private func hero(_ allocation: BudgetAllocation) -> some View {
        let left = allocation.left
        let status = store.money(abs(left)) + store.text(left < 0 ? " over budget" : " left", left < 0 ? " ကျော်သုံးထား" : " ကျန်")
        let limit = store.text("of " + store.money(allocation.limit), store.money(allocation.limit) + " အနက်")
        let name = store.budgetMonthName(month)
        return VStack(alignment: .leading, spacing: PP.Space.m) {
            VStack(alignment: .leading, spacing: PP.Space.xxs) {
                MonoLabel(store.text("Spent in " + name, name + " သုံးငွေ"))
                MoneyText(store.money(allocation.spent), variant: .hero)
            }
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: PP.Space.xs) {
                        BudgetStatusPill(text: status, tone: left < 0 ? .over : .calm)
                        Text(limit).ppText(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: PP.Space.s) {
                            BudgetStatusPill(text: status, tone: left < 0 ? .over : .calm).fixedSize()
                            Spacer(minLength: PP.Space.s)
                            Text(limit).ppText(.secondary).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: PP.Space.xs) {
                            BudgetStatusPill(text: status, tone: left < 0 ? .over : .calm)
                            Text(limit).ppText(.secondary).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                }
            }
            ProgressBar(spent: allocation.spent, limit: allocation.limit).accessibilityHidden(true)
        }
        .padding(.horizontal, PP.Space.screenText)
        .padding(.top, PP.Space.m)
        .padding(.bottom, PP.Space.xs)
    }

    private func daySection(_ day: String, rows: [TransactionDTO]) -> some View {
        VStack(alignment: .leading, spacing: PP.Space.s) {
            AdaptivePairRow {
                MonoLabel(dayTitle(day))
            } trailing: {
                MonoLabel(store.money(store.amount(rows, type: .expense))).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, PP.Space.xs)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            PPCard {
                ForEach(Array(rows.enumerated()), id: \.element.clientId) { index, row in
                    Button { open(row) } label: {
                        EntryRow(category: row.category, title: row.description, subtitle: subtitle(row),
                                 amount: store.money(row.amountKyat), showsDivider: index < rows.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, PP.Space.screen)
    }

    /// A scanned receipt opens as the whole receipt; any other entry opens in the editor.
    private func open(_ row: TransactionDTO) {
        if let receipt = row.receiptId { router.push(.receipt(id: receipt)) } else { router.edit([row]) }
    }

    private func subtitle(_ row: TransactionDTO) -> String {
        var parts: [String] = []
        if category == .everythingElse { parts.append(store.categoryTitle(row.category)) }
        if row.receiptId != nil {
            parts.append(store.text("Receipt", "ပြေစာ"))
            if let count = row.items?.count, count > 0 {
                let number = count.formatted(.number.locale(store.displayLocale))
                parts.append(store.text(count == 1 ? "1 item" : "\(number) items", "ပစ္စည်း \(number) ခု"))
            }
        } else {
            switch row.source {
            case .voice: parts.append(store.text("Voice entry", "အသံဖြင့်ထည့်ထားသည်"))
            case .scan: parts.append(store.text("Scanned entry", "ဓာတ်ပုံဖတ်ထားသည်"))
            case .web: parts.append(store.text("Web entry", "ဝဘ်မှထည့်ထားသည်"))
            case .manual: parts.append(store.text("Typed entry", "ရိုက်ထည့်ထားသည်"))
            }
        }
        return parts.joined(separator: " · ")
    }

    /// "Today · Thu 3 Dec" for an ISO day, in the app language and the Yangon calendar.
    private func dayTitle(_ day: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Yangon") ?? .current
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        let formatter = DateFormatter()
        formatter.locale = store.displayLocale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let label = formatter.string(from: date)
        if day == Finance.date() { return store.text("Today", "ဒီနေ့") + " · " + label }
        if day == Finance.date(Date().addingTimeInterval(-86_400)) { return store.text("Yesterday", "မနေ့က") + " · " + label }
        return label
    }
}
