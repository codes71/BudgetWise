import Foundation

public enum TransactionType: String, Codable, CaseIterable, Sendable { case expense, income }
public enum TransactionSource: String, Codable, CaseIterable, Sendable { case manual, voice, scan, web }
public enum SyncState: String, Codable, Sendable { case pending, synced, failed }

public struct EntryItem: Codable, Equatable, Sendable, Identifiable {
    public var name: String
    public var quantity: Int
    public var unitPrice: Int64
    public var id: String { name }
    public var amount: Int64 { Int64(quantity).multipliedReportingOverflow(by: unitPrice).partialValue }
    public init(name: String, quantity: Int = 1, unitPrice: Int64) {
        self.name = name; self.quantity = quantity; self.unitPrice = unitPrice
    }
}

public struct TransactionInput: Codable, Equatable, Sendable, Identifiable {
    public var clientId: String
    public var type: TransactionType
    public var amount: Int64
    public var category: String
    public var description: String
    public var date: String
    public var source: TransactionSource
    public var transcript: String?
    public var receiptId: String?
    public var merchant: String?
    public var items: [EntryItem]?
    public var id: String { clientId }
    public init(clientId: String = UUID().uuidString.lowercased(), type: TransactionType, amount: Int64,
                category: String, description: String, date: String, source: TransactionSource = .manual,
                transcript: String? = nil, receiptId: String? = nil, merchant: String? = nil, items: [EntryItem]? = nil) {
        self.clientId = clientId; self.type = type; self.amount = amount; self.category = category
        self.description = description; self.date = date; self.source = source; self.transcript = transcript
        self.receiptId = receiptId; self.merchant = merchant; self.items = items
    }
}

public struct TransactionDTO: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var clientId: String
    public var type: TransactionType
    public var amount: Double
    public var category: String
    public var description: String
    public var date: String
    public var source: TransactionSource
    public var transcript: String?
    public var receiptId: String?
    public var merchant: String?
    public var items: [EntryItem]?
    public var createdAt: String
    public var updatedAt: String
    public var amountKyat: Int64 { Finance.roundedKyat(amount) ?? 0 }
    public init(id: String, clientId: String, type: TransactionType, amount: Double, category: String,
                description: String, date: String, source: TransactionSource = .manual, transcript: String? = nil,
                receiptId: String? = nil, merchant: String? = nil, items: [EntryItem]? = nil,
                createdAt: String = Finance.timestamp(), updatedAt: String = Finance.timestamp()) {
        self.id = id; self.clientId = clientId; self.type = type; self.amount = amount; self.category = category
        self.description = description; self.date = date; self.source = source; self.transcript = transcript
        self.receiptId = receiptId; self.merchant = merchant; self.items = items
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }
    public init(input: TransactionInput) {
        self.init(id: "local:" + input.clientId, clientId: input.clientId, type: input.type, amount: Double(input.amount),
                  category: input.category, description: input.description, date: input.date, source: input.source,
                  transcript: input.transcript, receiptId: input.receiptId, merchant: input.merchant, items: input.items)
    }
}

public struct User: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var email: String
    public var fullName: String?
    public init(id: String, email: String, fullName: String? = nil) { self.id = id; self.email = email; self.fullName = fullName }
}
public struct AuthGrant: Codable, Equatable, Sendable {
    public var token: String
    public var expiresAt: String
    public var user: User
    public init(token: String, expiresAt: String, user: User) { self.token = token; self.expiresAt = expiresAt; self.user = user }
}
public struct Budget: Codable, Equatable, Sendable, Identifiable {
    public var category: String
    public var limit: Double
    public var id: String { category }
    public init(category: String, limit: Double) { self.category = category; self.limit = limit }
}
public struct MonthShare: Codable, Equatable, Sendable, Identifiable {
    public var category: String
    public var limit: Int64
    public var id: String { category }
    public init(category: String, limit: Int64) { self.category = category; self.limit = limit }
}
public struct EndCheck: Codable, Equatable, Sendable {
    public var onHand: Double
    public var checkedAt: String
    public init(onHand: Double, checkedAt: String) { self.onHand = onHand; self.checkedAt = checkedAt }
}
public struct MonthPlanInput: Codable, Equatable, Sendable {
    public var newMoney: Int64
    public var carriedOver: Int64
    public var shares: [MonthShare]
    public init(newMoney: Int64, carriedOver: Int64, shares: [MonthShare] = []) {
        self.newMoney = newMoney; self.carriedOver = carriedOver; self.shares = shares
    }
}
public struct MonthPlan: Codable, Equatable, Sendable, Identifiable {
    public var month: String
    public var newMoney: Double
    public var carriedOver: Double
    public var shares: [Budget]
    public var endCheck: EndCheck?
    public var updatedAt: String
    public var id: String { month }
    public var total: Double { newMoney + carriedOver }
    public init(month: String, newMoney: Double, carriedOver: Double, shares: [Budget] = [], endCheck: EndCheck? = nil, updatedAt: String = Finance.timestamp()) {
        self.month = month; self.newMoney = newMoney; self.carriedOver = carriedOver; self.shares = shares
        self.endCheck = endCheck; self.updatedAt = updatedAt
    }
}
public struct ScanItem: Codable, Equatable, Sendable {
    public var name: String
    public var amount: Int64
    public var quantity: Int?
    public var unitPrice: Int64?
    public init(name: String, amount: Int64, quantity: Int? = nil, unitPrice: Int64? = nil) {
        self.name = name; self.amount = amount; self.quantity = quantity; self.unitPrice = unitPrice
    }
}
public struct DraftEntry: Codable, Equatable, Sendable, Identifiable {
    public var type: TransactionType
    public var amount: Double
    public var category: String
    public var description: String
    public var date: String
    public var dateGuessed: Bool?
    public var reference: String?
    public var clientId: String?
    public var items: [ScanItem]?
    public var id: String { clientId ?? "\(type.rawValue):\(date):\(description):\(amount)" }
    public init(type: TransactionType, amount: Double, category: String, description: String, date: String,
                dateGuessed: Bool? = nil, reference: String? = nil, clientId: String? = nil, items: [ScanItem]? = nil) {
        self.type = type; self.amount = amount; self.category = category; self.description = description
        self.date = date; self.dateGuessed = dateGuessed; self.reference = reference; self.clientId = clientId; self.items = items
    }
    public func transaction(source: TransactionSource, receiptId: String? = nil, merchant: String? = nil, transcript: String? = nil) throws -> TransactionInput {
        guard let kyat = Finance.roundedKyat(amount), kyat > 0 else { throw ValidationError.invalidAmount }
        let mapped = items?.map { EntryItem(name: $0.name, quantity: $0.quantity ?? 1, unitPrice: $0.unitPrice ?? $0.amount) }
        let result = TransactionInput(clientId: clientId ?? UUID().uuidString.lowercased(), type: type, amount: kyat,
                                      category: type == .income ? "Income" : category, description: description, date: date,
                                      source: source, transcript: transcript, receiptId: receiptId, merchant: merchant, items: mapped)
        try Finance.validate(result)
        return result
    }
}
public struct ScanResult: Codable, Equatable, Sendable {
    public var kind: String
    public var reason: String?
    public var currency: String?
    public var merchant: String?
    public var date: String?
    public var total: Double?
    public var entries: [DraftEntry]
    public init(kind: String, reason: String? = nil, currency: String? = nil, merchant: String? = nil, date: String? = nil, total: Double? = nil, entries: [DraftEntry] = []) {
        self.kind = kind; self.reason = reason; self.currency = currency; self.merchant = merchant
        self.date = date; self.total = total; self.entries = entries
    }
}
public struct VoiceQuestion: Codable, Equatable, Sendable {
    public var metric: String
    public var category: String?
    public var from: String
    public var to: String
    public init(metric: String, category: String? = nil, from: String, to: String) { self.metric = metric; self.category = category; self.from = from; self.to = to }
}
public struct VoiceResult: Codable, Equatable, Sendable {
    public var intent: String
    public var heard: String
    public var entries: [DraftEntry]
    public var question: VoiceQuestion?
    public init(intent: String, heard: String = "", entries: [DraftEntry] = [], question: VoiceQuestion? = nil) {
        self.intent = intent; self.heard = heard; self.entries = entries; self.question = question
    }
}

public enum ValidationError: Error, LocalizedError, Equatable {
    case invalidAmount, invalidDate, invalidClientID, invalidText, invalidItems, invalidBudget, accountDeleted, entryGone, busy
    public var errorDescription: String? {
        switch self {
        case .invalidAmount: return "Enter a whole-kyat amount above zero."
        case .invalidDate: return "Choose a valid calendar date."
        case .invalidClientID: return "This entry has an invalid identifier."
        case .invalidText: return "Check the category and description."
        case .invalidItems: return "Check the receipt item names, quantities and prices."
        case .invalidBudget: return "The budget split must fit the total, with each category listed once."
        case .accountDeleted: return "This account has been deleted."
        case .entryGone: return "This entry changed or was deleted. Refresh and try again."
        case .busy: return "A sync is already running."
        }
    }
}
public enum Finance {
    public static let maxKyat: Int64 = 9_007_199_254_740_991
    public static let builtInCategories = ["Groceries", "Utilities", "Entertainment", "Transport", "Housing", "Health", "Food and Drink Item", "Other"]
    public static func timestamp(_ date: Date = Date()) -> String { ISO8601DateFormatter().string(from: date) }
    public static func parseTimestamp(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]; return formatter.date(from: text)
    }
    public static func date(_ value: Date = Date()) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = TimeZone(identifier: "Asia/Yangon")
        formatter.dateFormat = "yyyy-MM-dd"; return formatter.string(from: value)
    }
    public static func month(_ value: Date = Date()) -> String { String(date(value).prefix(7)) }
    public static func validDate(_ text: String) -> Bool {
        guard text.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return false }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        guard let value = formatter.date(from: text) else { return false }; return formatter.string(from: value) == text
    }
    public static func validMonth(_ text: String) -> Bool { validDate(text + "-01") }
    public static func roundedKyat(_ value: Double) -> Int64? {
        guard value.isFinite, value >= 0, value <= Double(maxKyat) else { return nil }; return Int64(value.rounded(.toNearestOrAwayFromZero))
    }
    public static func parseKyat(_ text: String, allowZero: Bool = false) -> Int64? {
        var number = String(text.unicodeScalars.map { scalar -> Character in
            if (0x1040...0x1049).contains(scalar.value) { return Character(UnicodeScalar(scalar.value - 0x1040 + 48)!) }
            return Character(scalar)
        }).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Like Android, pasted bank amounts can carry a currency label and a zero-only fraction.
        // Entry values remain nonnegative; direction belongs to the income/expense control.
        for currency in ["ks.", "ks", "ကျပ်"] where number.hasPrefix(currency) {
            number = String(number.dropFirst(currency.count)).trimmingCharacters(in: .whitespacesAndNewlines); break
        }
        for currency in ["ks.", "ks", "ကျပ်"] where number.hasSuffix(currency) {
            number = String(number.dropLast(currency.count)).trimmingCharacters(in: .whitespacesAndNewlines); break
        }
        var lakh = false
        for unit in ["lakhs", "lakh", "သိန်း"] {
            if number.hasPrefix(unit) {
                guard !lakh else { return nil }; lakh = true
                number = String(number.dropFirst(unit.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if number.hasSuffix(unit) {
                guard !lakh else { return nil }; lakh = true
                number = String(number.dropLast(unit.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), !parts[0].isEmpty else { return nil }
        let wholeText = String(parts[0])
        let plain = wholeText.range(of: "^[0-9]+$", options: .regularExpression) != nil
        let grouped = wholeText.range(of: "^[0-9]{1,3}(,[0-9]{3})+$", options: .regularExpression) != nil
        guard plain || grouped else { return nil }
        let wholeDigits = wholeText.replacingOccurrences(of: ",", with: "").drop(while: { $0 == "0" })
        guard let whole = Int64(wholeDigits.isEmpty ? "0" : String(wholeDigits)) else { return nil }
        var fraction: Int64 = 0
        if parts.count == 2 {
            let raw = String(parts[1])
            guard !raw.isEmpty, raw.range(of: "^[0-9]+$", options: .regularExpression) != nil else { return nil }
            if lakh {
                // Five decimal lakh places equal whole kyat. Extra trailing zeros do not change that value.
                let significant = String(raw.reversed().drop(while: { $0 == "0" }).reversed())
                guard significant.count <= 5 else { return nil }
                fraction = Int64(significant + String(repeating: "0", count: 5 - significant.count)) ?? 0
            } else {
                guard raw.count <= 2, raw.allSatisfy({ $0 == "0" }) else { return nil }
            }
        }
        let scale: Int64 = lakh ? 100_000 : 1
        guard whole <= (maxKyat - fraction) / scale else { return nil }
        let amount = whole * scale + fraction
        guard amount >= (allowZero ? 0 : 1) else { return nil }; return amount
    }
    public static func formatKyat(_ amount: Int64) -> String {
        // Match Android's Money.kt independently of OS locale and NumberFormatter behavior.
        let raw = String(amount)
        let digits = Array(amount < 0 ? String(raw.dropFirst()) : raw)
        var grouped = amount < 0 ? "−" : ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { grouped += "," }
            grouped.append(digit)
        }
        return grouped + " Ks"
    }
    /// The mobile API's JavaScript/Zod limits count UTF-16 units. Keep whole user-perceived characters so neither
    /// surrogate pairs nor Burmese combining sequences are cut when preparing a bounded recognition result.
    public static func apiPrefix(_ text: String, maxUTF16: Int) -> String {
        guard maxUTF16 > 0 else { return "" }
        var result = ""; var used = 0
        for character in text {
            let units = String(character).utf16.count
            guard units <= maxUTF16 - used else { break }
            result.append(character); used += units
        }
        return result
    }
    public static func validate(_ input: TransactionInput) throws {
        guard isUUIDv4(input.clientId), input.receiptId.map(isUUIDv4) ?? true else { throw ValidationError.invalidClientID }
        guard input.amount > 0, input.amount <= maxKyat else { throw ValidationError.invalidAmount }
        guard validDate(input.date) else { throw ValidationError.invalidDate }
        guard !input.category.isEmpty, input.category.utf16.count <= 60, !input.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              input.description.utf16.count <= 200, (input.transcript?.utf16.count ?? 0) <= 2000, input.source != .web,
              input.merchant.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf16.count <= 100 }) ?? true else { throw ValidationError.invalidText }
        guard (input.items?.count ?? 0) <= 100, input.items?.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.utf16.count <= 120 && (1...999).contains($0.quantity) && $0.unitPrice >= 0 && $0.unitPrice <= maxKyat }) ?? true else { throw ValidationError.invalidItems }
    }
    public static func validate(_ plan: MonthPlanInput) throws {
        guard plan.newMoney >= 0, plan.carriedOver >= 0, plan.newMoney <= maxKyat, plan.carriedOver <= maxKyat,
              plan.newMoney <= maxKyat - plan.carriedOver, plan.newMoney + plan.carriedOver > 0,
              plan.shares.count <= 50, Set(plan.shares.map(\.category)).count == plan.shares.count else { throw ValidationError.invalidBudget }
        var split: Int64 = 0
        for share in plan.shares {
            guard !share.category.isEmpty, share.category.utf16.count <= 60, share.limit > 0, share.limit <= maxKyat - split else { throw ValidationError.invalidBudget }
            split += share.limit
        }
        guard split <= plan.newMoney + plan.carriedOver else { throw ValidationError.invalidBudget }
    }
    public static func isUUIDv4(_ text: String) -> Bool {
        text.range(of: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$", options: .regularExpression) != nil
    }
}
