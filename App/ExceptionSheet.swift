import AlarmCore
import SwiftUI

/// The Changes section of the alarm editor: each change to the alarm or to
/// one of its steps, with what it does and how long it lasts, a visible
/// delete button, and Add. A change ends on its own and the alarm goes back
/// to normal. Neb asked on 2026-12-15 to wake up earlier for a day or a
/// couple of weeks, and on 2026-12-17 to set it on the alarm or a step, for
/// the next N rings, days, or weeks or until a date and time.
struct ExceptionsSection: View {
    @Binding var exceptions: [RoutineException]
    let schedule: RoutineSchedule
    var steps: [ExceptionSheet.Target] = []
    @Binding var editing: ExceptionSheet.Editing?

    var body: some View {
        Section {
            if schedule.ringsOnce {
                Text("An alarm that rings once takes no changes. Change its time instead.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("exceptions-once-note")
            } else {
                ForEach(Array(exceptions.enumerated()), id: \.element.id) { index, exception in
                    HStack {
                        Button {
                            editing = .existing(exception)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name(exception)).font(.subheadline.weight(.semibold))
                                Text(exception.shownBehavior)
                                Text(exception.lastsText)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        // Borderless, so a tap on the delete button beside it is its own.
                        .buttonStyle(.borderless)
                        .foregroundStyle(.primary)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("exception-\(index)")
                        Button(role: .destructive) {
                            exceptions.removeAll { $0.id == exception.id }
                        } label: {
                            Image(systemName: "minus.circle.fill").font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete the change for \(exception.lastsText)")
                        .accessibilityIdentifier("delete-exception-\(index)")
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { exceptions.removeAll { $0.id == exception.id } }
                    }
                }
                Button {
                    editing = .new(from: CivilDate(Date(), in: .current))
                } label: {
                    Label("Add a Change…", systemImage: "calendar.badge.clock")
                }
                .accessibilityIdentifier("add-exception")
                ForEach(RoutineException.problems(exceptions, for: schedule), id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Changes")
        } footer: {
            if !schedule.ringsOnce {
                Text(
                    schedule.isElapsedInterval
                        ? "Turn the alarm or a step off for a while. It comes back on its own."
                        : "Ring at another time, or not at all, for the next few rings, days, or weeks, or until a date. Change one step the same way with Change on the step. The alarm comes back to normal on its own."
                )
            }
        }
    }

    private func name(_ exception: RoutineException) -> String {
        guard let id = exception.stepID else { return "Whole alarm" }
        return steps.first { $0.id == id }?.label ?? "A removed step"
    }
}

/// Add or change one change: what it changes (the whole alarm or one
/// step), what it does (another time, another offset, or off), and how long
/// it lasts (the next N rings, days, or weeks, until a date and time, or
/// from one date to another). The alarm goes back to normal on its own
/// after. Neb asked for this on the alarm itself on 2026-12-17.
struct ExceptionSheet: View {
    enum Editing: Identifiable {
        case new(from: CivilDate, hour: Int? = nil, minute: Int? = nil, step: Target? = nil)
        case existing(RoutineException)

        var id: String {
            switch self {
            case .new(let from, let hour, let minute, let step):
                "new-\(from.iso)-\(hour ?? -1)-\(minute ?? -1)-\(step?.id.uuidString ?? "all")"
            case .existing(let exception): exception.id.uuidString
            }
        }
    }

    /// The step a change is for, with what the sheet shows of it.
    struct Target: Equatable {
        var id: UUID
        var label: String
        var offsetMinutes: Int
    }

    /// How long a change lasts.
    enum Lasts: String, CaseIterable, Identifiable {
        case next, until, dates
        var id: String { rawValue }
        var title: String {
            switch self {
            case .next: "For the next"
            case .until: "Until"
            case .dates: "Dates"
            }
        }
    }

    let editing: Editing
    let schedule: RoutineSchedule
    /// The alarm's own weekdays, which a limited change starts on.
    let routineDays: [Int]
    /// The alarm's steps, to name the one a change is for.
    var steps: [Target] = []
    /// The alarm's other changes. One that meets the new change on a date
    /// gives way to it, and the sheet names it before Save (Neb, 2026-12-25).
    var others: [RoutineException] = []
    /// Saves the alarm's changes as a whole: the new one, and what is left
    /// of any it replaced.
    let save: ([RoutineException]) -> Void
    var delete: ((UUID) -> Void)?
    @Environment(\.dismiss) private var dismiss

    @State private var target: UUID?
    @State private var from: Date
    /// True once he picks Starting himself. Until then "For the next N
    /// rings" shows the day of the first of them.
    @State private var startPicked = false
    /// True once he picks the last day or the time it ends himself.
    @State private var toPicked = false
    @State private var untilPicked = false
    @State private var to: Date
    @State private var lasts: Lasts
    @State private var count: Int
    @State private var unit: RoutineException.Span.Unit
    @State private var untilTime: Date
    @State private var off: Bool
    @State private var time: Date
    @State private var offset: TimeSpan
    @State private var limited: Bool
    @State private var days: Set<Int>
    private let id: UUID

    init(
        editing: Editing, schedule: RoutineSchedule, routineDays: [Int], steps: [Target] = [],
        others: [RoutineException] = [], save: @escaping ([RoutineException]) -> Void,
        delete: ((UUID) -> Void)? = nil
    ) {
        self.editing = editing
        self.schedule = schedule
        self.routineDays = routineDays
        self.steps = steps
        self.others = others
        self.save = save
        self.delete = delete
        let calendar = Calendar.current
        func date(_ day: CivilDate?) -> Date {
            day.flatMap { calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day)) } ?? Date()
        }
        func clock(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(hour: hour, minute: minute)) ?? Date()
        }
        let allDays = Set(routineDays.isEmpty ? Array(1...7) : routineDays)
        switch editing {
        case .new(let start, let hour, let minute, let step):
            id = UUID()
            _target = State(initialValue: step?.id)
            _from = State(initialValue: date(start))
            _to = State(initialValue: date(start))
            _lasts = State(initialValue: .next)
            _count = State(initialValue: 1)
            _unit = State(initialValue: .rings)
            _untilTime = State(initialValue: clock(schedule.hour, schedule.minute))
            _off = State(initialValue: schedule.isElapsedInterval)
            _time = State(initialValue: clock(hour ?? max(0, schedule.hour - 1), minute ?? schedule.minute))
            _offset = State(initialValue: TimeSpan(minutes: step?.offsetMinutes ?? 5))
            _limited = State(initialValue: false)
            _days = State(initialValue: allDays)
        case .existing(let exception):
            id = exception.id
            _target = State(initialValue: exception.stepID)
            _from = State(initialValue: date(exception.start))
            _to = State(initialValue: date(exception.end))
            _lasts = State(initialValue: exception.span != nil ? .next : exception.untilTime != nil ? .until : .dates)
            _count = State(initialValue: exception.span?.count ?? 1)
            _unit = State(initialValue: exception.span?.unit ?? .rings)
            let until = RoutineException.minutes(exception.untilTime) ?? (schedule.hour * 60 + schedule.minute)
            _untilTime = State(initialValue: clock(until / 60, until % 60))
            _off = State(initialValue: exception.off)
            _time = State(
                initialValue: clock(exception.hour ?? schedule.hour, exception.minute ?? schedule.minute))
            _offset = State(
                initialValue: TimeSpan(
                    minutes: exception.offsetMinutes
                        ?? steps.first(where: { $0.id == exception.stepID })?.offsetMinutes ?? 5))
            _limited = State(initialValue: exception.days != nil)
            _days = State(initialValue: Set(exception.days ?? Array(allDays)))
        }
    }

    private var step: Target? { steps.first { $0.id == target } }
    private var first: CivilDate { CivilDate(from, in: .current) }

    /// The changes it meets give way, so the rings it counts are the
    /// others' rings: its own saved version left out.
    private var rest: [RoutineException] { others.filter { $0.id != id } }

    /// What Starting shows: for "the next N rings" the day of the first of
    /// them, the next ring as it will sound, until he picks a day himself
    /// (Neb, 2026-12-25). Rings are counted from the day he picks.
    private var starting: Binding<Date> {
        Binding(
            get: {
                guard lasts == .next, unit == .rings, !startPicked, let ring = rings.first else { return from }
                return Calendar.current.startOfDay(for: ring)
            },
            set: {
                from = $0
                startPicked = true
            })
    }

    /// "For the next N rings": those rings as they will sound, changes
    /// counted, from the Starting day and never one that has passed.
    private var rings: [Date] {
        guard lasts == .next, unit == .rings else { return [] }
        return schedule.nextRings(count, from: first, after: AppClock.now, exceptions: rest, calendar: .current)
    }

    /// The dates and weekdays a change for `rings` covers.
    private var ringDays: (from: CivilDate, to: CivilDate, days: [Int]?)? {
        guard lasts == .next, unit == .rings, rings.count == count else { return nil }
        return RoutineException.ringDays(rings, schedule: schedule, off: off || target != nil, calendar: .current)
    }

    /// The last date the change covers, from how long it lasts.
    private var last: CivilDate? {
        switch lasts {
        case .next:
            if unit == .rings { return ringDays?.to }
            return schedule.lastDate(
                of: .init(count: count, unit: unit), from: first, after: AppClock.now, calendar: .current)
        case .until, .dates: return CivilDate(max(from, to), in: .current)
        }
    }

    private var exception: RoutineException {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let end = (last ?? first).iso
        let span = lasts == .next ? RoutineException.Span(count: count, unit: unit) : nil
        let until: String? =
            lasts == .until
            ? {
                let c = Calendar.current.dateComponents([.hour, .minute], from: untilTime)
                return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            }() : nil
        let start = ringDays?.from.iso ?? first.iso
        if let target {
            return .step(
                target, id: id, from: start, to: end, offsetMinutes: off ? nil : offset.minutes, untilTime: until,
                span: span)
        }
        let weekdays = limited && lasts == .dates ? days.sorted() : ringDays?.days
        return RoutineException(
            id: id, from: start, to: end, hour: off ? nil : parts.hour, minute: off ? nil : parts.minute, off: off,
            days: weekdays, untilTime: until, span: span)
    }

    /// The alarm's changes once Save lays this one over them, and the ones
    /// that give way.
    private var saving: (exceptions: [RoutineException], replaced: [RoutineException.Replacement]) {
        RoutineException.replacing(exception, in: others, schedule: schedule)
    }

    private var problems: [String] {
        var problems = RoutineException.problems(saving.exceptions, for: schedule)
        if lasts == .next, last == nil { problems.append("The alarm does not ring that many times in two years.") }
        let saved = saving.exceptions
        if let problem = exception.ringsProblem(
            after: AppClock.now, schedule: schedule, exceptions: saved, calendar: .current)
        {
            problems.append(problem)
        }
        // Only "for the next N rings" counts rings. Run against no rings in
        // Until or Dates, this refused every Rings at change there (simulator,
        // 2026-12-25).
        if lasts == .next, unit == .rings,
            let problem = RoutineException.ringsProblem(
                rings, change: exception, schedule: schedule, calendar: .current)
        {
            problems.append(problem)
        }
        return problems
    }

    /// "Sat 26 Dec is changed to 22:30. Save replaces it with Off." One
    /// line for each change that gives way, before Save.
    private var replacements: [String] {
        let exception = exception
        return saving.replaced.map { $0.text(for: exception, time: { RoutineText.time(hour: $0, minute: $1) }) }
    }

    /// "Sat 26 Dec at 22:30", or "Sat 26 Dec at 22:30 to Mon 28 Dec at
    /// 21:30": the rings an Off takes. A change with a time names the days.
    private var ringsText: String? {
        guard let firstRing = rings.first, let lastRing = rings.last, rings.count == count else { return nil }
        func day(_ ring: Date) -> String { RoutineException.dayText(CivilDate(ring, in: .current)) }
        func at(_ ring: Date) -> String { "\(day(ring)) at \(ring.formatted(date: .omitted, time: .shortened))" }
        let showsTime = off && target == nil
        if rings.count == 1 { return showsTime ? at(firstRing) : day(firstRing) }
        return showsTime ? "\(at(firstRing)) to \(at(lastRing))" : "\(day(firstRing)) to \(day(lastRing))"
    }

    /// What happens, in one sentence: "Rings at 05:30 for the next 3 rings,
    /// through Mon 21 Dec, then at 06:45 again."
    private var preview: String {
        let exception = exception
        let whose = step.map { "\($0.label) " } ?? ""
        let what: String
        if exception.off {
            what = step == nil ? "Off" : "\(whose)is off"
        } else if let step {
            what = "\(step.label) rings \(offset.minutes) min after the one before it"
        } else {
            what = "Rings at \(RoutineText.time(hour: exception.hour ?? 0, minute: exception.minute ?? 0))"
        }
        let lasts: String
        if let span = exception.span, span.unit == .rings, let ringsText {
            lasts = "for \(span.text), \(ringsText)"
        } else {
            lasts = exception.lastsText.prefix(1).lowercased() + exception.lastsText.dropFirst()
        }
        let others = saving.exceptions
        // Another change may already hold the day after this one ends. In
        // build 408 the summary said the normal time came back on a day
        // another change moved (2026-12-19).
        if step == nil, !schedule.isElapsedInterval, let next = exception.end?.adding(days: 1),
            let following = schedule.exception(on: next, in: others.filter { $0.id != exception.id })
        {
            // The phone's own time, as the first half of the sentence writes
            // it. "Rings at 4:30 AM … then rings at 04:45" failed in CI on a
            // 12-hour simulator (2026-12-21).
            let then =
                following.off
                ? "is off"
                : "rings at \(RoutineText.time(hour: following.hour ?? schedule.hour, minute: following.minute ?? 0))"
            return "\(what) \(lasts), then \(then) from \(RoutineException.dayText(next))."
        }
        let normal =
            step == nil ? "at \(RoutineText.time(hour: schedule.hour, minute: schedule.minute))" : "at its normal time"
        return "\(what) \(lasts), then rings \(normal) again."
    }

    /// A binding that notes he set the value himself, so a default never
    /// overwrites it.
    private func picked(_ value: Binding<Date>, _ mark: @escaping () -> Void) -> Binding<Date> {
        Binding(
            get: { value.wrappedValue },
            set: {
                value.wrappedValue = $0
                mark()
            })
    }

    /// Until and Dates start from the next real ring, as "For the next
    /// ring" does (Neb, 2026-12-25, "1: the next real ring"): Until runs to
    /// the ring after it, and Dates take its day. A new Until at 23:00
    /// started today and ended at the alarm's own time, covering only a ring
    /// that had rung, and Save stayed off (CI, 2026-12-25). What he set
    /// himself stays, and the sheet still refuses a choice of his that
    /// covers no ring. A change already saved keeps its own dates.
    private func startFromTheNextRing(_ chosen: Lasts) {
        guard chosen != .next, case .new = editing,
            let defaults = schedule.changeDefaults(after: AppClock.now, exceptions: rest, calendar: .current)
        else { return }
        let calendar = Calendar.current
        func day(_ civil: CivilDate) -> Date {
            calendar.date(from: DateComponents(year: civil.year, month: civil.month, day: civil.day)) ?? from
        }
        if !startPicked { from = day(chosen == .until ? defaults.from : defaults.dates) }
        if !toPicked { to = day(chosen == .until ? defaults.to : defaults.dates) }
        if chosen == .until, !untilPicked,
            let time = calendar.date(from: DateComponents(hour: defaults.untilHour, minute: defaults.untilMinute))
        {
            untilTime = time
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !steps.isEmpty {
                    Section {
                        Picker("Changes", selection: $target) {
                            Text("The whole alarm").tag(UUID?.none)
                            ForEach(steps, id: \.id) { step in
                                Text(step.label).tag(UUID?.some(step.id))
                            }
                        }
                        .accessibilityIdentifier("exception-target")
                    } footer: {
                        Text(
                            target == nil
                                ? "The ring moves, and its steps move with it."
                                : "Only this step changes. The ring and the other steps keep their times.")
                    }
                }
                Section {
                    if !schedule.isElapsedInterval || target != nil {
                        Picker("It", selection: $off) {
                            Text(target == nil ? "Rings at" : "Rings after").tag(false)
                            Text("Off").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("exception-kind")
                    }
                    if !off {
                        if target == nil {
                            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                                .accessibilityIdentifier("exception-time")
                        } else {
                            SpanField(title: "After the step before", span: $offset, id: "exception-offset")
                        }
                    }
                }
                Section {
                    DatePicker("Starting", selection: starting, displayedComponents: .date)
                        .accessibilityIdentifier("exception-from")
                    Picker("Lasts", selection: $lasts) {
                        ForEach(Lasts.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("exception-lasts")
                    switch lasts {
                    case .next:
                        HStack {
                            TextField(
                                "Count",
                                text: Binding(
                                    get: { count == 0 ? "" : String(count) },
                                    set: { count = Int($0.filter(\.isNumber).prefix(3)) ?? 0 }),
                                prompt: Text("1")
                            )
                            .keyboardType(.numberPad)
                            .frame(maxWidth: 60)
                            .accessibilityIdentifier("exception-count")
                            Picker("Unit", selection: $unit) {
                                ForEach(RoutineException.Span.Unit.allCases, id: \.self) { unit in
                                    Text(unit.rawValue).tag(unit)
                                }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("exception-unit")
                        }
                    case .until:
                        DatePicker(
                            "Until", selection: picked($to) { toPicked = true }, in: from..., displayedComponents: .date
                        )
                        .accessibilityIdentifier("exception-to")
                        DatePicker(
                            "At", selection: picked($untilTime) { untilPicked = true },
                            displayedComponents: .hourAndMinute
                        )
                        .accessibilityIdentifier("exception-until-time")
                    case .dates:
                        DatePicker(
                            "Last day", selection: picked($to) { toPicked = true }, in: from...,
                            displayedComponents: .date
                        )
                        .accessibilityIdentifier("exception-to")
                        if target == nil {
                            Toggle("Only on some days of the week", isOn: $limited)
                                .accessibilityIdentifier("exception-limited")
                            if limited {
                                DayButtons(days: $days, idPrefix: "exception-day")
                            }
                        }
                    }
                } header: {
                    Text("How long")
                } footer: {
                    Text("After that the alarm goes back to normal on its own.")
                }
                Section {
                    Text(preview)
                        .accessibilityIdentifier("exception-preview")
                    // Only while Save is on: a line that says Save replaces
                    // a change must not show beside a refusal.
                    ForEach(problems.isEmpty ? replacements : [], id: \.self) { line in
                        Text(line)
                            .accessibilityIdentifier("exception-replaces")
                    }
                    ForEach(problems, id: \.self) { problem in
                        Text(problem).foregroundStyle(.red)
                            .accessibilityIdentifier("exception-problem")
                    }
                }
                if case .existing(let saved) = editing, let delete {
                    Section {
                        Button("Delete This Change", role: .destructive) {
                            delete(saved.id)
                            dismiss()
                        }
                        .accessibilityIdentifier("delete-exception")
                    }
                }
            }
            .navigationTitle(step.map { "Change \($0.label)" } ?? "Change the Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: lasts) { _, chosen in startFromTheNextRing(chosen) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(saving.exceptions)
                        dismiss()
                    }
                    .disabled(!problems.isEmpty)
                    .accessibilityIdentifier("save-exception")
                }
            }
        }
    }
}

extension RoutineSchedule {
    /// Every N minutes or hours: an exception can only turn it off.
    var isElapsedInterval: Bool { repeatMode == .interval && (unit == .minutes || unit == .hours) }
}

extension RoutineException {
    /// What it does, with the time as the phone writes it: "Rings at 4:45 AM".
    var shownBehavior: String {
        guard isWhole, !off, let hour else { return behaviorText }
        return "Rings at \(RoutineText.time(hour: hour, minute: minute ?? 0))"
    }
}
