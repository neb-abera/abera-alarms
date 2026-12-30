import AlarmCore
import BackgroundTasks
import Foundation
import Observation

/// The screen's state. Every button calls one method here, and each method
/// ends in the one sync path (AlarmSync). A tap shows on the screen before
/// that path runs: the sync waits on the network, and the screen does not.
@MainActor
@Observable
final class AppModel {
    nonisolated static let refreshTask = "tech.abera.alarms.refresh"

    private(set) var paired = false
    private(set) var started = false
    private(set) var busy = false
    private(set) var state: AlertsState?
    private(set) var report: SyncReport?
    private(set) var permission: AlarmPermission = .notAsked
    private(set) var pairingError: String?

    /// The readiness checks that fail, blocking ones first.
    private(set) var checks: [ReadinessCheck] = []
    /// When the test alarm rings, while the owner has not said it was heard.
    private(set) var testRingsAt: Date?
    private(set) var testError: String?
    /// The owner said the last test alarm was silent.
    private(set) var testMissed = false
    /// When the running timer rings, and its label. Nil when none runs.
    private(set) var timerEndsAt: Date?
    private(set) var timerLabel = "Timer"
    private(set) var timerError: String?

    /// A paired phone stays on the setup screen while a blocking check fails.
    var blocked: Bool { paired && checks.contains { $0.severity == .blocking } }

    private let dependencies: Dependencies
    /// The trips to each day's first event with a place, from Maps.
    let travel: TravelModel

    init(dependencies: Dependencies = .shared) {
        self.dependencies = dependencies
        travel = TravelModel(estimator: dependencies.travel)
    }

    /// The Agenda's days from `first`: rings, steps, and events, with the
    /// changes tapped on this phone already in place, and when to leave.
    ///
    /// The days are kept until what they were made from changes. The plan
    /// does not read the time, so the Agenda's tick each minute plans
    /// nothing. Planning 8 days of a ring every minute on each tick held
    /// the app at full CPU for about 30 s (simulator, 2026-12-21).
    func agenda(from first: CivilDate, days count: Int, now: Date) -> [DayPlan] {
        let inputs = AgendaInputs(
            first: first, count: count, state: sending.shown(state) ?? AlertsState(), travel: travel.estimates,
            bufferMinutes: phone.leaveBufferMinutes, zone: Calendar.current.timeZone)
        if let agendaKept, agendaKept.inputs == inputs { return agendaKept.plans }
        let plans = DayTimeline.days(
            state: inputs.state, from: first, count: count, now: now, calendar: .current,
            travel: inputs.travel, bufferMinutes: inputs.bufferMinutes)
        agendaKept = (inputs, plans)
        return plans
    }

    /// What the Agenda's days are made from.
    private struct AgendaInputs: Equatable {
        var first: CivilDate
        var count: Int
        var state: AlertsState
        var travel: [String: TravelEstimate]
        var bufferMinutes: Int
        var zone: TimeZone
    }

    /// The last days planned, with what they were made from.
    @ObservationIgnored private var agendaKept: (inputs: AgendaInputs, plans: [DayPlan])?

    /// All events, or only the ones that ring on this phone.
    var showAll = true
    /// The changes not saved, and the sync error dismissed. The next change
    /// of a kind clears that kind's error.
    private var errors = ChangeErrors()

    struct ErrorMessage: Equatable {
        var id: String
        var text: String
        var offline = false
    }

    /// The error above the tab bar.
    var errorMessage: ErrorMessage? {
        switch errors.shown(sync: report?.error) {
        case nil:
            nil
        case .change(let failure)?:
            ErrorMessage(id: Self.errorID(failure.kind), text: failure.text)
        case .sync(.offline)?:
            ErrorMessage(
                id: "sync-error", text: "Offline. The alarms marked Set on this phone ring without a connection.",
                offline: true)
        case .sync(.unpaired)?:
            ErrorMessage(
                id: "sync-error",
                text:
                    "abera.tech refused this phone's token. The alarms already set still ring. Pair again to get new ones."
            )
        case .sync(let error)?:
            ErrorMessage(id: "sync-error", text: Self.describe(error))
        }
    }

    private static func errorID(_ kind: ChangeErrors.Kind) -> String {
        switch kind {
        case .event: "edit-error"
        case .alarm: "routine-error"
        case .countdown: "countdown-error"
        }
    }

    func dismissError() { errors.dismiss(sync: report?.error) }

    /// Why the last change to an alarm was not saved, for the editor.
    var routineError: String? { errors[.alarm]?.text }

    /// The Clock-style alarms, as abera.tech holds them, with the changes
    /// tapped on this phone already in place.
    var routines: [Routine] { sending.shown(state)?.routines ?? [] }

    /// Changes on their way to abera.tech, and the mark under each row.
    private(set) var sending = RoutineSending()

    /// A change made in place redraws every row that reads `sending`, even
    /// when it changes nothing. A new value redraws them only when it differs.
    private func updateSending(_ change: (inout RoutineSending) -> Void) {
        var next = sending
        change(&next)
        sending = next
    }

    func syncStatus(_ routine: Routine) -> RoutineSyncStatus? { sending.status[routine.id] }

    /// The events not yet over: every one, or the alarms alone. An event
    /// stays listed until its end.
    var events: [PlannedAlert] {
        let now = Date()
        return (state?.alerts ?? []).filter { $0.isListed(at: now) && (showAll || $0.isAlarm) }
    }

    /// The events grouped by the day their alert goes off, in order.
    var days: [(day: Date, alerts: [PlannedAlert])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: events) { calendar.startOfDay(for: $0.alertAt) }
        return grouped.keys.sorted().map { day in
            (day, grouped[day]!.sorted { ($0.alertAt, $0.key) < ($1.alertAt, $1.key) })
        }
    }

    var emptyMessage: String {
        // The listed window is abera.tech's look-ahead setting, not always
        // 48 hours, and the new event button is a calendar icon. Build 335
        // counted 4 events "in 48 hours" where 2 were, and said "tap +"
        // (2026-12-15).
        let add = "The calendar button at the top right adds an event."
        if showAll { return "No events listed. \(add)" }
        let now = Date()
        let others = (state?.alerts ?? []).filter { !$0.isAlarm && $0.isListed(at: now) }.count
        let hint =
            "Show All events and pick Ring until stopped from the icon beside one, or add #critical to it in Google Calendar. \(add)"
        return others == 0
            ? "No alarms listed. \(add)"
            : "No alarms listed. \(others == 1 ? "1 listed event is" : "\(others) listed events are") not an alarm. \(hint)"
    }

    /// How many listed alerts go to Pushover alone.
    var notificationCount: Int {
        (state?.alerts ?? []).filter { $0.type == AlertType.notification }.count
    }

    func isHeld(_ alert: PlannedAlert) -> Bool {
        report?.held.contains { $0.key == alert.key } ?? false
    }

    func start() async {
        paired = await dependencies.sync.pairing() != nil
        if let last = await dependencies.sync.lastState() { show(last) } else { state = nil }
        travel.restore(await dependencies.sync.currentTrips())
        permission = await dependencies.permissions.current()
        started = true
        if paired { await sync() } else { await checkReadiness() }
        await WidgetFeed.publish(dependencies)
    }

    /// Reads every setting an alarm depends on. Runs on launch, after every
    /// sync and each time the app comes back from Settings.
    func checkReadiness() async {
        await readTimer()
        permission = await dependencies.permissions.current()
        let device = dependencies.device.read()
        let inputs = ReadinessInputs(
            alarmsAllowed: permission == .allowed, backgroundRefresh: device.backgroundRefresh,
            pushRegistered: device.pushRegistered, lowPowerMode: device.lowPower,
            lastSyncedAt: await dependencies.sync.lastSyncedAt(), testHeardAt: dependencies.device.testHeardAt,
            refused: report?.refused.count ?? 0, pushoverInstalled: device.pushover)
        checks = Readiness.failing(inputs, now: Date())
    }

    /// Sets the test alarm 10 seconds out, with the sound every alarm plays.
    func ringTestAlarm() async {
        testError = nil
        testMissed = false
        if await dependencies.device.ringTest(sound: phone.sound) {
            testRingsAt = Date().addingTimeInterval(10)
        } else {
            testRingsAt = nil
            testError = "iOS refused the test alarm. Check that alarms are on for this app."
        }
    }

    func heardTest() async {
        dependencies.device.markTestHeard(Date())
        testRingsAt = nil
        testMissed = false
        await checkReadiness()
    }

    /// The test alarm was silent: the setup check stays open and the app
    /// says what to change.
    func missedTest() {
        testRingsAt = nil
        testMissed = true
    }

    func dismissTestHelp() { testMissed = false }
    /// Starts the timer, replacing one already running. True when it runs.
    func startTimer(_ length: TimerLength, label: String) async -> Bool {
        timerError = nil
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        timerLabel = name.isEmpty ? "Timer" : name
        timerEndsAt = await dependencies.device.startTimer(
            seconds: length.seconds, label: timerLabel, sound: phone.sound)
        if timerEndsAt == nil { timerError = "iOS refused the timer. Check that alarms are on for this app." }
        await WidgetFeed.publish(dependencies)
        return timerEndsAt != nil
    }

    func cancelTimer() async {
        await dependencies.device.cancelTimer()
        timerEndsAt = nil
        await WidgetFeed.publish(dependencies)
    }

    /// Reads the running timer back after a launch. A timer that rang and was stopped is gone.
    func readTimer() async {
        let before = timerEndsAt
        timerEndsAt = await dependencies.device.timerEndsAt()
        if timerEndsAt != before { await WidgetFeed.publish(dependencies) }
    }

    /// Waits for the timer's ring, then reads the timer each second, so its
    /// row goes once the ring is stopped on the Lock Screen.
    func followTimer() async {
        guard let endsAt = timerEndsAt else { return }
        try? await Task.sleep(for: .seconds(max(0, endsAt.timeIntervalSinceNow)))
        while !Task.isCancelled, timerEndsAt == endsAt {
            await readTimer()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func sync() async {
        await run { await self.dependencies.sync.sync() }
        errors.showSyncErrorsAgain()
        heldOrder = nil
        await refreshTrips()
    }

    /// Asks Maps for the trip to each event in person in the next day that
    /// rings its time to leave, whatever tab is open, and sets the alarms
    /// from it. Until now only the Agenda tab asked.
    func refreshTrips() async {
        guard let state else { return }
        for event in Self.tripsNeeded(state, now: Date()) { await travel.refresh(event, settings: phone) }
        await updateLeaveTimes()
    }

    /// The events whose trip sets an alarm in the next 24 hours.
    nonisolated static func tripsNeeded(_ state: AlertsState, now: Date) -> [PlannedAlert] {
        state.alerts.filter { event in
            event.type != AlertType.none && !event.skipped && event.leaveBy && event.effectiveMode == .inPerson
                && event.startsAt > now && event.startsAt < now.addingTimeInterval(86_400)
                && !(event.location ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    func pair(link: String) async {
        pairingError = nil
        let pairing: Pairing
        do {
            pairing = try PairingLink.parse(link, allowedServers: dependencies.allowedServers)
        } catch {
            pairingError = Self.describe(error)
            return
        }
        if permission == .notAsked { permission = await dependencies.permissions.request() }
        await run { await self.dependencies.sync.pair(pairing) }
        if let error = report?.error {
            pairingError = Self.describe(error)
        } else {
            paired = true
            PushDelegate.askForNotifications()
            await PushRegistration.shared.send()
        }
    }

    func unpair() async {
        busy = true
        await dependencies.sync.unpair()
        paired = false
        state = nil
        synced = nil
        report = nil
        busy = false
        await WidgetFeed.publish(dependencies)
    }

    func requestPermission() async {
        permission = await dependencies.permissions.request()
        await sync()
    }

    func skip(_ alert: PlannedAlert) async {
        let key = alert.key
        await edit("The skip of \(alert.title)", { state in Self.changing(key, in: state) { $0.skipped = true } }) {
            client throws(APIError) in try await client.skip(key: key)
        }
    }

    func unskip(_ alert: PlannedAlert) async {
        let key = alert.key
        await edit("The unskip of \(alert.title)", { state in Self.changing(key, in: state) { $0.skipped = false } }) {
            client throws(APIError) in try await client.unskip(key: key)
        }
    }

    /// Sets the get-ready and leave alarms from the trips Maps has worked
    /// out. Neb asked on 2026-12-17 for an event in person to say when to
    /// get ready and when to leave the house.
    func updateLeaveTimes() async {
        let trips = travel.estimates.mapValues(\.seconds)
        if let result = await dependencies.sync.setTrips(trips) {
            report = result
            if let state = result.state { show(state) }
        }
    }

    /// In person or virtual for this event, from one tap on its row. Saved
    /// on abera.tech for the whole series, as the type is.
    func setMode(_ alert: PlannedAlert, _ mode: EventMode) async {
        let key = alert.key
        let change = EventEdit(
            key: key, scope: alert.recurring ? .series : .occurrence, title: alert.title, startsAt: alert.startsAt,
            durationMinutes: alert.durationMinutes, location: alert.location, leadMinutes: nil, mode: mode.rawValue)
        await edit(
            "In person or virtual for \(alert.title)", { state in Self.changing(key, in: state) { $0.mode = mode } }
        ) {
            client throws(APIError) in try await client.updateEvent(change)
        }
    }

    /// Done on one reminder of an event: it does not ring. Neb asked on
    /// 2026-12-17 for Done, Delay, and Skip on each reminder, as on an alarm.
    func done(_ note: EventNotification, of alert: PlannedAlert) async {
        let key = note.key
        await edit("Done on \(alert.title)", { state in Self.noting(key, in: state) { $0.acknowledged = true } }) {
            client throws(APIError) in try await client.acknowledge(key: key)
        }
    }

    func skip(_ note: EventNotification, of alert: PlannedAlert) async {
        let key = note.key
        await edit("The skip of \(alert.title)", { state in Self.noting(key, in: state) { $0.skipped = true } }) {
            client throws(APIError) in try await client.skip(key: key)
        }
    }

    func unskip(_ note: EventNotification, of alert: PlannedAlert) async {
        let key = note.key
        await edit("The unskip of \(alert.title)", { state in Self.noting(key, in: state) { $0.skipped = false } }) {
            client throws(APIError) in try await client.unskip(key: key)
        }
    }

    /// The reminder rings again `minutes` after it would have.
    func delay(_ note: EventNotification, of alert: PlannedAlert, minutes: Int) async {
        let key = note.key
        let to = max(Date(), note.ringsAt).addingTimeInterval(TimeInterval(minutes * 60))
        await edit("The delay of \(alert.title)", { state in Self.noting(key, in: state) { $0.delayedTo = to } }) {
            client throws(APIError) in try await client.delayNotification(key: key, minutes: minutes, until: to)
        }
    }

    private static func noting(_ key: String, in state: AlertsState, _ change: (inout EventNotification) -> Void)
        -> AlertsState
    {
        var state = state
        state.alerts = state.alerts.map { $0.noting(key, change) }
        return state
    }

    /// The event's own row shows the type at once. Following the calendar
    /// and the default shows once abera.tech says what that is.
    func setType(_ alert: PlannedAlert, _ type: String) async {
        let key = alert.key
        let shown: (AlertsState) -> AlertsState =
            type == AlertType.default ? { $0 } : { state in Self.changing(key, in: state) { $0.type = type } }
        await edit("The alert type of \(alert.title)", shown) { client throws(APIError) in
            try await client.setType(key: key, type: type)
        }
    }

    private static func changing(_ key: String, in state: AlertsState, _ change: (inout PlannedAlert) -> Void)
        -> AlertsState
    {
        var state = state
        if let at = state.alerts.firstIndex(where: { $0.key == key }) { change(&state.alerts[at]) }
        return state
    }

    /// The event is listed on the tap, under a key of its own until
    /// abera.tech answers with the one Google gave it.
    func createEvent(_ event: NewEvent) async {
        showAll = showAll || event.type != AlertType.alarm
        let id = UUID()
        await edit("The new event \(event.title)", { ShownEdit.created($0, event, id: id) }) {
            client throws(APIError) in try await client.createEvent(event)
        }
    }

    func clearRoutineError() { errors.clear(.alarm, sync: report?.error) }

    /// The sound and snooze abera.tech holds for this phone.
    var phone: PhoneSettings { state?.phone ?? PhoneSettings() }

    /// The rules for what an event sends, as abera.tech holds them.
    var rules: [TypeRule] { state?.rules ?? [] }

    /// Replaces every rule on abera.tech. The rules change on the tap. The
    /// types they give events show once abera.tech answers.
    func saveRules(_ rules: [TypeRule]) async {
        await edit(
            "The rules",
            { state in
                var state = state
                state.rules = rules
                return state
            }
        ) { client throws(APIError) in try await client.saveRules(rules) }
    }

    /// The sound and snooze change on the tap.
    func savePhoneSettings(_ settings: PhoneSettings) async {
        await edit(
            "Sound and snooze",
            { state in
                var state = state
                state.phone = settings
                return state
            }
        ) { client throws(APIError) in try await client.updatePhoneSettings(settings) }
    }

    /// The event changes on the tap.
    /// A new alert type, when given, is set first, for every event in the
    /// series, as the type menu beside the event sets it. The key it names
    /// changes once the start moves.
    /// An edit that changes nothing on the calendar is not sent: abera.tech
    /// keeps the type itself, and Google refuses any edit of an event
    /// someone else organized. On 12 Nov 2026 that refusal read as the
    /// alarm not being set.
    func updateEvent(_ change: EventEdit, of alert: PlannedAlert, type: String? = nil) async {
        let changes = change.changesEvent(alert)
        let shown: (AlertsState) -> AlertsState = { state in
            ShownEdit.edited(state, change, type: type)
        }
        await edit("The change to \(alert.title)", shown) { client throws(APIError) in
            if let type {
                let state = try await client.setType(key: change.key, type: type)
                if !changes { return state }
            }
            return changes ? try await client.updateEvent(change) : try await client.status()
        }
    }

    /// The event goes from the list on the tap. Views call
    /// `delete(.event(_:scope:))`, which offers Undo.
    private func deleteEvent(_ alert: PlannedAlert, scope: EditScope) async {
        let key = alert.key
        await edit("The delete of \(alert.title)", { ShownEdit.deleted($0, key: key, scope: scope) }) {
            client throws(APIError) in try await client.deleteEvent(key: key, scope: scope)
        }
    }

    /// Routine changes waiting for a connection to reach abera.tech.
    private(set) var waitingRoutineChanges = 0

    /// Adds a routine, or replaces the one with this id. The list shows it
    /// at once, it is set on the phone with or without a connection, and it
    /// reaches abera.tech when it can. False only when abera.tech refused it.
    @discardableResult
    func saveRoutine(id: UUID?, _ draft: RoutineDraft) async -> Bool {
        await changeRoutines([Self.saving(id: id, draft)])
    }

    /// Saves the alarm and deletes the alarms its steps took in, in one
    /// tap. The list shows all of it at once. The alarms taken in go only
    /// once abera.tech has the steps, and come back if it refuses them.
    func saveRoutine(id: UUID?, _ draft: RoutineDraft, absorbing absorbed: [Routine]) async {
        let deletes = absorbed.filter { alarm in draft.steps.contains { $0.id == alarm.id } }
        await changeRoutines([Self.saving(id: id, draft)] + deletes.map { .delete(id: $0.id) })
    }

    private static func saving(id: UUID?, _ draft: RoutineDraft) -> RoutineChange {
        id.map { .update(id: $0, draft: draft) } ?? .create(local: UUID(), draft: draft)
    }

    /// The list holds its order, so the row stays under the finger. In
    /// build 408 a switched-off alarm went to the bottom at once and a
    /// second tap turned off the alarm that slid up (2026-12-19).
    func setRoutine(_ routine: Routine, enabled: Bool) async {
        holdOrder()
        var draft = routine.draft
        draft.enabled = enabled
        _ = await saveRoutine(id: routine.id, draft)
    }

    /// Deletes in one tap with no dialog, and offers Undo for
    /// `undoSeconds`. Every delete goes through here. Neb asked on
    /// 2026-12-21 for one tap with Undo everywhere (abera-alarms #131).
    /// `scripts/check-one-delete.sh` fails on a view that deletes another way.
    func delete(_ kind: Deleted.Kind) async {
        deleted = Deleted(kind: kind, at: Date())
        switch kind {
        case .routines(let gone):
            await changeRoutines(gone.map { .delete(id: $0.id) }, stopOnRefusal: gone.count == 1)
        case .step(let step, let parent):
            // The steps after it close its gap, as on a move (Neb's pick 4A,
            // 2026-12-22): each keeps its own minutes after the step above.
            var draft = parent.draft
            draft.steps = StepMoves.leaving(step.id, from: parent.steps)
            await saveRoutine(id: parent.id, draft)
        case .countdown(let countdown):
            await deleteCountdown(countdown)
        case .event(let alert, let scope):
            await deleteEvent(alert, scope: scope)
        }
    }

    /// What one delete took, for Undo. In build 335 a swipe took an alarm
    /// and its step with no way back (2026-12-15).
    struct Deleted: Equatable {
        enum Kind: Equatable {
            /// The alarms, with their steps.
            case routines([Routine])
            /// One step, with its alarm as it was, so Undo puts it back in its place.
            case step(RoutineStep, of: Routine)
            /// A countdown, which abera.tech restores under its own id.
            case countdown(Countdown)
            /// A calendar event, this occurrence or its series, which
            /// abera.tech brings back from Google's trash with its reminders.
            case event(PlannedAlert, scope: EditScope)
        }
        var kind: Kind
        var at: Date
        var text: String {
            switch kind {
            case .routines(let gone): gone.count == 1 ? "Deleted \(gone[0].label)" : "Deleted \(gone.count) alarms"
            case .step(let step, _): "Deleted \(step.label)"
            case .countdown(let countdown): "Deleted \(countdown.label)"
            case .event(let alert, let scope):
                scope == .series ? "Deleted every \(alert.title)" : "Deleted \(alert.title)"
            }
        }
    }
    private(set) var deleted: Deleted?

    /// How long Undo stays offered.
    static let undoSeconds = 10

    func forgetDeleted(_ shown: Deleted) {
        if deleted == shown { deleted = nil }
    }

    /// Makes the deleted alarms again, each with its steps, its times, and
    /// its repeat. Works offline like any alarm change.
    func undoDelete() async {
        guard let back = deleted else { return }
        deleted = nil
        switch back.kind {
        case .routines(let gone):
            // Each comes back under its own id with its delays and check-offs.
            await changeRoutines(gone.map { .restore(id: $0.id, draft: $0.draft) }, stopOnRefusal: false)
        case .step(_, let parent):
            // The alarm's steps as they were, on the alarm as it is now.
            guard let now = routines.first(where: { $0.id == parent.id }) else { return }
            var draft = now.draft
            draft.steps = parent.steps
            await saveRoutine(id: parent.id, draft)
        case .countdown(let countdown):
            let id = countdown.id
            await changeCountdown("The undo of \(countdown.label)", { Self.restored($0, countdown) }) {
                client throws(APIError) in try await client.restoreCountdown(id: id)
            }
        case .event(let alert, let scope):
            let key = alert.key
            await edit("The undo of \(alert.title)", { $0 }) {
                client throws(APIError) in try await client.restoreEvent(key: key, scope: scope)
            }
        }
    }

    /// The countdown back on the list on the tap, before abera.tech answers.
    private static func restored(_ state: AlertsState, _ countdown: Countdown) -> AlertsState {
        var state = state
        if !state.countdowns.contains(where: { $0.id == countdown.id }) { state.countdowns.append(countdown) }
        state.countdowns.sort { ($0.targetAt, $0.label) < ($1.targetAt, $1.label) }
        return state
    }

    /// The changes one tap makes, all on the list at once, then sent in
    /// order. A refusal stops the ones after it, which come back off the
    /// list, unless each change stands alone. False when abera.tech refused
    /// one. Offline or a server error leaves each change on the phone,
    /// waiting. Until 2026-12-14 a change made with another waited for the
    /// first one's round trip before it showed.
    @discardableResult
    private func changeRoutines(_ changes: [RoutineChange], stopOnRefusal: Bool = true) async -> Bool {
        clearRoutineError()
        updateSending { for change in changes { $0.begin(change) } }
        var saved = true
        for (index, change) in changes.enumerated() {
            let result = await runReturning { await self.dependencies.sync.changeRoutine(change) }
            let waiting = Set(await dependencies.sync.routineChanges().map(\.id))
            updateSending { $0.finish(change, error: result.error, waiting: waiting) }
            clearSavedSoon(change.id)
            let refusal: String? =
                switch result.error {
                case .refused(let reason)?: reason
                case .unpaired?: Self.describe(APIError.unpaired)
                default: nil
                }
            guard let refusal else { continue }
            errors.fail(.alarm, refusal, cause: result.error)
            saved = false
            guard stopOnRefusal else { continue }
            for dropped in changes.dropFirst(index + 1) {
                updateSending { $0.finish(dropped, error: .refused(refusal), waiting: []) }
            }
            return false
        }
        return saved
    }

    // MARK: Steps

    /// The steps checked off, with the phone's own check-offs not yet sent laid over them.
    var completions: [RoutineCompletion] { state?.routineCompletions ?? [] }
    /// Check-offs waiting for a connection to reach abera.tech.
    private(set) var waitingCompletions = 0
    private(set) var stepError: String?

    func completion(_ routine: Routine, _ ring: RoutineCycle.StepRing) -> RoutineCompletion? {
        completions.first { $0.stepKey == ring.key }
    }

    /// Checks a step off for one cycle. Its alarm for that cycle is cancelled
    /// at once, offline too. The photo is a JPEG.
    func completeStep(
        _ routine: Routine, cycle: RoutineCycle, step: RoutineStep, note: String? = nil, photo: Data? = nil,
        removePhoto: Bool = false
    ) async {
        // A skipped step checked off is done now, not when it was skipped.
        let earlier = completion(routine, cycle, step).flatMap { $0.skipped ? nil : $0.completedAt }
        let draft = CompletionDraft(
            routineId: routine.id, stepId: step.id, cycle: cycle.stamp, note: note, removePhoto: removePhoto,
            completedAt: earlier ?? AppClock.second(of: AppClock.now))
        // The photo is saved on the phone by the sync. Until then the row
        // shows that it has one.
        var shown = draft
        if photo != nil { shown.photoName = "saving" }
        await tapStep(.complete(shown)) { await self.dependencies.sync.completeStep(draft, photo: photo) }
    }

    /// Skips a step for this ring alone. It does not ring, and Undo or a
    /// tap on its circle takes the skip back. Neb picked Skip in the
    /// step's ⋯ menu and a swipe right (1A, 2026-12-22).
    func skipStep(_ routine: Routine, cycle: RoutineCycle, step: RoutineStep) async {
        let draft = CompletionDraft(
            routineId: routine.id, stepId: step.id, cycle: cycle.stamp,
            completedAt: AppClock.second(of: AppClock.now), status: .skipped)
        await tapStep(.complete(draft)) { await self.dependencies.sync.completeStep(draft, photo: nil) }
    }

    /// The circle on a step: open checks it off, checked takes it back,
    /// and skipped checks it off. The circle is always Done.
    func tapCircle(_ routine: Routine, cycle: RoutineCycle, step: RoutineStep) async {
        if let done = completion(routine, cycle, step), !done.skipped {
            await undoStep(routine, cycle: cycle, step: step)
        } else {
            await completeStep(routine, cycle: cycle, step: step)
        }
    }

    func undoStep(_ routine: Routine, cycle: RoutineCycle, step: RoutineStep) async {
        await tapStep(.undo(routineId: routine.id, stepId: step.id, cycle: cycle.stamp)) {
            await self.dependencies.sync.undoStep(routineId: routine.id, stepId: step.id, cycle: cycle.stamp)
        }
    }

    /// A check-off, a mark or a delay: on the screen at once, then the sync.
    private func tapStep(_ change: CompletionChange, _ work: @escaping () async -> SyncReport) async {
        stepError = nil
        let result = await tap({ state in CompletionChange.applied([change], to: state) }, work)
        noteStepError(result.error)
    }

    private func completion(_ routine: Routine, _ cycle: RoutineCycle, _ step: RoutineStep) -> RoutineCompletion? {
        completions.first { $0.routineId == routine.id && $0.stepId == step.id && $0.cycle == cycle.stamp }
    }

    private func noteStepError(_ error: APIError?) {
        switch error {
        case .refused(let reason)?: stepError = reason
        case .unpaired?: stepError = Self.describe(APIError.unpaired)
        default: break
        }
    }

    /// Makes `child` a step of `parent`, at its own time or a set time
    /// after the alarm or one of its steps, and deletes it as an alarm.
    /// Works offline like any alarm change.
    func subordinate(_ child: Routine, under parent: Routine, _ placement: RoutineChaining.Placement = .ownTime) async {
        // The alarm as it is now: a step may have gone since the sheet opened.
        let parent = routines.first { $0.id == parent.id } ?? parent
        switch RoutineChaining.subordinate(child, under: parent, placement) {
        case .failure(let refusal):
            errors.fail(.alarm, refusal.message, cause: nil)
        case .success(let draft):
            await changeRoutines([.update(id: parent.id, draft: draft), .delete(id: child.id)])
        }
    }

    /// Makes a step the alarm `alarm`, which the owner set in the editor,
    /// and takes it out of its alarm. The steps after it keep their times.
    func separate(_ step: RoutineStep, from parent: Routine, as alarm: RoutineDraft) async {
        let parent = routines.first { $0.id == parent.id } ?? parent
        guard parent.steps.contains(where: { $0.id == step.id }) else { return }
        var remaining = parent.draft
        remaining.steps = RoutineChaining.remove(step.id, from: parent.steps)
        await changeRoutines([.create(local: UUID(), draft: alarm), .update(id: parent.id, draft: remaining)])
    }

    /// Moves or copies a step to another alarm, or to another place in its
    /// own, `gap` minutes after the item `anchor` names (nil: right after the
    /// alarm's ring). The steps after it keep their own gaps, and a step that
    /// leaves closes its gap (Neb's picks 2A, 3B, 4A, 2026-12-22). Nil when
    /// it is saved, else why it was refused.
    func placeStep(
        _ stepID: UUID, _ kind: StepMoves.Kind, from sourceID: UUID, to targetID: UUID, after anchor: UUID?, gap: Int
    ) async -> String? {
        guard let source = routines.first(where: { $0.id == sourceID }),
            let target = routines.first(where: { $0.id == targetID })
        else { return RoutineChaining.Refusal.noSuchStep.message }
        switch StepMoves.place(stepID, kind, from: source, to: target, after: anchor, gap: gap) {
        case .failure(let refusal):
            return refusal.message
        case .success(let plan):
            var targetDraft = target.draft
            targetDraft.steps = plan.target
            // The alarm it lands in first, so a refusal there leaves the step
            // where it was, and it is never in neither alarm. A save that
            // cannot go out waits on the phone and goes out later, even after
            // a restart (StepMoveSyncTests).
            guard await changeRoutines([.update(id: target.id, draft: targetDraft)]) else {
                return explainRefusal("\(plan.placed.label) stays in \(source.label).")
            }
            guard source.id != target.id, kind == .move else { return nil }
            var sourceDraft = source.draft
            sourceDraft.steps = plan.source
            guard await changeRoutines([.update(id: source.id, draft: sourceDraft)]) else {
                return explainRefusal("\(plan.placed.label) is now in \(target.label) and still in \(source.label).")
            }
            return nil
        }
    }

    /// Puts what a refusal left undone before its reason.
    private func explainRefusal(_ outcome: String) -> String {
        let refusal = errors[.alarm]
        let text = "\(outcome) \(refusal?.text ?? "")"
        errors.fail(.alarm, text, cause: refusal?.cause)
        return text
    }

    /// Moves one step a place up or down. Each step keeps its own time
    /// after the item above it.
    func moveStep(_ step: RoutineStep, in parent: Routine, _ direction: StepOrder.Direction) async {
        let parent = routines.first { $0.id == parent.id } ?? parent
        var steps = parent.steps
        guard let at = steps.firstIndex(where: { $0.id == step.id }),
            StepOrder.move(&steps, at: at, direction)
        else { return }
        var draft = parent.draft
        draft.steps = steps
        await saveRoutine(id: parent.id, draft)
    }

    /// Moves a step dragged on the Alarms tab to sit before the step at
    /// `destination` in its alarm's list. Each step keeps its own time
    /// after the item above it.
    func moveStep(in parent: Routine, from source: Int, to destination: Int) async {
        let parent = routines.first { $0.id == parent.id } ?? parent
        var steps = parent.steps
        guard StepOrder.move(&steps, from: source, to: destination) else { return }
        var draft = parent.draft
        draft.steps = steps
        await saveRoutine(id: parent.id, draft)
    }

    /// Renames a step in place on its row (Neb, 2026-12-19). A blank or
    /// unchanged name sends nothing.
    func renameStep(_ step: RoutineStep, in parent: Routine, to name: String) async {
        let parent = routines.first { $0.id == parent.id } ?? parent
        guard let steps = StepRename.renamed(parent.steps, id: step.id, to: name) else { return }
        var draft = parent.draft
        draft.steps = steps
        await saveRoutine(id: parent.id, draft)
    }

    /// The cycle the Alarms tab shows under an alarm.
    func shownCycle(_ routine: Routine, at now: Date) -> RoutineCycle? {
        let window = TimeInterval((state?.stopAfterMinutes ?? AlertsState.defaultStopAfterMinutes) * 60)
        return RoutineCycle.shown(routine, in: state ?? AlertsState(), now: now, window: window, calendar: .current)
    }

    /// What a row under an alarm offers for one ring: Done and Skip for
    /// a ring within the next 12 hours, or a delayed ring, that nothing has
    /// settled, or the mark on a ring and its Undo.
    enum RingControl: Hashable {
        case mark(RoutineCycle)
        case marked(RoutineCycle, RoutineOutcome)
    }

    static let markAhead: TimeInterval = 12 * 3600

    /// The rows under an alarm. A ring marked Done or Skipped keeps its
    /// mark and Undo until 12 hours after its ring, and the ring after it
    /// offers Done, Skip, and Delay below that, however far off it is.
    /// The mark alone stood in for both until 2026-12-14, when Neb skipped
    /// a ring and had no buttons for the next one, 15 hours off.
    func ringControls(_ routine: Routine, at now: Date) -> [RingControl] {
        guard routine.enabled, let state else { return [] }
        let (current, next) = RoutineCycle.around(routine, now: now, calendar: .current)
        for cycle in [next, current].compactMap({ $0 }) {
            if let outcome = cycle.outcome(in: state), cycle.at.addingTimeInterval(Self.markAhead) > now {
                let after = cycle.at > now ? RoutineCycle.around(routine, now: cycle.at, calendar: .current).next : next
                guard let after, after.at > cycle.at, after.outcome(in: state) == nil else {
                    return [.marked(cycle, outcome)]
                }
                return [.marked(cycle, outcome), .mark(after)]
            }
        }
        return ringControl(routine, at: now, state: state).map { [$0] } ?? []
    }

    /// The Done and Skip a ring offers when no ring near now is marked.
    private func ringControl(_ routine: Routine, at now: Date, state: AlertsState) -> RingControl? {
        // Done and Skip are for a ring still to come, and for one that has
        // rung with steps left: Skip then silences the steps.
        if let underWay = AlarmList.underWay(routine, in: state, now: now, calendar: .current),
            underWay.outcome(in: state) == nil
        {
            return .mark(underWay)
        }
        // A delayed ring keeps its row however far it moved, so its delay
        // shows and can be added to or undone.
        guard let shown = shownCycle(routine, at: now), shown.outcome(in: state) == nil, shown.at > now,
            shown.at.timeIntervalSince(now) <= Self.markAhead || shown.delay(in: routine) != nil
        else { return nil }
        return .mark(shown)
    }

    /// Adds or replaces one exception of an alarm. The rings move at once,
    /// offline too, and abera.tech hears of it as of any edit.
    @discardableResult
    func saveException(_ routine: Routine, _ exception: RoutineException) async -> Bool {
        var draft = routine.draft
        draft.exceptions = RoutineException.saving(exception, in: routine.exceptions)
        return await saveRoutine(id: routine.id, draft)
    }

    /// Saves an alarm's changes as a whole, as the change sheet leaves them:
    /// a new change, and what is left of any it replaced (Neb, 2026-12-25).
    @discardableResult
    func saveExceptions(_ routine: Routine, _ exceptions: [RoutineException]) async -> Bool {
        var draft = routine.draft
        draft.exceptions = exceptions
        return await saveRoutine(id: routine.id, draft)
    }

    /// Takes one exception off an alarm: the normal time comes back.
    func deleteException(_ routine: Routine, id: UUID) async {
        var draft = routine.draft
        draft.exceptions = routine.exceptions.filter { $0.id != id }
        _ = await saveRoutine(id: routine.id, draft)
    }

    /// Marks one ring of an alarm Done or Skipped. Its alarm goes at once, offline too.
    func mark(_ routine: Routine, cycle: RoutineCycle, _ status: RoutineOutcome.Status) async {
        holdOrder()
        let draft = OutcomeDraft(
            routineId: routine.id, cycle: cycle.stamp, status: status, at: AppClock.second(of: Date()))
        await tapStep(.outcome(draft)) { await self.dependencies.sync.setOutcome(draft) }
    }

    /// Moves one ring of an alarm, and its steps, later. The alarms move at once, offline too.
    func delay(_ routine: Routine, cycle: RoutineCycle, minutes: Int) async {
        let delay = RoutineDelay(routineId: routine.id, cycle: cycle.stamp, minutes: minutes, at: Date())
        // Delay is often tapped as the alarm rings, and the phone locked at
        // once. `runReturning` holds background time for every change, this
        // one included.
        await tapStep(.delay(delay)) { await self.dependencies.sync.setDelay(delay) }
    }

    /// Puts the ring back at its planned time.
    func undelay(_ routine: Routine, cycle: RoutineCycle) async {
        await tapStep(.clearDelay(routineId: routine.id, cycle: cycle.stamp)) {
            await self.dependencies.sync.clearDelay(routineId: routine.id, cycle: cycle.stamp)
        }
    }

    func unmark(_ routine: Routine, cycle: RoutineCycle) async {
        holdOrder()
        await tapStep(.clearOutcome(routineId: routine.id, cycle: cycle.stamp)) {
            await self.dependencies.sync.clearOutcome(routineId: routine.id, cycle: cycle.stamp)
        }
    }

    // MARK: The list's order and open steps

    static let stepsOpenKey = "steps-open-choices"

    /// His own open or closed choice for the steps of a ring, by the ring's
    /// key. Kept on the phone across launches.
    private(set) var stepsOpenChoices: [String: Bool] = AppModel.loadStepsOpenChoices()

    private static func loadStepsOpenChoices() -> [String: Bool] {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-reset-steps-open") {
                UserDefaults.standard.removeObject(forKey: stepsOpenKey)
            }
        #endif
        return UserDefaults.standard.dictionary(forKey: stepsOpenKey) as? [String: Bool] ?? [:]
    }

    /// The alarms in the order they next ring. Switched-off ones last.
    func orderedRoutines(at now: Date) -> [Routine] {
        let ordered = AlarmList.ordered(routines, in: state ?? AlertsState(), now: now, calendar: .current)
        guard let held = heldOrder else { return ordered }
        return HeldOrder.apply(ordered, held: held)
    }

    /// The list's order when Done, Skip, Undo, or a switch was tapped, kept until the
    /// next sync. Done moved the alarm below the ones that ring before its
    /// next ring, out of view with its Undo (build 335, 2026-12-15).
    private(set) var heldOrder: [UUID]?

    private func holdOrder() {
        if heldOrder == nil { heldOrder = orderedRoutines(at: Date()).map(\.id) }
    }

    /// Whether an alarm shows its steps: his choice for this ring, else open
    /// when the ring is today.
    func stepsOpen(_ routine: Routine, at now: Date) -> Bool {
        AlarmList.isOpen(
            routine, cycle: shownCycle(routine, at: now), now: now, calendar: .current, choices: stepsOpenChoices)
    }

    /// Opens or closes an alarm's steps for the ring they list, in one tap.
    func toggleSteps(_ routine: Routine, at now: Date) {
        guard let cycle = shownCycle(routine, at: now) else { return }
        toggleSteps(routine, cycle: cycle, at: now)
    }

    /// Whether one ring's steps are open: his choice for that ring, else
    /// open when the ring is today or has rung. The Agenda and the Alarms
    /// tab read the same choice, so a ring opened on one is open on both.
    /// A ring with a flagged step opens by default (`AlarmList.isOpen`).
    func stepsOpen(_ routine: Routine, cycle: RoutineCycle, at now: Date, flagged: Bool = false) -> Bool {
        AlarmList.isOpen(
            routine, cycle: cycle, now: now, calendar: .current, choices: stepsOpenChoices, flagged: flagged,
            skipped: state.flatMap { cycle.outcome(in: $0) }?.status == .skipped)
    }

    /// Opens or closes one ring's steps. A choice holds until its day has passed.
    func toggleSteps(_ routine: Routine, cycle: RoutineCycle, at now: Date, flagged: Bool = false) {
        var choices = stepsOpenChoices
        choices[cycle.key] = !stepsOpen(routine, cycle: cycle, at: now, flagged: flagged)
        let yesterday = CivilDate(now, in: .current).adding(days: -1) ?? CivilDate(now, in: .current)
        stepsOpenChoices = AlarmList.pruned(choices, from: yesterday)
        UserDefaults.standard.set(stepsOpenChoices, forKey: Self.stepsOpenKey)
    }

    /// The rings that show Done, Skip, and Delay as buttons: the ring under
    /// way and the next ring. Every other ring offers them in its menu.
    ///
    /// Every row asks, so the answer is kept for the minute. Worked out in
    /// each row, it took as long as planning the 8 days (MacBook,
    /// 2026-12-29).
    func currentRings(at now: Date) -> Set<String> {
        let inputs = RingInputs(routines: routines, state: state ?? AlertsState(), minute: AppClock.minute(of: now))
        if let ringsKept, ringsKept.inputs == inputs { return ringsKept.keys }
        let keys = AlarmList.current(inputs.routines, in: inputs.state, now: now, calendar: .current)
        ringsKept = (inputs, keys)
        return keys
    }

    private struct RingInputs: Equatable {
        var routines: [Routine]
        var state: AlertsState
        var minute: Date
    }

    @ObservationIgnored private var ringsKept: (inputs: RingInputs, keys: Set<String>)?

    /// The last two weeks from abera.tech, or why they could not be read.
    func history() async -> Result<RoutineHistory, APIError> {
        await dependencies.sync.history()
    }

    func photo(_ id: UUID) async -> Data? {
        try? await dependencies.sync.photo(completionId: id).get()
    }

    // MARK: Countdowns

    /// The dates counted down to, as abera.tech holds them.
    var countdowns: [Countdown] { state?.countdowns ?? [] }

    /// Adds a countdown, or replaces the one with this id. The list changes
    /// on the tap. Countdowns need a connection: nothing is kept on the
    /// phone to send later, so one that does not reach abera.tech comes
    /// off the list again.
    func saveCountdown(id: UUID?, _ draft: CountdownDraft) async {
        let newId = UUID()
        await changeCountdown(draft.sentLabel, { ShownEdit.savedCountdown($0, id: id, draft, newId: newId) }) {
            client throws(APIError) in
            if let id {
                try await client.updateCountdown(id: id, draft)
            } else {
                try await client.createCountdown(draft)
            }
        }
        if let reason = errors[.countdown]?.text {
            refusedCountdown = RefusedCountdown(countdownId: id, draft: draft, reason: reason)
        }
    }

    /// A countdown save abera.tech refused, with what was typed, for the
    /// editor to open again. Build 335 closed the editor, refused the save,
    /// and the typed countdown was gone (2026-12-15).
    struct RefusedCountdown: Identifiable, Equatable {
        let id = UUID()
        var countdownId: UUID?
        var draft: CountdownDraft
        var reason: String
    }
    private(set) var refusedCountdown: RefusedCountdown?

    func takeRefusedCountdown() { refusedCountdown = nil }

    /// The countdown goes from the list on the tap. Views call
    /// `delete(.countdown(_:))`, which offers Undo.
    private func deleteCountdown(_ countdown: Countdown) async {
        let id = countdown.id
        await changeCountdown("The delete of \(countdown.label)", { ShownEdit.deletedCountdown($0, id: id) }) {
            client throws(APIError) in try await client.deleteCountdown(id: id)
        }
    }

    private func changeCountdown(
        _ what: String, _ shown: @escaping (AlertsState) -> AlertsState,
        _ action: @escaping @Sendable (AlertsClient) async throws(APIError) -> AlertsState
    ) async {
        errors.clear(.countdown, sync: report?.error)
        let result = await tap(shown) { await self.dependencies.sync.perform(action) }
        switch result.error {
        case nil:
            break
        case .offline?:
            errors.fail(
                .countdown,
                "\(what) was not saved. No connection to abera.tech. Countdown changes need one. Try again when online.",
                cause: .offline)
        case .notFound?:
            errors.fail(.countdown, "abera.tech no longer has that countdown. Pull to refresh.", cause: .notFound)
            await sync()
        case let error?:
            errors.fail(.countdown, "\(what) was not saved. \(Self.describe(error))", cause: error)
        }
    }

    /// The banner and the muted rows show on the tap.
    func mute(_ length: AlertsClient.MuteLength) async {
        let until = ShownEdit.muteEnd(length, now: Date(), calendar: .current)
        await edit("The mute", { ShownEdit.muted($0, until: until) }) { client throws(APIError) in
            try await client.mute(length)
        }
    }

    func unmute() async {
        await edit("The unmute", { ShownEdit.muted($0, until: nil) }) { client throws(APIError) in
            try await client.unmute()
        }
    }

    // MARK: Background refresh

    /// Asks iOS to wake the app in about 15 minutes. iOS decides when, from
    /// how the phone is used, and may wait hours.
    nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    nonisolated static func backgroundRefresh() async {
        scheduleRefresh()
        let report = await Dependencies.shared.sync.sync()
        // The trips too, so the get-ready and leave alarms follow traffic
        // while the app is closed.
        if let state = report.state {
            let travel = await MainActor.run { TravelModel(estimator: Dependencies.shared.travel) }
            let settings = state.phone
            var trips: [String: TimeInterval] = [:]
            for event in tripsNeeded(state, now: Date()) {
                await travel.refresh(event, settings: settings)
                if let trip = await travel.estimates[event.key] { trips[event.key] = trip.seconds }
            }
            _ = await Dependencies.shared.sync.setTrips(trips)
        }
        await WidgetFeed.publish()
    }

    // MARK: Private

    /// Taps on the screen that the sync has not answered yet. Each is laid
    /// over every state shown, so a sync that read abera.tech before the tap
    /// cannot take it off the screen. On 2026-12-13 Neb saw a lag between a
    /// tap and the screen: Done, Skip, a check-off and a delay each showed
    /// only after a sync with abera.tech, two requests or more.
    private var taps: [(id: UUID, shown: (AlertsState) -> AlertsState)] = []
    /// The last state the sync gave, before the taps are laid over it.
    private var synced: AlertsState?

    private func show(_ incoming: AlertsState) {
        let incoming = incoming.onScreen
        synced = incoming
        state = taps.reduce(incoming) { state, tap in tap.shown(state) }
    }

    /// Shows the tap at once, then runs the sync. When the sync returns the
    /// tap comes off, and the screen shows what abera.tech holds: the change
    /// itself, or the state before it when abera.tech refused it or could
    /// not be reached.
    @discardableResult
    private func tap(_ shown: @escaping (AlertsState) -> AlertsState, _ work: @escaping () async -> SyncReport)
        async -> SyncReport
    {
        let id = UUID()
        taps.append((id, shown))
        if let state { self.state = shown(state) }
        let result = await runReturning(work)
        taps.removeAll { $0.id == id }
        if let synced { show(synced) }
        return result
    }

    /// An edit only abera.tech can make: on the screen at once, then sent.
    /// No control waits on it. A failure takes it back off and says so in
    /// one line. On 2026-12-14 Neb saw event edits wait on abera.tech
    /// before the editor closed.
    private func edit(
        _ what: String, _ shown: @escaping (AlertsState) -> AlertsState,
        _ action: @escaping @Sendable (AlertsClient) async throws(APIError) -> AlertsState
    ) async {
        errors.clear(.event, sync: report?.error)
        let result = await tap(shown) { await self.dependencies.sync.perform(action) }
        if let error = result.error {
            errors.fail(.event, "\(what) was not saved. \(Self.describe(error))", cause: error)
        }
    }

    private func run(_ work: @escaping () async -> SyncReport) async {
        _ = await runReturning(work)
    }

    /// The report of this run. `report` may already hold a later one.
    private func runReturning(_ work: @escaping () async -> SyncReport) async -> SyncReport {
        // A change is often tapped as an alarm rings, and the phone locked
        // at once. iOS gives the app time to set it in AlarmKit first.
        // Without it, Delay then Home lost the moved ring in 3 of 3
        // simulator runs on 2026-12-19. Every change runs here.
        let time = BackgroundTime.begin("Save a change")
        defer { time.finish() }
        busy = true
        let result = await work()
        report = result
        if result.error == nil { errors.showSyncErrorsAgain() }
        if let state = result.state { show(state) }
        if result.error == .unpaired, await dependencies.sync.pairing() == nil { paired = false }
        let waiting = await dependencies.sync.routineChanges().map(\.id)
        waitingRoutineChanges = waiting.count
        waitingCompletions = await dependencies.sync.completionChanges().count
        let before = sending.status
        updateSending { $0.settle(waiting: Set(waiting)) }
        for (id, status) in sending.status where status == .saved && before[id] != .saved { clearSavedSoon(id) }
        await checkReadiness()
        await WidgetFeed.publish(dependencies)
        busy = false
        return result
    }

    /// A saved mark shows for 2 s.
    private func clearSavedSoon(_ id: UUID) {
        guard sending.status[id] == .saved else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            updateSending { $0.clearSaved(id) }
        }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case PairingError.notAPairingLink:
            "That is not a pairing link. Copy the whole link from abera.tech/alerts."
        case PairingError.badToken:
            "The link has no valid token. Press Pair a phone on abera.tech/alerts again."
        case PairingError.serverNotAllowed:
            "The link points somewhere other than abera.tech."
        case APIError.unpaired:
            "abera.tech refused the token. It may have been revoked. Pair again."
        case APIError.offline:
            "No connection to abera.tech."
        case APIError.rateLimited:
            "Too many requests. Wait a minute."
        case APIError.refused(let reason):
            reason
        case APIError.status(let code):
            "abera.tech answered \(code)."
        default:
            "abera.tech sent something this app cannot read."
        }
    }
}
