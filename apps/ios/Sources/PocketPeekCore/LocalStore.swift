import Foundation

public struct LocalTransaction: Codable, Equatable, Sendable, Identifiable {
    public var transaction: TransactionDTO
    public var state: SyncState
    public var deleted: Bool
    public var failureMessage: String?
    public var id: String { transaction.clientId }
    public init(transaction: TransactionDTO, state: SyncState = .synced, deleted: Bool = false, failureMessage: String? = nil) {
        self.transaction = transaction; self.state = state; self.deleted = deleted; self.failureMessage = failureMessage
    }
}
public struct AccountSnapshot: Sendable {
    public var transactions: [LocalTransaction]
    public var categories: [String]
    public var budgets: [Budget]
    public var monthPlans: [MonthPlan]
    public var confirmedPlanRanges: [ClosedRange<String>]

    /// A successful range query with no plan confirms zero carry. A cache miss alone proves nothing.
    public func carriedOver(in month: String) -> Int64? {
        if let plan = monthPlans.first(where: { $0.month == month }) {
            return Finance.roundedKyat(plan.carriedOver)
        }
        return confirmedPlanRanges.contains(where: { $0.contains(month) }) ? 0 : nil
    }
    public var pendingCount: Int
    public var deletionConfirmed: Bool
}
internal enum OutboxKind: String, Codable { case create, delete, replace }
internal struct OutboxOperation: Codable, Sendable {
    var id = UUID().uuidString
    var kind: OutboxKind
    var clientID: String
    var input: TransactionInput?
    var serverID: String?
    var sent = false
    var dependsOn: [String] = []
    var replacementGroup: String?
    var original: TransactionDTO?
    var remoteDeleted: Bool?
    var restoreOriginal: Bool?
    var rejectedLocalCreate: Bool?
}
private struct AccountData: Codable {
    var transactions: [String: LocalTransaction] = [:]
    var outbox: [OutboxOperation] = []
    var categories = Finance.builtInCategories
    var budgets: [Budget] = []
    var monthPlans: [MonthPlan] = []
    // Optional so snapshots written by previous releases continue to decode.
    var confirmedPlanRanges: [ClosedRange<String>]?
    var cursor: String?
    var deletionConfirmed = false
    var drafts: [String: Data] = [:]
}
private struct DiskState: Codable { var version = 1; var accounts: [String: AccountData] = [:] }

/// One atomic file contains account partitions and their outboxes. A failed write never publishes memory changes.
public actor LocalStore {
    private let fileURL: URL
    private var disk: DiskState
    public init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("accounts.json")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            disk = try JSONDecoder().decode(DiskState.self, from: Data(contentsOf: fileURL))
        } else { disk = DiskState() }
    }
    public func snapshot(ownerID: String) -> AccountSnapshot {
        let account = disk.accounts[ownerID] ?? AccountData()
        return AccountSnapshot(transactions: account.transactions.values.sorted {
            $0.transaction.date == $1.transaction.date ? $0.transaction.updatedAt > $1.transaction.updatedAt : $0.transaction.date > $1.transaction.date
        }, categories: account.categories, budgets: account.budgets, monthPlans: account.monthPlans,
                               confirmedPlanRanges: account.confirmedPlanRanges ?? [], pendingCount: account.outbox.count, deletionConfirmed: account.deletionConfirmed)
    }
    @discardableResult public func add(ownerID: String, inputs: [TransactionInput]) throws -> [String] {
        try inputs.forEach(Finance.validate)
        return try update(ownerID) { account in
            var ids: [String] = []
            for input in inputs {
                if let existing = account.transactions[input.clientId], !existing.deleted { continue }
                let dependencies = account.outbox.filter { $0.clientID == input.clientId }.map(\.id)
                account.transactions[input.clientId] = LocalTransaction(transaction: TransactionDTO(input: input), state: .pending)
                account.outbox.append(OutboxOperation(kind: .create, clientID: input.clientId, input: input, dependsOn: dependencies))
                ids.append(input.clientId)
            }
            return ids
        }
    }
    /// Fresh-id replacements are accepted before originals are deleted. A caller retaining an original id (KPay)
    /// uses a durable delete/recreate operation, with the original retained for rollback on permanent rejection.
    @discardableResult public func replace(ownerID: String, oldClientIDs: [String], inputs: [TransactionInput], expected: [TransactionDTO]? = nil) throws -> [String] {
        try inputs.forEach(Finance.validate)
        return try update(ownerID) { account in
            guard !oldClientIDs.isEmpty, oldClientIDs.allSatisfy({ account.transactions[$0]?.deleted == false }) else { throw ValidationError.entryGone }
            guard Set(inputs.map(\.clientId)).count == inputs.count else { throw ValidationError.invalidClientID }
            if let expected {
                let expectedIDs = Set(expected.map(\.clientId))
                guard expectedIDs.count == expected.count, Set(oldClientIDs).isSubset(of: expectedIDs),
                      expected.allSatisfy({ account.transactions[$0.clientId]?.deleted == false && account.transactions[$0.clientId]?.transaction == $0 }) else { throw ValidationError.entryGone }
                // A receipt-wide edit must still refer to precisely the receipt the editor opened, even when only
                // one category is being replaced. Check membership and values inside the same disk transaction.
                for receiptID in Set(expected.compactMap(\.receiptId)) {
                    let actualMembers = Set(account.transactions.values.filter { !$0.deleted && $0.transaction.receiptId == receiptID }.map(\.id))
                    let expectedMembers = Set(expected.filter { $0.receiptId == receiptID }.map(\.clientId))
                    guard actualMembers == expectedMembers else { throw ValidationError.entryGone }
                }
            }
            let group = UUID().uuidString
            var created: [String] = []
            var savedIDs: [String] = []
            var retainedIDs = Set<String>()
            for input in inputs {
                if oldClientIDs.contains(input.clientId), let old = account.transactions[input.clientId] {
                    retainedIDs.insert(input.clientId); savedIDs.append(input.clientId)
                    if let index = account.outbox.firstIndex(where: { $0.clientID == input.clientId && $0.kind == .create && !$0.sent }) {
                        // No request can hold this input yet. Keep its id and dependency identity.
                        account.outbox[index].input = input
                        created.append(account.outbox[index].id)
                    } else if old.transaction.id.hasPrefix("local:"), !account.outbox.contains(where: { $0.clientID == input.clientId }) {
                        let operation = OutboxOperation(kind: .create, clientID: input.clientId, input: input, replacementGroup: group)
                        created.append(operation.id); account.outbox.append(operation)
                    } else {
                        let dependencies = account.outbox.filter { $0.clientID == input.clientId }.map(\.id)
                        let operation = OutboxOperation(kind: .replace, clientID: input.clientId, input: input,
                                                        serverID: old.transaction.id.hasPrefix("local:") ? nil : old.transaction.id,
                                                        dependsOn: dependencies, replacementGroup: group, original: old.transaction)
                        created.append(operation.id); account.outbox.append(operation)
                    }
                    account.transactions[input.clientId] = LocalTransaction(transaction: TransactionDTO(input: input), state: .pending)
                    continue
                }
                guard account.transactions[input.clientId] == nil else { throw ValidationError.entryGone }
                account.transactions[input.clientId] = LocalTransaction(transaction: TransactionDTO(input: input), state: .pending)
                let operation = OutboxOperation(kind: .create, clientID: input.clientId, input: input, replacementGroup: group)
                created.append(operation.id); savedIDs.append(input.clientId); account.outbox.append(operation)
            }
            for id in oldClientIDs where !retainedIDs.contains(id) { Self.enqueueDelete(id, account: &account, dependsOn: created, group: group) }
            return savedIDs
        }
    }
    public func delete(ownerID: String, clientIDs: [String], matching expected: [TransactionInput]? = nil) throws {
        try update(ownerID) { account in
            if let expected {
                guard expected.map(\.clientId) == clientIDs else { throw ValidationError.entryGone }
                for input in expected {
                    guard let row = account.transactions[input.clientId], !row.deleted,
                          let current = try? Self.input(row.transaction),
                          Self.comparableTransaction(current) == Self.comparableTransaction(input) else {
                        throw ValidationError.entryGone
                    }
                }
            }
            for id in clientIDs { Self.enqueueDelete(id, account: &account) }
        }
    }
    public func undoDelete(ownerID: String, clientIDs: [String]) throws {
        try update(ownerID) { account in
            for id in clientIDs {
                guard let row = account.transactions[id], row.deleted,
                      let operation = account.outbox.first(where: { $0.clientID == id && $0.kind == .delete }),
                      !operation.sent, operation.replacementGroup == nil else { throw ValidationError.entryGone }
            }
            for id in clientIDs {
                let operation = account.outbox.first { $0.clientID == id && $0.kind == .delete }
                let restoresFailedCreate = operation.map { Self.discardsRejectedCreate($0, account: account) } ?? false
                account.outbox.removeAll { $0.clientID == id && $0.kind == .delete }
                account.transactions[id]?.deleted = false
                if let input = operation?.input {
                    account.outbox.append(OutboxOperation(kind: .create, clientID: id, input: input))
                    account.transactions[id]?.state = .pending
                } else { account.transactions[id]?.state = restoresFailedCreate ? .failed : .synced }
            }
        }
    }
    public func retryFailed(ownerID: String, clientID: String) throws {
        try update(ownerID) { account in
            guard var row = account.transactions[clientID], row.state == .failed, !row.deleted else { throw ValidationError.entryGone }
            let input = try Self.input(row.transaction); row.state = .pending; row.failureMessage = nil
            account.transactions[clientID] = row
            if !account.outbox.contains(where: { $0.clientID == clientID }) { account.outbox.append(OutboxOperation(kind: .create, clientID: clientID, input: input)) }
        }
    }
    public func saveDraft(ownerID: String, key: String, data: Data?) throws {
        try update(ownerID) { $0.drafts[key] = data }
    }
    public func draft(ownerID: String, key: String) -> Data? { disk.accounts[ownerID]?.drafts[key] }
    public func cacheReferenceData(ownerID: String, categories: [String]? = nil, budgets: [Budget]? = nil, monthPlans: [MonthPlan]? = nil, monthRange: ClosedRange<String>? = nil) throws {
        try update(ownerID) { account in
            if let categories, !categories.isEmpty { account.categories = categories }
            if let budgets { account.budgets = budgets }
            if let monthPlans {
                if let monthRange {
                    account.monthPlans.removeAll { monthRange.contains($0.month) }
                    var union = monthRange
                    let disjoint = (account.confirmedPlanRanges ?? []).filter { range in
                        guard range.overlaps(monthRange) else { return true }
                        union = min(union.lowerBound, range.lowerBound)...max(union.upperBound, range.upperBound)
                        return false
                    }
                    account.confirmedPlanRanges = disjoint + [union]
                }
                var plans = Dictionary(uniqueKeysWithValues: account.monthPlans.map { ($0.month, $0) })
                for plan in monthPlans { plans[plan.month] = plan }; account.monthPlans = plans.values.sorted { $0.month < $1.month }
            }
        }
    }
    /// Confirmed server end check, optional idempotent adjustment and intent removal commit together.
    public func completeEndCheck(ownerID: String, plan: MonthPlan, adjustment: TransactionInput?, intentKey: String) throws {
        guard Finance.validMonth(plan.month), let check = plan.endCheck, Finance.roundedKyat(check.onHand) != nil,
              Finance.parseTimestamp(check.checkedAt) != nil, adjustment.map({ $0.date.hasPrefix(plan.month + "-") }) ?? true else { throw ValidationError.invalidBudget }
        if let adjustment { try Finance.validate(adjustment) }
        try update(ownerID) { account in
            account.monthPlans.removeAll { $0.month == plan.month }; account.monthPlans.append(plan)
            account.monthPlans.sort { $0.month < $1.month }
            if plan.month == Finance.month() { account.budgets = plan.shares }
            if let adjustment, account.transactions[adjustment.clientId] == nil {
                account.transactions[adjustment.clientId] = LocalTransaction(transaction: TransactionDTO(input: adjustment), state: .pending)
                account.outbox.append(OutboxOperation(kind: .create, clientID: adjustment.clientId, input: adjustment))
            }
            account.drafts.removeValue(forKey: intentKey)
        }
    }
    /// Call only after exactly HTTP 204 from DELETE /account. This durable receipt precedes local cleanup.
    public func confirmAccountDeletion(ownerID: String) throws {
        try update(ownerID, allowDeleted: true) { $0.deletionConfirmed = true }
    }
    public func finishAccountDeletion(ownerID: String) throws {
        try update(ownerID, allowDeleted: true) { account in
            guard account.deletionConfirmed else { throw ValidationError.accountDeleted }
            account = AccountData(); account.deletionConfirmed = true
        }
    }
    public func confirmedDeletionOwners() -> [String] { disk.accounts.filter { $0.value.deletionConfirmed }.map(\.key) }

    private static func enqueueDelete(_ id: String, account: inout AccountData, dependsOn: [String] = [], group: String? = nil) {
        guard var row = account.transactions[id], !row.deleted else { return }
        let create = account.outbox.first { $0.clientID == id && $0.kind == .create }
        let replacements = account.outbox.filter { $0.clientID == id && $0.kind == .replace }
        row.deleted = true; row.state = .pending; account.transactions[id] = row
        if row.transaction.id.hasPrefix("local:") {
            if hasRejectedLocalCreate(id, account: account) {
                account.outbox.append(OutboxOperation(kind: .delete, clientID: id, dependsOn: dependsOn,
                                                      replacementGroup: group, rejectedLocalCreate: true))
            } else if group == nil, replacements.isEmpty, let create, !create.sent {
                // Keep the local input for Undo. Sync can acknowledge this delete without sending either request.
                account.outbox.removeAll { $0.clientID == id }
                account.outbox.append(OutboxOperation(kind: .delete, clientID: id, input: create.input))
            } else {
                let dependencies = dependsOn + (create.map { [$0.id] } ?? []) + replacements.map(\.id)
                account.outbox.append(OutboxOperation(kind: .delete, clientID: id, dependsOn: dependencies, replacementGroup: group))
            }
        } else {
            account.outbox.append(OutboxOperation(kind: .delete, clientID: id, serverID: row.transaction.id, dependsOn: dependsOn, replacementGroup: group))
        }
    }

    private static func hasRejectedLocalCreate(_ id: String, account: AccountData) -> Bool {
        guard let row = account.transactions[id], row.transaction.id == "local:" + id, row.failureMessage != nil else { return false }
        return !account.outbox.contains { $0.clientID == id && ($0.kind == .create || $0.kind == .replace) }
    }

    private static func discardsRejectedCreate(_ operation: OutboxOperation, account: AccountData) -> Bool {
        guard operation.kind == .delete, operation.serverID == nil, operation.input == nil else { return false }
        // Older stores did not tag this delete. A local tombstone with a rejected create and no remaining create or
        // replacement is sufficient evidence. An unknown server ID by itself does not make a deletion local-only.
        return operation.rejectedLocalCreate == true || (account.transactions[operation.clientID]?.deleted == true &&
            hasRejectedLocalCreate(operation.clientID, account: account))
    }

    private func update<T>(_ ownerID: String, allowDeleted: Bool = false, _ body: (inout AccountData) throws -> T) throws -> T {
        guard !ownerID.isEmpty else { throw ValidationError.invalidText }
        var copy = disk; var account = copy.accounts[ownerID] ?? AccountData()
        guard allowDeleted || !account.deletionConfirmed else { throw ValidationError.accountDeleted }
        let result = try body(&account); copy.accounts[ownerID] = account
        let data = try JSONEncoder().encode(copy)
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
        disk = copy; return result
    }
    internal func claimNext(ownerID: String) throws -> OutboxOperation? {
        try update(ownerID) { account in
            guard let index = account.outbox.firstIndex(where: { operation in
                operation.dependsOn.allSatisfy { dependency in !account.outbox.contains { $0.id == dependency } }
            }) else { return nil }
            let operation = account.outbox[index]
            if operation.kind == .delete, operation.serverID == nil {
                if let row = account.transactions[operation.clientID], !row.transaction.id.hasPrefix("local:") {
                    account.outbox[index].serverID = row.transaction.id
                } else if Self.discardsRejectedCreate(operation, account: account) {
                    account.outbox[index].rejectedLocalCreate = true
                }
            }
            account.outbox[index].sent = true; return account.outbox[index]
        }
    }
    internal func acknowledgeCreate(ownerID: String, operation: OutboxOperation, saved: TransactionDTO, restoredOriginal: Bool = false) throws {
        guard saved.clientId == operation.clientID, !saved.id.isEmpty, Finance.validDate(saved.date),
              Finance.roundedKyat(saved.amount).map({ $0 > 0 }) == true else { throw APIError.invalidResponse }
        try update(ownerID) { account in
            guard account.outbox.contains(where: { $0.id == operation.id }) else { return }
            account.outbox.removeAll { $0.id == operation.id }
            if restoredOriginal, let group = operation.replacementGroup {
                Self.restoreOriginalDeletes(group: group, account: &account)
            }
            if let next = account.outbox.firstIndex(where: { $0.clientID == operation.clientID && $0.kind == .replace }) {
                // An edit was queued while this create/replace was awaiting the server. Keep the newer local input.
                account.outbox[next].serverID = saved.id; account.outbox[next].original = saved
                return
            }
            if account.outbox.contains(where: { $0.clientID == operation.clientID && $0.kind == .create }) {
                // Explicit re-add waits for the old server copy's deletion. Keep its newer local input.
                for index in account.outbox.indices where account.outbox[index].clientID == operation.clientID && account.outbox[index].kind == .delete {
                    account.outbox[index].serverID = saved.id
                }
                return
            }
            let deleted = account.transactions[operation.clientID]?.deleted ?? true
            account.transactions[operation.clientID] = LocalTransaction(transaction: saved, state: deleted ? .pending : .synced, deleted: deleted)
            if deleted && !account.outbox.contains(where: { $0.clientID == operation.clientID && $0.kind == .delete }) {
                account.outbox.append(OutboxOperation(kind: .delete, clientID: operation.clientID, serverID: saved.id, replacementGroup: operation.replacementGroup))
            }
        }
    }
    internal func acknowledgeDelete(ownerID: String, operation: OutboxOperation) throws {
        try update(ownerID) { account in
            account.outbox.removeAll { $0.id == operation.id }
            if !account.outbox.contains(where: { $0.clientID == operation.clientID }) { account.transactions.removeValue(forKey: operation.clientID) }
        }
    }
    internal func replacementDeleted(ownerID: String, operation: OutboxOperation) throws {
        try update(ownerID) { account in
            guard let index = account.outbox.firstIndex(where: { $0.id == operation.id }) else { throw ValidationError.entryGone }
            account.outbox[index].remoteDeleted = true
        }
    }
    internal func requireReplacementRollback(ownerID: String, operation: OutboxOperation) throws {
        try update(ownerID) { account in
            guard let index = account.outbox.firstIndex(where: { $0.id == operation.id }) else { throw ValidationError.entryGone }
            account.outbox[index].restoreOriginal = true
        }
    }
    internal func replacementRollbackInput(_ operation: OutboxOperation) throws -> TransactionInput {
        guard let original = operation.original else { throw APIError.invalidResponse }
        var restored = original; if restored.source == .web { restored.source = .manual }
        return try Self.input(restored)
    }
    internal func rejectCreate(ownerID: String, operation: OutboxOperation, message: String) throws {
        try update(ownerID) { account in
            account.outbox.removeAll { $0.id == operation.id }
            if let next = account.outbox.firstIndex(where: { $0.clientID == operation.clientID && $0.kind == .replace }) {
                // The server rejected the old claimed CREATE. Its newer edit needs no delete step.
                account.outbox[next].kind = .create; account.outbox[next].serverID = nil; account.outbox[next].original = nil
                return
            }
            if account.transactions[operation.clientID]?.deleted == true, operation.replacementGroup == nil {
                // A rejected never-created row has nothing to delete remotely, even if Delete raced the POST.
                account.transactions.removeValue(forKey: operation.clientID)
                account.outbox.removeAll { $0.clientID == operation.clientID && $0.kind == .delete }
                return
            }
            account.transactions[operation.clientID]?.state = .failed
            account.transactions[operation.clientID]?.failureMessage = message
            if let group = operation.replacementGroup {
                // Do not delete any original when a replacement was rejected. Restore its visible local row.
                Self.restoreOriginalDeletes(group: group, account: &account)
            }
        }
    }
    private static func restoreOriginalDeletes(group: String, account: inout AccountData) {
        let originals = account.outbox.filter { $0.kind == .delete && $0.replacementGroup == group }
        for original in originals {
            let restoresFailedCreate = discardsRejectedCreate(original, account: account)
            account.transactions[original.clientID]?.deleted = false
            account.transactions[original.clientID]?.state = restoresFailedCreate ? .failed : .synced
        }
        account.outbox.removeAll { $0.kind == .delete && $0.replacementGroup == group }
    }
    internal func cursor(ownerID: String) -> String? { disk.accounts[ownerID]?.cursor }
    internal func applyPull(ownerID: String, rows: [TransactionDTO], full: Bool) throws -> Int {
        try update(ownerID) { account in
            let listed = Set(rows.map(\.clientId)); var count = 0
            for row in rows {
                guard !row.id.isEmpty, Finance.validDate(row.date), Finance.roundedKyat(row.amount).map({ $0 > 0 }) == true else { continue }
                guard !account.outbox.contains(where: { $0.clientID == row.clientId }), account.transactions[row.clientId]?.state != .failed else { continue }
                let next = LocalTransaction(transaction: row)
                if account.transactions[row.clientId] != next { count += 1 }; account.transactions[row.clientId] = next
            }
            if full {
                let removed = account.transactions.filter { key, value in
                    value.state == .synced && !listed.contains(key) && !account.outbox.contains(where: { $0.clientID == key })
                }.map(\.key)
                for key in removed { account.transactions.removeValue(forKey: key); count += 1 }
            }
            let formatter = ISO8601DateFormatter()
            let timestamps = rows.compactMap { row -> Date? in
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: row.updatedAt) { return date }
                formatter.formatOptions = [.withInternetDateTime]; return formatter.date(from: row.updatedAt)
            }
            if let newest = timestamps.max() { account.cursor = Finance.timestamp(newest.addingTimeInterval(-120)) }
            return count
        }
    }
    private static func input(_ row: TransactionDTO) throws -> TransactionInput {
        guard let amount = Finance.roundedKyat(row.amount) else { throw ValidationError.invalidAmount }
        let input = TransactionInput(clientId: row.clientId, type: row.type, amount: amount, category: row.category,
                                     description: row.description, date: row.date, source: row.source, transcript: row.transcript,
                                     receiptId: row.receiptId, merchant: row.merchant, items: row.items)
        try Finance.validate(input); return input
    }

    private static func comparableTransaction(_ input: TransactionInput) -> TransactionInput {
        // Match the server's normalization so Undo works before and after sync.
        var result = input
        result.description = input.description.trimmingCharacters(in: .whitespacesAndNewlines)
        result.merchant = input.merchant?.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.transcript?.isEmpty == true { result.transcript = nil }
        if let items = input.items, !items.isEmpty {
            result.items = items.map { item in
                var result = item
                result.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return result
            }
        } else {
            result.items = nil
        }
        return result
    }
}
