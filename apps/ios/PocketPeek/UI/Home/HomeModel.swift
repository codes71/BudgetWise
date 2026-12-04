import SwiftUI
import PocketPeekCore

// The numbers and groupings behind the Home screens. Everything here is built once per data change and kept in
// a `HomeCache`, so scrolling and unrelated store updates (sync flags, banners) never redo the work.

/// One line of activity: a single entry, or every entry saved from one receipt.
struct ActivityGroup: Identifiable, Equatable {
    let rows: [TransactionDTO]
    let income: Int64
    let expense: Int64
    /// The worst sync state among the rows: failed beats pending beats synced.
    let state: SyncState

    var id: String { rows.first?.clientId ?? "" }
    var first: TransactionDTO? { rows.first }
    var date: String { rows.first?.date ?? "" }
    var receiptID: String? { rows.first?.receiptId }
    var itemCount: Int { rows.reduce(0) { $0 + ($1.items?.count ?? 0) } }
}

enum HomeMath {
    /// The same saturating sum as `AppStore.amount(_:type:)`, usable off the main actor.
    static func amount(_ rows: [TransactionDTO], type: TransactionType) -> Int64 {
        rows.reduce(0) { result, row in
            guard row.type == type else { return result }
            let sum = result.addingReportingOverflow(row.amountKyat)
            return sum.overflow ? Finance.maxKyat : min(sum.partialValue, Finance.maxKyat)
        }
    }

    /// `AppStore.transactions` orders by date, then creation time. Entries made in the same second have no
    /// order of their own there, so settle them by id: every screen then lists them the same way.
    static func ordered(_ rows: [TransactionDTO]) -> [TransactionDTO] {
        rows.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.clientId < $1.clientId
        }
    }

    static func clamp(_ value: Int64) -> Int64 { min(Finance.maxKyat, max(-Finance.maxKyat, value)) }

    /// Receipt rows collapse into one group at the place of their first row. Order is kept. O(n).
    static func groups(_ rows: [TransactionDTO], states: [String: SyncState]) -> [ActivityGroup] {
        var order: [String] = []
        var byKey: [String: [TransactionDTO]] = [:]
        for row in rows {
            let key = row.receiptId ?? row.clientId
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(row)
        }
        return order.compactMap { key in
            guard let rows = byKey[key], !rows.isEmpty else { return nil }
            var state = SyncState.synced
            for row in rows {
                switch states[row.clientId] ?? .synced {
                case .failed: state = .failed
                case .pending: if state != .failed { state = .pending }
                case .synced: break
                }
            }
            return ActivityGroup(rows: rows, income: amount(rows, type: .income), expense: amount(rows, type: .expense), state: state)
        }
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    static func firstDay(of month: String) -> Date? {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1))
    }

    static func daysInMonth(_ month: String) -> Int {
        guard let start = firstDay(of: month) else { return 30 }
        return calendar.range(of: .day, in: .month, for: start)?.count ?? 30
    }

    static func month(_ month: String, adding value: Int) -> String {
        guard let start = firstDay(of: month), let moved = calendar.date(byAdding: .month, value: value, to: start) else { return month }
        let parts = calendar.dateComponents([.year, .month], from: moved)
        return String(format: "%04d-%02d", parts.year ?? 2000, parts.month ?? 1)
    }

    static func year(of month: String) -> Int { Int(month.prefix(4)) ?? 2000 }
}

/// Turns `yyyy-MM-dd` into the labels the lists show. Make one per build: it owns its date formatters.
struct DayLabeler {
    private let parser = DateFormatter()
    private let dayMonth = DateFormatter()
    private let dayMonthYear = DateFormatter()
    private let weekday = DateFormatter()
    private let today: String
    private let yesterday: String
    private let todayWord: String
    private let yesterdayWord: String

    @MainActor init(store: AppStore) {
        let zone = TimeZone(identifier: "Asia/Yangon") ?? .current
        let calendar = Calendar(identifier: .gregorian)
        parser.calendar = calendar; parser.timeZone = zone
        parser.locale = Locale(identifier: "en_US_POSIX"); parser.dateFormat = "yyyy-MM-dd"
        for (formatter, template) in [(dayMonth, "dMMM"), (dayMonthYear, "dMMMy"), (weekday, "EEE")] {
            formatter.calendar = calendar; formatter.timeZone = zone; formatter.locale = store.displayLocale
            formatter.setLocalizedDateFormatFromTemplate(template)
        }
        if store.language != "my" {
            // The design writes English dates day first ("3 Dec"), whatever the region's habit.
            dayMonth.dateFormat = "d MMM"; dayMonthYear.dateFormat = "d MMM y"
        }
        today = Finance.date()
        yesterday = Finance.date(Date().addingTimeInterval(-86_400))
        todayWord = store.text("Today", "ဒီနေ့")
        yesterdayWord = store.text("Yesterday", "မနေ့က")
    }

    /// "3 Dec", with the year when it is not this year.
    func date(_ iso: String) -> String {
        guard let date = parser.date(from: iso) else { return iso }
        return (iso.prefix(4) == today.prefix(4) ? dayMonth : dayMonthYear).string(from: date)
    }

    /// "Today", "Yesterday" or "3 Dec": the short form beside a category.
    func short(_ iso: String) -> String {
        if iso == today { return todayWord }
        if iso == yesterday { return yesterdayWord }
        return date(iso)
    }

    /// "Today · 3 Dec" or "Tue · 1 Dec": the day header of a list.
    func header(_ iso: String) -> String {
        guard let date = parser.date(from: iso) else { return iso }
        let lead = iso == today ? todayWord : iso == yesterday ? yesterdayWord : weekday.string(from: date)
        return lead + " · " + self.date(iso)
    }
}

/// Remembers the last value built for a key. Held in `@State`, so it lives as long as its screen.
@MainActor final class HomeCache<Key: Equatable, Value> {
    private var key: Key?
    private var value: Value?

    func value(for key: Key, build: () -> Value) -> Value {
        if self.key == key, let value { return value }
        let built = build()
        self.key = key; value = built
        return built
    }
}

// MARK: Month summary (Overview and Balance breakdown)

struct MonthSummary {
    enum Period { case past, current, future }

    let month: String
    let period: Period
    let income: Int64
    let spent: Int64
    /// `nil` while the carried-over amount is not confirmed. It is never treated as zero for display.
    let carry: Int64?
    let plan: MonthPlan?
    let hasAnyEntries: Bool
    let entryCount: Int
    let recent: [ActivityGroup]
    /// Spending by category, largest first.
    let categories: [(name: String, amount: Int64)]
    let daysInMonth: Int
    /// Days still to pay for, today included. Zero for a past month.
    let daysLeft: Int

    /// The money this month had to spend: income plus a confirmed carry-over.
    var available: Int64 { income + (carry ?? 0) }
    /// What is left (or the net of income and spending while the carry-over is unknown). Negative when overspent.
    var left: Int64 { available - spent }
    var carryConfirmed: Bool { carry != nil }
    var overspent: Bool { left < 0 }

    /// The share of the available money that is spent. `nil` when there is nothing to measure against.
    var spentRatio: Double? {
        guard available > 0 else { return nil }
        return Double(spent) / Double(available)
    }

    /// A daily allowance requires a confirmed carry-over. Overspending leaves zero to spend.
    var perDayLeft: Int64? {
        guard carryConfirmed else { return nil }
        guard left > 0 else { return 0 }
        switch period {
        case .past: return 0
        case .current: return left / Int64(max(1, daysLeft))
        case .future: return left / Int64(max(1, daysInMonth))
        }
    }

    /// The average spent per day of a finished month.
    var perDaySpent: Int64 { spent / Int64(max(1, daysInMonth)) }
}

extension AppStore {
    func homeStates() -> [String: SyncState] {
        guard !isDemo, let snapshot else { return [:] }
        var states: [String: SyncState] = [:]
        for row in snapshot.transactions where !row.deleted && row.state != .synced { states[row.id] = row.state }
        return states
    }

    func monthSummary(for month: String, recentLimit: Int = 5) -> MonthSummary {
        let all = HomeMath.ordered(transactions)
        let rows = all.filter { $0.date.hasPrefix(month) }
        let balance = ledgerBalance(in: month)
        let today = Finance.date()
        let current = String(today.prefix(7))
        let period: MonthSummary.Period = month < current ? .past : month > current ? .future : .current
        let days = HomeMath.daysInMonth(month)
        let dayOfMonth = Int(today.suffix(2)) ?? 1
        let expenses = rows.filter { $0.type == .expense }
        let totals = Dictionary(grouping: expenses, by: \.category).map { (name: $0.key, amount: HomeMath.amount($0.value, type: .expense)) }
        let groups = HomeMath.groups(rows, states: homeStates())
        return MonthSummary(
            month: month, period: period, income: balance.income, spent: balance.spending, carry: balance.carryover,
            plan: monthPlans.first { $0.month == month }, hasAnyEntries: !all.isEmpty, entryCount: rows.count,
            recent: Array(groups.prefix(recentLimit)),
            categories: totals.sorted { $0.amount == $1.amount ? $0.name < $1.name : $0.amount > $1.amount },
            daysInMonth: days, daysLeft: period == .current ? max(1, days - dayOfMonth + 1) : 0)
    }

    /// "67%" in the display digits. Very large shares stop at 999%.
    func percent(_ ratio: Double) -> String {
        let safe = ratio.isFinite ? max(0, ratio) : 0
        let capped = min(safe, 9.99)
        let text = capped.formatted(.percent.precision(.fractionLength(0)).locale(displayLocale))
        return safe > 9.99 ? ">" + text : text
    }

    func count(_ value: Int) -> String { value.formatted(.number.locale(displayLocale)) }

    /// "5 items" or "2 entries" for a receipt group.
    func receiptDetail(_ group: ActivityGroup) -> String {
        let items = group.itemCount
        if items > 0 { return text(items == 1 ? "1 item" : "\(count(items)) items", "ပစ္စည်း \(count(items)) ခု") }
        let entries = group.rows.count
        return text(entries == 1 ? "1 entry" : "\(count(entries)) entries", "စာရင်း \(count(entries)) ခု")
    }

    func receiptTitle(_ group: ActivityGroup) -> String {
        let merchant = (group.first?.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return merchant.isEmpty ? text("Receipt", "ပြေစာ") : text("\(merchant) receipt", "\(merchant) ပြေစာ")
    }

    func entryTitle(_ row: TransactionDTO) -> String {
        let title = row.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? categoryTitle(row.category) : title
    }

    /// The words for an entry that has not reached the server. `nil` when it is synced (or in demo mode).
    func syncBadge(_ state: SyncState) -> String? {
        switch state {
        case .synced: nil
        case .pending: text("Waiting to sync", "ချိတ်ဆက်ရန်ကျန်")
        case .failed: text("Needs attention", "စစ်ဆေးရန်လို")
        }
    }
}
