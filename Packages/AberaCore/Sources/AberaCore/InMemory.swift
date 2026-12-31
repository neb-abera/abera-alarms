import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public actor MemoryCredentials: CredentialStore {
    var session: Session?

    public init(_ session: Session? = nil) { self.session = session }

    public func load() -> Session? { session }
    public func save(_ session: Session) { self.session = session }
    public func remove() { session = nil }
}

public actor MemoryDocuments: DocumentStore {
    var files: [String: Data] = [:]

    public init() {}

    public func load(_ name: String) -> Data? { files[name] }
    public func save(_ data: Data, as name: String) { files[name] = data }
}

/// Weigh-ins as Apple Health would give them.
public actor MemoryWeights: WeightReading {
    public var stored: [WeightSample]
    public var denied = false
    /// A read that throws, as Apple Health does while the phone is locked.
    public var failure: String?

    public init(_ stored: [WeightSample] = []) { self.stored = stored }

    public func add(_ sample: WeightSample) { stored.append(sample) }
    public func deny() { denied = true }
    public func fail(_ reason: String?) { failure = reason }

    public func samples(since: Date) async throws -> [WeightSample] {
        if let failure { throw ReadFailure(reason: failure) }
        // Apple Health answers a denied read with nothing, not an error.
        return denied ? [] : stored.filter { $0.date >= since }
    }

    struct ReadFailure: Error, CustomStringConvertible {
        let reason: String
        var description: String { reason }
    }
}

/// Food as Apple Health would total it.
public actor MemoryFood: CalorieReading {
    public var stored: [FoodDay]
    public var failure: String?

    public init(_ stored: [FoodDay] = []) { self.stored = stored }

    public func set(_ days: [FoodDay]) { stored = days }
    public func fail(_ reason: String?) { failure = reason }

    public func food(from: Date, to: Date, calendar: Calendar) async throws -> [FoodDay] {
        if let failure { throw MemoryWeights.ReadFailure(reason: failure) }
        return stored.filter { $0.date >= from }
    }
}

/// abera.tech's /api/app in memory: the sign-in exchange, one person's
/// requests, the wish list, the fitness summary, weigh-ins, and food. For the
/// tests and the demo build.
public actor FakeAberaServer: HTTPTransport {
    public var requestItems: [RequestItem]
    public var wishItems: [WishItem]
    public var fitnessSummary: FitnessSummary
    public private(set) var weights: [String: Double] = [:]
    /// What the phone reported for runs that uploaded nothing.
    public private(set) var healthReports: [String] = []
    /// The same for the food.
    public private(set) var foodReports: [String] = []
    /// Food by day, in kcal.
    public private(set) var food: [String: Double] = [:]
    /// Body fat by day, as abera.tech stores it from the phone's uploads.
    public private(set) var bodyFat: [String: Double] = [:]
    public private(set) var calls: [String] = []
    public var offline = false
    /// Every write times out, as build 56's status write did (15 Dec 2026).
    public var writesTimeOut = false
    /// Fitness and the wish list answer 502, as when Notion or the model is down.
    public var readsFail = false
    public var latency: Duration = .zero
    /// The token the server accepts; empty when the session was ended.
    public var token: String
    public var role: Session.Role
    public var name: String
    /// Codes and their PKCE challenges, as the Google hand-off stores them.
    var codes: [String: String] = [:]
    private var nextId = 1

    public init(
        token: String, name: String = "Heb", role: Session.Role = .household,
        requests: [RequestItem] = [], wishList: [WishItem] = [],
        fitness: FitnessSummary = FitnessSummary(dueOn: nil, sections: [], weight: [])
    ) {
        self.token = token
        self.name = name
        self.role = role
        self.requestItems = requests
        self.wishItems = wishList
        self.fitnessSummary = fitness
    }

    public func setOffline(_ offline: Bool) { self.offline = offline }
    public func setLatency(_ latency: Duration) { self.latency = latency }
    public func setWritesTimeOut(_ on: Bool) { writesTimeOut = on }
    public func setReadsFail(_ on: Bool) { readsFail = on }
    public func revoke() { token = "" }
    public func setStatus(_ id: String, _ status: RequestItem.Status, reason: String? = nil) {
        guard let index = requestItems.firstIndex(where: { $0.id == id }) else { return }
        requestItems[index].status = status
        requestItems[index].reason = reason
        requestItems[index].editable = status.isOpen
    }

    /// What Google and abera.tech do between the sheet opening and the
    /// redirect: a code for this challenge.
    public func issueCode(challenge: String) -> String {
        let code = "code-\(codes.count + 1)"
        codes[code] = challenge
        return code
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if latency > .zero { try? await Task.sleep(for: latency) }
        // URLSession stops a cancelled task's request with this error.
        guard !Task.isCancelled else { throw URLError(.cancelled) }
        guard !offline else { throw URLError(.notConnectedToInternet) }
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        if writesTimeOut, method != "GET", path != "/api/app/session" { throw URLError(.timedOut) }
        calls.append("\(method) \(path)")
        if readsFail, method == "GET", path.hasSuffix("/fitness") || path.hasSuffix("/wishlist") {
            return respond(request, 502)
        }

        if method == "POST", path == "/api/app/session" {
            struct Body: Decodable { let code, verifier, device: String }
            guard let body = request.httpBody.flatMap({ try? JSONDecoder().decode(Body.self, from: $0) }),
                let challenge = codes.removeValue(forKey: body.code),
                challenge == SignIn(state: "", verifier: body.verifier).challenge
            else { return respond(request, 401) }
            return respond(request, 200, ["token": token, "name": name, "role": role.rawValue])
        }

        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)", !token.isEmpty else {
            return respond(request, 401)
        }

        let parts = path.split(separator: "/").map(String.init)
        switch (method, parts.dropFirst(2).joined(separator: "/")) {
        case ("GET", "me"):
            return respond(request, 200, ["name": name, "role": role.rawValue])
        case ("GET", "requests"):
            return respond(request, 200, requestItems.filter { !($0.reason?.hasPrefix("Removed by") ?? false) })
        case ("POST", "requests"):
            guard let input = decode(RequestInput.self, request) else { return respond(request, 400) }
            if let problem = input.problem { return respond(request, 400, ["errors": ["request": [problem]]]) }
            let item = RequestItem(
                id: "new-\(nextId)", title: input.title, details: input.details, due: input.due, link: input.link)
            nextId += 1
            requestItems.insert(item, at: 0)
            return respond(request, 200, item)
        case ("GET", "wishlist"):
            return respond(request, 200, wishItems)
        case ("GET", "fitness"):
            return respond(request, 200, fitnessSummary)
        case ("POST", "health/weights"):
            guard role == .owner else { return respond(request, 403) }
            struct Upload: Decodable { let weights: [DailyWeight] }
            guard let upload = decode(Upload.self, request), !upload.weights.isEmpty else {
                return respond(request, 400)
            }
            var saved = 0
            for weight in upload.weights {
                let fat = weight.bodyFatPercent
                guard weights[weight.date] != weight.weightKg || (fat != nil && bodyFat[weight.date] != fat) else {
                    continue
                }
                weights[weight.date] = weight.weightKg
                if let fat { bodyFat[weight.date] = fat }
                saved += 1
            }
            return respond(request, 200, HealthUploadResult(saved: saved, unchanged: upload.weights.count - saved))
        case ("POST", "health/calories"):
            guard role == .owner else { return respond(request, 403) }
            struct Upload: Decodable { let days: [DailyCalories] }
            guard let upload = decode(Upload.self, request), !upload.days.isEmpty else {
                return respond(request, 400)
            }
            let changed = upload.days.filter { food[$0.date] != $0.kcal }
            for day in changed { food[day.date] = day.kcal }
            return respond(
                request, 200, HealthUploadResult(saved: changed.count, unchanged: upload.days.count - changed.count))
        case ("POST", "health/status"):
            guard role == .owner else { return respond(request, 403) }
            struct Report: Decodable {
                let outcome: String
                let kind: String?
            }
            guard let report = decode(Report.self, request), !report.outcome.isEmpty else {
                return respond(request, 400)
            }
            switch report.kind {
            case nil: healthReports.append(report.outcome)
            case "calories": foodReports.append(report.outcome)
            default: return respond(request, 400)
            }
            return respond(request, 204)
        case ("DELETE", "session"):
            token = ""
            return respond(request, 204)
        default:
            break
        }

        // requests/{id}, requests/{id}/status, and requests/{id}/remove
        if parts.count >= 4, parts[2] == "requests", let index = requestItems.firstIndex(where: { $0.id == parts[3] }) {
            if method == "PUT", parts.count == 4 {
                guard requestItems[index].editable else {
                    return respond(request, 409, ["detail": "A finished request cannot be changed."])
                }
                guard let input = decode(RequestInput.self, request), input.problem == nil else {
                    return respond(request, 400)
                }
                requestItems[index].title = input.title
                requestItems[index].details = input.details
                requestItems[index].due = input.due
                requestItems[index].link = input.link
                return respond(request, 200, requestItems[index])
            }
            if method == "POST", parts.count == 5, parts[4] == "status" {
                guard role == .owner else { return respond(request, 403) }
                guard let change = decode(StatusChange.self, request) else { return respond(request, 400) }
                if let problem = change.problem { return respond(request, 400, ["errors": ["status": [problem]]]) }
                requestItems[index].status = change.status
                requestItems[index].reason = change.cleaned.reason
                requestItems[index].editable = change.status.isOpen
                return respond(request, 200, requestItems[index])
            }
            if method == "POST", parts.count == 5, parts[4] == "remove" {
                requestItems[index].status = .notDoing
                requestItems[index].reason = "Removed by \(name)"
                requestItems[index].editable = false
                return respond(request, 204)
            }
        }
        return respond(request, 404)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ request: URLRequest) -> T? {
        request.httpBody.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func respond(_ request: URLRequest, _ status: Int) -> (Data, HTTPURLResponse) {
        (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func respond(_ request: URLRequest, _ status: Int, _ body: some Encodable) -> (Data, HTTPURLResponse) {
        (
            (try? JSONEncoder().encode(body)) ?? Data(),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
    }
}
