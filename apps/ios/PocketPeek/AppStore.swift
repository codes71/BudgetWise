import Foundation
import Combine
import Network
import PocketPeekCore

typealias SavedSession = AuthGrant

struct EntrySaveNotice: Identifiable {
    let id = UUID()
    let title: String
    fileprivate let owner: String
    fileprivate let entries: [TransactionInput]
}

@MainActor
final class AppStore: ObservableObject {
    @Published var session: AuthGrant?
    @Published var accounts: [AuthGrant] = []
    @Published var snapshot: AccountSnapshot?
    @Published private(set) var isOffline = false
    @Published var syncing = false
    @Published var signingIn = false
    @Published var deleting = false
    @Published var ready = false
    @Published private(set) var needsOnboarding = false
    @Published var requiresSignIn = false
    @Published var error: String?
    @Published var notice: String?
    @Published private(set) var entrySaveNotice: EntrySaveNotice?
    @Published var reminderMonth: String?
    @Published var language: String { didSet { UserDefaults.standard.set(language, forKey: "language") } }
    @Published var myanmarDigits: Bool { didSet { UserDefaults.standard.set(myanmarDigits, forKey: "myanmarDigits") } }
    @Published var cloudVoice: Bool { didSet { UserDefaults.standard.set(cloudVoice, forKey: "cloudVoice") } }
    @Published var remindersEnabled: Bool { didSet { if let id = session?.user.id { UserDefaults.standard.set(remindersEnabled, forKey: "reminders." + id) } } }
    let local: LocalStore
    let api: APIClient
    let syncEngine: SyncEngine
    let voice = VoiceController()
    let reminders = ReminderService()
    private let monitor = NWPathMonitor()
    private var generation = 0
    private var referenceRevision: [String: Int] = [:]
    private var accountWrites = 0
    private var drainingAccounts: [AuthGrant] = []
    private var starting = false
    private var undoRows: [TransactionDTO] = []
    private var undoOwner: String?
    private var undoTask: Task<Void, Never>?
    private var entrySaveTask: Task<Void, Never>?
    private let root: URL
    private static let pendingOnboardingKey = "onboarding-pending"
    @Published private(set) var canUndo = false
    #if DEBUG
    let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")
    let isDesignLab = ["-demo", "-design-lab"].allSatisfy(ProcessInfo.processInfo.arguments.contains)
    @Published private(set) var designData = OverviewDataFixture.launchSelection
    @Published private(set) var loadingDesignData = false
    #else
    let isDemo = false
    #endif

    init() throws {
        let defaults = UserDefaults.standard
        language = defaults.string(forKey: "language") ?? "en"
        myanmarDigits = defaults.bool(forKey: "myanmarDigits")
        cloudVoice = defaults.object(forKey: "cloudVoice") as? Bool ?? true
        remindersEnabled = false
        var dataRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PocketPeek", isDirectory: true)
        #if DEBUG
        if isDesignLab { dataRoot.appendPathComponent("DesignLab", isDirectory: true) }
        #endif
        root = dataRoot
        local = try LocalStore(directory: root.appendingPathComponent("Accounts", isDirectory: true))
        let configured = Bundle.main.object(forInfoDictionaryKey: "BudgetWiseAPIBaseURL") as? String ?? ""
        api = APIClient(baseURL: URL(string: configured) ?? URL(string: "https://api.budgetwise.invalid/api/v1/")!)
        syncEngine = SyncEngine(store: local, api: api)
        reminders.onOpenMonth = { [weak self] owner, month in
            guard self?.session?.user.id == owner else { return }
            self?.reminderMonth = month
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor [weak self] in
                self?.isOffline = offline
                if !offline { await self?.sync(automatic: true) }
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.pocketpeek.network"))
    }
    deinit { monitor.cancel() }
    var transactions: [TransactionDTO] { snapshot?.transactions.filter { !$0.deleted }.map(\.transaction).sorted { $0.date == $1.date ? $0.createdAt > $1.createdAt : $0.date > $1.date } ?? [] }
    var categories: [String] { let list = snapshot?.categories ?? []; return list.isEmpty ? Finance.builtInCategories : list }
    var monthPlans: [MonthPlan] { snapshot?.monthPlans ?? [] }
    var pendingCount: Int { snapshot?.pendingCount ?? 0 }
    var failedCount: Int { snapshot?.transactions.filter { !$0.deleted && $0.state == .failed }.count ?? 0 }
    func text(_ english: String, _ burmese: String) -> String { language == "my" ? burmese : english }
    var syncStatusText: String {
        if isDemo { return text("Demo", "နမူနာ") }
        if requiresSignIn { return text("Sign in", "အကောင့်ဝင်ရန်") }
        if failedCount > 0 { return text("Sync issue", "ချိတ်ဆက်မှု အမှား") }
        if isOffline { return text("Offline", "လိုင်းမရှိ") }
        if syncing { return text("Syncing…", "ချိတ်ဆက်နေသည်") }
        if pendingCount > 0 { return text("Queued", "စောင့်နေသည်") }
        if notice != nil { return text("Check sync", "ချိတ်ဆက်မှု စစ်ဆေးရန်") }
        return text("Synced", "ချိတ်ဆက်ပြီး")
    }
    func money(_ amount: Int64) -> String {
        let formatted = Finance.formatKyat(amount)
        guard myanmarDigits else { return formatted }
        return String(formatted.unicodeScalars.map { scalar -> Character in
            if scalar.value >= 48 && scalar.value <= 57 { return Character(UnicodeScalar(scalar.value - 48 + 0x1040)!) }
            return Character(scalar)
        })
    }
    func amount(_ rows: [TransactionDTO], type: TransactionType) -> Int64 {
        rows.filter { $0.type == type }.reduce(0) { result, row in
            let sum = result.addingReportingOverflow(row.amountKyat)
            return sum.overflow ? Finance.maxKyat : min(sum.partialValue, Finance.maxKyat)
        }
    }
    func start() async {
        guard !starting, !ready else { return }; starting = true
        defer { ready = true }
        do {
            #if DEBUG
            if isDemo { await loadDemo(); return }
            #endif
            accounts = try KeychainVault.read([AuthGrant].self, key: "accounts") ?? []
            drainingAccounts = try KeychainVault.read([AuthGrant].self, key: "pendingAccounts") ?? []
            // The durable local receipts are authoritative even if Keychain cleanup already partially completed.
            for owner in await local.confirmedDeletionOwners() { try await finishDeletion(owner) }
            if let id = UserDefaults.standard.string(forKey: "activeAccount"), let grant = accounts.first(where: { $0.user.id == id }) { try await activate(grant) }
            else if !drainingAccounts.isEmpty { Task { await sync(automatic: true) } }
        } catch { self.error = error.localizedDescription }
    }
    func authenticate(email: String, password: String, name: String?, registering: Bool) async throws {
        try await authenticate(email: email, password: password, name: name, registering: registering, expectedOwner: nil)
    }

    func reauthenticate(owner: String, password: String) async throws {
        guard let user = session?.user, user.id == owner else { throw reauthenticationAccountError() }
        try await authenticate(email: user.email, password: password, name: nil, registering: false, expectedOwner: owner)
    }

    private func reauthenticationAccountError() -> APIError {
        .server(status: 0, code: "wrong_reauthentication_account",
                message: text("Sign in again with the account shown.", "ပြထားသည့် အကောင့်ဖြင့် ပြန်ဝင်ပါ။"), retryAfter: nil)
    }

    private func authenticate(email: String, password: String, name: String?, registering: Bool, expectedOwner: String?) async throws {
        guard !isDemo else { throw APIError.server(status: 0, code: "demo_only", message: "Close demo mode before signing into a real account.", retryAfter: nil) }
        guard !signingIn, !deleting else { throw ValidationError.busy }
        signingIn = true; defer { signingIn = false }
        let captured = generation
        let grant = try await (registering ? api.register(email: email, password: password, fullName: name ?? "") : api.login(email: email, password: password))
        guard !(await local.snapshot(ownerID: expectedOwner ?? grant.user.id)).deletionConfirmed else { throw ValidationError.accountDeleted }
        if let expectedOwner {
            guard captured == generation, session?.user.id == expectedOwner, grant.user.id == expectedOwner else {
                throw reauthenticationAccountError()
            }
        }
        if registering {
            try await local.saveDraft(ownerID: grant.user.id, key: Self.pendingOnboardingKey, data: Data([1]))
        }
        guard !deleting else { throw ValidationError.busy }
        var updated = accounts.filter { $0.user.id != grant.user.id }; updated.append(grant)
        try KeychainVault.write(updated, key: "accounts")
        accounts = updated
        try await activate(grant)
    }

    func activate(_ grant: AuthGrant) async throws {
        guard !deleting else { throw ValidationError.busy }
        generation += 1
        let captured = generation
        let previousOwner = session?.user.id
        let onboardingPending = await local.draft(ownerID: grant.user.id, key: Self.pendingOnboardingKey) != nil
        let state = await local.snapshot(ownerID: grant.user.id)
        guard captured == generation, !deleting else { throw ValidationError.busy }
        guard !state.deletionConfirmed else { try await finishDeletion(grant.user.id); throw ValidationError.accountDeleted }
        voice.cancel(); undoTask?.cancel(); canUndo = false
        clearEntrySaveNotice()
        session = grant; snapshot = state; error = nil; requiresSignIn = false
        needsOnboarding = onboardingPending
        UserDefaults.standard.set(grant.user.id, forKey: "activeAccount")
        remindersEnabled = UserDefaults.standard.bool(forKey: "reminders." + grant.user.id)
        try await reload(owner: grant.user.id)
        if let previousOwner { await reminders.cancel(ownerID: previousOwner) }
        guard captured == generation else { return }
        if let month = reminders.takePendingMonth(ownerID: grant.user.id) { reminderMonth = month }
        Task { await sync(automatic: true) }
    }

    func finishOnboarding(owner: String) async throws {
        guard !deleting, session?.user.id == owner else { throw ValidationError.accountDeleted }
        try await local.saveDraft(ownerID: owner, key: Self.pendingOnboardingKey, data: nil)
        clearDraft(owner: owner, key: StartingIncome.draftKey)
        if session?.user.id == owner { needsOnboarding = false }
    }

    func signOut() async {
        if isDemo {
            generation += 1; voice.cancel(); session = nil; snapshot = nil; needsOnboarding = false
            clearEntrySaveNotice()
            return
        }
        guard !deleting, let owner = session?.user.id else { return }
        let captured = generation
        do {
            let state = await local.snapshot(ownerID: owner)
            guard session?.user.id == owner, captured == generation, !deleting else { return }
            if state.pendingCount > 0, let grant = session {
                let pending = drainingAccounts.filter { $0.user.id != owner } + [grant]
                try KeychainVault.write(pending, key: "pendingAccounts"); drainingAccounts = pending
            }
            let remaining = accounts.filter { $0.user.id != owner }
            try KeychainVault.write(remaining, key: "accounts")
            accounts = remaining
            generation += 1; voice.cancel(); session = nil; snapshot = nil; canUndo = false; needsOnboarding = false
            undoTask?.cancel(); undoRows = []; undoOwner = nil
            clearEntrySaveNotice()
            UserDefaults.standard.removeObject(forKey: "activeAccount")
            await reminders.cancel(ownerID: owner)
            Task { await sync(automatic: true) }
        } catch { self.error = error.localizedDescription }
    }
    func sync(automatic: Bool = false) async {
        guard !isDemo, !syncing, !deleting, !canUndo, session != nil || !drainingAccounts.isEmpty else { return }
        let captured = generation
        syncing = true
        defer {
            syncing = false
            if captured != generation, session != nil, !deleting { Task { await sync(automatic: true) } }
        }
        let active = session
        var seen = Set<String>()
        let grants = ([active].compactMap { $0 } + accounts + drainingAccounts).filter { seen.insert($0.user.id).inserted }
        for grant in grants {
            guard !deleting else { return }
            let isActive = session?.user.id == grant.user.id
            let state = await local.snapshot(ownerID: grant.user.id)
            guard !state.deletionConfirmed else { continue }
            if !isActive && state.pendingCount == 0 { continue }
            if !isActive, let expiry = Finance.parseTimestamp(grant.expiresAt), expiry <= Date() { continue }
            if automatic && isActive && requiresSignIn { continue }
            do {
                let report = try await syncEngine.sync(ownerID: grant.user.id, token: grant.token, fullPull: isActive)
                if isActive {
                    try await refreshReferenceData(grant)
                    if (await local.snapshot(ownerID: grant.user.id)).pendingCount > 0 {
                        _ = try await syncEngine.sync(ownerID: grant.user.id, token: grant.token, fullPull: false)
                    }
                }
                if drainingAccounts.contains(where: { $0.user.id == grant.user.id }), (await local.snapshot(ownerID: grant.user.id)).pendingCount == 0 {
                    let remaining = drainingAccounts.filter { $0.user.id != grant.user.id }
                    try KeychainVault.write(remaining, key: "pendingAccounts"); drainingAccounts = remaining
                }
                guard session?.user.id == grant.user.id, captured == generation else { continue }
                try await reload(owner: grant.user.id); requiresSignIn = false
                if report.failed > 0 || failedCount > 0 { self.notice = text("Some entries need attention. They remain on this iPhone.", "စာရင်းအချို့ကို ပြန်စစ်ဖို့လိုပါတယ်။ ဒီဖုန်းမှာ ဆက်သိမ်းထားပါတယ်။") } else { notice = nil }
                if remindersEnabled { await reminders.schedule(ownerID: grant.user.id, months: monthPlans, language: language) }
            } catch {
                guard session?.user.id == grant.user.id, captured == generation else { continue }
                if (error as? APIError)?.statusCode == 401 { requiresSignIn = true }
                if automatic { self.notice = text("Entries are saved on this iPhone. Sync will retry when available.", "စာရင်းတွေကို ဒီဖုန်းမှာ သိမ်းထားပါတယ်။ ချိတ်ဆက်နိုင်တဲ့အခါ ပြန်စမ်းပါမယ်။") }
                else { self.error = error.localizedDescription }
                try? await reload(owner: grant.user.id)
            }
        }
    }
    /// Normal sync covers a rolling window. Older transaction months need their own confirmed plan.
    func refreshLedgerCarry(for month: String) async {
        guard !isDemo, !isOffline else { return }
        if referenceMonthRange().contains(month), snapshot?.carriedOver(in: month) != nil || syncing { return }
        do {
            try await refreshMonthPlan(for: month)
        } catch {
            // Keep any last confirmed data. An unverified amount stays explicitly unknown in the ledger.
        }
    }

    func canOfferPlanCreation(for month: String) -> Bool {
        isDemo || (!isOffline && snapshot?.confirmedPlanRanges.contains(where: { $0.contains(month) }) == true)
    }

    /// Returns nil only after a successful lookup confirms the month has no plan.
    @discardableResult
    func refreshMonthPlan(for month: String) async throws -> MonthPlan? {
        guard !deleting, let grant = session else { throw ValidationError.accountDeleted }
        guard !isDemo else { return monthPlans.first { $0.month == month } }
        guard !isOffline else { throw URLError(.notConnectedToInternet) }
        guard accountWrites == 0 else { throw ValidationError.busy }
        let owner = grant.user.id
        let captured = generation
        let revision = referenceRevision[owner, default: 0]
        let plan = try await lookupMonthPlan(month, token: grant.token)
        try Task.checkCancellation()
        guard !deleting, generation == captured, session?.user.id == owner else { throw CancellationError() }
        guard accountWrites == 0, referenceRevision[owner, default: 0] == revision else { throw ValidationError.busy }
        let plans = plan.map { [$0] } ?? []
        try await local.cacheReferenceData(ownerID: owner, monthPlans: plans, monthRange: month...month)
        try await recoverEndChecks(owner: owner, plans: plans)
        try await reload(owner: owner)
        try Task.checkCancellation()
        guard generation == captured else { throw CancellationError() }
        guard accountWrites == 0, referenceRevision[owner, default: 0] == revision else { throw ValidationError.busy }
        return plan
    }

    private func lookupMonthPlan(_ month: String, token: String) async throws -> MonthPlan? {
        let plans = try await api.monthPlans(token: token, from: month, to: month)
        guard plans.count <= 1, plans.allSatisfy({ $0.month == month && Finance.roundedKyat($0.carriedOver) != nil }) else {
            throw APIError.invalidResponse
        }
        return plans.first
    }

    private func refreshReferenceData(_ grant: AuthGrant) async throws {
        let revision = referenceRevision[grant.user.id, default: 0]
        let range = referenceMonthRange()
        let reference = try await api.referenceData(token: grant.token, from: range.lowerBound, to: range.upperBound)
        guard revision == referenceRevision[grant.user.id, default: 0] else { return }
        try await local.cacheReferenceData(ownerID: grant.user.id, categories: reference.categories,
                                           budgets: reference.budgets, monthPlans: reference.months, monthRange: range)
        try await recoverEndChecks(owner: grant.user.id, plans: reference.months)

        let historicalMonths = await local.snapshot(ownerID: grant.user.id).monthPlans.map(\.month)
        for month in historicalMonths where !range.contains(month) {
            guard await local.draft(ownerID: grant.user.id, key: "end-check-" + month) != nil else { continue }
            try Task.checkCancellation()
            guard session?.user.id == grant.user.id, referenceRevision[grant.user.id, default: 0] == revision else { return }
            guard let plan = try? await lookupMonthPlan(month, token: grant.token) else { continue }
            try Task.checkCancellation()
            guard session?.user.id == grant.user.id, referenceRevision[grant.user.id, default: 0] == revision else { return }
            try await recoverEndChecks(owner: grant.user.id, plans: [plan])
        }
    }
    private func reload(owner: String) async throws {
        let state = await local.snapshot(ownerID: owner)
        guard session?.user.id == owner else { return }
        snapshot = state
    }
    func save(_ inputs: [TransactionInput], owner: String, replacing old: [String] = [], expected: [TransactionDTO]? = nil,
              offerUndoForNewEntries: Bool = false) async throws {
        guard !deleting, session?.user.id == owner else { throw ValidationError.accountDeleted }
        let captured = generation
        let added: [String]
        if old.isEmpty {
            added = try await local.add(ownerID: owner, inputs: inputs)
        } else {
            try await local.replace(ownerID: owner, oldClientIDs: old, inputs: inputs, expected: expected)
            added = []
        }
        try await reload(owner: owner)
        if offerUndoForNewEntries, !added.isEmpty, captured == generation, session?.user.id == owner, !deleting {
            let ids = Set(added)
            showEntrySaveNotice(owner: owner, entries: inputs.filter { ids.contains($0.clientId) })
        }
        Task { await sync(automatic: true) }
    }

    private func showEntrySaveNotice(owner: String, entries: [TransactionInput]) {
        clearEntrySaveNotice()
        let title: String
        if entries.count > 1 {
            title = text("Entries saved", "စာရင်းများ သိမ်းပြီးပါပြီ")
        } else if entries.first?.type == .income {
            title = text("Income saved", "ဝင်ငွေ သိမ်းပြီးပါပြီ")
        } else {
            title = text("Expense saved", "အသုံးစရိတ် သိမ်းပြီးပါပြီ")
        }
        let notice = EntrySaveNotice(title: title, owner: owner, entries: entries)
        entrySaveNotice = notice
        entrySaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, self?.entrySaveNotice?.id == notice.id else { return }
            self?.entrySaveNotice = nil
        }
    }

    private func clearEntrySaveNotice() {
        entrySaveTask?.cancel()
        entrySaveTask = nil
        entrySaveNotice = nil
    }

    func undoEntrySave(id: UUID) async {
        guard let saved = entrySaveNotice, saved.id == id,
              session?.user.id == saved.owner, !deleting else { return }
        let captured = generation
        clearEntrySaveNotice()
        do {
            try await local.delete(ownerID: saved.owner, clientIDs: saved.entries.map(\.clientId), matching: saved.entries)
            try await reload(owner: saved.owner)
            Task { await sync(automatic: true) }
        } catch {
            if captured == generation { self.error = error.localizedDescription }
        }
    }
    func delete(_ rows: [TransactionDTO], owner expectedOwner: String? = nil) async {
        guard !deleting, let owner = session?.user.id, expectedOwner == nil || expectedOwner == owner else { return }
        let captured = generation
        do {
            try await local.delete(ownerID: owner, clientIDs: rows.map(\.clientId))
            try await reload(owner: owner)
            guard captured == generation, session?.user.id == owner else { return }
            undoRows = rows; undoOwner = owner; canUndo = true
            undoTask?.cancel()
            undoTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                self?.canUndo = false; await self?.sync(automatic: true)
            }
        } catch { self.error = error.localizedDescription }
    }
    func undo() async {
        guard !deleting, let owner = undoOwner, session?.user.id == owner, canUndo else { return }
        undoTask?.cancel()
        do {
            try await local.undoDelete(ownerID: owner, clientIDs: undoRows.map(\.clientId))
            try await reload(owner: owner); canUndo = false
        } catch { self.error = error.localizedDescription }
    }
    func savePlan(month: String, newMoney: Int64, carriedOver: Int64, shares: [MonthShare], creating: Bool,
                  newCategories: [String] = []) async throws {
        guard !deleting, let grant = session else { throw ValidationError.accountDeleted }
        let captured = generation
        let input = MonthPlanInput(newMoney: newMoney, carriedOver: carriedOver, shares: shares)
        try Finance.validate(input)
        if creating {
            // Check again before saving (including against servers that lack the create-only precondition).
            guard try await refreshMonthPlan(for: month) == nil else {
                throw APIError.server(status: 412, code: "plan_already_exists", message: "A plan already exists.", retryAfter: nil)
            }
            guard generation == captured, !deleting else { throw ValidationError.accountDeleted }
        }
        accountWrites += 1; referenceRevision[grant.user.id, default: 0] += 1
        defer { accountWrites -= 1; referenceRevision[grant.user.id, default: 0] += 1 }
        let result: MonthPlan
        if isDemo {
            result = MonthPlan(month: month, newMoney: Double(newMoney), carriedOver: Double(carriedOver), shares: shares.map { Budget(category: $0.category, limit: Double($0.limit)) })
        } else {
            result = try await api.saveMonthPlan(token: grant.token, month: month, plan: input, createOnly: creating,
                                                 newCategories: newCategories)
        }
        guard generation == captured, session?.user.id == grant.user.id, !deleting else {
            throw ValidationError.accountDeleted
        }
        let confirmedCategories = Set(result.shares.map(\.category))
        guard result.month == month, newCategories.allSatisfy(confirmedCategories.contains) else {
            throw APIError.invalidResponse
        }
        let updatedCategories = newCategories.isEmpty ? nil : Array(Set(categories).union(newCategories)).sorted()
        try await cachePlan(result, owner: grant.user.id, categories: updatedCategories)
        try await reload(owner: grant.user.id)
    }
    private func cachePlan(_ plan: MonthPlan, owner: String, categories: [String]? = nil) async throws {
        try await local.cacheReferenceData(ownerID: owner, categories: categories,
                                           budgets: plan.month == Finance.month() ? plan.shares : nil, monthPlans: [plan])
    }
    func refreshRequired() async throws {
        undoTask?.cancel(); canUndo = false
        guard !isDemo, !deleting, let grant = session else { throw ValidationError.accountDeleted }
        let captured = generation
        while syncing { try await Task.sleep(for: .milliseconds(100)); guard captured == generation, !deleting else { throw ValidationError.accountDeleted } }
        syncing = true; defer { syncing = false }
        _ = try await syncEngine.sync(ownerID: grant.user.id, token: grant.token, fullPull: true)
        try await refreshReferenceData(grant)
        if (await local.snapshot(ownerID: grant.user.id)).pendingCount > 0 {
            _ = try await syncEngine.sync(ownerID: grant.user.id, token: grant.token, fullPull: false)
        }
        guard session?.user.id == grant.user.id, captured == generation else { throw ValidationError.accountDeleted }
        try await reload(owner: grant.user.id)
        guard pendingCount == 0 else { throw ValidationError.busy }
    }
    func endCheck(month: String, onHand: Int64, recordMissing: Bool) async throws {
        guard !deleting, let grant = session, month < Finance.month() else { throw ValidationError.invalidDate }
        guard accountWrites == 0 else { throw ValidationError.busy }
        let owner = grant.user.id
        let captured = generation
        let key = "end-check-" + month
        accountWrites += 1; referenceRevision[owner, default: 0] += 1
        defer { accountWrites -= 1; referenceRevision[owner, default: 0] += 1 }
        let previous = try await loadEndCheckIntent(owner: owner, key: key)
        try await refreshRequired()
        guard !deleting, generation == captured, session?.user.id == owner else { throw ValidationError.accountDeleted }
        guard pendingCount == 0 else { throw ValidationError.busy }

        if let previous {
            if let pending = try await loadEndCheckIntent(owner: owner, key: key) {
                guard let remote = try await lookupMonthPlan(month, token: grant.token) else { throw APIError.invalidResponse }
                guard !deleting, generation == captured, session?.user.id == owner else { throw ValidationError.accountDeleted }
                if pending.isConfirmed(by: remote) {
                    try await local.completeEndCheck(ownerID: owner, plan: remote, adjustment: pending.adjustment, intentKey: key)
                } else {
                    guard pending.canRetry(against: remote), pending.matches(onHand: onHand, recordMissing: recordMissing) else {
                        throw APIError.server(status: 409, code: "end_check_pending",
                            message: text("An earlier month-end check for \(money(pending.onHand)) is still pending. Refresh before saving again.",
                                          "\(money(pending.onHand)) ဖြင့် စစ်ထားသော လကုန်စာရင်းကို အတည်မပြုရသေးပါ။ မသိမ်းမီ ပြန်ယူပါ။"), retryAfter: nil)
                    }
                    try await sendEndCheck(pending, month: month, grant: grant, key: key)
                }
            }
            try await finishSavingEndCheck(owner: owner)
            guard previous.matches(onHand: onHand, recordMissing: recordMissing) else {
                throw APIError.server(status: 409, code: "end_check_recovered",
                    message: text("Your earlier month-end check was recovered. Review the updated amounts before saving again.",
                                  "အရင် လကုန်စာရင်းစစ်ချက်ကို ပြန်ယူပြီးပါပြီ။ မသိမ်းမီ မွမ်းမံထားသော ပမာဏများကို စစ်ကြည့်ပါ။"), retryAfter: nil)
            }
            return
        }

        let plan: MonthPlan?
        if referenceMonthRange().contains(month) {
            plan = monthPlans.first { $0.month == month }
        } else {
            plan = try await lookupMonthPlan(month, token: grant.token)
            guard !deleting, generation == captured, session?.user.id == owner else { throw ValidationError.accountDeleted }
        }
        guard let plan else { throw ValidationError.busy }
        let spent = amount(transactions.filter { $0.date.hasPrefix(month) }, type: .expense)
        let total = Finance.roundedKyat(plan.total) ?? 0
        let missing = total - spent - onHand
        let adjustment = recordMissing && missing > 0 ? TransactionInput(type: .expense, amount: missing, category: "Other", description: text("Month-end spending adjustment", "လကုန် အသုံးစရိတ်ညှိခြင်း"), date: monthEnd(month), source: .manual) : nil
        let intent = MonthEndIntent(onHand: onHand, startedAt: Finance.timestamp(), adjustment: adjustment, confirmed: false,
                                    baseline: .init(checkedAt: plan.endCheck?.checkedAt), recordMissing: recordMissing)
        try await local.saveDraft(ownerID: owner, key: key, data: try JSONEncoder().encode(intent))
        try await sendEndCheck(intent, month: month, grant: grant, key: key)
        try await finishSavingEndCheck(owner: owner)
    }

    private func sendEndCheck(_ intent: MonthEndIntent, month: String, grant: AuthGrant, key: String) async throws {
        // No gap entry exists until the server confirms the check. A fixed UUID makes recovery idempotent.
        let result = try await api.saveEndCheck(token: grant.token, month: month, onHand: intent.onHand)
        guard result.month == month, Finance.roundedKyat(result.endCheck?.onHand ?? -1) == intent.onHand else { throw APIError.invalidResponse }
        var confirmed = intent; confirmed.confirmed = true
        try await local.saveDraft(ownerID: grant.user.id, key: key, data: try JSONEncoder().encode(confirmed))
        try await local.completeEndCheck(ownerID: grant.user.id, plan: result, adjustment: intent.adjustment, intentKey: key)
    }

    private func finishSavingEndCheck(owner: String) async throws {
        try await reload(owner: owner)
        if session?.user.id == owner, remindersEnabled { await reminders.schedule(ownerID: owner, months: monthPlans, language: language) }
        Task { await sync(automatic: true) }
    }
    func deleteAccount(password: String) async throws {
        guard !isDemo, !deleting, let grant = session else { throw ValidationError.accountDeleted }
        deleting = true; defer { deleting = false }
        voice.cancel()
        while syncing || accountWrites > 0 { try await Task.sleep(for: .milliseconds(100)) }
        // Keep the original bearer for interrupted deletion retries after the server locks the account.
        let attempt = try KeychainVault.read(AuthGrant.self, key: "deletion." + grant.user.id) ?? grant
        try KeychainVault.write(attempt, key: "deletion." + grant.user.id)
        do { try await api.deleteAccount(token: attempt.token, password: password) }
        catch let failure as APIError where failure.statusCode == 401 && failure.code != "invalid_password" {
            let refreshed = try await api.login(email: grant.user.email, password: password)
            guard refreshed.user.id == grant.user.id else { throw ValidationError.accountDeleted }
            try KeychainVault.write(refreshed, key: "deletion." + grant.user.id)
            try await api.deleteAccount(token: refreshed.token, password: password)
        }
        try await local.confirmAccountDeletion(ownerID: grant.user.id)
        try await finishDeletion(grant.user.id)
    }
    private func finishDeletion(_ owner: String) async throws {
        // Quarantine before any fallible cleanup. Stale in-memory rows must never remain visible after confirmation.
        if session?.user.id == owner {
            generation += 1; voice.cancel(); undoTask?.cancel(); canUndo = false; undoRows = []; undoOwner = nil
            clearEntrySaveNotice()
            session = nil; snapshot = nil; needsOnboarding = false; UserDefaults.standard.removeObject(forKey: "activeAccount")
        }
        await reminders.cancel(ownerID: owner, forgetHistory: true)
        try await local.finishAccountDeletion(ownerID: owner)
        try removeDrafts(owner: owner)
        let updated = accounts.filter { $0.user.id != owner }
        try KeychainVault.write(updated, key: "accounts"); accounts = updated
        let waiting = drainingAccounts.filter { $0.user.id != owner }
        try KeychainVault.write(waiting, key: "pendingAccounts"); drainingAccounts = waiting
        try KeychainVault.remove(key: "deletion." + owner)
        let defaults = UserDefaults.standard
        ["reminders." + owner, "consent.\(owner).scan", "consent.\(owner).voice"].forEach { defaults.removeObject(forKey: $0) }
    }
    func consent(_ feature: String, owner: String) -> Bool { UserDefaults.standard.integer(forKey: "consent.\(owner).\(feature)") == 1 }
    func setConsent(_ feature: String, owner: String, allowed: Bool) { UserDefaults.standard.set(allowed ? 1 : 0, forKey: "consent.\(owner).\(feature)") }
    @discardableResult func saveDraft<T: Encodable>(_ value: T, owner: String, key: String) -> Bool {
        guard !deleting, session?.user.id == owner else { return false }
        do {
            let url = draftURL(owner: owner, key: key)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func loadDraft<T: Decodable>(_ type: T.Type, owner: String, key: String) -> T? {
        guard session?.user.id == owner, let data = try? Data(contentsOf: draftURL(owner: owner, key: key)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    func clearDraft(owner: String, key: String) { try? FileManager.default.removeItem(at: draftURL(owner: owner, key: key)) }
    private func draftURL(owner: String, key: String) -> URL { root.appendingPathComponent("Drafts", isDirectory: true).appendingPathComponent(Data(owner.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")).appendingPathComponent(key + ".json") }
    private func removeDrafts(owner: String) throws {
        let folder = draftURL(owner: owner, key: "manual").deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
    private struct MonthEndIntent: Codable {
        struct Baseline: Codable { let checkedAt: String? }

        var onHand: Int64
        var startedAt: String
        var adjustment: TransactionInput?
        var confirmed: Bool
        var baseline: Baseline?
        var recordMissing: Bool?

        func matches(onHand: Int64, recordMissing: Bool) -> Bool {
            guard self.onHand == onHand else { return false }
            if let recordedChoice = self.recordMissing { return recordedChoice == recordMissing }
            return adjustment == nil || recordMissing
        }

        func isConfirmed(by plan: MonthPlan) -> Bool {
            guard let check = plan.endCheck, let checked = Finance.parseTimestamp(check.checkedAt) else { return false }
            if confirmed { return true }
            guard Finance.roundedKyat(check.onHand) == onHand else { return false }
            if let baseline {
                guard let previousCheck = baseline.checkedAt else { return true }
                return Finance.parseTimestamp(previousCheck).map { checked > $0 } ?? false
            }
            return Finance.parseTimestamp(startedAt).map { checked >= $0 } ?? false
        }

        func canRetry(against plan: MonthPlan) -> Bool {
            guard !confirmed else { return false }
            if let baseline { return plan.endCheck?.checkedAt == baseline.checkedAt }
            guard let check = plan.endCheck else { return true }
            // Older intents recorded the device time instead of the previous server check.
            guard let checked = Finance.parseTimestamp(check.checkedAt), let started = Finance.parseTimestamp(startedAt) else {
                return false
            }
            return checked < started
        }
    }

    private func loadEndCheckIntent(owner: String, key: String) async throws -> MonthEndIntent? {
        guard let data = await local.draft(ownerID: owner, key: key) else { return nil }
        return try JSONDecoder().decode(MonthEndIntent.self, from: data)
    }

    private func recoverEndChecks(owner: String, plans: [MonthPlan]) async throws {
        for plan in plans {
            let key = "end-check-" + plan.month
            guard let intent = try? await loadEndCheckIntent(owner: owner, key: key), intent.isConfirmed(by: plan) else { continue }
            try await local.completeEndCheck(ownerID: owner, plan: plan, adjustment: intent.adjustment, intentKey: key)
        }
    }
    private func referenceMonthRange() -> ClosedRange<String> {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Yangon")!
        let now = Date()
        return Finance.month(calendar.date(byAdding: .month, value: -12, to: now)!)...Finance.month(calendar.date(byAdding: .month, value: 11, to: now)!)
    }
    private func monthEnd(_ month: String) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Yangon")!
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, let first = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)), let next = cal.date(byAdding: .month, value: 1, to: first), let last = cal.date(byAdding: .day, value: -1, to: next) else { return Finance.date() }
        return Finance.date(last)
    }
    #if DEBUG
    func selectDesignData(_ fixture: OverviewDataFixture) async {
        guard isDesignLab, !loadingDesignData else { return }
        loadingDesignData = true
        defer { loadingDesignData = false }

        let captured = generation
        let owner = "design-lab-" + Finance.month() + "-" + fixture.rawValue
        do {
            let seedKey = "overview-seed"
            // Keep local edits, including an intentionally empty ledger, when switching fixtures.
            if await local.draft(ownerID: owner, key: seedKey) == nil {
                let rows = fixture.rows()
                if !rows.isEmpty { try await local.add(ownerID: owner, inputs: rows) }
                let choices = Set(Finance.builtInCategories + rows.map(\.category))
                let plan = fixture.plan
                try await local.cacheReferenceData(ownerID: owner, categories: choices.sorted(),
                                                   budgets: plan?.shares, monthPlans: plan.map { [$0] })
                try await local.saveDraft(ownerID: owner, key: seedKey, data: Data([1]))
            }
            let state = await local.snapshot(ownerID: owner)
            guard captured == generation else { return }
            generation += 1
            undoTask?.cancel()
            canUndo = false
            undoRows = []
            undoOwner = nil
            clearEntrySaveNotice()
            voice.cancel()
            error = nil
            notice = nil
            requiresSignIn = false
            session = AuthGrant(token: "demo-no-network", expiresAt: "2099-01-01T00:00:00Z",
                                user: User(id: owner, email: "demo@example.invalid", fullName: "Pocket Peek demo"))
            snapshot = state
            designData = fixture
            UserDefaults.standard.set(fixture.rawValue, forKey: "designLabData")
        } catch { self.error = error.localizedDescription }
    }

    private func loadDemo() async {
        if isDesignLab { await selectDesignData(designData); return }
        let prototype = ProcessInfo.processInfo.arguments.contains("-prototype")
        let ownerID = prototype ? "local-demo-prototype" : "local-demo"
        let grant = AuthGrant(token: "demo-no-network", expiresAt: "2099-01-01T00:00:00Z", user: User(id: ownerID, email: "demo@example.invalid", fullName: "Pocket Peek demo"))
        session = grant
        let rows = [TransactionInput(type: .income, amount: 1500000, category: "Income", description: "Salary", date: Finance.date()), TransactionInput(type: .expense, amount: 6500, category: "Food", description: "Lunch", date: Finance.date()), TransactionInput(type: .expense, amount: 12000, category: "Transport", description: "Taxi home", date: Finance.date())]
        let state = await local.snapshot(ownerID: grant.user.id)
        if state.transactions.isEmpty {
            _ = try? await local.add(ownerID: ownerID, inputs: prototype ? DebugOverviewFixture.rows : rows)
        }
        if prototype && !state.monthPlans.contains(where: { $0.month == Finance.month() }) {
            try? await cachePlan(DebugOverviewFixture.plan, owner: ownerID)
        }
        try? await reload(owner: grant.user.id)
    }
    #endif
}
