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
        case event(PlannedAlert)
        case delay(RoutinesView.Delaying)
        case step(RoutinesView.StepOpened)
        case travel
        case event(EditRequest)

        var id: String {
            switch self {
            case .edit(let routine): "edit-" + routine.id.uuidString
            case .event(let alert): "event-" + alert.key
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
                        "\(plans.compactMap { $0.firstPlace?.key }.joined(separator: ","))|\(model.phone.homeAddress ?? "")|\(model.phone.travelMode)"
                ) {
                    for first in plans.compactMap(\.firstPlace) { await model.travel.refresh(first, settings: model.phone) }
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
                case .event(let alert):
                    EventEditor(model: model, alert: alert)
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
            Button {
                sheet = .edit(routine)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Label("\(routine.label) is off", systemImage: "alarm.waves.left.and.right")
                        .symbolVariant(.slash)
                    Text(exception.lastsText).font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-off-\(routine.label)-\(day.iso)")
        case .notification(let event, let note):
            NotificationRow(model: model, event: event, note: note, now: now) { sheet = .event(event) }
        case .event(let event, let allDay):
            // The trip to the day's first event with a place, when Maps cannot work it out, sits above that event.
            if plan.firstPlace?.key == event.key, model.travel.estimates[event.key] == nil,
                let problem = model.travel.problems[event.key]
            {
                TravelProblemRow(problem: problem, event: event) { sheet = .travel }
            }
            VStack(alignment: .leading, spacing: 6) {
                if allDay {
                    Text("All day").font(.caption).foregroundStyle(.secondary)
                }
                EventRow(model: model, alert: event, ticking: onScreen, idPrefix: "day-event") { sheet = .event($0) }
                ForEach(item.conflicts, id: \.self) { conflict in
                    if case .ringsInside(let count) = conflict {
                        Label(
                            count == 1 ? "1 alarm rings during it" : "\(count) alarms ring during it",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("conflict-event-\(event.key)")
                    }
                }
            }
        case .leaveBy(let leave):
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leave by \(DayText.time(leave.at))").font(.headline)
                    Text(
                        "For \(leave.event.title) at \(DayText.time(leave.event.startsAt)): \(leave.travel.text) \(DayText.mode(model.phone.travelMode)) from \(leave.travel.origin == .here ? "here" : "home")"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    Text(leave.event.leaveBy ? "Rings at this time" : "Turn on Time to Leave in the event to ring it")
                        .font(.caption)
                        .foregroundStyle(leave.event.leaveBy ? .blue : .secondary)
                }
            } icon: {
                Image(systemName: "figure.walk.departure").foregroundStyle(.blue)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("leave-by")
            .contentShape(Rectangle())
            .onTapGesture { sheet = .event(leave.event) }
        }
    }
}

/// One reminder of an event, at the time it rings, with Done, Delay, and
/// Skip as an alarm has. Neb asked on 2026-12-17 for several reminders on
/// an event, each with the usual Delay.
struct NotificationRow: View {
    @Bindable var model: AppModel
    let event: PlannedAlert
    let note: EventNotification
    let now: Date
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: event.isAlarm ? "alarm" : "bell")
                    .foregroundStyle(note.pending ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(DayText.time(note.ringsAt))  \(event.title)")
                        .font(.body.monospacedDigit())
                        .strikethrough(!note.pending)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("day-note-\(note.key)")
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            if note.pending, note.ringsAt > now.addingTimeInterval(-3600) {
                HStack {
                    Button("Done") { Task { await model.done(note, of: event) } }
                        .accessibilityIdentifier("note-done-\(note.key)")
                    Menu("Delay") {
                        ForEach([5, 10, 15, 30, 60], id: \.self) { minutes in
                            Button("\(minutes) min") { Task { await model.delay(note, of: event, minutes: minutes) } }
                        }
                    }
                    .accessibilityIdentifier("note-delay-\(note.key)")
                    Button("Skip") { Task { await model.skip(note, of: event) } }
                        .accessibilityIdentifier("note-skip-\(note.key)")
                }
                .buttonStyle(.bordered)
                .font(.subheadline)
                .padding(.leading, 28)
            } else if note.skipped {
                Button("Unskip") { Task { await model.unskip(note, of: event) } }
                    .buttonStyle(.borderless)
                    .padding(.leading, 28)
                    .accessibilityIdentifier("note-unskip-\(note.key)")
            }
        }
    }

    /// "1 h before Dentist at 10:00", with Done, Skipped, or Delayed.
    private var detail: String {
        let what = note.kind == .leaveBy ? "Time to leave" : note.text
        var text = "\(what), starts \(DayText.time(event.startsAt))"
        if note.acknowledged { text += ". Done" }
        if note.skipped { text += ". Skipped" }
        if let delayed = note.delayedTo, note.pending { text += ". Delayed from \(DayText.time(note.alertAt)) to \(DayText.time(delayed))" }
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
    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()) }

    static func mode(_ mode: String) -> String {
        switch mode {
        case "walking": "walk"
        case "transit": "by transit"
        default: "drive"
        }
    }
}

/// A routine's own ring on the day: its time, a change for the day, Done,
/// Skip, and Delay, and what clashes with one tap to fix it.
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
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DayText.time(cycle.at))
                        .font(.system(size: 34, weight: .light).monospacedDigit())
                    Text(routine.label).font(.headline)
                    if let normal {
                        Text("Changed. Normally \(DayText.time(normal)). Change it in the alarm.")
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .accessibilityIdentifier("day-exception-\(routine.label)-\(cycle.stamp)")
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("day-ring-\(routine.label)-\(cycle.stamp)")
                .contentShape(Rectangle())
                .onTapGesture { edit() }
                Spacer()
            }
            if let control = control {
                RingControlRow(
                    model: model, routine: routine, control: control, delay: { _ in delay() }, idPrefix: "day-ring")
            }
            ForEach(item.conflicts, id: \.self) { conflict in
                ConflictBox(
                    model: model, routine: routine, cycle: cycle, at: cycle.at, conflict: conflict, id: item.id,
                    change: change)
            }
        }
    }

    private var control: AppModel.RingControl? {
        guard routine.enabled, let state = model.state else { return nil }
        if let outcome = cycle.outcome(in: state) { return .marked(cycle, outcome) }
        return .mark(cycle)
    }
}

/// One step on the day, checked off with the same circle as on the Alarms
/// tab, and what clashes with it.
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
            HStack(alignment: .top) {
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
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(done == nil ? "Check off \(ring.step.label)" : "Undo \(ring.step.label)")
                .accessibilityIdentifier("day-check-\(ring.step.label)-\(cycle.stamp)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(ring.step.label).strikethrough(done != nil)
                    Text("\(DayText.time(ring.at)), step of \(routine.label)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("day-step-\(ring.step.label)-\(cycle.stamp)")
                .contentShape(Rectangle())
                .onTapGesture { open() }
                Spacer()
            }
            ForEach(item.conflicts, id: \.self) { conflict in
                ConflictBox(
                    model: model, routine: routine, cycle: cycle, at: ring.at, conflict: conflict, id: item.id,
                    change: { _, _ in change() })
            }
        }
        .padding(.leading, 20)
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
                    Text("Ring at \(earlier.timeText) This Day").fontWeight(.semibold).lineLimit(1).fixedSize()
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
    @State private var mode: String
    @State private var home: String

    init(model: AppModel) {
        self.model = model
        _buffer = State(initialValue: TimeSpan(model.phone.leaveBufferMinutes, .minutes))
        _mode = State(initialValue: model.phone.travelMode)
        _home = State(initialValue: model.phone.homeAddress ?? "")
    }

    private var problem: String? {
        buffer.minutes > PhoneSettings.maxLeaveBufferMinutes || buffer.minutes < 0
            ? "At most \(PhoneSettings.maxLeaveBufferMinutes / 60) hours." : nil
    }

    var body: some View {
        NavigationStack {
            Form {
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
