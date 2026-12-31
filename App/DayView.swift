import AlarmCore
import SwiftUI
import UIKit

/// The first tab, Agenda: every alarm ring, step, event reminder, time to
/// leave, and event, today and the next 7 days, in the order they go off,
/// in one list. Neb asked for one view as the default on 2026-12-15, and on
/// 2026-12-17 said the paged Day tab did not read as that view: he wants to
/// see that he wakes in time for the routine, the reminder to leave, and the
/// event, in sequence. Changes to an alarm are made on the alarm, in the
/// Alarms tab. A row opens the alarm or the event.
struct DayView: View {
    @Bindable var model: AppModel
    var onScreen = true
    /// The one sheet open, if any. One sheet modifier holds them all: the
    /// leaving settings, opened by a row inside the list, did not open while
    /// five sheet modifiers sat on the list (simulator, 2026-12-16).
    @State private var sheet: DaySheet?

    enum DaySheet: Identifiable {
        case edit(Routine)
        case delay(RoutinesView.Delaying)
        case step(RoutinesView.StepOpened)
        case travel
        case event(EditRequest)
        case change(RoutinesView.Changing)
        case place(RoutinesView.Placing)

        var id: String {
            switch self {
            case .edit(let routine): "edit-" + routine.id.uuidString
            case .delay(let delaying): "delay-" + delaying.id
            case .step(let opened): "step-" + opened.id
            case .travel: "travel"
            case .event(let request): "event-" + request.id
            case .change(let changing): "change-" + changing.id
            case .place(let placing): "place-" + placing.id
            }
        }
    }

    /// Today and the seven days after it.
    static let shownDays = 8

    /// The minute the list is drawn for. A step's own line counts the seconds.
    ///
    /// A `TimelineView` around the list did this until 2026-12-29. Each
    /// second a step's `TimelineView` inside it drew the whole list again,
    /// and the Agenda froze for about 0.75 s at a time (simulator).
    @State private var now = AppClock.minute
    /// True once the list has opened at the next thing to go off.
    @State private var placed = false

    private var today: CivilDate { CivilDate(now, in: .current) }

    var body: some View {
        NavigationStack {
            let plans = model.agenda(from: today, days: Self.shownDays, now: now)
            ScrollViewReader { reader in
                List {
                    ReadinessSection(model: model)
                    StatusSection(model: model)
                    ForEach(plans, id: \.day) { plan in
                        Section {
                            if plan.items.isEmpty {
                                Text("Nothing goes off.")
                                    .foregroundStyle(.secondary)
                                    .accessibilityIdentifier("day-empty-\(plan.day.iso)")
                            }
                            // One list row per item, in one stack, so the List
                            // knows the count without building the row and
                            // builds only the rows on screen. A row that could
                            // be none, one, or two made it build all of them:
                            // 8 days of a ring every minute, about 11,500 rows,
                            // held the app at full CPU for 30 s at launch
                            // (simulator, 2026-12-21).
                            let steps = plan.stepConflictsByRing()
                            ForEach(plan.items.filter(\.drawnOnItsOwn)) { item in
                                VStack(alignment: .leading, spacing: 12) {
                                    row(item, plan: plan, steps: steps, now: now)
                                }
                                // Drawn at the height it was measured. At the largest
                                // text an alarm with a clash was measured at 2,400
                                // points and drawn shorter: a sentence lost a line,
                                // and 102 points above the time were empty
                                // (simulator, 2026-12-31).
                                .fixedSize(horizontal: false, vertical: true)
                                .id(item.id)
                            }
                        } header: {
                            Text(DayStrip.heading(plan.day, today: today))
                                .accessibilityIdentifier("agenda-day-\(plan.day.iso)")
                        }
                    }
                    Section {
                    } footer: {
                        if let horizon = model.state?.horizon,
                            DayTimeline.bounds(of: plans.last?.day ?? today, calendar: .current).end > horizon
                        {
                            Text(
                                "Events after \(horizon.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())) are not loaded yet. Look-ahead on abera.tech/alerts sets how far abera.tech reads the calendar."
                            )
                            .accessibilityIdentifier("events-horizon")
                        }
                    }
                }
                // Opens at the next thing to go off, on whichever day it
                // falls. Looking at today alone, an evening with nothing
                // left opened at the top of today's past rows, and six
                // Agenda tests failed on main after 21:10 UTC
                // (CI, 2026-12-22). Once: on every return to the tab it took
                // the list from where Neb had scrolled it (iPhone,
                // 2026-12-29).
                .onAppear {
                    guard model.state != nil, !placed else { return }
                    placed = true
                    // The minute it opens. `now` can still hold the minute
                    // the app started, on another tab.
                    let opened = AppClock.minute
                    now = opened
                    let days = model.agenda(
                        from: CivilDate(opened, in: .current), days: Self.shownDays, now: opened)
                    let next = days.lazy.flatMap { $0.items.filter(\.drawnOnItsOwn) }.first { $0.at >= opened }
                    if let next { reader.scrollTo(next.id, anchor: .top) }
                }
                // A new list once the alarms are in. A scroll in the update
                // that added the days to the empty list named a section
                // UIKit did not hold yet, and the app crashed at launch
                // (nightly run, 2026-12-30).
                .id(model.state != nil)
            }
            .task {
                while !Task.isCancelled {
                    now = AppClock.minute
                    try? await Task.sleep(for: .seconds(now.addingTimeInterval(60).timeIntervalSince(AppClock.now)))
                }
            }
            // A new home address or travel mode asks Maps again.
            .task(
                id:
                    "\(plans.flatMap(\.places).map(\.key).joined(separator: ","))|\(model.phone.homeAddress ?? "")|\(model.phone.travelMode)"
            ) {
                for place in plans.flatMap(\.places) { await model.travel.refresh(place, settings: model.phone) }
                await model.updateLeaveTimes()
            }
            // Small. On the way back to the tab, iOS opened a folded large
            // title again and moved every row down (iPhone, 2026-12-31).
            .navigationTitle("Agenda")
            .navigationBarTitleDisplayMode(.inline)
            .messageBar(model)
            .barBackdrops()
            .refreshable { await model.sync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sheet = .travel
                    } label: {
                        Label("Leaving settings", systemImage: "car")
                    }
                    .accessibilityIdentifier("travel-settings")
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .edit(let routine):
                    RoutineEditor(model: model, routine: routine)
                case .delay(let delaying):
                    if let routine = model.routines.first(where: { $0.id == delaying.routineID }) {
                        DelaySheet(model: model, routine: routine, cycle: delaying.cycle)
                    }
                case .step(let opened):
                    CompletionSheet(model: model, routine: opened.routine, cycle: opened.cycle, ring: opened.ring)
                case .travel:
                    TravelSettingsView(model: model)
                case .event(let request):
                    EventEditor(model: model, alert: request.alert, asksLead: request.asksLead)
                case .place(let placing):
                    StepPlaceSheet(model: model, step: placing.step, source: placing.source, kind: placing.kind)
                case .change(let changing):
                    let routine = model.routines.first { $0.id == changing.routine.id } ?? changing.routine
                    ExceptionSheet(
                        editing: changing.editing, schedule: routine.schedule, routineDays: routine.days,
                        steps: routine.steps.map { .init(id: $0.id, label: $0.label, offsetMinutes: $0.offsetMinutes) },
                        others: routine.exceptions,
                        save: { changes in Task { await model.saveExceptions(routine, changes) } },
                        delete: { id in Task { await model.deleteException(routine, id: id) } })
                }
            }
        }
    }

    @ViewBuilder
    private func row(
        _ item: DayItem, plan: DayPlan, steps: [String: [String: [DayConflict]]], now: Date
    ) -> some View {
        switch item.kind {
        case .ring(let routine, let cycle, let normal):
            AlarmRow(
                model: model, routine: routine, cycle: cycle, place: .agenda,
                actions: AlarmRowActions(
                    edit: { sheet = .edit(routine) },
                    delay: { cycle in sheet = .delay(RoutinesView.Delaying(routineID: routine.id, cycle: cycle)) },
                    change: { step in sheet = .change(RoutinesView.Changing.new(routine, step: step)) },
                    openStep: { cycle, ring in
                        sheet = .step(RoutinesView.StepOpened(routine: routine, cycle: cycle, ring: ring))
                    },
                    separate: { _ in sheet = .edit(routine) },
                    place: { step, kind in sheet = .place(RoutinesView.Placing(step: step, source: routine, kind: kind))
                    }),
                normal: normal, conflicts: item.conflicts, stepConflicts: steps[cycle.key] ?? [:],
                conflictID: item.id, sounds: item.sounds, ticking: onScreen)
        case .step, .resting:
            // Drawn under their ring, which opens and closes them.
            EmptyView()
        case .off(let routine, let exception, let day):
            AgendaLine(
                at: nil, timeText: "All day", symbol: "alarm.waves.left.and.right", tint: .secondary,
                title: "\(routine.label) is off", detail: exception.lastsText, dimmed: true
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-off-\(routine.label)-\(day.iso)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { sheet = .edit(routine) }
            .contentShape(Rectangle())
            .onTapGesture { sheet = .edit(routine) }
        case .notification(let event, let note):
            NotificationRow(model: model, event: event, note: note) {
                sheet = .event(EditRequest(alert: event, asksLead: false))
            }
        case .event(let event, let allDay):
            // The trip to the day's first event with a place, when Maps cannot work it out, sits above that event.
            if plan.firstPlace?.key == event.key, model.travel.estimates[event.key] == nil,
                let problem = model.travel.problems[event.key]
            {
                TravelProblemRow(problem: problem, event: event) { sheet = .travel }
            }
            VStack(alignment: .leading, spacing: 6) {
                AgendaEventRow(model: model, event: event, allDay: allDay) { sheet = .event($0) }
                ForEach(item.conflicts, id: \.self) { conflict in
                    if case .ringsInside(let count) = conflict {
                        Label(
                            count == 1 ? "1 alarm rings during it" : "\(count) alarms ring during it",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .padding(.leading, 108)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("conflict-event-\(event.key)")
                    }
                }
            }
        case .leaveBy(let leave):
            VStack(alignment: .leading, spacing: 8) {
                AgendaLine(
                    at: leave.at, symbol: "figure.walk.departure", tint: .blue, title: "Leave for \(leave.event.title)",
                    detail: leaveDetail(leave), struck: leave.note?.skipped ?? false,
                    dimmed: !item.sounds
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("leave-by")
                .contentShape(Rectangle())
                .onTapGesture { sheet = .event(EditRequest(alert: leave.event, asksLead: false)) }
                if let note = leave.note {
                    if note.pending {
                        GoOffButtons(
                            id: "note-\(note.key)",
                            done: { Task { await model.done(note, of: leave.event) } },
                            delay: { minutes in Task { await model.delay(note, of: leave.event, minutes: minutes) } },
                            skip: { Task { await model.skip(note, of: leave.event) } })
                    } else {
                        GoOffMark(
                            id: "note-\(note.key)", text: note.skipped ? "Skipped" : "Done", done: !note.skipped,
                            undo: note.skipped ? { Task { await model.unskip(note, of: leave.event) } } : nil)
                    }
                }
            }
        }
    }
}

extension DayItem {
    /// A step and a resting step are drawn under their ring, not as rows of their own.
    var drawnOnItsOwn: Bool {
        switch kind {
        case .step, .resting: false
        default: true
        }
    }
}

extension DayPlan {
    /// What clashes with each step, by its ring's key, then the step ring's
    /// key. Made once for the day: made for each ring, it read the whole day
    /// once a row, and 1,440 rings a day took seconds (simulator, 2026-12-21).
    func stepConflictsByRing() -> [String: [String: [DayConflict]]] {
        var found: [String: [String: [DayConflict]]] = [:]
        for item in items {
            if case .step(_, let ringCycle, let ring) = item.kind, !item.conflicts.isEmpty {
                found[ringCycle.key, default: [:]][ring.key] = item.conflicts
            }
        }
        return found
    }
}

extension DayView {
    /// "25 min drive from here, 15 min early for 10:00". With no trip yet:
    /// "Trip not known yet: 15 min before 10:00".
    func leaveDetail(_ leave: LeaveBy) -> String {
        let early = model.phone.arrivalBufferMinutes
        let starts = DayText.time(leave.event.startsAt)
        var text: String
        if let trip = leave.travel {
            text =
                "\(trip.text) \(DayText.mode(model.phone.travelMode)) from \(trip.origin == .here ? "here" : "home"), \(early) min early for \(starts)"
        } else {
            text = "Trip not known yet: \(early) min early for \(starts)"
        }
        if leave.note == nil { text += ". Silent: turn on Time to Leave in the event to ring it" }
        return text
    }
}

/// One reminder of an event, at the time it rings, with Done, Delay, and
/// Skip as an alarm's ring has. Neb asked on 2026-12-17 for several
/// reminders on an event, each with the usual Delay.
struct NotificationRow: View {
    @Bindable var model: AppModel
    let event: PlannedAlert
    let note: EventNotification
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AgendaLine(
                at: note.ringsAt,
                symbol: note.kind == .getReady ? "tshirt" : event.isAlarm ? "alarm" : "bell.fill",
                tint: note.kind == .getReady ? .blue : .orange,
                title: note.kind == .getReady ? "Get ready for \(event.title)" : event.title,
                detail: detail, struck: note.skipped, dimmed: !note.pending
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-note-\(note.key)")
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            if note.pending {
                GoOffButtons(
                    id: "note-\(note.key)",
                    done: { Task { await model.done(note, of: event) } },
                    delay: { minutes in Task { await model.delay(note, of: event, minutes: minutes) } },
                    skip: { Task { await model.skip(note, of: event) } })
            } else if note.skipped {
                GoOffMark(
                    id: "note-\(note.key)", text: "Skipped", done: false,
                    undo: { Task { await model.unskip(note, of: event) } })
            } else {
                GoOffMark(id: "note-\(note.key)", text: "Done", done: true)
            }
        }
    }

    /// "Reminder 1 h before, starts 10:00", and where a Delay moved it from.
    private var detail: String {
        var text =
            note.kind == .getReady
            ? "Get ready to leave, starts \(DayText.time(event.startsAt))"
            : "Reminder \(note.text.lowercased()), starts \(DayText.time(event.startsAt))"
        if let delayed = note.delayedTo, note.pending, delayed != note.alertAt {
            text += ". Delayed from \(DayText.time(note.alertAt))"
        }
        return text
    }
}

/// The eight days the Day tab lists, as chips.
struct DayStrip: View {
    let days: [CivilDate]
    @Binding var selected: CivilDate

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(days, id: \.self) { day in
                        let on = day == selected
                        Button {
                            selected = day
                        } label: {
                            Text(Self.chip(day, today: days.first ?? day))
                                .font(.subheadline.weight(on ? .semibold : .regular))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(on ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(on ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("day-chip-\(day.iso)")
                        .id(day)
                    }
                }
            }
            .onChange(of: selected) { _, day in withAnimation { reader.scrollTo(day, anchor: .center) } }
        }
    }

    /// "Today", "Tomorrow", then "Fri 18".
    static func chip(_ day: CivilDate, today: CivilDate) -> String {
        if day == today { return "Today" }
        if day == today.adding(days: 1) { return "Tomorrow" }
        return "\(day.weekdayName) \(day.day)"
    }

    /// "Today, Wed 16 Dec".
    static func heading(_ day: CivilDate, today: CivilDate) -> String {
        let text = RoutineException.dayText(day)
        if day == today { return "Today, \(text)" }
        if day == today.adding(days: 1) { return "Tomorrow, \(text)" }
        return text
    }
}

enum DayText {
    /// The phone's own short time: "5:30 AM", or "05:30" on a 24-hour phone.
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func mode(_ mode: String) -> String {
        switch mode {
        case "walking": "walk"
        case "transit": "by transit"
        default: "drive"
        }
    }
}

/// An event on the Agenda, at its start: its type and a tap to open it.
struct AgendaEventRow: View {
    @Bindable var model: AppModel
    let event: PlannedAlert
    let allDay: Bool
    /// Opens the editor, with the cursor in the first reminder after Ring
    /// until stopped.
    let open: (EditRequest) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the accessibility sizes the line takes the row's width and
        // its two buttons go under it, as on an alarm's row.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            AgendaLine(
                at: allDay ? nil : event.startsAt, timeText: "All day", symbol: "calendar", tint: .purple,
                title: event.title, detail: detail, struck: event.skipped, dimmed: event.skipped
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-event-\(event.key)")
            // VoiceOver's double tap opens the editor through this action,
            // not through a touch on the row's center (simulator pass of
            // 2026-12-19).
            .accessibilityAddTraits(event.isPending ? [] : .isButton)
            .accessibilityAction { openEditor() }
            .contentShape(Rectangle())
            .onTapGesture { openEditor() }
            if !event.isPending {
                HStack(alignment: .firstTextBaseline) {
                    // An all-day event has no trip and no reminders to set by it.
                    if !allDay { ModeButton(model: model, event: event) }
                    // Ring until stopped opens the editor with the cursor in the
                    // first reminder: one tap, then the number.
                    TypeMenu(model: model, alert: event, idPrefix: "day-event-type") {
                        // A sheet asked for while the menu is still closing is
                        // dropped, so it opens once the menu has gone.
                        let request = EditRequest(alert: event, asksLead: true)
                        Task {
                            try? await Task.sleep(for: .milliseconds(400))
                            open(request)
                        }
                    }
                }
            }
        }
    }

    private func openEditor() {
        if !event.isPending { open(EditRequest(alert: event, asksLead: false)) }
    }

    /// "Event until 11:00, 1 Main St, 2 reminders".
    private var detail: String {
        var parts: [String] = []
        if !allDay, let end = event.endsAt {
            parts.append("Event until \(DayText.time(end))")
        } else {
            parts.append("Event")
        }
        if let location = event.location, !location.isEmpty { parts.append(location) }
        let count = event.allNotifications.count
        parts.append(count == 0 ? "no reminder" : count == 1 ? "1 reminder" : "\(count) reminders")
        if event.type != AlertType.none, event.leaveBy {
            parts.append(event.effectiveMode == .inPerson ? "get ready and leave" : "time to leave")
        }
        return parts.joined(separator: ", ")
    }
}

/// What clashes with a ring or a step, and the fixes, each one tap.
struct ConflictBox: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    /// The ring or step that clashes.
    let at: Date
    let conflict: DayConflict
    let id: String
    let change: (Int?, Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch conflict {
            case .ringsDuring(let event):
                Label(
                    "Rings during \(event.title), \(DayText.time(event.startsAt)) to \(DayText.time(event.endsAt ?? event.startsAt))",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("conflict-\(id)")
                let minutes = DayTimeline.delayToClear(
                    [cycle.at] + cycle.steps.map(\.at), meeting: event, delayedAlready: cycle.delay(in: routine) ?? 0)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        delayButton(minutes, event); skipButton()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        delayButton(minutes, event); skipButton()
                    }
                    // At the largest size one line was wider than the screen.
                    // The row slid left, and iOS gave it twice its height
                    // (simulator, 2026-12-31).
                    VStack(alignment: .leading, spacing: 6) {
                        delayButton(minutes, event, wraps: true); skipButton(wraps: true)
                    }
                }
            case .lateForLeave(let leaveBy, let overrun):
                Label(
                    "Ends \(overrun) min too late to leave at \(DayText.time(leaveBy)) with \(model.phone.leaveBufferMinutes) min to spare",
                    systemImage: "clock.badge.exclamationmark"
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("conflict-\(id)")
                let earlier = DayTimeline.earlier(routine, cycle, by: overrun, calendar: .current)
                Button {
                    Task { await model.saveException(routine, earlier) }
                } label: {
                    // Wraps at a large text size: under a step's indent it
                    // ran past the screen's edge at Accessibility L (2026-12-21).
                    Text("Ring at \(RoutineText.time(hour: earlier.hour ?? 0, minute: earlier.minute ?? 0)) This Day")
                        .fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("fix-earlier-\(id)")
            case .ringsInside:
                EmptyView()
            }
        }
        .font(.subheadline)
        .foregroundStyle(.orange)
        // Inside the row's width at every text size: at Accessibility L the
        // fix sat 0.7 pt past the screen's left edge (2026-12-21).
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func delayButton(_ minutes: Int, _ event: PlannedAlert, wraps: Bool = false) -> some View {
        Button {
            Task { await model.delay(routine, cycle: cycle, minutes: minutes) }
        } label: {
            fixText("Delay Past \(DayText.time(event.endsAt ?? event.startsAt))", wraps: wraps)
        }
        .buttonStyle(.bordered)
        .tint(.blue)
        .accessibilityIdentifier("fix-delay-\(id)")
    }

    private func skipButton(wraps: Bool = false) -> some View {
        Button {
            Task { await model.mark(routine, cycle: cycle, .skipped) }
        } label: {
            fixText("Skip This Ring", wraps: wraps)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .accessibilityIdentifier("fix-skip-\(id)")
    }

    private func fixText(_ text: String, wraps: Bool) -> some View {
        Text(text).fontWeight(.semibold).lineLimit(wraps ? nil : 1).fixedSize(horizontal: !wraps, vertical: true)
    }
}

/// Why the time to leave is missing, with the fix.
struct TravelProblemRow: View {
    let problem: TravelProblem
    let event: PlannedAlert
    let settings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("No time to leave for \(event.title)", systemImage: "location.slash")
                .font(.headline)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("travel-problem")
            Text(problem.text).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                if problem == .noOrigin {
                    Button("Allow Location") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("allow-location")
                }
                Button("Set Home Address") { settings() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("set-home-address")
            }
        }
    }
}

/// The buffer before leaving, the travel mode, and the home address. Saved
/// on abera.tech beside the sound and snooze.
struct TravelSettingsView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var buffer: TimeSpan
    @State private var arrival: TimeSpan
    @State private var ready: TimeSpan
    @State private var mode: String
    @State private var home: String

    init(model: AppModel) {
        self.model = model
        _buffer = State(initialValue: TimeSpan(model.phone.leaveBufferMinutes, .minutes))
        _arrival = State(initialValue: TimeSpan(model.phone.arrivalBufferMinutes, .minutes))
        _ready = State(initialValue: TimeSpan(model.phone.getReadyMinutes, .minutes))
        _mode = State(initialValue: model.phone.travelMode)
        _home = State(initialValue: model.phone.homeAddress ?? "")
    }

    private var problem: String? {
        if buffer.minutes > PhoneSettings.maxLeaveBufferMinutes || buffer.minutes < 0 {
            return "Before leaving is at most \(PhoneSettings.maxLeaveBufferMinutes / 60) hours."
        }
        if arrival.minutes > PhoneSettings.maxArrivalBufferMinutes {
            return "Arrive early by at most \(PhoneSettings.maxArrivalBufferMinutes / 60) hours."
        }
        if ready.minutes > PhoneSettings.maxGetReadyMinutes {
            return "Get ready at most \(PhoneSettings.maxGetReadyMinutes / 60) hours before leaving."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SpanField(title: "Arrive early by", span: $arrival, id: "arrival-buffer")
                    SpanField(title: "Get ready before leaving", span: $ready, id: "get-ready")
                } header: {
                    Text("Events in person")
                } footer: {
                    Text(
                        "An event in person rings Get ready this long before the time to leave, and leaves to arrive this early. A virtual event rings 10 and 2 minutes before."
                    )
                }
                Section {
                    SpanField(title: "Before leaving", span: $buffer, id: "leave-buffer")
                } header: {
                    Text("Done before leaving by")
                } footer: {
                    Text(
                        "The Day tab flags a morning routine whose last step ends later than this before the time to leave."
                    )
                }
                Section("Travel by") {
                    Picker("Travel by", selection: $mode) {
                        ForEach(PhoneSettings.travelModes, id: \.value) { choice in
                            Text(choice.label).tag(choice.value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("travel-mode")
                }
                Section {
                    TextField("Street, city", text: $home, axis: .vertical)
                        .textContentType(.fullStreetAddress)
                        .accessibilityIdentifier("home-address")
                } header: {
                    Text("Home address")
                } footer: {
                    Text(
                        "Used when the app may not read where the phone is. Maps works out the trip. The phone's location goes to Apple's Maps only."
                    )
                }
                if let problem {
                    Text(problem).foregroundStyle(.red)
                }
            }
            .navigationTitle("Leaving")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var settings = model.phone
                        settings.leaveBufferMinutes = buffer.minutes
                        settings.arrivalBufferMinutes = arrival.minutes
                        settings.getReadyMinutes = ready.minutes
                        settings.travelMode = mode
                        let trimmed = home.trimmingCharacters(in: .whitespacesAndNewlines)
                        settings.homeAddress = trimmed.isEmpty ? nil : trimmed
                        model.travel.forget()
                        Task { await model.savePhoneSettings(settings) }
                        dismiss()
                    }
                    .disabled(problem != nil)
                    .accessibilityIdentifier("save-travel")
                }
            }
        }
    }
}

/// One line of the Agenda: the time it goes off, what kind of thing it is,
/// its name, and one line of detail. Every ring, step, reminder, time to
/// leave, and event has this shape, so the list reads as one sequence. Neb
/// asked on 2026-12-17 to see things go off in the right order.
struct AgendaLine<Trailing: View>: View {
    /// The time in the left column, or nil for `timeText`.
    var at: Date?
    var timeText: String = ""
    let symbol: String
    var tint: Color = .accentColor
    let title: String
    var detail: String?
    var struck = false
    var dimmed = false
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // The time and the symbol on one line, the name under them
                // at the row's whole width. In columns at the largest size
                // the time read "01:3" over "9", the symbol sat on it, and
                // "Standup" broke into "Standu" and "p" (simulator, 2026-12-22).
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        time
                        symbolImage
                        Spacer(minLength: 4)
                        trailing()
                    }
                    names
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    time.frame(minWidth: 76, alignment: .leading)
                    symbolImage.frame(width: 22)
                    names
                    Spacer(minLength: 4)
                    trailing()
                }
            }
        }
        .opacity(dimmed ? 0.55 : 1)
    }

    private var time: some View {
        Text(at.map(DayText.time) ?? timeText)
            .font(.body.monospacedDigit().weight(.semibold))
            .lineLimit(1)
            .fixedSize()
    }

    private var symbolImage: some View {
        Image(systemName: symbol).foregroundStyle(tint)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).strikethrough(struck)
            if let detail, !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension AgendaLine where Trailing == EmptyView {
    init(
        at: Date?, timeText: String = "", symbol: String, tint: Color = .accentColor, title: String,
        detail: String? = nil, struck: Bool = false, dimmed: Bool = false
    ) {
        self.init(
            at: at, timeText: timeText, symbol: symbol, tint: tint, title: title, detail: detail, struck: struck,
            dimmed: dimmed, trailing: { EmptyView() })
    }
}

/// Done, Delay, and Skip: the same three buttons under an alarm's ring and
/// under an event's reminder. Neb asked on 2026-12-17 for alarms and events
/// to share one design.
struct GoOffButtons: View {
    let id: String
    let done: () -> Void
    let delay: (Int) -> Void
    /// "Other…" in the Delay menu, for any number of minutes. Nil hides it.
    var otherDelay: (() -> Void)?
    let skip: () -> Void

    static let delays = [5, 10, 15, 30, 60]

    var body: some View {
        // Beside the time column when it fits, under it at a large text
        // size, and one per line at the largest.
        ViewThatFits(in: .horizontal) {
            HStack { buttons }.padding(.leading, 108)
            HStack { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
        .buttonStyle(.bordered)
        .font(.subheadline.weight(.semibold))
    }

    @ViewBuilder private var buttons: some View {
        Button(action: done) { Text("Done").lineLimit(1).fixedSize() }
            .tint(.green)
            .accessibilityIdentifier("\(id)-done")
        Button(action: skip) { Text("Skip").lineLimit(1).fixedSize() }
            .tint(.orange)
            .accessibilityIdentifier("\(id)-skip")
        Menu {
            ForEach(Self.delays, id: \.self) { minutes in
                Button("\(minutes) min") { delay(minutes) }
            }
            if let otherDelay {
                Button("Other…", action: otherDelay)
            }
        } label: {
            Text("Delay").lineLimit(1).fixedSize()
        }
        .tint(.blue)
        .accessibilityIdentifier("\(id)-delay")
    }
}

/// What a Done or Skip left, with Undo: the same under a ring and a reminder.
struct GoOffMark: View {
    let id: String
    let text: String
    let done: Bool
    var undo: (() -> Void)?

    var body: some View {
        HStack {
            Label(text, systemImage: done ? "checkmark.circle.fill" : "forward.fill")
                .font(.subheadline)
                .foregroundStyle(done ? Color.green : Color.orange)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("\(id)-mark")
            Spacer()
            if let undo {
                Button("Undo", action: undo)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("\(id)-undo")
            }
        }
        .padding(.leading, 108)
    }
}

/// In person or virtual, shown on the event and switched with one tap. It
/// sets the event's default alarms. Neb asked on 2026-12-17 that the choice
/// show and never be guessed silently.
struct ModeButton: View {
    @Bindable var model: AppModel
    let event: PlannedAlert

    var body: some View {
        let mode = event.effectiveMode
        Button {
            Task { await model.setMode(event, mode == .inPerson ? .virtual : .inPerson) }
        } label: {
            Image(systemName: mode == .inPerson ? "figure.walk" : "video")
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(
            "\(mode.name)\(event.mode == nil ? ", found from the event" : ""). Switch to \(mode == .inPerson ? "virtual" : "in person")"
        )
        .accessibilityIdentifier("day-event-mode-\(event.key)")
    }
}
