import AberaCore
import BackgroundTasks
import Foundation
import HealthKit

/// Weigh-ins from Apple Health, for abera.tech/fitness.
///
/// Neb logs his weight in Lose It, which writes it to Apple Health. Apple
/// Health has no server API, so the phone reads it here and `WeightSync`
/// sends it (2026-11-21). Read access only. iOS never says whether a read
/// was refused: a refused read returns no samples.
struct HealthKitWeights: WeightReading {
    static let store = HKHealthStore()
    static let bodyMass = HKQuantityType(.bodyMass)
    /// Written by the Withings app with each weigh-in (2026-12-12).
    static let bodyFat = HKQuantityType(.bodyFatPercentage)

    /// The demo also writes, to put a weigh-in in the simulator's Health.
    var writes = false

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Shows the Health sheet the first time, and returns at once after.
    /// One request at a time: the launch refresh and the app turning active
    /// both ask, and on 2026-11-22 iOS 27 showed a second sheet for the
    /// second request after the first was allowed.
    func requestAccess() async {
        guard Self.available else { return }
        await Self.requests.ask(toShare: writes ? [Self.bodyMass] : [], read: [Self.bodyMass, Self.bodyFat])
    }

    static let requests = AccessRequests()

    /// Shares a request on screen with every caller, and asks only while
    /// iOS says a request is still needed.
    actor AccessRequests {
        private var pending: Task<Void, Never>?

        func ask(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async {
            if let pending { return await pending.value }
            let task = Task {
                let store = HealthKitWeights.store
                let status = try? await store.statusForAuthorizationRequest(toShare: toShare, read: read)
                guard status != .unnecessary else { return }
                try? await store.requestAuthorization(toShare: toShare, read: read)
            }
            pending = task
            await task.value
            pending = nil
        }
    }

    func samples(since: Date) async throws -> [WeightSample] {
        guard Self.available else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.bodyMass, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate)])
        let fatQuery = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.bodyFat, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate)])
        // A refused body fat read returns nothing, and weigh-ins still go.
        let fats = (try? await fatQuery.result(for: Self.store)) ?? []
        return try await query.result(for: Self.store).map { weight in
            WeightSample(
                date: weight.endDate, kilograms: weight.quantity.doubleValue(for: .gramUnit(with: .kilo)),
                bodyFatPercent: Self.fat(at: weight.endDate, in: fats))
        }
    }

    /// The body fat the scale wrote with a weigh-in: the same moment, give
    /// or take a minute.
    static func fat(at date: Date, in fats: [HKQuantitySample]) -> Double? {
        fats.filter { abs($0.endDate.timeIntervalSince(date)) <= 60 }
            .min { abs($0.endDate.timeIntervalSince(date)) < abs($1.endDate.timeIntervalSince(date)) }
            .map { $0.quantity.doubleValue(for: .percent()) * 100 }
    }

    /// A weigh-in in Health now, for the demo.
    func add(kilograms: Double, at date: Date = Date()) async throws {
        let sample = HKQuantitySample(
            type: Self.bodyMass, quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kilograms),
            start: date, end: date)
        try await Self.store.save(sample)
    }

    /// Runs `onChange` when a weigh-in is added, with the app closed too:
    /// iOS wakes the app for each new sample once background delivery is on.
    static func observe(_ onChange: @escaping @Sendable () async -> Void) {
        guard available else { return }
        let query = HKObserverQuery(sampleType: bodyMass, predicate: nil) { _, completion, error in
            let done = UncheckedCompletion(completion)
            guard error == nil else {
                done.call()
                return
            }
            Task {
                await onChange()
                done.call()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: bodyMass, frequency: .immediate) { _, _ in }
    }
}

/// A run of the weigh-in sync about twice a day, with no new weigh-in and
/// the app closed. HealthKit wakes the app only for a new sample, and a
/// wake whose read fails (Health is locked with the phone) left nothing to
/// try again until the app was next opened. This catches those, and it
/// reports to abera.tech so a phone gone quiet shows on its Data tab.
/// iOS picks the moment, and runs it only while Background App Refresh is
/// on for aberaTech.
enum WeightRefresh {
    static let identifier = "tech.abera.alarms.weights"
    static let interval: TimeInterval = 12 * 3600

    /// Before launch finishes, as BGTaskScheduler requires.
    static func register(_ dependencies: SiteDependencies = .shared) {
        guard let weights = dependencies.weights else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            schedule()
            let done = UncheckedTask(task)
            let work = Task {
                _ = await weights.run()
                done.complete(!Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        schedule()
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// The refresh task, carried into the Swift task that ends it. iOS allows
/// its completion from any thread, once.
private struct UncheckedTask: @unchecked Sendable {
    let task: BGTask
    init(_ task: BGTask) { self.task = task }
    func complete(_ success: Bool) { task.setTaskCompleted(success: success) }
}

/// HealthKit's completion handler, carried into the task that ends it.
/// HealthKit calls it from its own queue, once, and it may be called from any.
private struct UncheckedCompletion: @unchecked Sendable {
    let completion: HKObserverQueryCompletionHandler
    init(_ completion: @escaping HKObserverQueryCompletionHandler) { self.completion = completion }
    func call() { completion() }
}
