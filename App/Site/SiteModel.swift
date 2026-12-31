import AberaCore
import Foundation
import Observation
import UIKit

/// The screens' state. Every button calls one method here.
@MainActor
@Observable
final class SiteModel {
    private(set) var session: Session?
    private(set) var started = false
    /// Sign-in is under way. Only the sign-in screen reads it.
    private(set) var signingIn = false
    private(set) var requests: [RequestItem] = []
    private(set) var wishList: [WishItem] = []
    /// The wish list has loaded at least once, so an empty list means empty.
    private(set) var wishListLoaded = false
    private(set) var fitness: FitnessSummary?
    private(set) var signInError: String?
    /// What went wrong on each screen, for that screen alone. Build 56
    /// shared one error and one busy flag across every tab and sheet: a
    /// failed status tap greyed every button for 18 s and its error then
    /// showed in the next blank New request sheet (15 Dec 2026).
    private(set) var requestsError: String?
    private(set) var fitnessError: String?
    private(set) var wishListError: String?
    /// What the last send of Apple Health weigh-ins did.
    private(set) var weightStatus: String?
    /// When abera.tech last took an upload of them from this phone.
    private(set) var weightsSentAt: Date?
    /// The same for the food.
    private(set) var foodStatus: String?
    private(set) var foodSentAt: Date?
    private(set) var sendingHealth = false
    /// A request taken off the list, sent to abera.tech once Undo has had
    /// its time.
    private(set) var pendingRemoval: (item: RequestItem, index: Int)?
    private var removalTask: Task<Void, Never>?
    /// How long Undo shows before the removal is sent.
    var undoWindow: Duration = .seconds(5)

    let dependencies: SiteDependencies

    init(dependencies: SiteDependencies = .shared) {
        self.dependencies = dependencies
    }

    var isOwner: Bool { session?.role == .owner }
    /// Signed in as a household member, who sees no alarm.
    var isHousehold: Bool { session?.role == .household }

    func start() async {
        session = try? await dependencies.credentials.load()
        started = true
        if session != nil { await refresh() }
    }

    // MARK: Sign-in

    /// Google in a browser sheet, then the code traded for a session.
    /// `authenticate` opens the sheet and returns its last address.
    func signIn(authenticate: @escaping @MainActor (URL) async throws -> URL) async {
        signInError = nil
        signingIn = true
        defer { signingIn = false }
        let signIn = SignIn(server: dependencies.server)
        do {
            let callback: URL
            if let demo = dependencies.demoSignIn {
                callback = await demo(signIn)
            } else {
                callback = try await authenticate(signIn.startURL)
            }
            let code = try signIn.code(from: callback)
            let session = try await signIn.exchange(
                code: code, device: UIDevice.current.name, transport: dependencies.transport)
            try await dependencies.credentials.save(session)
            self.session = session
            await refresh()
        } catch let failure as SignIn.Failure {
            signInError = Self.describe(failure)
        } catch {
            // The person closed the sheet. Nothing to say.
        }
    }

    func signOut() async {
        if let client = client() { try? await client.signOut() }
        await forget()
    }

    // MARK: Loading

    func refresh() async {
        await loadRequests()
        await loadFitness()
        await loadWishList()
        if isOwner { await sendHealth() }
    }

    func loadRequests() async {
        guard let client = client() else { return }
        do {
            requests = try await client.requests()
            if let pendingRemoval { requests.removeAll { $0.id == pendingRemoval.item.id } }
            requestsError = nil
        } catch {
            requestsError = await message(error)
        }
    }

    func loadWishList() async {
        guard let client = client() else { return }
        do {
            wishList = try await client.wishList()
            wishListLoaded = true
            wishListError = nil
        } catch {
            wishListError = await message(error)
        }
    }

    func loadFitness() async {
        guard let client = client() else { return }
        do {
            fitness = try await client.fitness()
            fitnessError = nil
        } catch {
            fitnessError = await message(error)
        }
    }

    // MARK: Requests

    /// Each returns nil when abera.tech stored it, so the sheet can close,
    /// or what went wrong, for the sheet that asked to show.
    func add(_ input: RequestInput) async -> String? {
        if let problem = input.problem { return problem }
        guard let client = client() else { return APIError.unauthorized.message }
        do {
            let item = try await client.addRequest(input)
            requests.insert(item, at: 0)
            return nil
        } catch {
            return await message(error)
        }
    }

    func edit(_ id: String, _ input: RequestInput) async -> String? {
        if let problem = input.problem { return problem }
        guard let client = client() else { return APIError.unauthorized.message }
        do {
            let item = try await client.editRequest(id: id, input)
            if let index = requests.firstIndex(where: { $0.id == id }) { requests[index] = item }
            return nil
        } catch {
            return await message(error)
        }
    }

    /// Neb sets a request's status.
    func setStatus(_ id: String, _ change: StatusChange) async -> String? {
        if let problem = change.problem { return problem }
        guard isOwner, let client = client() else { return APIError.forbidden.message }
        do {
            let item = try await client.setRequestStatus(id: id, change)
            if let index = requests.firstIndex(where: { $0.id == id }) { requests[index] = item }
            return nil
        } catch {
            return await message(error)
        }
    }

    /// The swipe's Done, which has no sheet. The row shows Done at once and
    /// goes back, with the error on the list, if abera.tech refuses.
    func markDone(_ id: String) async {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        let before = requests[index]
        requests[index].status = .done
        requests[index].editable = false
        if let failure = await setStatus(id, StatusChange(status: .done)) {
            if let now = requests.firstIndex(where: { $0.id == id }) { requests[now] = before }
            requestsError = failure
        } else {
            requestsError = nil
        }
    }

    /// Off the list at once, with Undo. abera.tech is told once Undo has
    /// had its time, or when the app leaves the screen, and archives it in
    /// Notion with the reason "Removed by" the person's name. It never
    /// deletes. Build 56 removed on the swipe with no way back.
    func remove(_ item: RequestItem) {
        if let earlier = pendingRemoval { Task { await send(removalOf: earlier.item, at: earlier.index) } }
        removalTask?.cancel()
        let index = requests.firstIndex { $0.id == item.id } ?? 0
        pendingRemoval = (item, index)
        requests.removeAll { $0.id == item.id }
        removalTask = Task { [undoWindow] in
            try? await Task.sleep(for: undoWindow)
            guard !Task.isCancelled else { return }
            // From here the timer is done. Undo, a later removal, and the
            // app leaving the screen must not cancel the send. The 5e6aae7
            // build called commitRemoval here, which cancelled this task,
            // so the removal never reached abera.tech (17 Dec 2026).
            self.removalTask = nil
            guard let (item, index) = self.pendingRemoval else { return }
            self.pendingRemoval = nil
            await self.send(removalOf: item, at: index)
        }
    }

    func undoRemoval() {
        removalTask?.cancel()
        removalTask = nil
        guard let (item, index) = pendingRemoval else { return }
        pendingRemoval = nil
        restore(item, at: index)
    }

    /// Sends the removal waiting on Undo, if there is one.
    func commitRemoval() async {
        removalTask?.cancel()
        removalTask = nil
        guard let (item, index) = pendingRemoval else { return }
        pendingRemoval = nil
        await send(removalOf: item, at: index)
    }

    private func send(removalOf item: RequestItem, at index: Int) async {
        guard let client = client() else { return }
        do {
            try await client.removeRequest(id: item.id)
            requestsError = nil
        } catch {
            restore(item, at: index)
            requestsError = await message(error)
        }
    }

    private func restore(_ item: RequestItem, at index: Int) {
        guard !requests.contains(where: { $0.id == item.id }) else { return }
        requests.insert(item, at: min(index, requests.count))
    }

    // MARK: Apple Health

    /// The last 30 days of Apple Health weigh-ins and food to
    /// abera.tech/fitness. The first time, iOS shows the Health sheet.
    func sendHealth() async {
        guard isOwner, let weights = dependencies.weights, let food = dependencies.food, !sendingHealth else { return }
        sendingHealth = true
        defer { sendingHealth = false }
        if await dependencies.health?.requestAccess() == true { Self.observeHealth(dependencies) }
        weightStatus = await weights.run().message
        weightsSentAt = await weights.lastSent()
        foodStatus = await food.run().message
        foodSentAt = await food.lastSent()
    }

    /// Sends when HealthKit adds a reading, with the app closed too. Food
    /// wakes the app at most once an hour: a day is sent once it has ended,
    /// so a food logged today changes nothing yet.
    static func observeHealth(_ dependencies: SiteDependencies = .shared) {
        guard let weights = dependencies.weights, let food = dependencies.food, dependencies.health != nil else {
            return
        }
        AppleHealth.observe(AppleHealth.bodyMass, .immediate) { _ = await weights.run() }
        AppleHealth.observe(AppleHealth.food, .hourly) { _ = await food.run() }
    }

    // MARK: Private

    private func client() -> AberaClient? {
        session.map { AberaClient(session: $0, transport: dependencies.transport) }
    }

    /// What to show for a failure. A 401 ends the session instead, and the
    /// sign-in screen says why.
    private func message(_ error: APIError) async -> String? {
        guard error == .unauthorized else { return error.message }
        await forget()
        signInError = error.message
        return nil
    }

    private func forget() async {
        try? await dependencies.credentials.remove()
        session = nil
        requests = []
        wishList = []
        fitness = nil
        wishListLoaded = false
        weightStatus = nil
        weightsSentAt = nil
        foodStatus = nil
        foodSentAt = nil
        requestsError = nil
        fitnessError = nil
        wishListError = nil
        removalTask?.cancel()
        removalTask = nil
        pendingRemoval = nil
    }

    static func describe(_ failure: SignIn.Failure) -> String {
        switch failure {
        case .notAllowed: "That Google account is not set up for aberaTech. Sign in with the account Neb added."
        case .badCallback: "The sign-in did not finish. Try again."
        case .server(let error): error.message
        }
    }
}
