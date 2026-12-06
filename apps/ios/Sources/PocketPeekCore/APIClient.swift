import Foundation

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }; return (data, http)
    }
}
public enum APIError: Error, LocalizedError, Equatable, Sendable {
    case server(status: Int, code: String, message: String, retryAfter: TimeInterval?)
    case invalidResponse
    case insecureURL
    public var statusCode: Int? { if case .server(let status, _, _, _) = self { return status }; return nil }
    public var code: String? { if case .server(_, let code, _, _) = self { return code }; return nil }
    public var retryAfter: TimeInterval? { if case .server(_, _, _, let retry) = self { return retry }; return nil }
    public var errorDescription: String? {
        switch self {
        case .server(_, _, let message, _): return message
        case .invalidResponse: return "The server sent an unreadable reply. Your saved entries are kept."
        case .insecureURL: return "The server address must use HTTPS."
        }
    }
    public var permanentlyRejectsTransaction: Bool {
        (statusCode == 422 && code == "validation_failed") || (statusCode == 400 && code == "invalid_json")
    }
}

public struct MobileReferenceData: Decodable, Sendable {
    public let categories: [String]
    public let budgets: [Budget]
    public let months: [MonthPlan]
}

public struct APIClient: Sendable {
    public let baseURL: URL
    private let transport: any HTTPTransport
    private let referenceRoute = ReferenceRouteAvailability()
    public init(baseURL: URL, transport: any HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL; self.transport = transport
    }
    public func login(email: String, password: String) async throws -> AuthGrant {
        try await request("auth/token", method: "POST", body: LoginBody(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password))
    }
    public func register(email: String, password: String, fullName: String) async throws -> AuthGrant {
        try await request("auth/register", method: "POST", body: RegisterBody(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password, fullName: fullName))
    }
    public func transactions(token: String, updatedSince: String? = nil) async throws -> [TransactionDTO] {
        let response: TransactionsEnvelope = try await request("transactions", token: token, query: updatedSince.map { [URLQueryItem(name: "updatedSince", value: $0)] } ?? [])
        return response.transactions
    }
    public func saveTransactions(token: String, transactions: [TransactionInput]) async throws -> [TransactionDTO] {
        guard (1...50).contains(transactions.count) else { throw ValidationError.invalidText }
        try transactions.forEach(Finance.validate)
        let response: SavedEnvelope = try await request("transactions", method: "POST", token: token, body: TransactionsBody(transactions: transactions))
        return response.saved
    }
    public func deleteTransaction(token: String, id: String) async throws {
        try await emptyRequest("transactions/" + Self.pathComponent(id), method: "DELETE", token: token)
    }
    public func deleteAccount(token: String, password: String) async throws {
        try await emptyRequest("account", method: "DELETE", token: token, body: PasswordBody(password: password))
    }
    public func referenceData(token: String, from: String, to: String) async throws -> MobileReferenceData {
        guard Finance.validMonth(from), Finance.validMonth(to), from <= to else { throw ValidationError.invalidDate }
        let query = [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)]
        if await referenceRoute.shouldProbe() {
            do {
                return try await request("reference-data", token: token, query: query)
            } catch let error as APIError where error.statusCode == 404 || error.statusCode == 405 {
                // Skip repeated probes during a rolling deployment and check again after five minutes.
                await referenceRoute.markUnavailable()
            }
        }
        async let names = categories(token: token)
        async let limits = budgets(token: token)
        async let plans = monthPlans(token: token, from: from, to: to)
        return try await MobileReferenceData(categories: names, budgets: limits, months: plans)
    }
    public func categories(token: String) async throws -> [String] {
        let response: CategoriesEnvelope = try await request("categories", token: token); return response.categories
    }
    public func budgets(token: String) async throws -> [Budget] {
        let response: BudgetsEnvelope = try await request("budgets", token: token); return response.budgets
    }
    public func monthPlans(token: String, from: String, to: String) async throws -> [MonthPlan] {
        guard Finance.validMonth(from), Finance.validMonth(to), from <= to else { throw ValidationError.invalidDate }
        let response: MonthsEnvelope = try await request("budget-months", token: token, query: [.init(name: "from", value: from), .init(name: "to", value: to)])
        return response.months
    }
    public func saveMonthPlan(token: String, month: String, plan: MonthPlanInput, createOnly: Bool = false,
                              newCategories: [String] = []) async throws -> MonthPlan {
        guard Finance.validMonth(month) else { throw ValidationError.invalidDate }; try Finance.validate(plan)
        let headers = createOnly ? ["If-None-Match": "*"] : [:]
        let body = SaveMonthPlanBody(newMoney: plan.newMoney, carriedOver: plan.carriedOver, shares: plan.shares,
                                     newCategories: newCategories.isEmpty ? nil : newCategories)
        let response: MonthEnvelope = try await request("budget-months/" + month, method: "PUT", token: token,
                                                        body: body, headers: headers)
        return response.month
    }
    public func saveEndCheck(token: String, month: String, onHand: Int64) async throws -> MonthPlan {
        guard Finance.validMonth(month) else { throw ValidationError.invalidDate }
        guard onHand >= 0, onHand <= Finance.maxKyat else { throw ValidationError.invalidAmount }
        let response: MonthEnvelope = try await request("budget-months/" + month + "/end-check", method: "PUT", token: token, body: EndCheckBody(onHand: onHand)); return response.month
    }
    public func scan(token: String, image: Data, mediaType: String = "image/jpeg") async throws -> ScanResult {
        guard !image.isEmpty, image.count <= 3 * 1024 * 1024, ["image/jpeg", "image/png", "image/webp"].contains(mediaType) else { throw ValidationError.invalidText }
        return try await request("scan", method: "POST", token: token, body: ScanBody(image: image.base64EncodedString(), mediaType: mediaType))
    }
    public func parseVoice(token: String, transcripts: [String]) async throws -> VoiceResult {
        let words = transcripts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard (1...3).contains(words.count), words.allSatisfy({ $0.utf16.count <= 500 }) else { throw ValidationError.invalidText }
        return try await request("voice/parse", method: "POST", token: token, body: VoiceBody(transcripts: words))
    }
    private func request<T: Decodable>(_ path: String, method: String = "GET", token: String? = nil, query: [URLQueryItem] = []) async throws -> T {
        let (data, _) = try await send(path, method: method, token: token, query: query, body: nil)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw APIError.invalidResponse }
    }
    private func request<T: Decodable, B: Encodable>(_ path: String, method: String, token: String? = nil, body: B,
                                                     headers: [String: String] = [:]) async throws -> T {
        let (data, _) = try await send(path, method: method, token: token, query: [], body: try JSONEncoder().encode(body), headers: headers)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw APIError.invalidResponse }
    }
    private func emptyRequest(_ path: String, method: String, token: String) async throws {
        let (_, response) = try await send(path, method: method, token: token, query: [], body: nil)
        guard response.statusCode == 204 else { throw APIError.invalidResponse }
    }
    private func emptyRequest<B: Encodable>(_ path: String, method: String, token: String, body: B) async throws {
        let (_, response) = try await send(path, method: method, token: token, query: [], body: try JSONEncoder().encode(body))
        guard response.statusCode == 204 else { throw APIError.invalidResponse }
    }
    private func send(_ path: String, method: String, token: String?, query: [URLQueryItem], body: Data?,
                      headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        guard baseURL.scheme == "https" || (baseURL.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(baseURL.host ?? "")) else { throw APIError.insecureURL }
        let root = baseURL.absoluteString.hasSuffix("/") ? baseURL.absoluteString : baseURL.absoluteString + "/"
        guard let url = URL(string: root + path), var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw APIError.invalidResponse }
        if !query.isEmpty { components.queryItems = query }; guard let endpoint = components.url else { throw APIError.invalidResponse }
        var request = URLRequest(url: endpoint); request.httpMethod = method; request.timeoutInterval = 75; request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await transport.data(for: request)
        guard (200...299).contains(response.statusCode) else {
            let error = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            let retry = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw APIError.server(status: response.statusCode, code: error?.error.code ?? "http_error",
                                  message: error?.error.message ?? "The server could not complete this request. Please try again.", retryAfter: retry)
        }
        return (data, response)
    }
    private static func pathComponent(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? ""
    }
}
private actor ReferenceRouteAvailability {
    private var retryAt: ContinuousClock.Instant?

    func shouldProbe() -> Bool {
        guard let retryAt else { return true }
        return ContinuousClock.now >= retryAt
    }

    func markUnavailable() {
        retryAt = ContinuousClock.now + .seconds(300)
    }
}

private struct LoginBody: Encodable { let email: String; let password: String }
private struct RegisterBody: Encodable { let email: String; let password: String; let fullName: String }
private struct PasswordBody: Encodable { let password: String }
private struct TransactionsBody: Encodable { let transactions: [TransactionInput] }
private struct ScanBody: Encodable { let image: String; let mediaType: String }
private struct VoiceBody: Encodable { let transcripts: [String] }
private struct SaveMonthPlanBody: Encodable {
    let newMoney: Int64
    let carriedOver: Int64
    let shares: [MonthShare]
    let newCategories: [String]?
}
private struct EndCheckBody: Encodable { let onHand: Int64 }
private struct TransactionsEnvelope: Decodable { let transactions: [TransactionDTO] }
private struct SavedEnvelope: Decodable { let saved: [TransactionDTO] }
private struct CategoriesEnvelope: Decodable { let categories: [String] }
private struct BudgetsEnvelope: Decodable { let budgets: [Budget] }
private struct MonthsEnvelope: Decodable { let months: [MonthPlan] }
private struct MonthEnvelope: Decodable { let month: MonthPlan }
private struct ErrorEnvelope: Decodable { let error: ErrorBody }
private struct ErrorBody: Decodable { let code: String; let message: String }
