import Foundation
import PocketPeekCore

// Saved in the account's draft directory. Keep existing field names and optional IDs.
struct EntryDraft: Codable {
    var clientID: String? = UUID().uuidString.lowercased()
    var type: TransactionType = .expense
    var amount = ""
    var category = "Other"
    var description = ""
    var date = Finance.date()
    var items: [EntryItem] = []

    static func key(for type: TransactionType) -> String { "manual." + type.rawValue }

    @MainActor
    static func restore(type: TransactionType, owner: String, store: AppStore) -> EntryDraft {
        let key = key(for: type)
        var restored = store.loadDraft(Self.self, owner: owner, key: key)
        if restored == nil, let legacy = store.loadDraft(Self.self, owner: owner, key: "manual"),
           legacy.type == type, store.saveDraft(legacy, owner: owner, key: key) {
            restored = legacy
            store.clearDraft(owner: owner, key: "manual")
        }
        if var draft = restored {
            if let id = draft.clientID, store.transactions.contains(where: { $0.clientId == id }) {
                store.clearDraft(owner: owner, key: key)
            } else {
                if draft.clientID == nil { draft.clientID = UUID().uuidString.lowercased() }
                return draft
            }
        }
        let category = store.categories.contains("Food and Drink Item") ? "Food and Drink Item" : store.categories.first ?? "Other"
        return EntryDraft(type: type, category: category)
    }

    mutating func updateItems(_ updated: [EntryItem]) {
        defer { items = updated }
        guard !items.isEmpty, let previous = Finance.parseKyat(amount),
              let total = adjustedEntryAmount(previous, before: items, after: updated), total > 0 else { return }
        amount = String(total)
    }

    @MainActor
    func save(owner: String, store: AppStore, editing original: TransactionDTO? = nil,
              receiptBaseline: [TransactionDTO] = []) async throws {
        guard let value = Finance.parseKyat(amount), Finance.validDate(date), date <= Finance.date() else {
            throw ValidationError.invalidAmount
        }
        if let original {
            guard store.transactions.first(where: { $0.clientId == original.clientId }) == original else {
                throw ValidationError.entryGone
            }
        } else if !store.saveDraft(self, owner: owner, key: Self.key(for: type)) {
            throw APIError.invalidResponse
        }
        var id = clientID ?? UUID().uuidString.lowercased()
        if let original, original.source == .scan, original.receiptId == nil { id = original.clientId }
        let input = TransactionInput(
            clientId: id, type: type, amount: value, category: type == .income ? "Income" : category,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines), date: date,
            source: original?.source == .web ? .manual : original?.source ?? .manual,
            transcript: original?.transcript, receiptId: type == .income ? nil : original?.receiptId,
            merchant: type == .income ? nil : original?.merchant, items: type == .income || items.isEmpty ? nil : items
        )
        try Finance.validate(input)
        var inputs = [input]
        var replaced = original.map { [$0.clientId] } ?? []
        if let original, original.receiptId != nil, type == .expense, date != original.date {
            for sibling in receiptBaseline where sibling.clientId != original.clientId {
                inputs.append(TransactionInput(
                    type: sibling.type, amount: sibling.amountKyat, category: sibling.category,
                    description: sibling.description, date: date, source: sibling.source == .web ? .manual : sibling.source,
                    transcript: sibling.transcript, receiptId: sibling.receiptId, merchant: sibling.merchant, items: sibling.items
                ))
                replaced.append(sibling.clientId)
            }
        }
        try await store.save(inputs, owner: owner, replacing: replaced,
                             expected: original.map { receiptBaseline.isEmpty ? [$0] : receiptBaseline },
                             offerUndoForNewEntries: original == nil)
        if original == nil { store.clearDraft(owner: owner, key: Self.key(for: type)) }
    }
}

func entryItemTotal(_ items: [EntryItem]) -> Int64? {
    var total: Int64 = 0
    for item in items {
        guard (1...999).contains(item.quantity), item.unitPrice >= 0 else { return nil }
        let line = Int64(item.quantity).multipliedReportingOverflow(by: item.unitPrice)
        guard !line.overflow else { return nil }
        let sum = total.addingReportingOverflow(line.partialValue)
        guard !sum.overflow, sum.partialValue <= Finance.maxKyat else { return nil }
        total = sum.partialValue
    }
    return total
}

func adjustedEntryAmount(_ amount: Int64, before: [EntryItem], after: [EntryItem]) -> Int64? {
    guard let old = entryItemTotal(before), let new = entryItemTotal(after) else { return nil }
    let result = amount.addingReportingOverflow(new - old)
    guard !result.overflow, (0...Finance.maxKyat).contains(result.partialValue) else { return nil }
    return result.partialValue
}

struct StartingIncome: Codable {
    var clientID = UUID().uuidString.lowercased()
    var amount = ""
    var source = "Salary"

    static let draftKey = "onboarding-income"

    @MainActor
    func save(owner: String, store: AppStore) async throws {
        guard owner == store.session?.user.id else { throw ValidationError.accountDeleted }
        guard let value = Finance.parseKyat(amount) else { throw ValidationError.invalidAmount }
        let description: String
        switch source {
        case "Salary": description = store.text("Salary", "လစာ")
        case "Shop": description = store.text("Shop", "ဆိုင်")
        case "Family": description = store.text("Family", "မိသားစု")
        default: description = store.text("Other", "အခြား")
        }
        let input = TransactionInput(clientId: clientID, type: .income, amount: value,
                                     category: "Income", description: description, date: Finance.date())
        // Retain the same client ID if the app closes between writing the entry and finishing setup.
        guard store.saveDraft(self, owner: owner, key: Self.draftKey) else { throw APIError.invalidResponse }
        try await store.save([input], owner: owner)
    }
}
