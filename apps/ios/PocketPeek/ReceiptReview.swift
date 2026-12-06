import Foundation
import PocketPeekCore

struct ReviewEntry: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var clientID: String?
    var selected = true
    var type: TransactionType
    var amount: String
    var category: String
    var description: String
    var date: String
    var guessed: Bool
    var items: [EntryItem]
    var duplicate = false

    init(_ entry: DraftEntry, duplicate: Bool = false) {
        clientID = entry.clientId ?? UUID().uuidString.lowercased()
        type = entry.type
        amount = String(Finance.roundedKyat(entry.amount) ?? 0)
        category = entry.category
        description = entry.description
        date = entry.date
        guessed = entry.dateGuessed ?? false
        items = entry.items?.map { EntryItem(name: $0.name, quantity: $0.quantity ?? 1, unitPrice: $0.unitPrice ?? $0.amount) } ?? []
        self.duplicate = duplicate
        selected = !duplicate
    }

    mutating func updateItems(_ updated: [EntryItem]) {
        defer { items = updated }
        guard let previous = Finance.parseKyat(amount, allowZero: true),
              let total = adjustedEntryAmount(previous, before: items, after: updated) else { return }
        amount = String(total)
        if total == 0 { selected = false }
    }
}

// The same state is used for both voice and scanned drafts on disk.
struct ReviewState: Codable {
    var signature: String
    var entries: [ReviewEntry]
    var receiptID: String
    var combinedID: String?
    var editedTranscript: String?

    static func draftKey(source: TransactionSource, existingReceipt: [TransactionDTO]) -> String? {
        guard let first = existingReceipt.first else { return source.rawValue + "-review" }
        guard let receiptID = first.receiptId.flatMap(UUID.init(uuidString:)) else { return nil }
        return "receipt-edit-" + receiptID.uuidString.lowercased()
    }

    /// Compares restored review content with the scan, ignoring generated row IDs and automatic duplicate checks.
    func hasCorrections(comparedWith original: [DraftEntry]) -> Bool {
        guard entries.count == original.count else { return true }
        return zip(entries, original).contains { reviewed, scanned in
            var expected = ReviewEntry(scanned, duplicate: reviewed.duplicate)
            expected.id = reviewed.id
            expected.clientID = reviewed.clientID
            return reviewed != expected
        }
    }

    @MainActor
    static func restore(entries original: [DraftEntry], owner: String, source: TransactionSource,
                        receipt: ScanResult?, transcript: String?, existingReceipt: [TransactionDTO], store: AppStore) -> Self {
        let signature = source.rawValue + (receipt?.merchant ?? "") + original.map(\.id).joined(separator: "|")
            + existingReceipt.map(\.updatedAt).joined(separator: "|")
        let restored = draftKey(source: source, existingReceipt: existingReceipt).flatMap { key in
            store.loadDraft(Self.self, owner: owner, key: key)
        }
        var state: Self
        if let restored, restored.signature == signature {
            state = restored
            if source == .voice, state.editedTranscript == nil { state.editedTranscript = transcript ?? "" }
        } else {
            let entries = original.map { entry in
                var reviewed = ReviewEntry(entry)
                if !existingReceipt.isEmpty { reviewed.clientID = UUID().uuidString.lowercased() }
                return reviewed
            }
            state = Self(signature: signature, entries: entries,
                         receiptID: existingReceipt.first?.receiptId ?? UUID().uuidString.lowercased(),
                         combinedID: nil, editedTranscript: source == .voice ? transcript ?? "" : nil)
        }
        if state.combinedID == nil { state.combinedID = UUID().uuidString.lowercased() }
        let existing = Set(store.transactions.map(\.clientId)).subtracting(existingReceipt.map(\.clientId))
        for index in state.entries.indices {
            let id = state.entries[index].clientID ?? UUID().uuidString.lowercased()
            state.entries[index].clientID = id
            if existing.contains(id) {
                state.entries[index].duplicate = true
                state.entries[index].selected = false
            }
        }
        return state
    }

    var selectedTotal: Int64? {
        var total: Int64 = 0
        for entry in entries where entry.selected {
            guard let amount = Finance.parseKyat(entry.amount) else { return nil }
            let next = total.addingReportingOverflow(amount)
            guard !next.overflow, next.partialValue <= Finance.maxKyat else { return nil }
            total = next.partialValue
        }
        return total
    }

    mutating func moveItem(from index: Int, item itemIndex: Int, to category: String, merchant: String?) throws {
        guard entries.indices.contains(index), entries[index].items.indices.contains(itemIndex),
              entries[index].type == .expense, entries[index].category != category else { return }
        let item = entries[index].items[itemIndex]
        guard let itemAmount = entryItemTotal([item]), let sourceAmount = Finance.parseKyat(entries[index].amount) else {
            throw ValidationError.invalidItems
        }
        // Preserve receipt discounts when moving the only paid line in a category.
        let transfer = min(itemAmount, sourceAmount)
        guard transfer > 0 else { throw ValidationError.invalidAmount }
        let date = entries[index].date
        if let destination = entries.firstIndex(where: { $0.selected && $0.type == .expense && $0.category == category && $0.date == date }) {
            guard let previous = Finance.parseKyat(entries[destination].amount) else { return }
            let total = previous.addingReportingOverflow(transfer)
            guard !total.overflow, total.partialValue <= Finance.maxKyat else { throw ValidationError.invalidAmount }
            entries[destination].items.append(item)
            entries[destination].amount = String(total.partialValue)
        } else {
            let line = ScanItem(name: item.name, amount: itemAmount, quantity: item.quantity, unitPrice: item.unitPrice)
            entries.append(ReviewEntry(DraftEntry(type: .expense, amount: Double(transfer), category: category,
                                                  description: merchant ?? category, date: date, items: [line])))
        }
        entries[index].items.remove(at: itemIndex)
        entries[index].amount = String(sourceAmount - transfer)
        if sourceAmount == transfer { entries[index].selected = false }
    }

    mutating func mergeByCategory() throws {
        var merged: [ReviewEntry] = []
        for row in entries {
            if row.selected, let index = merged.firstIndex(where: { $0.selected && $0.type == row.type && $0.category == row.category && $0.date == row.date }),
               let amount = Finance.parseKyat(row.amount), let existing = Finance.parseKyat(merged[index].amount) {
                let combined = amount.addingReportingOverflow(existing)
                guard !combined.overflow, combined.partialValue <= Finance.maxKyat else { throw ValidationError.invalidAmount }
                merged[index].amount = String(combined.partialValue)
                merged[index].items += row.items
            } else {
                merged.append(row)
            }
        }
        entries = merged
    }

    @MainActor
    func save(owner: String, source: TransactionSource, receipt: ScanResult?, transcript: String?,
              existingReceipt: [TransactionDTO], combinedCategory: String? = nil,
              acceptMismatch: Bool = false, store: AppStore) async throws {
        guard store.session?.user.id == owner else { throw ValidationError.accountDeleted }
        let key = Self.draftKey(source: source, existingReceipt: existingReceipt)
        if let key, !store.saveDraft(self, owner: owner, key: key) { throw APIError.invalidResponse }
        let selected = entries.filter(\.selected)
        guard !selected.isEmpty else { return }
        guard let sum = selectedTotal else { throw ValidationError.invalidAmount }
        let isReceipt = receipt?.kind == "receipt"
        if isReceipt, let target = receipt?.total.flatMap(Finance.roundedKyat), target != sum, !acceptMismatch {
            throw ValidationError.invalidAmount
        }
        var inputs = try selected.map { row in
            guard let amount = Finance.parseKyat(row.amount), row.date <= Finance.date() else { throw ValidationError.invalidAmount }
            let input = TransactionInput(
                clientId: row.clientID ?? UUID().uuidString.lowercased(), type: row.type, amount: amount,
                category: row.type == .income ? "Income" : row.category, description: row.description.trimmingCharacters(in: .whitespacesAndNewlines),
                date: row.date, source: source, transcript: source == .voice ? Finance.apiPrefix(editedTranscript ?? transcript ?? "", maxUTF16: 2000) : transcript,
                receiptId: isReceipt && row.type == .expense ? receiptID : nil, merchant: isReceipt && row.type == .expense ? receipt?.merchant : nil,
                items: row.type == .income || row.items.isEmpty ? nil : row.items
            )
            try Finance.validate(input)
            return input
        }
        if isReceipt, let category = combinedCategory {
            guard let combinedID, let first = inputs.first, inputs.allSatisfy({ $0.type == .expense && $0.date == first.date }) else {
                throw ValidationError.invalidText
            }
            inputs = [TransactionInput(clientId: combinedID, type: .expense, amount: sum, category: category,
                                       description: receipt?.merchant ?? "Receipt", date: first.date, source: .scan,
                                       receiptId: receiptID, merchant: receipt?.merchant, items: inputs.flatMap { $0.items ?? [] })]
        }
        try await store.save(inputs, owner: owner, replacing: existingReceipt.map(\.clientId),
                             expected: existingReceipt.isEmpty ? nil : existingReceipt,
                             offerUndoForNewEntries: existingReceipt.isEmpty)
        if let key { store.clearDraft(owner: owner, key: key) }
        if existingReceipt.isEmpty { store.clearDraft(owner: owner, key: source.rawValue) }
    }
}
