import Foundation

/// What the last sync did, for the screen.
public struct SyncReport: Equatable, Sendable {
    public var at: Date
    public var state: AlertsState?
    public var scheduled: Int
    public var cancelled: Int
    public var held: [DesiredAlarm]
    public var waitingAcknowledgements: Int
    public var error: APIError?
    /// An alarm the system refused to schedule, with its key.
    public var refused: [String]
    /// Routine changes made on the phone that abera.tech has not taken yet.
    public var waitingRoutineChanges: Int = 0
    /// Ringing alarms silenced because they were acknowledged elsewhere.
    public var stopped: Int = 0
    /// Steps checked off or taken back on the phone that abera.tech has not taken yet.
    public var waitingCompletions: Int = 0
}

/// The one path from the server's state to the phone's alarms. The app's
/// launch, pull to refresh, background refresh, a pairing, the Stop button
/// on a ringing alarm and every action button all end here.
public actor AlarmSync {
    static let ledgerName = "ledger.json"
    static let pendingName = "pending-acknowledgements.json"
    /// When each waiting acknowledgement was made: a stop sent late counts
    /// at its own time (Neb's pick A, 2026-12-22).
    static let stopTimesName = "pending-stop-times.json"
    static let stateName = "last-state.json"

    let credentials: any CredentialStore
    let transport: any HTTPTransport
    let alarms: any AlarmScheduling
    let documents: any DocumentStore
    /// The system's own sender for a Stop, when the app has one.
    let uploads: (any BackgroundUploading)?
    let now: @Sendable () -> Date
    /// The phone's calendar and zone. Routines ring in it, and every request
    /// names its zone.
    let calendar: Calendar
    /// The trip to each event in seconds, from Maps on this phone: it sets
    /// the times to get ready and to leave. Set by the app.
    /// Kept in a file, so an alarm set again after a relaunch, or in the
    /// background, keeps the trip and does not fall back to no trip.
    var trips: [String: TimeInterval] = [:]
    private var tripsLoaded = false
    static let tripsName = "trips.json"

    /// The trips, read from their file the first time.
    public func currentTrips() async -> [String: TimeInterval] {
        if !tripsLoaded {
            tripsLoaded = true
            if let data = try? await documents.load(Self.tripsName),
                let saved = try? JSONDecoder().decode([String: TimeInterval].self, from: data)
            {
                trips = saved.merging(trips) { _, new in new }
            }
        }
        return trips
    }

    /// New trips: the alarms are set again from the last state, with no
    /// request to abera.tech.
    public func setTrips(_ times: [String: TimeInterval]) async -> SyncReport? {
        let known = await currentTrips()
        // A trip Maps could not work out this time keeps the last one known.
        let merged = known.merging(times) { _, new in new }
        guard merged != known else { return nil }
        trips = merged
        if let data = try? JSONEncoder().encode(merged) { try? await documents.save(data, as: Self.tripsName) }
        guard await lastServerState() != nil else { return nil }
        return await oneAtATime {
            guard let state = await self.lastServerState() else { return nil }
            return await self.apply(state, keep: false)
        }
    }

    public init(
        credentials: any CredentialStore,
        transport: any HTTPTransport,
        alarms: any AlarmScheduling,
        documents: any DocumentStore,
        uploads: (any BackgroundUploading)? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.credentials = credentials
        self.transport = transport
        self.alarms = alarms
        self.documents = documents
        self.uploads = uploads
        self.now = now
        self.calendar = calendar
    }

    /// The operation running now. An actor lets a second call run while the
    /// first waits on the network, so a sync that read the server before a
    /// change finished after it and wrote the old state back: a routine
    /// switched off showed on again and was set to ring (2026-10-11). Every
    /// operation that reads or writes the phone's state waits its turn here.
    private var running: Task<Void, Never>?

    private func oneAtATime<T: Sendable>(_ work: @escaping @Sendable () async -> T) async -> T {
        let previous = running
        let task = Task {
            await previous?.value
            return await work()
        }
        running = Task { _ = await task.value }
        return await task.value
    }

    private func makeClient(_ pairing: Pairing) -> AlertsClient {
        AlertsClient(pairing: pairing, transport: transport, timeZone: calendar.timeZone)
    }

    // MARK: Pairing

    public func pairing() async -> Pairing? {
        try? await credentials.load()
    }

    /// Stores the pairing only once the server has accepted the token.
    public func pair(_ pairing: Pairing) async -> SyncReport {
        await oneAtATime { await self.pairNow(pairing) }
    }

    private func pairNow(_ pairing: Pairing) async -> SyncReport {
        let client = makeClient(pairing)
        do {
            let state = try await client.status()
            try await credentials.save(pairing)
            return await apply(state)
        } catch let error as APIError {
            return report(error: error, state: nil)
        } catch {
            return report(error: .badResponse, state: nil)
        }
    }

    /// Tells abera.tech where to push when this phone's alarms change. Safe
    /// to call on every launch: the server keeps the latest token.
    @discardableResult
    public func registerPush(token: String, environment: PushEnvironment) async -> APIError? {
        guard PushToken.isValid(token) else { return .badResponse }
        guard let pairing = await pairing() else { return .unpaired }
        do {
            try await makeClient(pairing)
                .registerPush(token: token, environment: environment)
            return nil
        } catch {
            return error
        }
    }

    /// Forgets the token and removes every alarm this app holds.
    public func unpair() async {
        await oneAtATime { await self.unpairNow() }
    }

    private func unpairNow() async {
        if let pairing = await pairing() {
            // Best effort: a phone with no signal still unpairs. Revoking the
            // phone on the page drops its push token as well.
            try? await makeClient(pairing).unregisterPush()
        }
        try? await credentials.remove()
        try? await documents.remove(Self.pendingName)
        try? await documents.remove(Self.stopTimesName)
        try? await documents.remove(Self.pendingOffName)
        try? await documents.remove(Self.routineChangesName)
        await removeUnusedPhotos(await completionChanges(), [])
        try? await documents.remove(Self.completionChangesName)
        _ = await apply(AlertsState(configured: false))
        try? await documents.remove(Self.stateName)
        try? await documents.remove(Self.syncedName)
    }

    // MARK: Sync

    /// Sends the acknowledgements that waited, reads the server, and makes
    /// the phone's alarms match. Offline, the alarms already scheduled stay:
    /// that is the point of holding them on the phone.
    public func sync() async -> SyncReport {
        await oneAtATime { await self.syncNow() }
    }

    private func syncNow() async -> SyncReport {
        guard let pairing = await pairing() else { return report(error: .unpaired, state: nil) }
        let client = makeClient(pairing)

        var latest: AlertsState?
        let stopTimes = await stopTimes()
        for key in await pending() {
            do {
                latest = try await client.acknowledge(key: key, at: stopTimes[key])
                await removePending(key)
            } catch .notFound {
                // The server no longer lists it: it started, or the event
                // is gone. Nothing is left to acknowledge.
                await removePending(key)
            } catch {
                if error == .unpaired { return await unpaired() }
                return report(error: error, state: await lastState())
            }
        }

        if let system = try? await alarms.scheduledIDs() {
            await noteRungOnce(ledger: await loadLedger(), system: system, at: now())
        }

        do {
            var state = try await client.status()
            // Routine changes made on the phone, in order, then the answer
            // to the last one is the state.
            let (afterRoutines, routineRefusal, ids) = await flushRoutineChanges(client, from: state)
            // Then the check-offs, naming a routine made offline by abera.tech's id.
            let completionRefusal: APIError?
            (state, completionRefusal) = await flushCompletionChanges(client, from: afterRoutines, renaming: ids)
            let refusal = routineRefusal ?? completionRefusal
            // A ring-once routine that rang is deleted on abera.tech. Neb
            // asked on 2026-11-03 for a one-time alarm to delete itself once
            // it goes off and is stopped. abera.tech deletes it too when the
            // Stop reaches it, so this covers a ring stopped offline.
            for id in await pendingOff() {
                if let routine = state.routines.first(where: { $0.id == id }), routine.enabled, !routine.repeats,
                    !Self.stepsStillDue(routine, state: state, at: now(), calendar: calendar)
                {
                    do {
                        state = try await client.deleteRoutine(id: id)
                    } catch .notFound {
                        // Deleted meanwhile: nothing left to do.
                    }
                } else if let routine = state.routines.first(where: { $0.id == id }), routine.enabled,
                    !routine.repeats
                {
                    // Its steps ring first. The routine goes once they are done.
                    continue
                }
                await removePendingOff(id)
            }
            var report = await apply(state)
            if report.error == nil { report.error = refusal }
            return report
        } catch .unpaired {
            return await unpaired()
        } catch {
            let fallback = await lastState()
            return report(error: error, state: latest ?? fallback)
        }
    }

    /// The Stop button on a ringing alarm. The phone remembers the key
    /// before it tries the network, so an acknowledgement made with no
    /// signal is sent on the next sync and the alarm is not scheduled again.
    /// It also hands the acknowledgement to the system, which sends it when
    /// iOS suspends the app before this request ends.
    public func acknowledge(key: String) async -> SyncReport {
        await oneAtATime { await self.acknowledgeNow(key: key) }
    }

    private func acknowledgeNow(key: String) async -> SyncReport {
        await addPending(key)
        await addStopTime(key, at: now())
        if let uploads, await pending().contains(key), let pairing = await pairing() {
            // A refusal leaves the foreground request and the next sync.
            let at = await stopTimes()[key]
            try? await uploads.upload(makeClient(pairing).acknowledgeRequest(key: key, at: at), label: key)
        }
        return await syncNow()
    }

    /// The system finished an acknowledgement handed to it on Stop. `status`
    /// is nil when it gave up. An answer that settles the key ends its wait,
    /// so the next sync does not send it again. Anything else waits for it.
    public func uploadFinished(label key: String, status: Int?) async {
        await oneAtATime { await self.uploadFinishedNow(label: key, status: status) }
    }

    private func uploadFinishedNow(label key: String, status: Int?) async {
        switch status {
        case 200, 201, 404: await removePending(key)
        default: break
        }
    }

    /// The Stop button on a ringing routine alarm. The ring stopped is the
    /// routine's latest scheduled ring within the stop window, snoozes
    /// included. It is acknowledged on abera.tech as any alarm is, and the
    /// routine stays set for its next time.
    public func acknowledgeRoutine(id: UUID) async -> SyncReport {
        await oneAtATime { await self.acknowledgeRoutineNow(id: id) }
    }

    private func acknowledgeRoutineNow(id: UUID) async -> SyncReport {
        let state = await lastState()
        // The schedule the alarm system holds is the one that rang.
        let schedule = await loadLedger()[id]?.routine ?? state?.routines.first { $0.id == id }?.schedule
        let window = TimeInterval((state?.stopAfterMinutes ?? AlertsState.defaultStopAfterMinutes) * 60)
        guard let schedule,
            let key = RoutineRing.key(
                routineID: id, schedule: schedule, stoppedAt: now(), window: window, calendar: calendar)
        else { return await syncNow() }
        return await acknowledgeNow(key: key)
    }

    /// Skip, unskip, mute and unmute: the server stores it, then the phone
    /// matches what the server answered.
    public func perform(_ action: @escaping @Sendable (AlertsClient) async throws(APIError) -> AlertsState) async
        -> SyncReport
    {
        await oneAtATime { await self.performNow(action) }
    }

    private func performNow(_ action: @Sendable (AlertsClient) async throws(APIError) -> AlertsState) async
        -> SyncReport
    {
        guard let pairing = await pairing() else { return report(error: .unpaired, state: nil) }
        do {
            return await apply(try await action(makeClient(pairing)))
        } catch .unpaired {
            return await unpaired()
        } catch {
            return report(error: error, state: await lastState())
        }
    }

    /// The last state the server sent, with the routine changes still
    /// waiting to reach it, for the screen before the first sync and offline.
    public func lastState() async -> AlertsState? {
        let changes = await routineChanges()
        // A phone that has never reached abera.tech still shows the alarms
        // made on it.
        let completions = await completionChanges()
        guard let raw = await lastServerState() ?? (changes.isEmpty && completions.isEmpty ? nil : AlertsState())
        else { return nil }
        return Self.shown(raw, changes, completions, stops: await unsentStops())
    }

    /// The server's state with the phone's waiting changes laid over it.
    static func shown(
        _ server: AlertsState, _ routines: [RoutineChange], _ completions: [CompletionChange],
        stops: [String: Date] = [:]
    ) -> AlertsState {
        var state = CompletionChange.applied(completions, to: RoutineChange.overlay(server, routines))
        // A stop the phone knows of and has not sent counts as heard.
        if !stops.isEmpty { state.routineStops = RoutineStop.laid(stops, over: state.routineStops) }
        return state
    }

    /// A ring-once routine with steps stays until its last step has rung
    /// out its stop window, or every step of its cycle is answered.
    static func stepsStillDue(_ routine: Routine, state: AlertsState, at: Date, calendar: Calendar) -> Bool {
        guard !routine.steps.isEmpty, let cycle = RoutineCycle.around(routine, now: at, calendar: calendar).current,
            let last = cycle.steps.last
        else { return false }
        let answered = Reconciler.answeredSteps(state, acknowledgedHere: [])
        if cycle.steps.allSatisfy({ answered.contains($0.key) }) { return false }
        return last.at.addingTimeInterval(TimeInterval(state.stopAfterMinutes * 60)) > at
    }

    /// The alarms this app scheduled that the alarm system still holds: the
    /// ones the Calendar tab marks Set on this phone, and the routines. Read
    /// from the phone alone, so it answers offline. Empty when the system
    /// cannot say.
    public func heldAlarms() async -> [DesiredAlarm] {
        await oneAtATime {
            guard let system = try? await self.alarms.scheduledIDs() else { return [] }
            return await self.loadLedger().values
                .filter { system.contains($0.id) }
                .sorted { ($0.fireAt, $0.key) < ($1.fireAt, $1.key) }
        }
    }

    static let syncedName = "last-sync.txt"

    /// When this phone last read its alarms from abera.tech. Nil before the first sync.
    public func lastSyncedAt() async -> Date? {
        guard let data = try? await documents.load(Self.syncedName),
            let seconds = Double(String(decoding: data, as: UTF8.self))
        else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Gives each routine the time it was made, as near as the phone knows:
    /// the one kept from an earlier sync, else the earlier of now and its
    /// `updatedAt`. abera.tech sends no creation time.
    private func stampMadeAt(_ server: AlertsState, at: Date) async -> AlertsState {
        let kept = Dictionary(
            (await lastServerState()?.routines ?? []).compactMap { routine in routine.madeAt.map { (routine.id, $0) } },
            uniquingKeysWith: { first, _ in first })
        var stamped = server
        for index in stamped.routines.indices {
            let routine = stamped.routines[index]
            stamped.routines[index].madeAt = kept[routine.id] ?? min(at, routine.updatedAt ?? at)
        }
        return stamped
    }

    private func lastServerState() async -> AlertsState? {
        guard let data = try? await documents.load(Self.stateName) else { return nil }
        return try? ServerDates.decoder().decode(AlertsState.self, from: data)
    }

    // MARK: Routine changes

    static let routineChangesName = "pending-routine-changes.json"

    /// Adds, changes, switches or deletes a routine alarm. The phone applies
    /// it to its own copy and its alarms at once, offline too, then sends it.
    /// A change abera.tech has not taken yet waits, in order, for the next sync.
    public func changeRoutine(_ change: RoutineChange) async -> SyncReport {
        await oneAtATime { await self.changeRoutineNow(change) }
    }

    private func changeRoutineNow(_ change: RoutineChange) async -> SyncReport {
        guard await pairing() != nil else { return report(error: .unpaired, state: nil) }
        await saveRoutineChanges(RoutineChange.coalesce(await routineChanges() + [change]))
        _ = await apply(await lastServerState() ?? AlertsState(), keep: false)
        return await syncNow()
    }

    public func routineChanges() async -> [RoutineChange] {
        guard let data = try? await documents.load(Self.routineChangesName),
            let changes = try? JSONDecoder().decode([RoutineChange].self, from: data)
        else { return [] }
        return changes
    }

    private func saveRoutineChanges(_ changes: [RoutineChange]) async {
        if let data = try? JSONEncoder().encode(Array(changes.suffix(Self.maxPending))) {
            try? await documents.save(data, as: Self.routineChangesName)
        }
    }

    /// Sends the waiting routine changes in order. Stops at the first that
    /// cannot reach abera.tech, which waits for the next sync. A change
    /// abera.tech refuses is dropped and its reason returned.
    private func flushRoutineChanges(_ client: AlertsClient, from start: AlertsState) async -> (
        AlertsState, APIError?, [UUID: UUID]
    ) {
        var state = start
        var refusal: APIError?
        var ids: [UUID: UUID] = [:]
        var changes = await routineChanges()
        while let change = changes.first {
            do {
                switch change {
                case .create(let local, let draft):
                    let known = Set(state.routines.map(\.id))
                    state = try await client.createRoutine(draft)
                    if let made = state.routines.first(where: { !known.contains($0.id) }) { ids[local] = made.id }
                case .update(let id, let draft):
                    state = try await client.updateRoutine(id: ids[id] ?? id, draft)
                case .delete(let id):
                    state = try await client.deleteRoutine(id: ids[id] ?? id)
                case .restore(let id, let draft):
                    do {
                        state = try await client.restoreRoutine(id: ids[id] ?? id)
                    } catch .notFound {
                        // Gone for good, or a server before the restore route.
                        let known = Set(state.routines.map(\.id))
                        state = try await client.createRoutine(draft)
                        if let made = state.routines.first(where: { !known.contains($0.id) }) { ids[id] = made.id }
                    }
                }
            } catch .notFound {
                // Deleted elsewhere: nothing left to change.
            } catch .refused(let reason) {
                refusal = .refused(reason)
            } catch {
                break
            }
            changes.removeFirst()
            // Later changes to a routine made offline name its server id now.
            changes = changes.map { $0.renaming(ids) }
            await saveRoutineChanges(changes)
        }
        return (state, refusal, ids)
    }

    // MARK: Step check-offs

    static let completionChangesName = "pending-completions.json"
    static let photoPrefix = "completion-photo-"

    /// Checks a step off for one cycle, with a note and a photo. The phone
    /// cancels the step's alarm for that cycle at once, offline too, and
    /// sends the check-off when it can. The photo waits on the phone until then.
    public func completeStep(_ draft: CompletionDraft, photo: Data?) async -> SyncReport {
        await oneAtATime { await self.completeStepNow(draft, photo: photo) }
    }

    private func completeStepNow(_ draft: CompletionDraft, photo: Data?) async -> SyncReport {
        guard await pairing() != nil else { return report(error: .unpaired, state: nil) }
        var draft = draft
        draft.photoName = nil
        if let photo, !draft.removePhoto {
            let name = Self.photoPrefix + UUID().uuidString.lowercased() + ".jpg"
            try? await documents.save(photo, as: name)
            draft.photoName = name
        }
        return await queueCompletion(.complete(draft))
    }

    /// Takes a check-off back. The step rings again in that cycle if its time is still ahead.
    public func undoStep(routineId: UUID, stepId: UUID, cycle: String) async -> SyncReport {
        await oneAtATime { await self.undoStepNow(routineId: routineId, stepId: stepId, cycle: cycle) }
    }

    private func undoStepNow(routineId: UUID, stepId: UUID, cycle: String) async -> SyncReport {
        guard await pairing() != nil else { return report(error: .unpaired, state: nil) }
        return await queueCompletion(.undo(routineId: routineId, stepId: stepId, cycle: cycle))
    }

    /// Marks one ring of an alarm Done or Skipped. The phone takes the ring
    /// off at once, offline too, and sends the mark when it can.
    public func setOutcome(_ draft: OutcomeDraft) async -> SyncReport {
        await oneAtATime { await self.changeOutcomeNow(.outcome(draft)) }
    }

    /// Takes the mark off. The ring sounds again if its time is still ahead.
    public func clearOutcome(routineId: UUID, cycle: String) async -> SyncReport {
        await oneAtATime { await self.changeOutcomeNow(.clearOutcome(routineId: routineId, cycle: cycle)) }
    }

    /// Moves one ring of an alarm and its steps later. The phone moves its
    /// alarms at once, offline too, and sends the delay when it can.
    public func setDelay(_ delay: RoutineDelay) async -> SyncReport {
        await oneAtATime { await self.changeOutcomeNow(.delay(delay)) }
    }

    /// Puts the ring back at its planned time.
    public func clearDelay(routineId: UUID, cycle: String) async -> SyncReport {
        await oneAtATime { await self.changeOutcomeNow(.clearDelay(routineId: routineId, cycle: cycle)) }
    }

    private func changeOutcomeNow(_ change: CompletionChange) async -> SyncReport {
        guard await pairing() != nil else { return report(error: .unpaired, state: nil) }
        return await queueCompletion(change)
    }

    private func queueCompletion(_ change: CompletionChange) async -> SyncReport {
        let before = await completionChanges()
        let after = CompletionChange.coalesce(before + [change])
        await saveCompletionChanges(after)
        await removeUnusedPhotos(before, after)
        _ = await apply(await lastServerState() ?? AlertsState(), keep: false)
        return await syncNow()
    }

    public func completionChanges() async -> [CompletionChange] {
        guard let data = try? await documents.load(Self.completionChangesName),
            let changes = try? ServerDates.decoder().decode([CompletionChange].self, from: data)
        else { return [] }
        return changes
    }

    private func saveCompletionChanges(_ changes: [CompletionChange]) async {
        if let data = try? ServerDates.encoder().encode(changes) {
            try? await documents.save(data, as: Self.completionChangesName)
        }
    }

    private func removeUnusedPhotos(_ before: [CompletionChange], _ after: [CompletionChange]) async {
        func names(_ changes: [CompletionChange]) -> Set<String> {
            Set(changes.compactMap { if case .complete(let draft) = $0 { draft.photoName } else { nil } })
        }
        for name in names(before).subtracting(names(after)) { try? await documents.remove(name) }
    }

    /// Sends the waiting check-offs in order. A routine made offline is
    /// named by abera.tech's id. One abera.tech refuses, or whose step is
    /// gone, is dropped. The rest wait for a connection.
    private func flushCompletionChanges(_ client: AlertsClient, from start: AlertsState, renaming ids: [UUID: UUID])
        async -> (AlertsState, APIError?)
    {
        var state = start
        var refusal: APIError?
        var changes = await completionChanges().map { $0.renaming(ids) }
        let all = changes
        while let change = changes.first {
            do {
                switch change {
                case .complete(let draft):
                    var photo: Data?
                    if let name = draft.photoName { photo = try? await documents.load(name) }
                    state = try await client.completeStep(draft, photo: photo)
                case .undo(let routineId, let stepId, let cycle):
                    state = try await client.undoStep(routineId: routineId, stepId: stepId, cycle: cycle)
                case .outcome(let draft):
                    state = try await client.setOutcome(draft)
                case .clearOutcome(let routineId, let cycle):
                    state = try await client.clearOutcome(routineId: routineId, cycle: cycle)
                case .delay(let delay):
                    state = try await client.setDelay(delay)
                case .clearDelay(let routineId, let cycle):
                    state = try await client.clearDelay(routineId: routineId, cycle: cycle)
                }
            } catch .notFound {
                // The routine or the step is gone: nothing left to check off.
            } catch .refused(let reason) {
                refusal = .refused(reason)
            } catch {
                break
            }
            changes.removeFirst()
            await saveCompletionChanges(changes)
        }
        await removeUnusedPhotos(all, changes)
        return (state, refusal)
    }

    /// The last two weeks, read from abera.tech. Needs a connection.
    public func history() async -> Result<RoutineHistory, APIError> {
        guard let pairing = await pairing() else { return .failure(.unpaired) }
        do {
            return .success(try await makeClient(pairing).history())
        } catch {
            return .failure(error)
        }
    }

    /// A check-off's photo, from abera.tech.
    public func photo(completionId: UUID) async -> Result<Data, APIError> {
        guard let pairing = await pairing() else { return .failure(.unpaired) }
        do {
            return .success(try await makeClient(pairing).photo(completionId: completionId))
        } catch {
            return .failure(error)
        }
    }

    // MARK: Applying

    /// `keep` false applies a state without storing it as the server's: the
    /// empty one a phone that never synced starts from.
    private func apply(_ server: AlertsState, keep: Bool = true) async -> SyncReport {
        let at = now()
        let server = await stampMadeAt(server, at: at)
        let state = Self.shown(
            server, await routineChanges(), await completionChanges(), stops: await unsentStops())
        let ledger = await loadLedger()
        let system: Set<UUID>
        do {
            system = try await alarms.scheduledIDs()
        } catch {
            let desired = Reconciler.desired(
                from: state, now: at, acknowledgedHere: Set(await pending()), calendar: calendar,
                trips: await currentTrips())
            return report(error: nil, state: state, refused: desired.map(\.key))
        }

        await noteRungOnce(ledger: ledger, system: system, at: at)
        let off = Set(await pendingOff())
        let answered = Set(await pending())
        // A phone that cannot say what is ringing stops nothing.
        var ringing = (try? await alarms.ringingIDs()) ?? []
        let desired =
            Reconciler.desired(
                from: state, now: at, acknowledgedHere: answered, calendar: calendar, trips: await currentTrips()
            )
            .filter { !off.contains($0.id) }
            + Reconciler.stillRinging(state, ringing: ringing, ledger: ledger, acknowledgedHere: answered)

        let changes = Reconciler.changes(desired: desired, ledger: ledger, system: system)
        var held = ledger.filter { system.contains($0.key) }
        var cancelled = 0
        for id in changes.cancel {
            // Stop first: AlarmKit documents cancel as removing the alarm,
            // and says nothing of one that is ringing.
            var silenced = false
            if ringing.remove(id) != nil { silenced = (try? await alarms.stop(id)) != nil }
            if (try? await alarms.cancel(id)) != nil || silenced {
                held[id] = nil
                cancelled += 1
            }
        }
        // A one-time routine stopped here is gone from the system. The next
        // sync switches it off as one that rang.
        var stopped = 0
        for id in Self.acknowledgedElsewhere(state, ringing: ringing, ledger: held, at: at, calendar: calendar) {
            if (try? await alarms.stop(id)) != nil { stopped += 1 }
        }
        var refused: [String] = []
        var scheduled = 0
        for alarm in changes.schedule {
            do {
                try await alarms.schedule(alarm)
                held[alarm.id] = alarm
                scheduled += 1
            } catch {
                refused.append(alarm.key)
            }
        }

        await saveLedger(held)
        // The server's own state is kept. The waiting changes are laid over
        // it again on every read, so none is applied twice.
        if keep, server.configured, let data = try? ServerDates.encoder().encode(server) {
            try? await documents.save(data, as: Self.stateName)
        }
        if server.configured {
            try? await documents.save(Data(String(at.timeIntervalSince1970).utf8), as: Self.syncedName)
        }

        return SyncReport(
            at: at, state: state, scheduled: scheduled, cancelled: cancelled,
            held: held.values.sorted { ($0.fireAt, $0.key) < ($1.fireAt, $1.key) },
            waitingAcknowledgements: await pending().count, error: nil, refused: refused,
            waitingRoutineChanges: await routineChanges().count, stopped: stopped,
            waitingCompletions: await completionChanges().count)
    }

    /// The ringing routine alarms whose current ring abera.tech lists as
    /// acknowledged: in a browser, in Pushover, or on another phone. One
    /// marked Done or Skipped stops too, before abera.tech hears of the mark.
    static func acknowledgedElsewhere(
        _ state: AlertsState, ringing: Set<UUID>, ledger: [UUID: DesiredAlarm], at: Date, calendar: Calendar
    ) -> [UUID] {
        let acknowledged = Set(state.routineRings.filter(\.acknowledged).map(\.key))
            .union(state.answeredByOutcome().rings)
        guard !acknowledged.isEmpty else { return [] }
        let window = TimeInterval(state.stopAfterMinutes * 60)
        return ringing.sorted { $0.uuidString < $1.uuidString }.filter { id in
            guard
                let schedule = ledger[id]?.routine ?? state.routines.first(where: { $0.id == id })?.schedule,
                let key = RoutineRing.key(
                    routineID: id, schedule: schedule, stoppedAt: at, window: window, calendar: calendar)
            else { return false }
            return acknowledged.contains(key)
        }
    }

    private func unpaired() async -> SyncReport {
        // A revoked token: the server will never say what to ring again, so
        // the alarms it last asked for are all this phone knows. They stay
        // until the owner unpairs or pairs again, and the screen says so.
        report(error: .unpaired, state: await lastState())
    }

    private func report(error: APIError?, state: AlertsState?, refused: [String] = []) -> SyncReport {
        SyncReport(
            at: now(), state: state, scheduled: 0, cancelled: 0, held: [],
            waitingAcknowledgements: 0, error: error, refused: refused)
    }

    // MARK: Documents

    private func loadLedger() async -> [UUID: DesiredAlarm] {
        guard let data = try? await documents.load(Self.ledgerName),
            let list = try? ServerDates.decoder().decode([DesiredAlarm].self, from: data)
        else { return [:] }
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func saveLedger(_ ledger: [UUID: DesiredAlarm]) async {
        let list = ledger.values.sorted { $0.id.uuidString < $1.id.uuidString }
        if let data = try? ServerDates.encoder().encode(list) {
            try? await documents.save(data, as: Self.ledgerName)
        }
    }

    static let pendingOffName = "pending-routines-off.json"

    /// A ring-once routine the phone held that is gone from the alarm system
    /// and whose time has passed has rung. It is not set again for tomorrow,
    /// and a sync switches it off on abera.tech.
    private func noteRungOnce(ledger: [UUID: DesiredAlarm], system: Set<UUID>, at: Date) async {
        for alarm in ledger.values where alarm.routine?.ringsOnce == true {
            if alarm.fireAt <= at, !system.contains(alarm.id) { await addPendingOff(alarm.id) }
        }
    }

    func pendingOff() async -> [UUID] {
        guard let data = try? await documents.load(Self.pendingOffName),
            let ids = try? JSONDecoder().decode([UUID].self, from: data)
        else { return [] }
        return ids
    }

    private func addPendingOff(_ id: UUID) async {
        var ids = await pendingOff()
        guard !ids.contains(id) else { return }
        ids.append(id)
        if let data = try? JSONEncoder().encode(Array(ids.suffix(Self.maxPending))) {
            try? await documents.save(data, as: Self.pendingOffName)
        }
    }

    private func removePendingOff(_ id: UUID) async {
        let ids = await pendingOff().filter { $0 != id }
        if let data = try? JSONEncoder().encode(ids) {
            try? await documents.save(data, as: Self.pendingOffName)
        }
    }

    /// At most this many acknowledgements wait. A phone offline for days
    /// holds at most two days of alarms.
    static let maxPending = 100

    func pending() async -> [String] {
        guard let data = try? await documents.load(Self.pendingName),
            let keys = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return keys
    }

    private func addPending(_ key: String) async {
        var keys = await pending()
        guard !keys.contains(key), key.utf8.count <= 200 else { return }
        keys.append(key)
        if let data = try? JSONEncoder().encode(Array(keys.suffix(Self.maxPending))) {
            try? await documents.save(data, as: Self.pendingName)
        }
    }

    private func removePending(_ key: String) async {
        let keys = await pending().filter { $0 != key }
        if let data = try? JSONEncoder().encode(keys) {
            try? await documents.save(data, as: Self.pendingName)
        }
        var times = await stopTimes()
        guard times.removeValue(forKey: key) != nil else { return }
        if let data = try? ServerDates.encoder().encode(times) {
            try? await documents.save(data, as: Self.stopTimesName)
        }
    }

    /// When each waiting acknowledgement was made, by key.
    func stopTimes() async -> [String: Date] {
        guard let data = try? await documents.load(Self.stopTimesName),
            let times = try? ServerDates.decoder().decode([String: Date].self, from: data)
        else { return [:] }
        return times
    }

    /// The routine stops waiting to be sent, with their times.
    func unsentStops() async -> [String: Date] {
        let keys = Set(await pending())
        return await stopTimes().filter { keys.contains($0.key) }
    }

    private func addStopTime(_ key: String, at: Date) async {
        var times = await stopTimes()
        guard times[key] == nil, key.hasPrefix(DesiredAlarm.routinePrefix) else { return }
        times[key] = at
        let kept = Set(await pending())
        times = times.filter { kept.contains($0.key) }
        if let data = try? ServerDates.encoder().encode(times) {
            try? await documents.save(data, as: Self.stopTimesName)
        }
    }
}
