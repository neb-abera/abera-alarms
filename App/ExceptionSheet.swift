import AlarmCore
import SwiftUI

/// The Exceptions section of the alarm editor: each change for a day or a
/// range of days, with a visible delete button, and Add. Neb asked on
/// 2026-12-15 to wake up earlier for a day or a couple of weeks, with the
/// alarm back at its normal time after.
struct ExceptionsSection: View {
    @Binding var exceptions: [RoutineException]
    let schedule: RoutineSchedule
    @Binding var editing: ExceptionSheet.Editing?

    var body: some View {
        Section {
            if schedule.ringsOnce {
                Text("An alarm that rings once takes no changes for a day. Change its time instead.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("exceptions-once-note")
            } else {
                ForEach(Array(exceptions.enumerated()), id: \.element.id) { index, exception in
                    HStack {
                        Button {
                            editing = .existing(exception)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exception.rangeText)
                                Text(exception.off ? "Off" : "Rings at \(exception.timeText)")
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
                        .accessibilityLabel("Delete the change for \(exception.rangeText)")
                        .accessibilityIdentifier("delete-exception-\(index)")
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { exceptions.removeAll { $0.id == exception.id } }
                    }
                }
                Button {
                    editing = .new(from: CivilDate(Date(), in: .current))
                } label: {
                    Label("Add a Change for Some Days…", systemImage: "calendar.badge.plus")
                }
                .accessibilityIdentifier("add-exception")
                ForEach(RoutineException.problems(exceptions, for: schedule), id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Changes for some days")
        } footer: {
            if !schedule.ringsOnce {
                Text(
                    schedule.isElapsedInterval
                        ? "Turn the alarm off for chosen days. Its times come back the day after."
                        : "Ring at another time, or not at all, for a day or a range of days. The steps move with it. The normal time comes back the day after."
                )
            }
        }
    }
}

/// Add or change one exception: the dates, ring at a time or off, and the
/// weekdays it covers. Opened from the editor, and from "Change for This
/// Day…" on the Day tab with that date filled in.
struct ExceptionSheet: View {
    enum Editing: Identifiable {
        case new(from: CivilDate, hour: Int? = nil, minute: Int? = nil)
        case existing(RoutineException)

        var id: String {
            switch self {
            case .new(let from, let hour, let minute): "new-\(from.iso)-\(hour ?? -1)-\(minute ?? -1)"
            case .existing(let exception): exception.id.uuidString
            }
        }
    }

    let editing: Editing
    let schedule: RoutineSchedule
    /// The alarm's own weekdays, which a limited change starts on.
    let routineDays: [Int]
    let save: (RoutineException) -> Void
    var delete: ((UUID) -> Void)?
    /// The alarm's other saved changes. The summary and the overlap check
    /// read them. In build 408 the summary said the normal time came back
    /// on a day another change already moved (2026-12-19).
    var others: [RoutineException] = []
    @Environment(\.dismiss) private var dismiss

    @State private var from: Date
    @State private var to: Date
    @State private var off: Bool
    @State private var time: Date
    @State private var limited: Bool
    @State private var days: Set<Int>
    private let id: UUID

    init(
        editing: Editing, schedule: RoutineSchedule, routineDays: [Int], save: @escaping (RoutineException) -> Void,
        delete: ((UUID) -> Void)? = nil, others: [RoutineException] = []
    ) {
        self.editing = editing
        self.schedule = schedule
        self.routineDays = routineDays
        self.save = save
        self.delete = delete
        self.others = others
        let calendar = Calendar.current
        func date(_ day: CivilDate?) -> Date {
            day.flatMap { calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day)) } ?? Date()
        }
        switch editing {
        case .new(let start, let hour, let minute):
            id = UUID()
            _from = State(initialValue: date(start))
            _to = State(initialValue: date(start))
            _off = State(initialValue: schedule.isElapsedInterval)
            _time = State(
                initialValue: calendar.date(
                    from: DateComponents(hour: hour ?? max(0, schedule.hour - 1), minute: minute ?? schedule.minute))
                    ?? Date())
            _limited = State(initialValue: false)
            _days = State(initialValue: Set(routineDays.isEmpty ? Array(1...7) : routineDays))
        case .existing(let exception):
            id = exception.id
            _from = State(initialValue: date(exception.start))
            _to = State(initialValue: date(exception.end))
            _off = State(initialValue: exception.off)
            _time = State(
                initialValue: calendar.date(
                    from: DateComponents(
                        hour: exception.hour ?? schedule.hour, minute: exception.minute ?? schedule.minute))
                    ?? Date())
            _limited = State(initialValue: exception.days != nil)
            _days = State(initialValue: Set(exception.days ?? (routineDays.isEmpty ? Array(1...7) : routineDays)))
        }
    }

    private var exception: RoutineException {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let start = CivilDate(from, in: .current).iso
        let end = CivilDate(max(from, to), in: .current).iso
        return RoutineException(
            id: id, from: start, to: end, hour: off ? nil : parts.hour, minute: off ? nil : parts.minute, off: off,
            days: limited ? days.sorted() : nil)
    }

    private var problems: [String] {
        let exception = exception
        let overlapping = others.filter { $0.id != exception.id && exception.overlaps($0) }
        return RoutineException.problems([exception], for: schedule)
            + overlapping.map { "\(exception.rangeText) and \($0.rangeText) cover the same day." }
    }

    /// "Rings at 05:30 on 14 days, then at 06:45 again from Tue 30 Dec."
    private var preview: String {
        let exception = exception
        guard exception.start != nil, let end = exception.end else { return "" }
        let count = exception.dayCount(for: schedule)
        let normal = String(format: "%02d:%02d", schedule.hour, schedule.minute)
        let what = exception.off ? "Off" : "Rings at \(exception.timeText)"
        let next = end.adding(days: 1)
        let after = next.map { RoutineException.dayText($0) } ?? ""
        let days = count == 1 ? "1 day" : "\(count) days"
        if !schedule.isElapsedInterval, let next,
            let following = schedule.exception(on: next, in: others.filter { $0.id != exception.id })
        {
            return "\(what) on \(days), then \(following.off ? "off" : following.timeText) from \(after)."
        }
        return schedule.isElapsedInterval
            ? "\(what) on \(days). Its times come back from \(after)."
            : "\(what) on \(days), then \(normal) again from \(after)."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("First day", selection: $from, displayedComponents: .date)
                        .accessibilityIdentifier("exception-from")
                    DatePicker("Last day", selection: $to, in: from..., displayedComponents: .date)
                        .accessibilityIdentifier("exception-to")
                }
                Section {
                    if !schedule.isElapsedInterval {
                        Picker("On those days", selection: $off) {
                            Text("Ring at").tag(false)
                            Text("Off").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("exception-kind")
                    }
                    if !off {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("exception-time")
                    }
                }
                Section {
                    Toggle("Only on some days of the week", isOn: $limited)
                        .accessibilityIdentifier("exception-limited")
                    if limited {
                        DayButtons(days: $days, idPrefix: "exception-day")
                    }
                } footer: {
                    Text(
                        off
                            ? "Off on the days chosen. The other days keep their time."
                            : "With days chosen it rings on each of them, on a day the alarm normally skips too."
                    )
                }
                Section {
                    Text(preview)
                        .accessibilityIdentifier("exception-preview")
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
            .navigationTitle("Change for Some Days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(exception)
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
