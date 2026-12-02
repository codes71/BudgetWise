import Foundation
import UserNotifications
import PocketPeekCore

/// One morning reminder per account/month, plus one explicitly requested reminder tonight.
/// Scheduling receipts prevent routine sync from repeatedly posting a month that was already reminded.
@MainActor
final class ReminderService: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((String) -> Void)?
    var onOpenMonth: ((String, String) -> Void)?
    private var epochs: [String: UUID] = [:]
    private var activeOwnerID: String?
    private var pendingOpen: (owner: String, month: String)?
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private let maximumPending = 64
    private nonisolated static let prefix = "month-end."

    override init() { super.init(); center.delegate = self }

    /// Called only after an explicit user action. Background scheduling never requests permission.
    func enable(ownerID: String, months: [MonthPlan], language: String, tonight: Bool = false) async throws {
        let operation = begin(ownerID)
        let allowed = try await center.requestAuthorization(options: [.alert, .sound])
        guard epochs[ownerID] == operation else { throw CancellationError() }
        guard allowed else { throw ReminderError.denied }
        if tonight {
            guard let month = months.filter({ Finance.validMonth($0.month) && $0.month < Finance.month() && $0.endCheck == nil }).map(\.month).max() else {
                throw ReminderError.noEndedMonth
            }
            guard ReminderCalendar.tonight(after: Date()) != nil else { throw ReminderError.tonightPassed }
            if let fire = readHistory(ownerID)[month + ".tonight"], fire <= Date() { throw ReminderError.alreadyRemindedTonight }
        }
        await apply(ownerID: ownerID, months: months, language: language, tonight: tonight, operation: operation)
    }

    func remindTonight(ownerID: String, months: [MonthPlan], language: String) async throws {
        try await enable(ownerID: ownerID, months: months, language: language, tonight: true)
    }

    /// Sign-out and account switching preserve delivery history. Account deletion may erase it explicitly.
    func cancel(ownerID: String, forgetHistory: Bool = false) async {
        let operation = begin(ownerID)
        if activeOwnerID == ownerID { activeOwnerID = nil }
        if pendingOpen?.owner == ownerID { pendingOpen = nil }
        let requests = await center.pendingNotificationRequests()
        guard epochs[ownerID] == operation else { return }
        center.removePendingNotificationRequests(withIdentifiers: requests.filter { belongs($0, to: ownerID) }.map(\.identifier))
        let delivered = await center.deliveredNotifications()
        guard epochs[ownerID] == operation else { return }
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter { belongs($0.request, to: ownerID) }.map { $0.request.identifier })
        if forgetHistory { defaults.removeObject(forKey: historyKey(ownerID)) }
        else {
            // A reminder cancelled before its trigger did not get a chance to post. Preserve only past attempts.
            saveHistory(readHistory(ownerID).filter { $0.value <= Date() }, ownerID: ownerID)
        }
    }

    func schedule(ownerID: String, months: [MonthPlan], language: String, tonight: Bool = false) async {
        let operation = begin(ownerID)
        await apply(ownerID: ownerID, months: months, language: language, tonight: tonight, operation: operation)
    }

    /// Allows a cold-start notification to wait until its account's local data has loaded.
    func takePendingMonth(ownerID: String) -> String? {
        guard let link = pendingOpen, link.owner == ownerID else { return nil }
        pendingOpen = nil
        return link.month
    }

    private func begin(_ ownerID: String) -> UUID {
        let operation = UUID()
        epochs[ownerID] = operation
        return operation
    }

    private func apply(ownerID: String, months: [MonthPlan], language: String, tonight: Bool, operation: UUID) async {
        let settings = await center.notificationSettings()
        guard epochs[ownerID] == operation else { return }
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
        activeOwnerID = ownerID
        let requests = await center.pendingNotificationRequests()
        guard epochs[ownerID] == operation else { return }
        let own = requests.filter { belongs($0, to: ownerID) }
        // Rebuild only this owner's requests. Each new request has an operation-specific ID, so cancelling
        // an older asynchronous schedule cannot accidentally remove a newer request for the same month.
        center.removePendingNotificationRequests(withIdentifiers: own.map(\.identifier))
        let delivered = await center.deliveredNotifications()
        guard epochs[ownerID] == operation else { return }
        let now = Date()
        let currentMonth = Finance.month(now)
        let unchecked = months.filter { Finance.validMonth($0.month) && $0.endCheck == nil }
        let validMonths = Set(unchecked.map(\.month))
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter {
            belongs($0.request, to: ownerID) && !validMonths.contains($0.request.content.userInfo["month"] as? String ?? "")
        }.map { $0.request.identifier })

        var history = readHistory(ownerID)
        // Migrate any notifications delivered by an earlier build, avoiding a duplicate morning reminder.
        for notification in delivered where belongs(notification.request, to: ownerID) {
            guard let month = notification.request.content.userInfo["month"] as? String, Finance.validMonth(month) else { continue }
            let kind = notification.request.content.userInfo["kind"] as? String ?? "daily"
            let key = month + "." + kind
            if history[key] == nil { history[key] = notification.date }
        }
        var candidates: [ReminderCandidate] = []
        let previousMonth = ReminderCalendar.previousMonth(currentMonth)
        let unique = Dictionary(unchecked.map { ($0.month, $0) }, uniquingKeysWith: { first, _ in first }).values
        for plan in unique {
            let dailyKey = plan.month + ".daily"
            if let existing = history[dailyKey] {
                if existing > now { candidates.append(.init(month: plan.month, kind: "daily", fire: existing)) }
            } else if plan.month >= previousMonth, let fire = ReminderCalendar.daily(month: plan.month, after: now) {
                // Android's daily worker asks about the immediately preceding month. Old backlog plans
                // do not all generate notifications at once; current/future plans fire only after they end.
                candidates.append(.init(month: plan.month, kind: "daily", fire: fire))
            }
            let tonightKey = plan.month + ".tonight"
            if let existing = history[tonightKey], existing > now, plan.month < currentMonth {
                candidates.append(.init(month: plan.month, kind: "tonight", fire: existing))
            }
        }
        if tonight, let plan = unique.filter({ $0.month < currentMonth }).max(by: { $0.month < $1.month }),
           history[plan.month + ".tonight"] == nil, let fire = ReminderCalendar.tonight(after: now) {
            candidates.append(.init(month: plan.month, kind: "tonight", fire: fire))
        }
        let capacity = max(0, maximumPending - requests.filter { !belongs($0, to: ownerID) }.count)
        candidates.sort { $0.fire == $1.fire ? $0.month > $1.month : $0.fire < $1.fire }
        for candidate in candidates.prefix(capacity) {
            guard epochs[ownerID] == operation else { return }
            let content = UNMutableNotificationContent()
            content.title = language == "my" ? "လကုန်ငွေစာရင်း စစ်ကြည့်ပါ" : "Check your month-end balance"
            content.body = language == "my" ? "\(candidate.month) လက်ကျန်ငွေကို Pocket Peek တွင် စစ်ကြည့်ပါ။" : "Compare your remaining cash with your \(candidate.month) Pocket Peek plan."
            content.sound = .default
            content.threadIdentifier = "month-end." + ownerID + "." + candidate.month
            content.userInfo = ["ownerID": ownerID, "month": candidate.month, "kind": candidate.kind]
            var components = ReminderCalendar.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: candidate.fire)
            components.timeZone = ReminderCalendar.calendar.timeZone
            let identifier = Self.prefix + operation.uuidString + "." + candidate.month + "." + candidate.kind
            let request = UNNotificationRequest(identifier: identifier, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            do {
                try await center.add(request)
                guard epochs[ownerID] == operation else {
                    center.removePendingNotificationRequests(withIdentifiers: [identifier])
                    return
                }
                history[candidate.month + "." + candidate.kind] = candidate.fire
                saveHistory(history, ownerID: ownerID)
            } catch {
                // Do not record a failed attempt as delivered. A later foreground sync can retry it.
            }
        }
        guard epochs[ownerID] == operation else { return }
        saveHistory(history, ownerID: ownerID)
    }

    private func belongs(_ request: UNNotificationRequest, to ownerID: String) -> Bool {
        request.identifier.hasPrefix(Self.prefix) && request.content.userInfo["ownerID"] as? String == ownerID
    }
    private func historyKey(_ ownerID: String) -> String {
        "month-end.history." + Data(ownerID.utf8).base64EncodedString()
    }
    private func readHistory(_ ownerID: String) -> [String: Date] {
        guard let data = defaults.data(forKey: historyKey(ownerID)), let decoded = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
        return decoded
    }
    private func saveHistory(_ history: [String: Date], ownerID: String) {
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: historyKey(ownerID)) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.identifier.hasPrefix(Self.prefix),
              let owner = response.notification.request.content.userInfo["ownerID"] as? String, !owner.isEmpty,
              let month = response.notification.request.content.userInfo["month"] as? String,
              Finance.validMonth(month), month < Finance.month() else { return }
        await MainActor.run {
            pendingOpen = (owner, month)
            onOpenMonth?(owner, month)
            onOpen?(owner)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard notification.request.identifier.hasPrefix(Self.prefix),
              let owner = notification.request.content.userInfo["ownerID"] as? String,
              let month = notification.request.content.userInfo["month"] as? String,
              Finance.validMonth(month), month < Finance.month() else { return [] }
        return await MainActor.run { owner == activeOwnerID ? [.banner, .sound] : [] }
    }

    enum ReminderError: LocalizedError {
        case denied, noEndedMonth, tonightPassed, alreadyRemindedTonight
        var errorDescription: String? {
            switch self {
            case .denied: return "Allow notifications for Pocket Peek in iPhone Settings to receive month-end reminders."
            case .noEndedMonth: return "There is no unchecked ended month to remind you about tonight."
            case .tonightPassed: return "Tonight's reminder window has ended. The normal month-end reminder stays enabled."
            case .alreadyRemindedTonight: return "The extra reminder for this month was already scheduled. Open Budgets to check the month."
            }
        }
    }
}

private struct ReminderCandidate {
    var month: String
    var kind: String
    var fire: Date
}

/// Budget dates and triggers use the app's canonical Yangon calendar, including when the phone travels.
private enum ReminderCalendar {
    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Yangon")!
        return value
    }
    static func previousMonth(_ month: String) -> String {
        guard let start = start(month), let date = calendar.date(byAdding: .month, value: -1, to: start) else { return month }
        return Finance.month(date)
    }
    static func daily(month: String, after now: Date) -> Date? {
        guard let first = start(month), let ended = calendar.date(byAdding: .month, value: 1, to: first) else { return nil }
        let base = max(now, ended)
        guard var candidate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) else { return nil }
        if candidate <= now { candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate }
        return candidate > now && candidate >= ended ? candidate : nil
    }
    static func tonight(after now: Date) -> Date? {
        guard let target = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now),
              let end = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now) else { return nil }
        let candidate = target > now ? target : now.addingTimeInterval(5)
        return candidate < end ? candidate : nil
    }
    private static func start(_ month: String) -> Date? {
        guard Finance.validMonth(month) else { return nil }
        let fields = month.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: fields[0], month: fields[1], day: 1))
    }
}
