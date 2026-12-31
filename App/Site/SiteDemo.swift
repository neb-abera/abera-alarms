#if DEBUG
    import AberaCore
    import Foundation

    /// The app with abera.tech in memory, for the UI tests and for trying
    /// the screens in the simulator. Debug builds only.
    ///
    /// `-demo` alone, as the alarm UI tests launch, starts signed out of
    /// abera.tech, with no Keychain read and no network. `-site-demo` starts
    /// signed in as a household member with four requests.
    /// `-site-owner` signs in as Neb instead. `-site-signed-out` starts on
    /// the sign-in screen, and Sign in finishes at once without a browser.
    /// `-site-health` sends Apple Health weigh-ins and food to the demo
    /// server through the simulator's real HealthKit, with one weigh-in of
    /// 77.111 kg and 2,100 kcal yesterday put there first.
    /// `-site-writes-time-out` makes every write time out,
    /// `-site-reads-fail` makes fitness and the wish list fail,
    /// `-site-slow` makes abera.tech answer after 3 s, and `-site-silent`
    /// after an hour, longer than any test.
    enum SiteDemo {
        static let token = "abt_" + String(repeating: "D", count: 43)

        static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments)
            -> SiteDependencies?
        {
            guard arguments.contains("-demo") else { return nil }
            let site = arguments.contains("-site-demo")
            let owner = arguments.contains("-site-owner")
            let role: Session.Role = owner ? .owner : .household
            let name = owner ? "Neb" : "Heb"
            let server = FakeAberaServer(
                token: token, name: name, role: role, requests: requests, wishList: wishList, fitness: fitness)
            if arguments.contains("-site-writes-time-out") { Task { await server.setWritesTimeOut(true) } }
            if arguments.contains("-site-reads-fail") { Task { await server.setReadsFail(true) } }
            if arguments.contains("-site-slow") { Task { await server.setLatency(.seconds(3)) } }
            if arguments.contains("-site-silent") { Task { await server.setLatency(.seconds(3600)) } }
            let session = Session(server: Session.production, token: token, name: name, role: role)
            let credentials = MemoryCredentials(
                !site || arguments.contains("-site-signed-out") ? nil : session)
            let health = arguments.contains("-site-health") ? AppleHealth(writes: true) : nil
            let seeded = health.map { SeededHealth(health: $0) }
            let documents = MemoryDocuments()
            return SiteDependencies(
                credentials: credentials,
                transport: server,
                server: Session.production,
                weights: seeded.map {
                    WeightSync(credentials: credentials, transport: server, reader: $0, documents: documents)
                },
                food: seeded.map {
                    CalorieSync(credentials: credentials, transport: server, reader: $0, documents: documents)
                },
                health: health,
                demoSignIn: { signIn in
                    let code = await server.issueCode(challenge: signIn.challenge)
                    return URL(string: "aberatech://signin?state=\(signIn.state)&code=\(code)")!
                })
        }

        static let requests: [RequestItem] = [
            RequestItem(
                id: "r1", title: "Rake the leaves to the tree box", details: "Section B, before Sunday",
                due: "2026-11-29", fromEmail: true),
            RequestItem(id: "r2", title: "Fix the bathroom faucet", due: inAMonth, status: .inProgress),
            RequestItem(id: "r3", title: "Book the flight to Kansas City", status: .done, editable: false),
            RequestItem(
                id: "r4", title: "Paint the fence", status: .notDoing, reason: "Hiring it out", editable: false),
        ]

        /// A due date a month from today, so it is never overdue whatever day the tests run.
        static var inAMonth: String {
            AberaCore.DayText.wire.string(from: Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now)
        }

        static let wishList: [WishItem] = [
            WishItem(
                id: "w1", item: "Running shoes", pick: "Nike Pegasus 42", price: 160,
                link: "https://www.example.com/pegasus", buyWindow: "Now"),
            WishItem(id: "w2", item: "AI camera", price: 299, buyWindow: "Q1 2027"),
            WishItem(
                id: "w3", item: "Rowing seat pad", price: 30, buyWindow: "Before a deadline", deadline: "2026-11-12"),
        ]

        static let fitness = FitnessSummary(
            dueOn: "2028-12-31",
            sections: [
                .init(
                    name: "Lifetime goal",
                    goals: [
                        .init(
                            label: "3200 m", unit: "s", lowerIsBetter: true, current: 806, goal: 570, met: false,
                            projected: 640, dueOn: "2031-12-14", lifetime: true)
                    ]),
                .init(
                    name: "Strength",
                    goals: [
                        .init(
                            label: "Bench Press", unit: "lb", current: 206.7, currentOn: "2026-11-17", goal: 247.5,
                            met: false, projected: 227.2, probability: 0.021)
                    ]),
                .init(
                    name: "Running",
                    goals: [
                        .init(
                            label: "2 mile", unit: "s", lowerIsBetter: true, current: 1009, goal: 840, met: false,
                            projected: 905, probability: 0.31)
                    ]),
            ],
            weight: [.init(date: "2026-11-19", pounds: 170.6), .init(date: "2026-11-21", pounds: 170.0)])
    }

    /// The simulator's Health with one weigh-in and one food put there before
    /// the first read of each.
    actor SeededHealth: WeightReading, CalorieReading {
        let health: AppleHealth
        private var seeded = false
        private var fed = false

        init(health: AppleHealth) { self.health = health }

        func samples(since: Date) async throws -> [WeightSample] {
            // Marked done only once the write succeeds. On iOS 27
            // (2026-11-22) the launch observer read first, before Health
            // access was allowed, and the refused write was never retried.
            if !seeded {
                do {
                    try await health.add(kilograms: 77.111)
                    seeded = true
                } catch {
                    throw SeedFailure(reason: "the demo weigh-in was not written: \(error.localizedDescription)")
                }
            }
            return try await health.samples(since: since)
        }

        func food(from: Date, to: Date, calendar: Calendar) async throws -> [FoodDay] {
            if !fed {
                do {
                    try await health.add(
                        kilocalories: 2100, at: calendar.date(byAdding: .hour, value: -12, to: to) ?? from)
                    fed = true
                } catch {
                    throw SeedFailure(reason: "the demo food was not written: \(error.localizedDescription)")
                }
            }
            return try await health.food(from: from, to: to, calendar: calendar)
        }
    }

    struct SeedFailure: Error, CustomStringConvertible {
        let reason: String
        var description: String { reason }
    }
#endif
