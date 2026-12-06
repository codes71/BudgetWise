import XCTest
@testable import PocketPeekCore

private actor MockTransport: HTTPTransport {
    struct Reply { var status: Int; var data: Data; var headers: [String: String] = [:] }
    var replies: [Reply]
    var requests: [URLRequest] = []
    init(_ replies: [Reply]) { self.replies = replies }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
        let reply = replies.removeFirst()
        return (reply.data, HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!)
    }
    func allRequests() -> [URLRequest] { requests }
}
private actor PausedTransport: HTTPTransport {
    let saved: TransactionDTO
    var requests: [URLRequest] = []
    var pending: CheckedContinuation<Void, Never>?
    var entered: CheckedContinuation<Void, Never>?
    var hasEntered = false
    init(saved: TransactionDTO) { self.saved = saved }
    func waitUntilEntered() async {
        if hasEntered { return }; await withCheckedContinuation { entered = $0 }
    }
    func release() { pending?.resume(); pending = nil }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if request.httpMethod == "POST" {
            await withCheckedContinuation { continuation in
                pending = continuation; hasEntered = true; entered?.resume(); entered = nil
            }
            let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved))
            let data = try JSONSerialization.data(withJSONObject: ["saved": [object]])
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let data = request.httpMethod == "DELETE" ? Data() : Data("{\"transactions\":[]}".utf8)
        return (data, HTTPURLResponse(url: request.url!, statusCode: request.httpMethod == "DELETE" ? 204 : 200, httpVersion: nil, headerFields: nil)!)
    }
    func methods() -> [String] { requests.compactMap(\.httpMethod) }
}
final class CoreTests: XCTestCase {
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("PocketPeekTests-" + UUID().uuidString) }
    private func input(_ name: String = "Coffee", amount: Int64 = 3000) -> TransactionInput {
        TransactionInput(type: .expense, amount: amount, category: "Food and Drink Item", description: name, date: "2026-11-12")
    }
    private func row(_ input: TransactionInput) -> TransactionDTO {
        var row = TransactionDTO(input: input); row.id = "server-" + input.clientId; return row
    }
    private func reply(_ json: String, status: Int = 200, headers: [String: String] = [:]) -> MockTransport.Reply {
        .init(status: status, data: Data(json.utf8), headers: headers)
    }
    private func saved(_ row: TransactionDTO) throws -> MockTransport.Reply {
        let data = try JSONSerialization.data(withJSONObject: ["saved": [JSONSerialization.jsonObject(with: JSONEncoder().encode(row))]])
        return .init(status: 200, data: data)
    }
    private func pulled(_ rows: [TransactionDTO]) throws -> MockTransport.Reply {
        let objects = try rows.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
        return .init(status: 200, data: try JSONSerialization.data(withJSONObject: ["transactions": objects]))
    }
    private func client(_ mock: MockTransport) -> APIClient { APIClient(baseURL: URL(string: "https://example.com/api/v1/")!, transport: mock) }

    private func rejectCreate(_ entry: TransactionInput, store: LocalStore) async throws {
        try await store.add(ownerID: "A", inputs: [entry])
        let rejected = reply(#"{"error":{"code":"validation_failed","message":"Invalid request"}}"#, status: 422)
        let mock = MockTransport([rejected, try pulled([])])
        let report = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        XCTAssertEqual(report.failed, 1)
    }

    func testReferenceSyncUsesOneAuthenticatedRequest() async throws {
        let reply = Data(#"{"categories":["Food"],"budgets":[],"months":[]}"#.utf8)
        let mock = MockTransport([.init(status: 200, data: reply)])
        let result = try await client(mock).referenceData(token: "test", from: "2026-11", to: "2026-12")
        XCTAssertEqual(result.categories, ["Food"])
        let requests = await mock.allRequests()
        XCTAssertEqual(requests.count, 1)
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.url?.path, "/api/v1/reference-data")
        XCTAssertEqual(request.url?.query, "from=2026-11&to=2026-12")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test")
    }

    func testReferenceSyncFallsBackOnOlderServerAndPropagatesExpiredSession() async throws {
        let reply = Data(#"{"categories":["Food"],"budgets":[],"months":[]}"#.utf8)
        let absent = MockTransport([.init(status: 404, data: Data())] +
                                   Array(repeating: .init(status: 200, data: reply), count: 6))
        let api = client(absent)
        let result = try await api.referenceData(token: "test", from: "2026-11", to: "2026-12")
        _ = try await api.referenceData(token: "test", from: "2026-11", to: "2026-12")
        XCTAssertEqual(result.categories, ["Food"])
        let paths = await absent.allRequests().compactMap { $0.url?.lastPathComponent }
        XCTAssertEqual(paths.count, 7)
        XCTAssertEqual(paths.filter { $0 == "reference-data" }.count, 1)
        XCTAssertEqual(paths.first, "reference-data")
        XCTAssertEqual(Set(paths.dropFirst()), ["categories", "budgets", "budget-months"])

        let expired = MockTransport([.init(status: 401, data: Data())])
        do {
            _ = try await client(expired).referenceData(token: "test", from: "2026-11", to: "2026-12")
            XCTFail("Expected authentication failure")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 401)
        }
        let requests = await expired.allRequests()
        XCTAssertEqual(requests.count, 1)
    }

    func testValidationMatchesServerAndBurmeseAmounts() throws {
        XCTAssertEqual(Finance.parseKyat("၁၂,၃၄၅"), 12345)
        XCTAssertNil(Finance.parseKyat("1.5")); XCTAssertNil(Finance.parseKyat("-1")); XCTAssertNil(Finance.parseKyat("0"))
        XCTAssertFalse(Finance.validDate("2026-02-30")); XCTAssertTrue(Finance.validDate("2028-02-29"))
        var invalid = input(); invalid.clientId = "legacy"; XCTAssertThrowsError(try Finance.validate(invalid))
        XCTAssertThrowsError(try Finance.validate(MonthPlanInput(newMoney: 100, carriedOver: 0, shares: [.init(category: "Food", limit: 101)])))
    }

    func testOnlyMonthPlanCreationSendsPrecondition() async throws {
        let mock = MockTransport([
            reply(#"{"error":{"code":"plan_already_exists","message":"A budget already exists for this month."}}"#, status: 412),
            reply(#"{"month":{"month":"2026-11","newMoney":1000,"carriedOver":0,"shares":[],"updatedAt":"2026-11-01T00:00:00Z"}}"#),
        ])
        let api = client(mock)
        let input = MonthPlanInput(newMoney: 1000, carriedOver: 0)
        do {
            _ = try await api.saveMonthPlan(token: "test", month: "2026-11", plan: input, createOnly: true)
            XCTFail("Expected conditional creation to fail")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 412)
            XCTAssertEqual(error.code, "plan_already_exists")
        }

        _ = try await api.saveMonthPlan(token: "test", month: "2026-11", plan: input)
        let requests = await mock.allRequests()
        XCTAssertEqual(requests.map(\.httpMethod), ["PUT", "PUT"])
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, ["*", nil])
        for request in requests {
            let body = try XCTUnwrap(request.httpBody)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertNil(fields["newCategories"])
        }
    }

    func testCustomCategoriesTravelWithTheBudgetSave() async throws {
        let mock = MockTransport([
            reply(#"{"month":{"month":"2026-12","newMoney":1500,"carriedOver":0,"shares":[{"category":"Bike repair","limit":700}],"updatedAt":"2026-12-01T00:00:00Z"}}"#),
        ])
        let plan = MonthPlanInput(newMoney: 1500, carriedOver: 0, shares: [.init(category: "Bike repair", limit: 700)])
        let result = try await client(mock).saveMonthPlan(token: "test", month: "2026-12", plan: plan,
                                                          newCategories: ["Bike repair"])
        XCTAssertEqual(result.shares.first?.category, "Bike repair")
        let requests = await mock.allRequests()
        let request = try XCTUnwrap(requests.first)
        let body = try XCTUnwrap(request.httpBody)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(fields["newCategories"] as? [String], ["Bike repair"])
    }

    func testAccountOwnershipAndDurability() async throws {
        let directory = directory(); let store = try LocalStore(directory: directory)
        let a = input(); let b = input("Bus")
        try await store.add(ownerID: "A", inputs: [a]); try await store.add(ownerID: "B", inputs: [b])
        try await store.delete(ownerID: "B", clientIDs: [a.clientId])
        let reloaded = try LocalStore(directory: directory)
        let snapshotA = await reloaded.snapshot(ownerID: "A"); let snapshotB = await reloaded.snapshot(ownerID: "B")
        XCTAssertEqual(snapshotA.transactions.map(\.id), [a.clientId]); XCTAssertFalse(snapshotA.transactions[0].deleted)
        XCTAssertEqual(snapshotB.transactions.map(\.id), [b.clientId])
    }
    func testFailedPersistenceNeverPublishesRows() async throws {
        let directory = directory(); let store = try LocalStore(directory: directory)
        try FileManager.default.removeItem(at: directory)
        do { try await store.add(ownerID: "A", inputs: [input()]); XCTFail("Must fail disk write") } catch {}
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertTrue(snapshot.transactions.isEmpty)
    }
    func testFullPullPreservesPendingCreatesAndDeletes() async throws {
        let store = try LocalStore(directory: directory()); let original = input("Original"); let local = input("Local")
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        try await store.delete(ownerID: "A", clientIDs: [original.clientId]); try await store.add(ownerID: "A", inputs: [local])
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        let snapshot = await store.snapshot(ownerID: "A")
        XCTAssertEqual(snapshot.transactions.count, 2); XCTAssertTrue(snapshot.transactions.first { $0.id == original.clientId }!.deleted)
        XCTAssertEqual(snapshot.pendingCount, 2)
    }
    func testFullPullRemovesOnlyConfirmedServerRows() async throws {
        let store = try LocalStore(directory: directory()); let original = input()
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        _ = try await store.applyPull(ownerID: "A", rows: [], full: false)
        var snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions.count, 1)
        _ = try await store.applyPull(ownerID: "A", rows: [], full: true)
        snapshot = await store.snapshot(ownerID: "A"); XCTAssertTrue(snapshot.transactions.isEmpty)
    }
    func testUnauthorizedPreservesOutbox() async throws {
        let store = try LocalStore(directory: directory()); try await store.add(ownerID: "A", inputs: [input()])
        let mock = MockTransport([reply("{\"error\":{\"code\":\"unauthorized\",\"message\":\"Sign in\"}}", status: 401)])
        do { _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "A-token"); XCTFail() }
        catch let error as APIError { XCTAssertEqual(error.statusCode, 401) }
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.pendingCount, 1); XCTAssertEqual(snapshot.transactions.count, 1)
        let requests = await mock.allRequests(); XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer A-token")
    }
    func testLostCreateReplyRetriesSameIDThenDeletes() async throws {
        let store = try LocalStore(directory: directory()); let entry = input(); try await store.add(ownerID: "A", inputs: [entry])
        let offline = MockTransport([])
        do { _ = try await SyncEngine(store: store, api: client(offline)).sync(ownerID: "A", token: "token"); XCTFail() } catch {}
        try await store.delete(ownerID: "A", clientIDs: [entry.clientId])
        let mock = MockTransport([try saved(row(entry)), reply("", status: 204), reply("{\"transactions\":[]}")])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertTrue(snapshot.transactions.isEmpty); XCTAssertEqual(snapshot.pendingCount, 0)
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["POST", "DELETE", "GET"])
        let posted = try JSONSerialization.jsonObject(with: requests[0].httpBody!) as! [String: [[String: Any]]]
        XCTAssertEqual(posted["transactions"]![0]["clientId"] as? String, entry.clientId)
    }
    func testReplacementIsCreatedBeforeOriginalDeletion() async throws {
        let store = try LocalStore(directory: directory()); let old = input("Original"); let replacement = input("Changed")
        _ = try await store.applyPull(ownerID: "A", rows: [row(old)], full: true)
        try await store.replace(ownerID: "A", oldClientIDs: [old.clientId], inputs: [replacement])
        let mock = MockTransport([try saved(row(replacement)), reply("", status: 204), reply("{\"transactions\":[]}")])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["POST", "DELETE", "GET"])
    }
    func testRejectedReplacementRestoresOriginal() async throws {
        let store = try LocalStore(directory: directory()); let old = input("Original"); let replacement = input("Changed")
        _ = try await store.applyPull(ownerID: "A", rows: [row(old)], full: true)
        try await store.replace(ownerID: "A", oldClientIDs: [old.clientId], inputs: [replacement])
        let mock = MockTransport([reply("{\"error\":{\"code\":\"validation_failed\",\"message\":\"Invalid request\"}}", status: 422), .init(status: 200, data: try JSONSerialization.data(withJSONObject: ["transactions": [JSONSerialization.jsonObject(with: JSONEncoder().encode(row(old)))]]))])
        let report = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        XCTAssertEqual(report.failed, 1)
        let snapshot = await store.snapshot(ownerID: "A")
        XCTAssertFalse(snapshot.transactions.first { $0.id == old.clientId }!.deleted)
        XCTAssertEqual(snapshot.transactions.first { $0.id == replacement.clientId }!.state, .failed)
        let requests = await mock.allRequests(); XCTAssertFalse(requests.contains { $0.httpMethod == "DELETE" })
    }
    func testUndoUnsentDeleteRestoresPendingCreate() async throws {
        let store = try LocalStore(directory: directory()); let entry = input(); try await store.add(ownerID: "A", inputs: [entry])
        try await store.delete(ownerID: "A", clientIDs: [entry.clientId]); try await store.undoDelete(ownerID: "A", clientIDs: [entry.clientId])
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertFalse(snapshot.transactions[0].deleted); XCTAssertEqual(snapshot.pendingCount, 1)
        let operation = try await store.claimNext(ownerID: "A"); XCTAssertEqual(operation?.kind, .create)
    }
    func testUndoNewBatchMatchesSyncedContentAndRejectsAnEditedRowAtomically() async throws {
        let store = try LocalStore(directory: directory())
        var coffee = input()
        coffee.merchant = " Café "
        coffee.transcript = ""
        coffee.items = [EntryItem(name: " Espresso ", unitPrice: coffee.amount)]
        let bus = input("Bus")
        var syncedCoffee = row(coffee)
        syncedCoffee.merchant = "Café"
        syncedCoffee.transcript = nil
        syncedCoffee.items = [EntryItem(name: "Espresso", unitPrice: coffee.amount)]
        var editedBus = row(bus)
        editedBus.amount *= 2
        _ = try await store.applyPull(ownerID: "A", rows: [syncedCoffee, editedBus], full: true)

        do {
            try await store.delete(ownerID: "A", clientIDs: [coffee.clientId, bus.clientId], matching: [coffee, bus])
            XCTFail("Undo must not remove any rows when one has changed")
        } catch ValidationError.entryGone {}
        var state = await store.snapshot(ownerID: "A")
        XCTAssertTrue(state.transactions.allSatisfy { !$0.deleted })
        XCTAssertEqual(state.pendingCount, 0)

        try await store.delete(ownerID: "A", clientIDs: [coffee.clientId], matching: [coffee])
        state = await store.snapshot(ownerID: "A")
        XCTAssertEqual(state.transactions.filter(\.deleted).map(\.id), [coffee.clientId])
        XCTAssertEqual(state.pendingCount, 1)
    }
    func testDiscardRejectedCreateBeforeLaterEntriesSync() async throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalStore(directory: root)
        let rejected = input("Rejected")
        var newer = input("Newer")
        newer.clientId = rejected.clientId
        let synced = row(newer)
        try await rejectCreate(rejected, store: store)
        try await store.delete(ownerID: "A", clientIDs: [rejected.clientId])
        try await store.add(ownerID: "A", inputs: [newer])

        let reopened = try LocalStore(directory: root)
        let mock = MockTransport([try saved(synced), try pulled([synced])])
        _ = try await SyncEngine(store: reopened, api: client(mock)).sync(ownerID: "A", token: "token")
        let requests = await mock.allRequests()
        XCTAssertEqual(requests.map(\.httpMethod), ["POST", "GET"])
        let snapshot = await reopened.snapshot(ownerID: "A")
        XCTAssertEqual(snapshot.pendingCount, 0)
        XCTAssertEqual(snapshot.transactions.map(\.transaction), [synced])
    }

    func testUndoDiscardOfRejectedCreateRestoresFailureWithoutReposting() async throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try LocalStore(directory: root)
        let rejected = input()
        try await rejectCreate(rejected, store: store)
        let before = await store.snapshot(ownerID: "A")
        try await store.delete(ownerID: "A", clientIDs: [rejected.clientId])
        try await store.undoDelete(ownerID: "A", clientIDs: [rejected.clientId])

        let after = await store.snapshot(ownerID: "A")
        XCTAssertEqual(after.transactions, before.transactions)
        XCTAssertEqual(after.transactions.first?.state, .failed)
        XCTAssertEqual(after.pendingCount, 0)
    }

    func testPreviouslyBlockedDeleteRecoversOnlyWithPersistedRejectionEvidence() async throws {
        for hasEvidence in [true, false] {
            let root = directory()
            defer { try? FileManager.default.removeItem(at: root) }
            let store = try LocalStore(directory: root)
            let rejected = input("Rejected")
            try await rejectCreate(rejected, store: store)
            try await store.delete(ownerID: "A", clientIDs: [rejected.clientId])
            let file = root.appendingPathComponent("accounts.json")
            var disk = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            var accounts = try XCTUnwrap(disk["accounts"] as? [String: [String: Any]])
            var account = try XCTUnwrap(accounts["A"])
            var outbox = try XCTUnwrap(account["outbox"] as? [[String: Any]])
            XCTAssertEqual(outbox.count, 1)
            outbox[0].removeValue(forKey: "rejectedLocalCreate")
            outbox[0]["sent"] = true
            account["outbox"] = outbox
            if !hasEvidence {
                var transactions = try XCTUnwrap(account["transactions"] as? [String: [String: Any]])
                transactions[rejected.clientId]?.removeValue(forKey: "failureMessage")
                account["transactions"] = transactions
            }
            accounts["A"] = account
            disk["accounts"] = accounts
            try JSONSerialization.data(withJSONObject: disk).write(to: file, options: .atomic)

            let reopened = try LocalStore(directory: root)
            let mock = MockTransport([try pulled([])])
            let sync = SyncEngine(store: reopened, api: client(mock))
            if hasEvidence {
                _ = try await sync.sync(ownerID: "A", token: "token")
            } else {
                do { _ = try await sync.sync(ownerID: "A", token: "token"); XCTFail("An unproven delete must be retained") }
                catch let error as APIError { XCTAssertEqual(error, .invalidResponse) }
            }
            let requests = await mock.allRequests()
            XCTAssertEqual(requests.map(\.httpMethod), hasEvidence ? ["GET"] : [])
            let snapshot = await reopened.snapshot(ownerID: "A")
            XCTAssertEqual(snapshot.pendingCount, hasEvidence ? 0 : 1)
            XCTAssertEqual(snapshot.transactions.count, hasEvidence ? 0 : 1)
        }
    }

    func testDeletionConfirmationSurvivesRestartAndBlocksOnlyOwner() async throws {
        let root = self.directory(); let persisted = try LocalStore(directory: root)
        try await persisted.add(ownerID: "A", inputs: [input()]); try await persisted.add(ownerID: "B", inputs: [input()])
        try await persisted.confirmAccountDeletion(ownerID: "A")
        let reopened = try LocalStore(directory: root); try await reopened.finishAccountDeletion(ownerID: "A")
        do { try await reopened.add(ownerID: "A", inputs: [input()]); XCTFail() } catch let error as ValidationError { XCTAssertEqual(error, .accountDeleted) }
        let a = await reopened.snapshot(ownerID: "A"); let b = await reopened.snapshot(ownerID: "B")
        XCTAssertTrue(a.deletionConfirmed); XCTAssertTrue(a.transactions.isEmpty); XCTAssertEqual(b.transactions.count, 1)
    }
    func testDeleteWhileCreateSuspendedNeverResurrectsAndSyncIsSerialized() async throws {
        let store = try LocalStore(directory: directory()); let entry = input()
        try await store.add(ownerID: "A", inputs: [entry])
        let transport = PausedTransport(saved: row(entry))
        let api = APIClient(baseURL: URL(string: "https://example.com/api/v1/")!, transport: transport)
        let sync = SyncEngine(store: store, api: api)
        let task = Task { try await sync.sync(ownerID: "A", token: "token") }
        await transport.waitUntilEntered()
        try await store.delete(ownerID: "A", clientIDs: [entry.clientId])
        do { _ = try await sync.sync(ownerID: "A", token: "token"); XCTFail("Concurrent sync must be refused") }
        catch let error as ValidationError { XCTAssertEqual(error, .busy) }
        await transport.release(); _ = try await task.value
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertTrue(snapshot.transactions.isEmpty)
        let methods = await transport.methods(); XCTAssertEqual(methods, ["POST", "DELETE", "GET"])
    }
    func testDraftIsolationAndRateLimitError() async throws {
        let store = try LocalStore(directory: directory()); try await store.saveDraft(ownerID: "A", key: "scan", data: Data("draft".utf8))
        let draft = await store.draft(ownerID: "B", key: "scan"); XCTAssertNil(draft)
        let mock = MockTransport([reply("{\"error\":{\"code\":\"rate_limited\",\"message\":\"Wait\"}}", status: 429, headers: ["Retry-After": "120"])])
        do { _ = try await client(mock).categories(token: "token"); XCTFail() }
        catch let error as APIError { XCTAssertEqual(error.retryAfter, 120); XCTAssertEqual(error.code, "rate_limited") }
    }
    func testAccountDeletionRequiresExactly204() async throws {
        let mock = MockTransport([reply("{}", status: 200)])
        do { try await client(mock).deleteAccount(token: "token", password: "secret"); XCTFail() }
        catch let error as APIError { XCTAssertEqual(error, .invalidResponse) }
    }
    func testNeverSyncedReplacementRejectionPreservesOriginal() async throws {
        let store = try LocalStore(directory: directory()); let old = input("Original"); let replacement = input("Changed")
        try await store.add(ownerID: "A", inputs: [old])
        try await store.replace(ownerID: "A", oldClientIDs: [old.clientId], inputs: [replacement])
        let originalObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(row(old)))
        let mock = MockTransport([try saved(row(old)), reply("{\"error\":{\"code\":\"validation_failed\",\"message\":\"Invalid\"}}", status: 422),
                                  .init(status: 200, data: try JSONSerialization.data(withJSONObject: ["transactions": [originalObject]]))])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let snapshot = await store.snapshot(ownerID: "A")
        XCTAssertFalse(snapshot.transactions.first { $0.id == old.clientId }!.deleted)
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["POST", "POST", "GET"])
    }
    func testReceiptAndVoiceDecodePreserveOptionalFieldsAndLegacyDecimal() throws {
        let transaction = "{\"id\":\"legacy\",\"clientId\":\"legacy\",\"type\":\"expense\",\"amount\":1500.5,\"category\":\"Other\",\"description\":\"Legacy\",\"date\":\"2026-11-12\",\"source\":\"web\",\"createdAt\":\"2026-11-12T00:00:00Z\",\"updatedAt\":\"2026-11-12T00:00:00Z\"}"
        let decoded = try JSONDecoder().decode(TransactionDTO.self, from: Data(transaction.utf8)); XCTAssertEqual(decoded.amountKyat, 1501)
        let scan = "{\"kind\":\"receipt\",\"merchant\":\"Shop\",\"entries\":[{\"type\":\"expense\",\"amount\":3000,\"category\":\"Groceries\",\"description\":\"Rice\",\"date\":\"2026-11-12\",\"items\":[{\"name\":\"Rice\",\"quantity\":2,\"unitPrice\":1500,\"amount\":3000}]}]}"
        let result = try JSONDecoder().decode(ScanResult.self, from: Data(scan.utf8)); let receiptId = UUID().uuidString.lowercased()
        let saved = try result.entries[0].transaction(source: .scan, receiptId: receiptId, merchant: result.merchant)
        XCTAssertEqual(saved.items?.first?.quantity, 2); XCTAssertEqual(saved.items?.first?.unitPrice, 1500); XCTAssertEqual(saved.receiptId, receiptId)
        let voice = try JSONDecoder().decode(VoiceResult.self, from: Data("{\"intent\":\"question\",\"heard\":\"What did I spend?\",\"entries\":[],\"question\":{\"metric\":\"total\",\"category\":null,\"from\":\"2026-11-01\",\"to\":\"2026-11-12\"}}".utf8))
        XCTAssertEqual(voice.question?.metric, "total"); XCTAssertNil(voice.question?.category)
    }
    func testScanStableIDsDedupePerOwner() async throws {
        let store = try LocalStore(directory: directory()); var entry = input(); entry.source = .scan
        let first = try await store.add(ownerID: "A", inputs: [entry, entry])
        let second = try await store.add(ownerID: "A", inputs: [entry])
        let other = try await store.add(ownerID: "B", inputs: [entry])
        XCTAssertEqual(first, [entry.clientId]); XCTAssertTrue(second.isEmpty); XCTAssertEqual(other, [entry.clientId])
    }
    func testStableIDEditBeforeFirstSendRewritesQueuedInput() async throws {
        let store = try LocalStore(directory: directory()); let original = input(); var change = original; change.amount = 5000
        try await store.add(ownerID: "A", inputs: [original])
        let ids = try await store.replace(ownerID: "A", oldClientIDs: [original.clientId], inputs: [change])
        XCTAssertEqual(ids, [original.clientId])
        let mock = MockTransport([try saved(row(change)), try pulled([row(change)])])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["POST", "GET"])
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions[0].transaction.amountKyat, 5000)
    }
    func testStableIDEditDeletesThenRecreatesAndRescanDedupes() async throws {
        let store = try LocalStore(directory: directory()); let original = input(); var change = original; change.amount = 5000
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        try await store.replace(ownerID: "A", oldClientIDs: [original.clientId], inputs: [change])
        let mock = MockTransport([reply("", status: 204), try saved(row(change)), try pulled([row(change)])])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["DELETE", "POST", "GET"])
        let added = try await store.add(ownerID: "A", inputs: [original]); XCTAssertTrue(added.isEmpty)
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions[0].transaction.amountKyat, 5000)
    }
    func testStableIDLostCreateReplyDoesNotRepeatDeleteAfterRestart() async throws {
        let root = directory(); let store = try LocalStore(directory: root); let original = input(); var change = original; change.amount = 5000
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        try await store.replace(ownerID: "A", oldClientIDs: [original.clientId], inputs: [change])
        let first = MockTransport([reply("", status: 204)])
        do { _ = try await SyncEngine(store: store, api: client(first)).sync(ownerID: "A", token: "token"); XCTFail() } catch {}
        let reopened = try LocalStore(directory: root)
        let retry = MockTransport([try saved(row(change)), try pulled([row(change)])])
        _ = try await SyncEngine(store: reopened, api: client(retry)).sync(ownerID: "A", token: "token")
        let methods = await retry.allRequests().map(\.httpMethod); XCTAssertEqual(methods, ["POST", "GET"])
        let snapshot = await reopened.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions[0].transaction.amountKyat, 5000)
    }
    func testStableIDPermanentFailureRestoresOriginalDurably() async throws {
        let root = directory(); let store = try LocalStore(directory: root); let original = input(); var change = original; change.amount = 5000
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        try await store.replace(ownerID: "A", oldClientIDs: [original.clientId], inputs: [change])
        let first = MockTransport([reply("", status: 204), reply("{\"error\":{\"code\":\"validation_failed\",\"message\":\"Invalid\"}}", status: 422)])
        do { _ = try await SyncEngine(store: store, api: client(first)).sync(ownerID: "A", token: "token"); XCTFail() } catch {}
        let reopened = try LocalStore(directory: root)
        let retry = MockTransport([try saved(row(original)), try pulled([row(original)])])
        let report = try await SyncEngine(store: reopened, api: client(retry)).sync(ownerID: "A", token: "token")
        XCTAssertEqual(report.failed, 1)
        let requests = await retry.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["POST", "GET"])
        let posted = try JSONSerialization.jsonObject(with: requests[0].httpBody!) as! [String: [[String: Any]]]
        XCTAssertEqual(posted["transactions"]![0]["amount"] as? Int, 3000)
        let snapshot = await reopened.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions[0].transaction.amountKyat, 3000)
    }
    func testStableIDEditAfterClaimWaitsForOriginalAndPreservesChange() async throws {
        let store = try LocalStore(directory: directory()); let original = input(); var change = original; change.amount = 5000
        try await store.add(ownerID: "A", inputs: [original])
        let claimed = try await store.claimNext(ownerID: "A")!
        try await store.replace(ownerID: "A", oldClientIDs: [original.clientId], inputs: [change])
        try await store.acknowledgeCreate(ownerID: "A", operation: claimed, saved: row(original))
        let pending = await store.snapshot(ownerID: "A"); XCTAssertEqual(pending.transactions[0].transaction.amountKyat, 5000)
        let mock = MockTransport([reply("", status: 204), try saved(row(change)), try pulled([row(change)])])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions[0].transaction.amountKyat, 5000)
    }
    func testStableIDReaddAfterExplicitDeleteIsAllowedAndOrdered() async throws {
        let store = try LocalStore(directory: directory()); let original = input()
        _ = try await store.applyPull(ownerID: "A", rows: [row(original)], full: true)
        try await store.delete(ownerID: "A", clientIDs: [original.clientId])
        let ids = try await store.add(ownerID: "A", inputs: [original]); XCTAssertEqual(ids, [original.clientId])
        let mock = MockTransport([reply("", status: 204), try saved(row(original)), try pulled([row(original)])])
        _ = try await SyncEngine(store: store, api: client(mock)).sync(ownerID: "A", token: "token")
        let requests = await mock.allRequests(); XCTAssertEqual(requests.map(\.httpMethod), ["DELETE", "POST", "GET"])
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.transactions.count, 1); XCTAssertFalse(snapshot.transactions[0].deleted)
    }
    func testEndCheckCompletesIntentAndAdjustmentAtomicallyAndIdempotently() async throws {
        let root = directory(); let store = try LocalStore(directory: root)
        var adjustment = input("Month-end spending adjustment"); adjustment.date = "2026-10-31"
        let plan = MonthPlan(month: "2026-10", newMoney: 100000, carriedOver: 0, endCheck: EndCheck(onHand: 1000, checkedAt: "2026-11-12T01:02:03.123Z"))
        try await store.saveDraft(ownerID: "A", key: "end-check-2026-10", data: Data("intent".utf8))
        try await store.completeEndCheck(ownerID: "A", plan: plan, adjustment: adjustment, intentKey: "end-check-2026-10")
        try await store.completeEndCheck(ownerID: "A", plan: plan, adjustment: adjustment, intentKey: "end-check-2026-10")
        let reopened = try LocalStore(directory: root); let snapshot = await reopened.snapshot(ownerID: "A")
        XCTAssertEqual(snapshot.monthPlans.first?.endCheck?.onHand, 1000); XCTAssertEqual(snapshot.transactions.count, 1); XCTAssertEqual(snapshot.pendingCount, 1)
        let draft = await reopened.draft(ownerID: "A", key: "end-check-2026-10"); XCTAssertNil(draft)
        let other = await reopened.snapshot(ownerID: "B"); XCTAssertTrue(other.transactions.isEmpty)
    }
    func testEndCheckWithoutConfirmedServerCheckCannotCreateAdjustment() async throws {
        let store = try LocalStore(directory: directory()); var adjustment = input(); adjustment.date = "2026-10-31"
        do { try await store.completeEndCheck(ownerID: "A", plan: MonthPlan(month: "2026-10", newMoney: 1000, carriedOver: 0), adjustment: adjustment, intentKey: "intent"); XCTFail() } catch {}
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertTrue(snapshot.transactions.isEmpty)
    }
    func testHistoricalCarryRequiresConfirmedPlanCoverageForTheSelectedOwnerAndMonth() async throws {
        let root = directory()
        let store = try LocalStore(directory: root)
        try await store.cacheReferenceData(ownerID: "A", monthPlans: [], monthRange: "2025-12"..."2027-11")
        var snapshot = await store.snapshot(ownerID: "A")
        XCTAssertNil(snapshot.carriedOver(in: "2024-06"))
        XCTAssertEqual(snapshot.carriedOver(in: "2026-12"), 0)
        let historical = MonthPlan(month: "2024-06", newMoney: 0, carriedOver: 84_000)
        try await store.cacheReferenceData(ownerID: "A", monthPlans: [historical], monthRange: "2024-06"..."2024-06")
        try await store.cacheReferenceData(ownerID: "A", monthPlans: [], monthRange: "2024-07"..."2024-07")
        let reopened = try LocalStore(directory: root)
        snapshot = await reopened.snapshot(ownerID: "A")
        XCTAssertEqual(snapshot.carriedOver(in: "2024-06"), 84_000)
        XCTAssertEqual(snapshot.carriedOver(in: "2024-07"), 0)
        XCTAssertNil(snapshot.carriedOver(in: "2024-05"))
        let anotherOwner = await reopened.snapshot(ownerID: "B")
        XCTAssertNil(anotherOwner.carriedOver(in: "2024-06"))
    }

    func testReferenceRangeRefreshRemovesAbsentMonthsAndKeepsOtherRanges() async throws {
        let store = try LocalStore(directory: directory())
        try await store.cacheReferenceData(ownerID: "A", monthPlans: [MonthPlan(month: "2026-01", newMoney: 1000, carriedOver: 0), MonthPlan(month: "2026-11", newMoney: 2000, carriedOver: 0)])
        try await store.cacheReferenceData(ownerID: "A", monthPlans: [], monthRange: "2026-10"..."2026-12")
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.monthPlans.map(\.month), ["2026-01"])
        XCTAssertNotNil(Finance.parseTimestamp("2026-11-12T01:02:03.123Z")); XCTAssertNotNil(Finance.parseTimestamp("2026-11-12T01:02:03Z"))
    }
    func testKyatFormattingMatchesAndroidGroupingAndMinus() {
        XCTAssertEqual(Finance.formatKyat(1_481_500), "1,481,500 Ks")
        XCTAssertEqual(Finance.formatKyat(-1_481_500), "−1,481,500 Ks")
        XCTAssertEqual(Finance.formatKyat(0), "0 Ks")
        XCTAssertEqual(Finance.formatKyat(Finance.maxKyat), "9,007,199,254,740,991 Ks")
        XCTAssertEqual(Finance.formatKyat(Int64.min), "−9,223,372,036,854,775,808 Ks")
    }
    func testLakhEntryUsesExactWholeKyatArithmetic() {
        XCTAssertEqual(Finance.parseKyat("၁.၅ သိန်း"), 150_000)
        XCTAssertEqual(Finance.parseKyat("သိန်း ၁.၅"), 150_000)
        XCTAssertEqual(Finance.parseKyat("1.5 lakh"), 150_000)
        XCTAssertEqual(Finance.parseKyat("  1,250.5 LAKHS  "), 125_050_000)
        XCTAssertEqual(Finance.parseKyat("0.00001 lakh"), 1)
        XCTAssertEqual(Finance.parseKyat("1.500000 lakh"), 150_000)
        XCTAssertEqual(Finance.parseKyat("90,071,992,547.40991 lakh"), Finance.maxKyat)
        XCTAssertNil(Finance.parseKyat("90,071,992,547.40992 lakh"))
        XCTAssertNil(Finance.parseKyat("9007199254740991 lakh"))
        XCTAssertNil(Finance.parseKyat("0.000001 lakh"))
        XCTAssertNil(Finance.parseKyat("1.5"))
        XCTAssertNil(Finance.parseKyat("သိန်း 1 lakh"))
        XCTAssertNil(Finance.parseKyat("1 lakh lakh"))
        XCTAssertEqual(Finance.parseKyat("0 lakh", allowZero: true), 0)
        XCTAssertNil(Finance.parseKyat("0 lakh"))
    }
    func testPastedWholeKyatLabelsAndMalformedNumbers() {
        XCTAssertEqual(Finance.parseKyat("Ks. 3,000"), 3000)
        XCTAssertEqual(Finance.parseKyat("3,000.00 Ks"), 3000)
        XCTAssertEqual(Finance.parseKyat("၁၅,၀၀၀.၀၀ ကျပ်"), 15000)
        XCTAssertEqual(Finance.parseKyat("9,007,199,254,740,991"), Finance.maxKyat)
        for invalid in ["−1500", "-1500", "1,,500", "15,00", ",1500", "1500,", "5.000", "150.50", ".00", "Ⅻ", "²", "about 1500", "9007199254740992"] {
            XCTAssertNil(Finance.parseKyat(invalid), invalid)
        }
    }
    func testAtomicExpectedEditRejectsChangedValuesWithoutOutboxMutation() async throws {
        let store = try LocalStore(directory: directory()); let original = input(); let baseline = row(original)
        _ = try await store.applyPull(ownerID: "A", rows: [baseline], full: true)
        var changed = baseline; changed.description = "Changed on another device"
        _ = try await store.applyPull(ownerID: "A", rows: [changed], full: true)
        do { try await store.replace(ownerID: "A", oldClientIDs: [baseline.clientId], inputs: [input("My edit")], expected: [baseline]); XCTFail() }
        catch let error as ValidationError { XCTAssertEqual(error, .entryGone) }
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.pendingCount, 0)
        XCTAssertEqual(snapshot.transactions.map(\.transaction), [changed])
    }
    func testAtomicExpectedReceiptEditRejectsAddedMember() async throws {
        let store = try LocalStore(directory: directory()); let receiptID = UUID().uuidString.lowercased()
        var one = input("Food"); one.receiptId = receiptID
        var two = input("Soap"); two.receiptId = receiptID
        var three = input("Added elsewhere"); three.receiptId = receiptID
        let baseline = [row(one), row(two)]
        _ = try await store.applyPull(ownerID: "A", rows: baseline + [row(three)], full: true)
        var edited = one; edited.description = "Edited"
        do { try await store.replace(ownerID: "A", oldClientIDs: [one.clientId], inputs: [edited], expected: baseline); XCTFail() }
        catch let error as ValidationError { XCTAssertEqual(error, .entryGone) }
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.pendingCount, 0); XCTAssertEqual(snapshot.transactions.count, 3)
    }
    func testAtomicExpectedWholeReceiptCanGuardSingleCategoryEdit() async throws {
        let store = try LocalStore(directory: directory()); let receiptID = UUID().uuidString.lowercased()
        var one = input("Food"); one.receiptId = receiptID
        var two = input("Soap"); two.receiptId = receiptID
        let baseline = [row(one), row(two)]
        _ = try await store.applyPull(ownerID: "A", rows: baseline, full: true)
        var edited = one; edited.description = "Edited"
        let ids = try await store.replace(ownerID: "A", oldClientIDs: [one.clientId], inputs: [edited], expected: baseline)
        XCTAssertEqual(ids, [one.clientId])
        let snapshot = await store.snapshot(ownerID: "A"); XCTAssertEqual(snapshot.pendingCount, 1)
        XCTAssertEqual(snapshot.transactions.first { $0.id == two.clientId }?.transaction, baseline[1])
    }
    func testAPIStringLimitsUseUTF16ForBurmeseAndEmoji() throws {
        let cluster = "က\u{103A}"
        XCTAssertLessThan(cluster.count, cluster.utf16.count)
        var value = input(); value.description = String(repeating: cluster, count: 100)
        XCTAssertNoThrow(try Finance.validate(value))
        value.description += "a"; XCTAssertThrowsError(try Finance.validate(value))
        value = input(); value.category = String(repeating: cluster, count: 31); XCTAssertThrowsError(try Finance.validate(value))
        value = input(); value.merchant = String(repeating: cluster, count: 51); XCTAssertThrowsError(try Finance.validate(value))
        value = input(); value.transcript = String(repeating: cluster, count: 1001); XCTAssertThrowsError(try Finance.validate(value))
        value = input(); value.items = [EntryItem(name: String(repeating: cluster, count: 61), unitPrice: 100)]
        XCTAssertThrowsError(try Finance.validate(value))
        value = input(); value.description = String(repeating: "😀", count: 101); XCTAssertThrowsError(try Finance.validate(value))
        let plan = MonthPlanInput(newMoney: 1000, carriedOver: 0, shares: [MonthShare(category: String(repeating: cluster, count: 31), limit: 1000)])
        XCTAssertThrowsError(try Finance.validate(plan))
    }
    func testAPIPrefixPreservesWholeBurmeseClustersAndSurrogatePairs() {
        let cluster = "က\u{103A}"
        XCTAssertEqual(Finance.apiPrefix(cluster + "a", maxUTF16: 1), "")
        XCTAssertEqual(Finance.apiPrefix(cluster + "a", maxUTF16: 2), cluster)
        XCTAssertEqual(Finance.apiPrefix("A😀B", maxUTF16: 2), "A")
        XCTAssertEqual(Finance.apiPrefix("A😀B", maxUTF16: 3), "A😀")
        XCTAssertEqual(Finance.apiPrefix("A😀B", maxUTF16: 4), "A😀B")
        XCTAssertEqual(Finance.apiPrefix("abc", maxUTF16: -1), "")
        XCTAssertEqual(Finance.apiPrefix(String(repeating: cluster, count: 251), maxUTF16: 500).utf16.count, 500)
    }
    func testVoiceRejects501UTF16UnitsBeforeTransportWithoutTruncating() async throws {
        let words = String(repeating: "က\u{103A}", count: 250) + "a"
        XCTAssertEqual(words.utf16.count, 501); XCTAssertLessThan(words.count, 500)
        let mock = MockTransport([])
        do { _ = try await client(mock).parseVoice(token: "token", transcripts: [words]); XCTFail() }
        catch let error as ValidationError { XCTAssertEqual(error, .invalidText) }
        let requests = await mock.allRequests(); XCTAssertTrue(requests.isEmpty)
    }
}
