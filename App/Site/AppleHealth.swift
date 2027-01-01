import AberaCore
import BackgroundTasks
import Foundation
import HealthKit

/// Weigh-ins and food from Apple Health, for abera.tech/fitness.
///
/// Neb logs his weight and his food in Lose It, which writes both to Apple
/// Health. Apple Health has no server API, so the phone reads them here, and
/// `WeightSync` (2026-11-21) and `CalorieSync` (2026-12-30) send them. Read
/// access only. iOS never says whether a read was refused: a refused read
/// returns no samples.
struct AppleHealth: WeightReading, CalorieReading {
    static let store = HKHealthStore()
    static let bodyMass = HKQuantityType(.bodyMass)
    /// Written by the Withings app with each weigh-in (2026-12-12).
    static let bodyFat = HKQuantityType(.bodyFatPercentage)
    /// Lose It writes one sample a food, stamped at the meal's hour.
    static let food = HKQuantityType(.dietaryEnergyConsumed)

    /// The demo also writes, to put a weigh-in and a day's food in the
    /// simulator's Health.
    var writes = false

    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Shows the Health sheet the first time, and returns at once after.
    /// One request at a time: the launch refresh and the app turning active
    /// both ask, and on 2026-11-22 iOS 27 showed a second sheet for the
    /// second request after the first was allowed. True when it was shown.
    @discardableResult
    func requestAccess() async -> Bool {
        guard Self.available else { return false }
        return await Self.requests.ask(
            toShare: writes ? [Self.bodyMass, Self.food] : [], read: [Self.bodyMass, Self.bodyFat, Self.food])
    }

    static let requests = AccessRequests()

    /// Shares a request on screen with every caller, and asks only while
    /// iOS says a request is still needed.
    actor AccessRequests {
        private var pending: Task<Bool, Never>?

        func ask(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async -> Bool {
            if let pending { return await pending.value }
            let task = Task {
                let store = AppleHealth.store
                let status = try? await store.statusForAuthorizationRequest(toShare: toShare, read: read)
                guard status != .unnecessary else { return false }
                try? await store.requestAuthorization(toShare: toShare, read: read)
                return true
            }
            pending = task
            let asked = await task.value
            pending = nil
            return asked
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

    /// Each day's food, summed by HealthKit, which counts a food that two
    /// apps wrote once. A day with none is left out.
    func food(from: Date, to: Date, calendar: Calendar) async throws -> [FoodDay] {
        guard Self.available else { return [] }
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(
                type: Self.food,
                predicate: HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)),
            options: .cumulativeSum, anchorDate: from, intervalComponents: DateComponents(day: 1))
        return try await query.result(for: Self.store).statistics().compactMap { day in
            day.sumQuantity().map { FoodDay(date: day.startDate, kilocalories: $0.doubleValue(for: .kilocalorie())) }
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

    /// A food in Health, for the demo.
    func add(kilocalories: Double, at date: Date) async throws {
        let sample = HKQuantitySample(
            type: Self.food, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kilocalories),
            start: date, end: date)
        try await Self.store.save(sample)
    }

    @MainActor private static var observers: [HKQuantityType: HKObserverQuery] = [:]

    /// Runs `onChange` when a reading of the type is added, with the app
    /// closed too: iOS wakes the app once background delivery is on. A type
    /// not allowed yet ends its query with an error, so this is called again
    /// after the Health sheet and replaces the query it made before.
    @MainActor static func observe(
        _ type: HKQuantityType, _ frequency: HKUpdateFrequency, _ onChange: @escaping @Sendable () async -> Void
    ) {
        guard available else { return }
        if let old = observers[type] { store.stop(old) }
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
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
        observers[type] = query
        store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
    }
}

/// A run of both syncs about twice a day, with nothing new in Health and
/// the app closed. HealthKit wakes the app only for a new sample, and a
/// wake whose read fails (Health is locked with the phone) left nothing to
/// try again until the app was next opened. This catches those, and it
/// reports to abera.tech so a phone gone quiet shows on its Data tab.
/// iOS picks the moment, and runs it only while Background App Refresh is
/// on for aberaTech.
enum HealthRefresh {
    /// Named when it sent weigh-ins alone (2026-12-09).
    static let identifier = "tech.abera.alarms.weights"
    static let interval: TimeInterval = 12 * 3600

    /// Before launch finishes, as BGTaskScheduler requires.
    static func register(_ dependencies: SiteDependencies = .shared) {
        guard dependencies.health != nil else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            schedule()
            let done = UncheckedTask(task)
            let work = Task {
                await dependencies.weights?.run()
                await dependencies.food?.run()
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
