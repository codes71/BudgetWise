import SwiftUI
import Charts
import PocketPeekCore

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var textSize
    let wide: Bool
    let openSettings: () -> Void
    let add: (EntryRoute) -> Void
    @State private var month = Finance.month()
    @State private var showSearch = false
    @State private var balanceDetails = false
    @State private var selectedID: String?
    @State private var chooseMonth = false

    var body: some View {
        let rows = store.transactions
        let monthly = rows.filter { $0.date.hasPrefix(month) }
        let months = Set(rows.map { String($0.date.prefix(7)) } + store.monthPlans.map(\.month) + [Finance.month(), month]).sorted(by: >)
        let income = store.amount(monthly, type: .income)
        let spent = store.amount(monthly, type: .expense)
        let carry = store.snapshot?.carriedOver(in: month) ?? (store.isDemo ? 0 : nil)
        let balance = income + (carry ?? 0) - spent
        let amountLabel = carry == nil ? store.text("Net activity", "အသားတင်ငွေ") : store.text("Remaining balance", "လက်ကျန်ငွေ")
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    ViewThatFits(in: .horizontal) {
                        HStack { heading; Spacer(minLength: 6); controls.fixedSize() }
                        VStack(alignment: .leading, spacing: 4) { heading; controls }
                    }
                    if store.isOffline || store.failedCount > 0 {
                        NoticeView(message: store.isOffline
                                   ? store.text("Offline. Entries are saved on this iPhone.", "လိုင်းမရှိပါ။ စာရင်းများကို ဒီဖုန်းမှာ သိမ်းထားပါသည်။")
                                   : store.text("Some entries need attention. Open Settings to retry sync.", "ချိတ်ဆက်ရန် ဆက်တင်ထဲတွင် ပြန်စမ်းပါ။"))
                    }
                    PeekCard {
                        ViewThatFits(in: .horizontal) {
                            HStack { balanceLabel(amountLabel).fixedSize(); Spacer(); monthButton.fixedSize() }
                            VStack(alignment: .leading) { balanceLabel(amountLabel); monthButton }
                        }
                        Button { balanceDetails = true } label: {
                            let digits = String(store.money(balance).dropLast(3))
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) { figure(digits).fixedSize(); unit }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(digits.replacingOccurrences(of: ",", with: ",\u{200B}"))
                                        .font(store.ledgerFont(size: 32, weight: .heavy, relativeTo: .title))
                                        .fixedSize(horizontal: false, vertical: true)
                                    unit
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(amountLabel)
                        .accessibilityValue(store.money(balance)).accessibilityHint(store.text("Show breakdown", "အသေးစိတ် ကြည့်ရန်"))
                        .accessibilityIdentifier("remaining-balance")
                        if carry == nil {
                            Text(store.text("Carryover is unconfirmed. Showing income minus spending.",
                                            "သယ်လာငွေကို အတည်မပြုရသေးပါ။ ဝင်ငွေထဲမှ သုံးငွေနုတ်ထားသော ပမာဏကို ပြထားပါသည်။"))
                                .font(.subheadline).foregroundStyle(PeekTheme.muted)
                        }
                    }
                    if carry != nil, balance < 0 {
                        NoticeView(message: store.text("Spending is above your balance", "အသုံးစရိတ်သည် လက်ကျန်ထက် များနေသည်"))
                    }
                    if monthly.contains(where: { $0.type == .expense }) {
                        SpendingCard(currentMonth: month, rows: rows)
                    } else if month == Finance.month() {
                        firstExpense
                    } else {
                        NoticeView(message: store.text("No expenses in this month.", "ဒီလတွင် အသုံးစရိတ် မရှိပါ။"))
                    }
                    if !monthly.isEmpty {
                        DatedLedger(rows: monthly, select: wide ? { selectedID = $0 } : nil,
                                    selectedID: wide ? selectedID : nil, browse: { showSearch = true })
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 18)
            }
            .frame(maxWidth: wide ? 460 : .infinity)
            .refreshable { await store.sync() }
            if wide {
                Divider()
                let groups = activityGroups(monthly)
                if let group = groups.first(where: { $0.first?.clientId == selectedID }) ?? groups.first, let row = group.first {
                    if let receipt = row.receiptId {
                        ReceiptDetailView(receiptID: receipt).id(receipt)
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(row.description).font(store.journalFont(.largeTitle, weight: .bold))
                            PeekCard {
                                Text(store.categoryTitle(row.category)).foregroundStyle(PeekTheme.muted)
                                Text(store.money(row.amountKyat)).font(store.journalFont(.title, weight: .bold))
                                Text(row.date).font(.subheadline)
                            }
                            NavigationLink(store.text("Edit entry", "စာရင်းပြင်မည်")) { TransactionEditor(transaction: row) }
                            Spacer()
                        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    ContentUnavailableView(store.text("No entries yet", "စာရင်း မရှိသေးပါ"), systemImage: "list.bullet.rectangle").frame(maxWidth: .infinity)
                }
            }
        }
        .foregroundStyle(PeekTheme.ink).background(PeekTheme.ground)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showSearch) { TransactionsView(addEntry: { add(.add) }) }
        .onChange(of: month) { _, _ in selectedID = nil }
        .task(id: month + (store.isOffline ? "-offline" : "-online")) { await store.refreshLedgerCarry(for: month) }
        .sheet(isPresented: $chooseMonth) {
            NavigationStack {
                List(months, id: \.self) { candidate in
                    Button { month = candidate; chooseMonth = false } label: {
                        HStack { Label(store.monthTitle(candidate), systemImage: "calendar"); Spacer(); if month == candidate { Image(systemName: "checkmark") } }
                    }.accessibilityAddTraits(month == candidate ? .isSelected : [])
                }.navigationTitle(store.text("Choose month", "လ ရွေးပါ"))
            }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $balanceDetails) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(store.monthTitle(month)).font(store.journalFont(.headline, weight: .semibold))
                        PeekCard {
                            LedgerAmountLine(label: store.text("Carried over", "လက်ကျန်သယ်လာငွေ"), amount: carry.map(store.money) ?? store.text("Unconfirmed", "အတည်မပြုရသေးပါ"))
                            LedgerAmountLine(label: store.text("Income", "ဝင်ငွေ"), amount: store.money(income))
                            LedgerAmountLine(label: store.text("Spending", "အသုံးစရိတ်"), amount: store.money(spent))
                            Divider()
                            LedgerAmountLine(label: amountLabel, amount: store.money(balance))
                            if carry == nil, !store.isOffline {
                                Button(store.text("Retry carryover lookup", "သယ်လာငွေကို ပြန်ယူမည်")) {
                                    let requestedMonth = month
                                    Task { await store.refreshLedgerCarry(for: requestedMonth) }
                                }
                            }
                        }
                    }.padding(20)
                }.background(PeekTheme.ground).navigationTitle(store.text("Balance breakdown", "လက်ကျန်ငွေ အသေးစိတ်"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(store.text("Done", "ပြီးပါပြီ")) { balanceDetails = false } }
            }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    private var heading: some View {
        Text(store.text("Transactions", "ငွေစာရင်း")).font(store.ledgerFont(size: 29, weight: .heavy, relativeTo: .title))
            .accessibilityAddTraits(.isHeader)
    }
    private var controls: some View {
        HStack(spacing: 5) {
            #if DEBUG
            if store.isDesignLab { DebugOverviewDataMenu() } else { syncLabel }
            #else
            syncLabel
            #endif
            if !wide {
                Button(action: openSettings) { glyph("PocketSettings") }
                    .accessibilityLabel(store.text("Settings", "ဆက်တင်")).accessibilityIdentifier("open-settings")
            }
            Button { showSearch = true } label: { glyph("PocketSearch") }
                .accessibilityLabel(store.text("Search entries", "စာရင်းရှာမည်")).accessibilityIdentifier("open-search")
        }.buttonStyle(.plain)
    }
    private func glyph(_ name: String) -> some View {
        Image(name).resizable().scaledToFit().frame(width: 20, height: 20).foregroundStyle(PeekTheme.accent)
            .frame(width: 44, height: 44).background(PeekTheme.raised, in: Circle())
    }
    private var syncLabel: some View {
        Button { Task { await store.sync() } } label: { Text(store.syncStatusText).font(store.journalFont(.caption, weight: .semibold)).foregroundStyle(PeekTheme.muted).frame(minHeight: 44) }
            .disabled(store.syncing || store.isDemo)
    }
    private func balanceLabel(_ label: String) -> some View {
        Text(label).font(store.journalFont(.subheadline, weight: .semibold)).foregroundStyle(PeekTheme.muted)
    }
    private var monthButton: some View {
        Button { chooseMonth = true } label: {
            HStack(spacing: 5) { Text(store.monthTitle(month, includeYear: String(month.prefix(4)) != String(Finance.month().prefix(4)))); Image(systemName: "chevron.down").font(.caption2) }
                .font(store.journalFont(.subheadline, weight: .semibold)).frame(minHeight: 44)
        }.foregroundStyle(PeekTheme.accent).accessibilityIdentifier("statement-month")
    }
    private func figure(_ digits: String) -> some View {
        Text(digits).font(store.ledgerFont(size: 48, weight: .heavy, relativeTo: .largeTitle)).tracking(-1.6)
    }
    private var unit: some View { Text(store.text("Ks", "ကျပ်")).font(store.journalFont(.title3, weight: .semibold)).foregroundStyle(PeekTheme.muted) }
    private var firstExpense: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.text("Add your first expense", "ပထမဆုံး အသုံးစရိတ် ထည့်ပါ")).font(store.journalFont(.title2, weight: .bold))
            Text(store.text("Your spending and balance will appear here.", "သုံးငွေနှင့် လက်ကျန်ကို ဒီမှာ ကြည့်နိုင်ပါတယ်။")).foregroundStyle(PeekTheme.muted)
            firstAction(.expense, "keyboard", store.text("Type an entry", "ရိုက်ထည့်မည်"))
            firstAction(.scan, "text.viewfinder", store.text("Scan a receipt", "ပြေစာဖတ်မည်"))
            firstAction(.voice, "mic", store.text("Say it", "အသံဖြင့်ထည့်မည်"))
        }
    }
    private func firstAction(_ route: EntryRoute, _ symbol: String, _ title: String) -> some View {
        Button { add(route) } label: {
            HStack { Label(title, systemImage: symbol); Spacer(); Image(systemName: "chevron.right") }
                .frame(minHeight: 44)
        }.foregroundStyle(PeekTheme.accent)
    }
}

private struct DatedLedger: View {
    @EnvironmentObject private var store: AppStore
    let rows: [TransactionDTO]
    let select: ((String) -> Void)?
    let selectedID: String?
    let browse: () -> Void

    var body: some View {
        let entries = activityGroups(rows).prefix(8)
        let byDay = Dictionary(grouping: entries, by: { $0.first?.date ?? "" })
        VStack(alignment: .leading, spacing: 12) {
            ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                VStack(spacing: 0) {
                    let all = rows.filter { $0.date == day }
                    let net = store.amount(all, type: .income) - store.amount(all, type: .expense)
                    LedgerAmountLine(label: dayLabel(day), amount: (net > 0 ? "+" : "") + store.money(net))
                        .font(store.journalFont(.caption, weight: .semibold)).foregroundStyle(PeekTheme.muted).padding(.bottom, 5)
                    ForEach(byDay[day] ?? [], id: \.first?.clientId) { group in
                        if let first = group.first {
                            if let select {
                                Button { select(first.clientId) } label: {
                                    if first.receiptId != nil { ReceiptLedgerRow(rows: group) }
                                    else { LedgerRow(transaction: first) }
                                }
                                .background(selectedID == first.clientId ? PeekTheme.raised : Color.clear)
                            } else { ActivityLink(row: first, group: group) }
                            Divider()
                        }
                    }
                }
            }
            Button(store.text("All entries", "ငွေစာရင်းအားလုံး"), action: browse).frame(minHeight: 44).foregroundStyle(PeekTheme.accent)
        }.buttonStyle(.plain)
    }
    private func dayLabel(_ iso: String) -> String {
        if iso == Finance.date() { return store.text("Today", "ယနေ့") }
        if iso == Finance.date(Date().addingTimeInterval(-86400)) { return store.text("Yesterday", "မနေ့က") }
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian); format.timeZone = TimeZone(identifier: "Asia/Yangon")
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        guard let day = format.date(from: iso) else { return iso }
        format.locale = store.displayLocale; format.setLocalizedDateFormatFromTemplate("MMMd")
        return format.string(from: day)
    }
}

struct TransactionsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @State private var search = ""
    @State private var filter = "all"
    @State private var owner = ""
    var addEntry: () -> Void

    private var days: [(date: String, groups: [[TransactionDTO]])] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let byDay = Dictionary(grouping: store.transactions, by: \.date)
        return byDay.keys.sorted(by: >).compactMap { date in
            let groups = activityGroups(byDay[date] ?? []).filter { group in
                group.contains { row in
                    (filter == "all" || row.type.rawValue == filter) &&
                    (query.isEmpty || [row.description, row.category, store.categoryTitle(row.category), row.merchant ?? "", row.date]
                        .contains { $0.localizedCaseInsensitiveContains(query) })
                }
            }
            return groups.isEmpty ? nil : (date, groups)
        }
    }

    var body: some View {
        List {
            let sections = days
            Picker(store.text("Show entries", "စာရင်းရွေးမည်"), selection: $filter) {
                Text(store.text("All", "အားလုံး")).tag("all")
                Text(store.text("Expenses", "အသုံးစရိတ်")).tag("expense")
                Text(store.text("Income", "ဝင်ငွေ")).tag("income")
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if sections.isEmpty {
                if store.transactions.isEmpty {
                    ContentUnavailableView {
                        Label(store.text("No activity yet", "ငွေစာရင်း မရှိသေးပါ"), systemImage: "list.bullet.rectangle")
                    } description: {
                        Text(store.text("Add an expense or income to get started.", "စတင်ရန် အသုံးစရိတ် သို့မဟုတ် ဝင်ငွေ ထည့်ပါ။"))
                    } actions: {
                        Button(store.text("Add entry", "စာရင်းထည့်"), action: addEntry)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView(
                        store.text("No matching entries", "ကိုက်ညီတဲ့ စာရင်း မရှိပါ"),
                        systemImage: "magnifyingglass",
                        description: Text(store.text("Try another search or filter.", "အခြားစာလုံးဖြင့် ရှာပါ။"))
                    )
                }
            }
            ForEach(sections, id: \.date) { day in
                Section {
                    ForEach(day.groups, id: \.first?.clientId) { group in
                        if let row = group.first {
                            ActivityLink(row: row, group: group)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        let deleteOwner = owner
                                        Task { await store.delete(group, owner: deleteOwner) }
                                    } label: { Label(store.text("Delete", "ဖျက်မည်"), systemImage: "trash") }
                                }
                        }
                    }
                } header: {
                    let rows = day.groups.flatMap { $0 }
                    let net = store.amount(rows, type: .income) - store.amount(rows, type: .expense)
                    HStack {
                        Text(dayLabel(day.date)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text((net > 0 ? "+" : "") + store.money(net)).monospacedDigit()
                    }
                }.listRowBackground(PeekTheme.surface)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(PeekTheme.ground)
        .navigationTitle(store.text("All entries", "ငွေစာရင်းအားလုံး"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: store.text("Search transactions", "ငွေစာရင်းရှာမည်"))
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.sync() }
        .task { if owner.isEmpty { owner = store.session?.user.id ?? "" } }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(store.text("All entries", "ငွေစာရင်းအားလုံး"))
                    .font(store.journalFont(.title2, weight: .medium))
                    .foregroundStyle(PeekTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ToolbarItem(placement: .primaryAction) {
                if !search.isEmpty {
                    Button(store.text("Clear search", "ရှင်းမည်")) { search = "" }
                }
            }
        }
    }

    private func dayLabel(_ date: String) -> String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return date }
        var localCalendar = calendar
        localCalendar.timeZone = timeZone
        guard let value = localCalendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return date }
        let now = Date()
        var format = Date.FormatStyle().month(.abbreviated).day().locale(store.displayLocale)
        if !localCalendar.isDate(value, equalTo: now, toGranularity: .year) { format = format.year() }
        let label = value.formatted(format)
        if localCalendar.isDate(value, inSameDayAs: now) { return store.text("Today", "ဒီနေ့") + " · " + label }
        if localCalendar.isDateInYesterday(value) { return store.text("Yesterday", "မနေ့က") + " · " + label }
        return label
    }

}

private func activityGroups(_ rows: [TransactionDTO]) -> [[TransactionDTO]] {
    let groups = Dictionary(grouping: rows) { $0.receiptId ?? $0.clientId }
    return rows.compactMap { row in
        let group = groups[row.receiptId ?? row.clientId]
        return group?.first?.clientId == row.clientId ? group : nil
    }
}

private struct ActivityLink: View {
    let row: TransactionDTO
    let group: [TransactionDTO]

    var body: some View {
        NavigationLink {
            if let receipt = row.receiptId { ReceiptDetailView(receiptID: receipt) }
            else { TransactionEditor(transaction: row) }
        } label: {
            if row.receiptId != nil { ReceiptLedgerRow(rows: group) }
            else { LedgerRow(transaction: row) }
        }
    }
}

struct LedgerRow: View {
    @EnvironmentObject private var store: AppStore
    let transaction: TransactionDTO
    var body: some View {
        let state = store.snapshot?.transactions.first(where: { $0.id == transaction.clientId })?.state
        EntryLine(title: transaction.description, detail: store.categoryTitle(transaction.category),
                  category: transaction.category, amount: (transaction.type == .expense ? "−" : "+") + store.money(transaction.amountKyat),
                  income: transaction.type == .income,
                  source: transaction.source == .voice ? "mic" : transaction.source == .scan ? "receipt" : nil,
                  status: store.isDemo || state == nil || state == .synced ? nil : store.text(state == .failed ? "Needs attention" : "Waiting to sync", state == .failed ? "စစ်ဆေးရန်လို" : "ချိတ်ဆက်ရန်ကျန်"))
    }
}

private struct ReceiptLedgerRow: View {
    @EnvironmentObject private var store: AppStore
    let rows: [TransactionDTO]
    var body: some View {
        EntryLine(title: rows.first?.merchant ?? store.text("Receipt", "ပြေစာ"),
                  detail: store.text("Receipt", "ပြေစာ") + " · \(rows.count) " + store.text(rows.count == 1 ? "entry" : "entries", "စာရင်း"),
                  category: nil, amount: "−" + store.money(store.amount(rows, type: .expense)), income: false)
    }
}

private struct LedgerAmountLine: View {
    let label: String
    let amount: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).fixedSize()
                Spacer(minLength: 0)
                Text(amount).fontWeight(.semibold).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).fixedSize(horizontal: false, vertical: true)
                Text(amount).fontWeight(.semibold).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}

private struct EntryLine: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let detail: String
    let category: String?
    let amount: String
    let income: Bool
    var source: String?
    var status: String?
    var body: some View {
        HStack(spacing: 12) {
            if let category { PeekCategoryBadge(category: category) }
            else {
                Image("PocketReceipt").resizable().scaledToFit().frame(width: 18, height: 18)
                    .foregroundStyle(PeekTheme.accent).frame(width: 38, height: 38)
                    .background(PeekTheme.raised, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
            }
            if size.isAccessibilitySize {
                stackedEntry
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        descriptionBlock.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        value.fixedSize()
                    }
                    stackedEntry
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private var descriptionBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.semibold)).lineLimit(2)
                .accessibilityLabel(title)
            HStack(spacing: 5) {
                Text(detail).lineLimit(2).accessibilityLabel(detail)
                if let source { Image(systemName: source) }
            }.font(.footnote).foregroundStyle(PeekTheme.muted)
            if let status { Text(status).font(.caption2).foregroundStyle(PeekTheme.muted) }
        }
    }

    private var stackedEntry: some View {
        VStack(alignment: .leading, spacing: 4) {
            descriptionBlock
            value.fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var value: some View {
        Text(amount).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(income ? PeekTheme.accent : PeekTheme.ink)
    }
}

private struct SpendingCard: View {
    @EnvironmentObject private var store: AppStore

    let currentMonth: String
    let rows: [TransactionDTO]
    private var today: String { Finance.date() }
    private var isCurrentMonth: Bool { currentMonth == String(today.prefix(7)) }
    private var currentDay: Int { isCurrentMonth ? (Int(today.suffix(2)) ?? 1) : currentMonthDays }
    private var chartDays: Int { max(currentMonthDays, previous.isEmpty ? 0 : previousMonthDays) }
    private var monthCalendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!; return calendar }
    private var monthStart: Date {
        let fields = currentMonth.split(separator: "-").compactMap { Int($0) }
        return monthCalendar.date(from: DateComponents(year: fields.first ?? 2000, month: fields.last ?? 1, day: 1)) ?? Date()
    }
    private var priorStart: Date { monthCalendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart }
    private var priorMonth: String {
        let fields = monthCalendar.dateComponents([.year, .month], from: priorStart)
        return String(format: "%04d-%02d", fields.year ?? 2000, fields.month ?? 1)
    }
    private var currentMonthDays: Int { monthCalendar.range(of: .day, in: .month, for: monthStart)?.count ?? 31 }
    private var previousMonthDays: Int { monthCalendar.range(of: .day, in: .month, for: priorStart)?.count ?? 31 }
    private var current: [TransactionDTO] { rows.filter { $0.type == .expense && $0.date.hasPrefix(currentMonth) && $0.date <= today } }
    private var previous: [TransactionDTO] { rows.filter { $0.type == .expense && $0.date.hasPrefix(priorMonth) } }
    private var currentSeries: String { store.monthTitle(currentMonth) }
    private var previousSeries: String { store.monthTitle(priorMonth) }
    private var comparison: String {
        let spent = store.amount(current, type: .expense)
        guard !previous.isEmpty else {
            return store.monthTitle(currentMonth) + " · " + store.money(spent)
        }
        if !isCurrentMonth {
            return currentSeries + " · " + store.money(spent) + "\n" +
                previousSeries + " · " + store.money(store.amount(previous, type: .expense))
        }
        let lastBySameDay = cumulative(previous, day: min(currentDay, previousMonthDays))
        let difference = spent - lastBySameDay
        if difference == 0 { return store.text("The same as last month by the same day.", "ပြီးခဲ့တဲ့လ ဒီရက်အထိ သုံးငွေနဲ့ တူပါတယ်။") }
        return store.money(abs(difference)) + store.text(difference > 0 ? " more than last month by the same day." : " less than last month by the same day.", difference > 0 ? " ပိုသုံးထားပါတယ်၊ ပြီးခဲ့တဲ့လ ဒီရက်အထိ သုံးငွေထက်။" : " လျော့သုံးထားပါတယ်၊ ပြီးခဲ့တဲ့လ ဒီရက်အထိ သုံးငွေထက်။")
    }
    @State private var byCategory = false
    @State private var expandedCategories = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { spendingTitle.fixedSize(); Spacer(); spendingModes.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { spendingTitle; spendingModes }
            }
            if byCategory {
                let categories = groups
                if categories.isEmpty {
                    Text(store.text("No expenses in the selected month.", "ရွေးထားသောလတွင် အသုံးစရိတ် မရှိပါ။"))
                        .font(.subheadline).foregroundStyle(PeekTheme.muted)
                } else {
                    let marked = Array(categories.enumerated())
                    let sum = max(1, store.amount(current, type: .expense))
                    VStack(spacing: 12) {
                        ForEach(expandedCategories ? marked[...] : marked.prefix(4), id: \.element.0) { item in
                            VStack(spacing: 5) {
                                LedgerAmountLine(label: store.categoryTitle(item.element.0), amount: store.money(item.element.1))
                                    .font(store.journalFont(.subheadline, weight: .semibold))
                                ProgressView(value: min(1, Double(item.element.1) / Double(sum)))
                                    .tint(tone(item.offset)).accessibilityHidden(true)
                            }
                        }
                        if categories.count > 4 {
                            Button(expandedCategories ? store.text("Show less", "လျှော့ပြရန်") : store.text("All categories", "အမျိုးအစားအားလုံး")) {
                                expandedCategories.toggle()
                            }.font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }
                }
            } else {
                Text(store.money(store.amount(current, type: .expense)) + store.text(" spent", " သုံးပြီး"))
                    .font(store.journalFont(.headline, weight: .bold))
                paceChart
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let todayX = width * CGFloat(currentDay) / CGFloat(chartDays)
                    ZStack(alignment: .topLeading) {
                        if !isCurrentMonth || todayX > 76 { Text(axisDay(1)) }
                        if !isCurrentMonth || todayX < width - 76 {
                            Text(axisDay(chartDays)).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        if isCurrentMonth {
                            Text(store.text("Today", "ယနေ့")).frame(width: 72)
                                .offset(x: max(0, min(width - 72, todayX - 36)))
                        }
                    }.font(.caption).foregroundStyle(PeekTheme.muted)
                }.frame(height: axisHeight)
                if !previous.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { chartLegend }
                        VStack(alignment: .leading, spacing: 6) { chartLegend }
                    }
                    .font(.caption).foregroundStyle(PeekTheme.muted)
                }
                Text(comparison).font(.footnote).foregroundStyle(PeekTheme.muted)
            }
        }.padding(.bottom, 6)
    }

    @ScaledMetric(relativeTo: .caption) private var axisHeight: CGFloat = 20
    private var spendingTitle: some View {
        Text(store.text("Spending", "အသုံးစရိတ်")).font(store.journalFont(.title2, weight: .bold))
            .accessibilityAddTraits(.isHeader)
    }
    private var spendingModes: some View {
        HStack(spacing: 5) {
            modeButton(false, store.text("Total", "စုစုပေါင်း"))
            modeButton(true, store.text("By category", "အမျိုးအစား"))
        }
    }
    private func modeButton(_ category: Bool, _ title: String) -> some View {
        Button { byCategory = category } label: {
            Text(title).font(store.journalFont(.footnote, weight: .semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .foregroundStyle(byCategory == category ? Color.white : PeekTheme.ink)
                .background(byCategory == category ? PeekTheme.forest : PeekTheme.raised, in: Capsule())
                .frame(minHeight: 44)
        }.buttonStyle(.plain).accessibilityAddTraits(byCategory == category ? .isSelected : [])
    }
    private func tone(_ index: Int) -> Color {
        let palette = [PeekTheme.accent, PeekTheme.chartCoral, PeekTheme.sage, Color(hex: 0xBD9C59), Color(hex: 0x8795A7)]
        return palette[index % palette.count]
    }

    @ViewBuilder private var chartLegend: some View {
        Label(currentSeries, systemImage: "line.diagonal")
            .labelStyle(.titleAndIcon)
            .foregroundStyle(PeekTheme.chartCoral)
        Label(previousSeries, systemImage: "ellipsis")
    }

    private func axisDay(_ day: Int) -> String {
        let numeral = day.formatted(.number.locale(store.displayLocale))
        let formatter = DateFormatter()
        formatter.locale = store.displayLocale
        formatter.timeZone = monthCalendar.timeZone
        formatter.dateFormat = "MMM"
        return formatter.string(from: monthStart) + " " + numeral
    }

    private var paceChart: some View {
        let todayDay = min(currentDay, currentMonthDays)
        let currentAmounts = runningTotals(current, through: todayDay)
        let previousAmounts = previous.isEmpty ? [] : runningTotals(previous, through: previousMonthDays)
        return Chart {
            ForEach(currentAmounts.indices, id: \.self) { day in
                LineMark(x: .value("Day", day), y: .value("Spent", currentAmounts[day]), series: .value("Month", currentSeries))
                    .foregroundStyle(PeekTheme.chartCoral)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(previousAmounts.indices, id: \.self) { day in
                LineMark(x: .value("Day", day), y: .value("Spent", previousAmounts[day]), series: .value("Month", previousSeries))
                    .foregroundStyle(PeekTheme.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1.25, dash: [2, 5]))
            }
            PointMark(x: .value("Day", todayDay), y: .value("Spent", currentAmounts.last ?? 0))
                .foregroundStyle(PeekTheme.chartCoral).symbolSize(42)
        }
        .chartXScale(domain: 0...chartDays)
        .chartYScale(domain: 0...Double(max(1, max(currentAmounts.last ?? 0, previousAmounts.last ?? 0))) * 1.12)
        .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
        .frame(height: 103)
        .overlay(alignment: .bottom) { Rectangle().fill(PeekTheme.line).frame(height: 1).allowsHitTesting(false) }
        .accessibilityLabel(store.text("Cumulative spending", "နေ့အလိုက် စုစုပေါင်းသုံးငွေ") + " · " + currentSeries + " / " + previousSeries)
        .accessibilityValue(comparison)
    }

    private func runningTotals(_ rows: [TransactionDTO], through lastDay: Int) -> [Int64] {
        let byDay = Dictionary(grouping: rows) { Int($0.date.suffix(2)) ?? 0 }
        var total: Int64 = 0
        return [0] + (1...lastDay).map { day in
            total = min(Finance.maxKyat, total + store.amount(byDay[day] ?? [], type: .expense))
            return total
        }
    }

    private var groups: [(String, Int64)] {
        let byCategory = Dictionary(grouping: current, by: \.category)
        let totals: [(String, Int64)] = byCategory.map { ($0.key, store.amount($0.value, type: .expense)) }
        return totals.sorted { first, second in
            if first.1 == second.1 { return first.0 < second.0 }
            return first.1 > second.1
        }
    }
    private func cumulative(_ rows: [TransactionDTO], day: Int) -> Int64 { store.amount(rows.filter { (Int($0.date.suffix(2)) ?? 32) <= day }, type: .expense) }
}
