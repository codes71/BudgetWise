import Foundation

public struct SyncReport: Sendable {
    public var pushed: Int
    public var pulled: Int
    public var failed: Int
    public init(pushed: Int = 0, pulled: Int = 0, failed: Int = 0) { self.pushed = pushed; self.pulled = pulled; self.failed = failed }
}

/// Explicit busy guard is required because Swift actors are reentrant while awaiting network calls.
public actor SyncEngine {
    private let store: LocalStore
    private let api: APIClient
    private var running = false
    public init(store: LocalStore, api: APIClient) { self.store = store; self.api = api }
    public func sync(ownerID: String, token: String, fullPull: Bool = true) async throws -> SyncReport {
        guard !running else { throw ValidationError.busy }; running = true; defer { running = false }
        var report = SyncReport()
        while let operation = try await store.claimNext(ownerID: ownerID) {
            do {
                switch operation.kind {
                case .create:
                    guard let input = operation.input else { throw APIError.invalidResponse }
                    let saved = try await api.saveTransactions(token: token, transactions: [input])
                    guard saved.count == 1, let row = saved.first else { throw APIError.invalidResponse }
                    try await store.acknowledgeCreate(ownerID: ownerID, operation: operation, saved: row)
                case .delete:
                    if let id = operation.serverID {
                        do { try await api.deleteTransaction(token: token, id: id) }
                        catch let error as APIError where error.statusCode == 404 { /* Already deleted. */ }
                    } else if operation.input == nil && operation.rejectedLocalCreate != true { throw APIError.invalidResponse }
                    try await store.acknowledgeDelete(ownerID: ownerID, operation: operation)
                case .replace:
                    guard let input = operation.input, let serverID = operation.serverID else { throw APIError.invalidResponse }
                    if operation.remoteDeleted != true {
                        do { try await api.deleteTransaction(token: token, id: serverID) }
                        catch let error as APIError where error.statusCode == 404 { /* Retry after lost DELETE reply. */ }
                        try await store.replacementDeleted(ownerID: ownerID, operation: operation)
                    }
                    if operation.restoreOriginal == true {
                        let original = try await store.replacementRollbackInput(operation)
                        let saved = try await api.saveTransactions(token: token, transactions: [original])
                        guard saved.count == 1, let restored = saved.first else { throw APIError.invalidResponse }
                        try await store.acknowledgeCreate(ownerID: ownerID, operation: operation, saved: restored, restoredOriginal: true)
                        report.failed += 1
                    } else {
                        do {
                            let saved = try await api.saveTransactions(token: token, transactions: [input])
                            guard saved.count == 1, let changed = saved.first else { throw APIError.invalidResponse }
                            try await store.acknowledgeCreate(ownerID: ownerID, operation: operation, saved: changed)
                        } catch let error as APIError where error.permanentlyRejectsTransaction {
                            // Restoring the original is itself durable and retryable, never a silent data loss.
                            try await store.requireReplacementRollback(ownerID: ownerID, operation: operation)
                            let original = try await store.replacementRollbackInput(operation)
                            let saved = try await api.saveTransactions(token: token, transactions: [original])
                            guard saved.count == 1, let restored = saved.first else { throw APIError.invalidResponse }
                            try await store.acknowledgeCreate(ownerID: ownerID, operation: operation, saved: restored, restoredOriginal: true)
                            report.failed += 1
                        }
                    }
                }
                report.pushed += 1
            } catch let error as APIError where operation.kind == .create && error.permanentlyRejectsTransaction {
                try await store.rejectCreate(ownerID: ownerID, operation: operation, message: error.localizedDescription)
                report.failed += 1
            }
        }
        let since = fullPull ? nil : await store.cursor(ownerID: ownerID)
        let rows = try await api.transactions(token: token, updatedSince: since)
        report.pulled = try await store.applyPull(ownerID: ownerID, rows: rows, full: fullPull)
        return report
    }
}
