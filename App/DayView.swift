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

        var id: String {
            switch self {
            case .edit(let routine): "edit-" + routine.id.uuidString
            case .delay(let delaying): "delay-" + delaying.id
            case .step(let opened): "step-" + opened.id
            case .travel: "travel"
            case .event(let request): "event-" + request.id
            }
        }
    }

    /// Today and the seven days after it.
    static let shownDays = 8

    private var today: CivilDate { CivilDate(Date(), in: .current) }
    private var days: [CivilDate] { (0..<Self.shownDays).compactMap { today.adding(days: $0) } }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let plans = days.map { model.dayPlan($0, now: context.date) }
                ScrollViewReader { reader in
                    List {
                        ReadinessSection(model: model)
                        EditErrorSection(model: model)
                        StatusSection(model: model)
                        ForEach(plans, id: \.day) { plan in
                            Section {
                                if plan.items.isEmpty {
                                    Text("Nothing goes off.")
                                        .foregroundStyle(.secondary)
                                        .accessibilityIdentifier("day-empty-\(plan.day.iso)")
                                }
                                ForEach(plan.items) { item in
                                    row(item, plan: plan, now: context.date)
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
                                DayTimeline.bounds(of: days.last ?? today, calendar: .current).end > horizon
                            {
                                Text(
                                    "Events after \(horizon.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())) are not loaded yet. Look-ahead on abera.tech/alerts sets how far abera.tech reads the calendar."
                                )
                                .accessibilityIdentifier("events-horizon")
                            }
                        }
                    }
                    // Opens at the next thing to go off.
                    .onAppear {
                        if let next = plans.first?.items.first(where: { $0.at >= context.date }) {
                            reader.scrollTo(next.id, anchor: .top)
                        }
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
            }
            .navigationTitle("Agenda")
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
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ item: DayItem, plan: DayPlan, now: Date) -> some View {
        switch item.kind {
        case .ring(let routine, let cycle, let normal):
            DayRingRow(
                model: model, routine: routine, cycle: cycle, normal: normal, item: item,
                edit: { sheet = .edit(routine) },
                change: { _, _ in sheet = .edit(routine) },
                delay: { sheet = .delay(RoutinesView.Delaying(routineID: routine.id, cycle: cycle)) })
        case .step(let routine, let cycle, let ring):
            DayStepRow(
                model: model, routine: routine, cycle: cycle, ring: ring, item: item, ticking: onScreen,
                open: { sheet = .step(RoutinesView.StepOpened(routine: routine, cycle: cycle, ring: ring)) },
                change: { sheet = .edit(routine) })
        case .resting(let routine, let cycle, let step):
            Label("\(step.label) rests today. \(routine.label) rings it on other days.", systemImage: "moon.zzz")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.leading, 20)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("day-resting-\(step.label)-\(cycle.stamp)")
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
            NotificationRow(model: model, event: event, note: note, now: now) {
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
    let now: Date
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

/// A routine's own ring on the Agenda: its time, the alarm, and Done,
/// Delay, and Skip, and what clashes with one tap to fix it. A tap on the
/// line opens the alarm, where its changes are made.
struct DayRingRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    let normal: Date?
    let item: DayItem
    let edit: () -> Void
    let change: (Int?, Int?) -> Void
    let delay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AgendaLine(
                at: cycle.at, symbol: "alarm.fill", title: routine.label, detail: detail, struck: !item.sounds,
                dimmed: !item.sounds
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-ring-\(routine.label)-\(cycle.stamp)")
            .contentShape(Rectangle())
            .onTapGesture { edit() }
            if let normal {
                Text("Changed. Normally \(DayText.time(normal)).")
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .padding(.leading, 108)
                    .accessibilityIdentifier("day-exception-\(routine.label)-\(cycle.stamp)")
            }
            switch control {
            case .mark(let cycle):
                GoOffButtons(
                    id: "day-ring-\(routine.label)-\(cycle.stamp)",
                    done: { Task { await model.mark(routine, cycle: cycle, .done) } },
                    delay: { minutes in Task { await model.delay(routine, cycle: cycle, minutes: minutes) } },
                    otherDelay: delay,
                    skip: { Task { await model.mark(routine, cycle: cycle, .skipped) } })
            case .marked(let cycle, let outcome):
                GoOffMark(
                    id: "day-ring-\(routine.label)-\(cycle.stamp)",
                    text: outcome.status == .done ? "Done" : "Skipped", done: outcome.status == .done,
                    undo: { Task { await model.unmark(routine, cycle: cycle) } })
            case nil:
                EmptyView()
            }
            ForEach(item.conflicts, id: \.self) { conflict in
                ConflictBox(
                    model: model, routine: routine, cycle: cycle, at: cycle.at, conflict: conflict, id: item.id,
                    change: change)
            }
        }
    }

    /// "Rings every day", or the steps it holds.
    private var detail: String {
        let steps = cycle.steps.count
        return steps == 0 ? "Alarm" : "Alarm, then \(steps) step\(steps == 1 ? "" : "s")"
    }

    private var control: AppModel.RingControl? {
        guard routine.enabled, let state = model.state else { return nil }
        if let outcome = cycle.outcome(in: state) { return .marked(cycle, outcome) }
        return .mark(cycle)
    }
}

/// One step on the Agenda, checked off with the same circle as on the
/// Alarms tab, and what clashes with it. A change to the step shows under it.
struct DayStepRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    let ring: RoutineCycle.StepRing
    let item: DayItem
    var ticking = true
    let open: () -> Void
    let change: () -> Void

    var body: some View {
        let done = model.completion(routine, ring)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                AgendaLine(
                    at: ring.at, symbol: "arrow.turn.down.right", tint: .secondary, title: ring.step.label,
                    detail: detail, struck: done != nil, dimmed: done != nil
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("day-step-\(ring.step.label)-\(cycle.stamp)")
                .contentShape(Rectangle())
                .onTapGesture { open() }
                Button {
                    Task {
                        if done == nil {
                            await model.completeStep(routine, cycle: cycle, step: ring.step)
                        } else {
                            await model.undoStep(routine, cycle: cycle, step: ring.step)
                        }
                    }
                } label: {
                    Image(systemName: done == nil ? "circle" : "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(done == nil ? Color.secondary : Color.green)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(done == nil ? "Check off \(ring.step.label)" : "Undo \(ring.step.label)")
                .accessibilityIdentifier("day-check-\(ring.step.label)-\(cycle.stamp)")
            }
            ForEach(item.conflicts, id: \.self) { conflict in
                ConflictBox(
                    model: model, routine: routine, cycle: cycle, at: ring.at, conflict: conflict, id: item.id,
                    change: { _, _ in change() })
            }
        }
    }

    private var detail: String {
        var text = "Step of \(routine.label)"
        if let change = routine.stepChange(ring.step.id, forStamp: cycle.stamp) {
            text += ". Changed: \(change.behaviorText.lowercased()), \(change.lastsText.lowercased())"
        }
        return text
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

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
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
                        delayButton(minutes, event); skipButton
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        delayButton(minutes, event); skipButton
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
                    Text("Ring at \(RoutineText.time(hour: earlier.hour ?? 0, minute: earlier.minute ?? 0)) This Day")
                        .fontWeight(.semibold).lineLimit(1).fixedSize()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("fix-earlier-\(id)")
            case .ringsInside:
                EmptyView()
            }
        }
        .font(.subheadline)
        .foregroundStyle(.orange)
    }

    private func delayButton(_ minutes: Int, _ event: PlannedAlert) -> some View {
        Button {
            Task { await model.delay(routine, cycle: cycle, minutes: minutes) }
        } label: {
            Text("Delay Past \(DayText.time(event.endsAt ?? event.startsAt))").fontWeight(.semibold).lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.blue)
        .accessibilityIdentifier("fix-delay-\(id)")
    }

    private var skipButton: some View {
        Button {
            Task { await model.mark(routine, cycle: cycle, .skipped) }
        } label: {
            Text("Skip This Ring").fontWeight(.semibold).lineLimit(1).fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .accessibilityIdentifier("fix-skip-\(id)")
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(at.map(DayText.time) ?? timeText)
                .font(.body.monospacedDigit().weight(.semibold))
                .frame(minWidth: 76, alignment: .leading)
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).strikethrough(struck)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            trailing()
        }
        .opacity(dimmed ? 0.55 : 1)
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
