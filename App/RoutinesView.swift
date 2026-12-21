import AlarmCore
import SwiftUI

/// The Clock app's alarm list: every routine with its time, label, days
/// and an on/off switch. Tap one to edit it, + to add. Delete one by a
/// swipe, a press and hold, or Delete Alarm in its editor. Select deletes
/// several, or all of them.
struct RoutinesView: View {
    @Bindable var model: AppModel
    @State private var adding = false
    @State private var editing: Routine?
    @State private var settings = false
    @State private var timer = false
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var confirmingDelete: Set<UUID>?
    @State private var showingHistory = false
    @State private var openedStep: StepOpened?
    @State private var checklist: Routine?
    @State private var moving: Moving?
    @State private var delaying: Delaying?

    /// The ring the Delay sheet is open for.
    struct Delaying: Identifiable {
        var routineID: UUID
        var cycle: RoutineCycle
        var id: String { cycle.key }
    }
    @State private var separating: Separating?
    @State private var changing: Changing?
    /// An alarm the editor saved and is to go under another, by their ids,
    /// held until the editor has closed.
    @State private var pendingMove: (child: UUID, parent: UUID)?

    struct StepOpened: Identifiable {
        var routine: Routine
        var cycle: RoutineCycle
        var ring: RoutineCycle.StepRing
        var id: String { ring.key }
    }

    /// An alarm about to go under another as a step.
    struct Moving: Identifiable {
        var child: Routine
        var parent: Routine
        var id: String { child.id.uuidString + parent.id.uuidString }
    }
    /// A change being made to an alarm, or to one of its steps.
    struct Changing: Identifiable {
        var routine: Routine
        var editing: ExceptionSheet.Editing
        var id: String { routine.id.uuidString + editing.id }

        /// The change sheet for the whole alarm or one step, starting today.
        static func new(_ routine: Routine, step: RoutineStep? = nil) -> Changing {
            Changing(
                routine: routine,
                editing: .new(
                    from: CivilDate(Date(), in: .current),
                    step: step.map { .init(id: $0.id, label: $0.label, offsetMinutes: $0.offsetMinutes) }))
        }
    }

    /// A step about to become an alarm of its own.
    struct Separating: Identifiable {
        var step: RoutineStep
        var parent: Routine
        var id: UUID { step.id }
    }
    var onScreen = true
    private static let testAlarmCard = "test-alarm-card"

    /// One alarm is named. Build 408 read "Delete 1 alarm? They are
    /// deleted..." for one alarm (2026-12-19).
    private func deleteTitle(_ ids: Set<UUID>) -> String {
        if ids.count == 1, let one = model.routines.first(where: { ids.contains($0.id) }) {
            return "Delete \(one.label)?"
        }
        return "Delete \(ids.count) alarms?"
    }

    var body: some View {
        NavigationStack {
            // The test alarm's card scrolls into view when the bell is
            // tapped. In build 408 it sat at the top, off screen once the
            // list was scrolled (2026-12-19).
            ScrollViewReader { proxy in
                List {
                    ReadinessSection(model: model)
                    if selecting {
                        Section {
                            HStack {
                                Button("Delete Selected (\(selected.count))", role: .destructive) {
                                    confirmingDelete = selected
                                }
                                .buttonStyle(.borderless)
                                .disabled(selected.isEmpty)
                                .accessibilityIdentifier("delete-selected-routines")
                                Spacer()
                                // Plain until its dialog, which is red. It looked
                                // armed in red with nothing selected (2026-12-15).
                                Button("Delete All") {
                                    confirmingDelete = Set(model.routines.map(\.id))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("delete-all-routines")
                            }
                        } footer: {
                            Text("Tap the circles to select alarms.")
                        }
                    }
                    TimerSection(model: model, ticking: onScreen)
                    if !model.blocked, model.testRingsAt != nil || model.testMissed || model.testError != nil {
                        Section("Test alarm") {
                            TestAlarmControls(model: model)
                        }
                        .id(Self.testAlarmCard)
                    }
                    if let error = model.routineError {
                        Section {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("routine-error")
                        }
                    }
                    EditErrorSection(model: model)
                    if model.waitingRoutineChanges > 0 {
                        Section {
                            Label(
                                "\(model.waitingRoutineChanges) change(s) set on this phone, waiting for a connection to reach abera.tech.",
                                systemImage: "icloud.slash"
                            )
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("routines-waiting")
                        }
                    }
                    if model.routines.contains(where: { !$0.steps.isEmpty }) {
                        Button {
                            showingHistory = true
                        } label: {
                            Label("Steps done, last 14 days", systemImage: "calendar.badge.checkmark")
                        }
                        .accessibilityIdentifier("steps-history")
                    }
                    if model.routines.isEmpty {
                        Text("No alarms. Tap + to add one.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("no-routines")
                    }
                    ForEach(model.orderedRoutines(at: Date())) { routine in
                        HStack {
                            if selecting {
                                let on = selected.contains(routine.id)
                                Button {
                                    if on { selected.remove(routine.id) } else { selected.insert(routine.id) }
                                } label: {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .font(.title2)
                                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(on ? "Selected \(routine.label)" : "Select \(routine.label)")
                                .accessibilityIdentifier("select-routine-\(routine.label)")
                            }
                            RoutineRow(model: model, routine: routine, ticking: onScreen, selecting: selecting) {
                                editing = routine
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Task { await model.deleteRoutine(routine) }
                            }
                        }
                        // A swipe right changes the alarm for a while, and shows or hides its steps.
                        .swipeActions(edge: .leading) {
                            if routine.repeats {
                                Button("Change") { changing = .new(routine) }
                                    .tint(.indigo)
                            }
                            if !routine.steps.isEmpty {
                                let open = model.stepsOpen(routine, at: Date())
                                Button(open ? "Hide Steps" : "Show Steps") {
                                    withAnimation(.easeInOut(duration: 0.2)) { model.toggleSteps(routine, at: Date()) }
                                }
                                .tint(.blue)
                            }
                        }
                        .contextMenu { rowMenu(routine) }
                        if !selecting {
                            ChangeNotes(routine: routine) { exception in
                                changing = Changing(routine: routine, editing: .existing(exception))
                            }
                        }
                        if !selecting {
                            ForEach(model.ringControls(routine, at: Date()), id: \.self) { control in
                                RingControlRow(model: model, routine: routine, control: control) { cycle in
                                    delaying = Delaying(routineID: routine.id, cycle: cycle)
                                }
                            }
                        }
                        if !selecting, !routine.steps.isEmpty {
                            let open = model.stepsOpen(routine, at: Date())
                            StepsToggleRow(model: model, routine: routine, open: open)
                            if open {
                                StepRows(
                                    model: model, routine: routine, ticking: onScreen,
                                    open: { cycle, ring in
                                        openedStep = StepOpened(routine: routine, cycle: cycle, ring: ring)
                                    },
                                    separate: { step in separating = Separating(step: step, parent: routine) },
                                    change: { step in changing = .new(routine, step: step) })
                            }
                        }
                    }
                }
                .onChange(of: model.testRingsAt) { _, at in
                    guard at != nil else { return }
                    withAnimation { proxy.scrollTo(Self.testAlarmCard, anchor: .top) }
                }
            }
            .navigationTitle("Alarms")
            // A hard edge under the floating buttons, so the top alarm's
            // lines do not show through them (2026-12-15).
            .scrollEdgeEffectStyle(.hard, for: .top)
            .safeAreaInset(edge: .bottom) {
                if let deleted = model.deleted {
                    UndoDeleteBar(model: model, deleted: deleted)
                }
            }
            .refreshable { await model.sync() }
            .toolbar {
                // Scrolled, the title squeezed between the buttons read "Al..."
                // (Neb's iPhone, 2026-11-21). The tab bar names the page.
                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(selecting ? "Done" : "Select") {
                        selecting.toggle()
                        selected = []
                    }
                    .disabled(model.routines.isEmpty && !selecting)
                    .accessibilityIdentifier("select-routines")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        settings = true
                    } label: {
                        Label("Sound & Snooze", systemImage: "speaker.wave.2")
                    }
                    .accessibilityIdentifier("sound-settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        timer = true
                    } label: {
                        Label("Timer", systemImage: "timer")
                    }
                    .accessibilityIdentifier("new-timer")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.ringTestAlarm() }
                    } label: {
                        Label("Ring a test alarm", systemImage: "bell.and.waves.left.and.right")
                    }
                    .accessibilityIdentifier("test-alarm")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        adding = true
                    } label: {
                        Label("Add alarm", systemImage: "plus")
                    }
                    .accessibilityIdentifier("add-routine")
                }
            }
            .confirmationDialog(
                confirmingDelete.map(deleteTitle) ?? "",
                isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } }),
                titleVisibility: .visible,
                presenting: confirmingDelete
            ) { ids in
                Button(ids.count == 1 ? "Delete Alarm" : "Delete \(ids.count) Alarms", role: .destructive) {
                    // Select mode ends at the tap, as the alarms go. In build
                    // 408 it waited for abera.tech's answer, and a tap on
                    // Done meanwhile turned it on again (2026-12-19).
                    selected = []
                    selecting = false
                    Task { await model.deleteRoutines(ids) }
                }
                .accessibilityIdentifier("confirm-delete-routines")
            } message: { ids in
                Text("\(ids.count == 1 ? "It is" : "They are") deleted on this phone and on abera.tech.")
            }
            .sheet(isPresented: $timer) {
                TimerSheet(model: model)
            }
            .sheet(isPresented: $adding) {
                RoutineEditor(model: model, routine: nil)
            }
            .sheet(isPresented: $settings) {
                SoundSettingsView(model: model)
            }
            .sheet(isPresented: $showingHistory) {
                HistoryView(model: model)
            }
            .sheet(item: $openedStep) { opened in
                CompletionSheet(model: model, routine: opened.routine, cycle: opened.cycle, ring: opened.ring)
            }
            .sheet(item: $delaying) { delayed in
                // The alarm as it is now, so a delay saved in the sheet shows in it.
                if let routine = model.routines.first(where: { $0.id == delayed.routineID }) {
                    DelaySheet(model: model, routine: routine, cycle: delayed.cycle)
                }
            }
            .navigationDestination(item: $checklist) { routine in
                ChecklistView(model: model, routineID: routine.id)
            }
            .sheet(item: $moving) { move in
                MakeStepSheet(model: model, child: move.child, parent: move.parent)
            }
            .sheet(item: $separating) { separating in
                RoutineEditor(model: model, routine: nil, separating: separating)
            }
            .sheet(item: $changing) { changing in
                let routine = model.routines.first { $0.id == changing.routine.id } ?? changing.routine
                ExceptionSheet(
                    editing: changing.editing, schedule: routine.schedule, routineDays: routine.days,
                    steps: routine.steps.map { .init(id: $0.id, label: $0.label, offsetMinutes: $0.offsetMinutes) },
                    others: routine.exceptions,
                    save: { exception in Task { await model.saveException(routine, exception) } },
                    delete: { id in Task { await model.deleteException(routine, id: id) } })
            }
            .sheet(
                item: $editing,
                onDismiss: {
                    // The editor saved the alarm and asked for it to go under another.
                    guard let move = pendingMove else { return }
                    pendingMove = nil
                    if let child = model.routines.first(where: { $0.id == move.child }),
                        let parent = model.routines.first(where: { $0.id == move.parent })
                    {
                        moving = Moving(child: child, parent: parent)
                    }
                }
            ) { routine in
                RoutineEditor(model: model, routine: routine) { parent in
                    pendingMove = (routine.id, parent.id)
                }
            }
        }
    }

    /// The long press on an alarm: edit, change for a while, Done or Skip,
    /// make it a step, its checklist, and delete.
    @ViewBuilder
    private func rowMenu(_ routine: Routine) -> some View {
        Button("Edit", systemImage: "pencil") { editing = routine }
        if routine.repeats {
            Button("Change for a While…", systemImage: "calendar.badge.clock") {
                changing = .new(routine)
            }
            .accessibilityIdentifier("context-change")
        }
        if case .mark(let cycle) = model.ringControls(routine, at: Date()).last {
            Button("Done for \(StepText.when(cycle.at))", systemImage: "checkmark.circle") {
                Task { await model.mark(routine, cycle: cycle, .done) }
            }
            Button("Skip \(StepText.when(cycle.at))", systemImage: "forward") {
                Task { await model.mark(routine, cycle: cycle, .skipped) }
            }
        }
        let others = model.routines.filter { $0.id != routine.id }
        if !others.isEmpty {
            Menu("Make a Step of…", systemImage: "arrow.turn.down.right") {
                ForEach(others) { parent in
                    Button(
                        "\(parent.label), \(RoutineText.time(hour: parent.hour, minute: parent.minute))"
                    ) {
                        moving = Moving(child: routine, parent: parent)
                    }
                }
            }
            .accessibilityIdentifier("make-step-of")
        }
        if !routine.steps.isEmpty {
            Button("Steps, This Time and Next", systemImage: "checklist") { checklist = routine }
                .accessibilityIdentifier("open-checklist")
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            Task { await model.deleteRoutine(routine) }
        }
        .accessibilityIdentifier("context-delete")
    }

}

struct RoutineRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    var ticking = true
    var selecting = false
    var open: () -> Void = {}

    var body: some View {
        // The switch lines up with the time, so a line under the label that
        // comes or goes never moves it. Centered on the whole row, it rose
        // about 10 pt when Saved to abera.tech went away after a switch-off,
        // and a second tap where the first one was missed it (CI, 2026-12-19).
        HStack(alignment: .routineTime) {
            // The tap that opens the editor covers the text and the space
            // beside it, never the switch. On the whole row, iOS 27 sent
            // some taps on the switch to the editor instead.
            HStack(alignment: .routineTime) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(RoutineText.time(hour: routine.hour, minute: routine.minute))
                        .font(.system(size: 44, weight: .light).monospacedDigit())
                        .alignmentGuide(.routineTime) { $0[VerticalAlignment.center] }
                    Text("\(routine.label), \(routine.repeatText)")
                        .font(.subheadline)
                    // One line at a time, swapped with no animation. In the
                    // list, an animated swap crossfaded the whole row, and
                    // Rings in drew over the sync line for a moment
                    // (2026-12-21).
                    Group {
                        if let status = model.syncStatus(routine) {
                            RoutineSyncLine(status: status)
                                .accessibilityIdentifier("routine-sync-\(routine.label)")
                        } else if routine.enabled {
                            TimelineView(Ticking.schedule(ticking)) { context in
                                let state = model.state ?? AlertsState()
                                if let clock = RingClock.text(for: routine, in: state, at: context.date) {
                                    // A ring that has rung with steps left is orange, with Rang beside it.
                                    let rang =
                                        AlarmList.underWay(routine, in: state, now: context.date, calendar: .current)
                                        != nil
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        if rang { StatusTag(status: .rang) }
                                        Text(clock)
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(rang ? Color.orange : Color.secondary)
                                    }
                                    .accessibilityIdentifier("routine-clock-\(routine.label)")
                                }
                            }
                        }
                    }
                    .transaction { $0.animation = nil }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("routine-\(routine.label)")
                Spacer()
            }
            .contentShape(Rectangle())
            // While selecting, the circle beside the row selects it, and the editor stays shut.
            .onTapGesture { if !selecting { open() } }
            .allowsHitTesting(!selecting)
            Toggle(
                "\(routine.label) on",
                isOn: Binding(
                    get: { routine.enabled },
                    set: { on in Task { await model.setRoutine(routine, enabled: on) } })
            )
            .labelsHidden()
            .disabled(selecting)
            .alignmentGuide(.routineTime) { $0[VerticalAlignment.center] }
            .accessibilityIdentifier("routine-switch-\(routine.label)")
        }
        .foregroundStyle(routine.enabled ? .primary : .secondary)
    }
}

extension VerticalAlignment {
    private enum RoutineTime: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    /// The middle of an alarm's time, where its switch sits.
    static let routineTime = VerticalAlignment(RoutineTime.self)
}

/// One small line under a routine while its change travels to abera.tech.
struct RoutineSyncLine: View {
    let status: RoutineSyncStatus

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(color)
            .symbolEffect(.pulse, isActive: status == .sending)
            .accessibilityElement(children: .combine)
    }

    private var text: String {
        switch status {
        case .sending: "Set on this phone. Sending to abera.tech."
        case .waiting: "Set on this phone. Sends when online."
        case .saved: "Saved to abera.tech."
        }
    }

    private var symbol: String {
        switch status {
        case .sending: "arrow.triangle.2.circlepath.icloud"
        case .waiting: "icloud.slash"
        case .saved: "checkmark.icloud"
        }
    }

    private var color: Color {
        switch status {
        case .sending: .secondary
        case .waiting: .orange
        case .saved: .green
        }
    }
}

enum RoutineText {
    /// "5:30 AM" or "05:30", as the phone's settings write a time.
    static func time(hour: Int, minute: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// Add or edit a routine: a time wheel, how it repeats, a label and the
/// snooze length. It repeats on days of the week, every N weeks on those
/// days, or every N minutes, hours, days, weeks, months, or years from a
/// start date. Neb asked on 2026-11-25 for a number and a unit: he could not
/// set an alarm for every 97 minutes, or every other week.
struct RoutineEditor: View {
    /// What the Repeat menu shows.
    enum RepeatChoice: Hashable {
        case once, weekdays, interval
    }

    @Bindable var model: AppModel
    let routine: Routine?
    /// A step this editor makes an alarm of its own. The fields open on
    /// the time it rings as a step, and Save takes it out of its alarm.
    let separating: RoutinesView.Separating?
    /// Called once the alarm is saved, to go on and make it a step of the alarm picked.
    let makeStepOf: (Routine) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var time: Date
    @State private var choice: RepeatChoice
    /// Weeks between ring weeks, for days of the week. 1 while the field is empty.
    @State private var weeks: Int
    /// The N of an interval, as typed: 1.5 hours. 1 while the field is empty.
    @State private var every: Double
    @State private var unit: RoutineUnit
    @State private var starts: Date
    @State private var days: Set<Int>
    @State private var label: String
    @State private var snoozeMinutes: Int
    @State private var steps: [EditableStep]
    @State private var absorbed: [Routine] = []
    @State private var stepRefusal: String?
    @State private var exceptions: [RoutineException]
    @State private var editingException: ExceptionSheet.Editing?

    init(
        model: AppModel, routine: Routine?, separating: RoutinesView.Separating? = nil,
        makeStepOf: @escaping (Routine) -> Void = { _ in }
    ) {
        self.model = model
        self.routine = routine
        self.separating = separating
        self.makeStepOf = makeStepOf
        // What the fields open on: the alarm edited, or the alarm a step would be on its own.
        let offered = separating.flatMap { RoutineChaining.proposedAlarm(for: $0.step.id, from: $0.parent) }
        let source =
            routine
            ?? offered.map {
                Routine(
                    id: UUID(), label: $0.label, hour: $0.hour, minute: $0.minute, days: $0.days,
                    enabled: $0.enabled, snoozeMinutes: $0.snoozeMinutes, repeatMode: $0.repeatMode, every: $0.every,
                    unit: $0.unit, startsOn: $0.startsOn)
            }
        let hour = source?.hour ?? 6
        let minute = source?.minute ?? 0
        _time = State(initialValue: Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? Date())
        _days = State(initialValue: Set(source?.days ?? []))
        let interval = source?.repeatMode == .interval
        let choice: RepeatChoice = interval ? .interval : (source?.days.isEmpty ?? true) ? .once : .weekdays
        _choice = State(initialValue: choice)
        _weeks = State(initialValue: interval ? 1 : max(source?.every ?? 1, 1))
        let shown = TypedInterval.shown(every: source?.every ?? 1, unit: source?.unit ?? .hours)
        _every = State(initialValue: interval ? shown.amount : 1)
        _unit = State(initialValue: interval ? shown.unit : .hours)
        _starts = State(
            initialValue: Self.date(of: source?.startsOn) ?? Calendar.current.startOfDay(for: Date()))
        _label = State(initialValue: source?.label == RoutineDraft.defaultLabel ? "" : source?.label ?? "")
        _snoozeMinutes = State(initialValue: source?.snoozeMinutes ?? 9)
        _steps = State(initialValue: source?.steps.map(EditableStep.init) ?? [])
        _exceptions = State(initialValue: routine?.exceptions ?? [])
    }

    /// What a step being separated is now, and what Save does.
    private var separatingNote: String? {
        guard let separating else { return nil }
        let parent = separating.parent
        let index = parent.steps.firstIndex { $0.id == separating.step.id } ?? 0
        let minutes = RoutineStep.cumulativeMinutes(parent.steps).dropFirst(index).first ?? 0
        return
            "\(separating.step.label) is a step of \(parent.label). It rings \(MakeStepSheet.words(minutes)) after \(parent.label). Set the time and the repeat it has as an alarm of its own. Save takes it out of \(parent.label), and the other steps keep their times."
    }

    /// Make this alarm a step of another, and delete it: only for a saved alarm.
    @ViewBuilder private var routineActions: some View {
        if let routine {
            let others = model.routines.filter { other in
                other.id != routine.id && !absorbed.contains(where: { $0.id == other.id })
            }
            if !others.isEmpty {
                Section {
                    Menu {
                        ForEach(others) { parent in
                            Button(
                                "\(parent.label), \(RoutineText.time(hour: parent.hour, minute: parent.minute))"
                            ) {
                                let draft = draft
                                let absorbed = absorbed
                                // The list holds the saved alarm on the tap, so
                                // the step sheet opens on it at once.
                                Task { await model.saveRoutine(id: routine.id, draft, absorbing: absorbed) }
                                makeStepOf(parent)
                                dismiss()
                            }
                        }
                    } label: {
                        Label("Make This Alarm a Step of…", systemImage: "arrow.turn.down.right")
                    }
                    .disabled(!draft.problems.isEmpty)
                    .accessibilityIdentifier("editor-make-step-of")
                } footer: {
                    Text("Saves this alarm, then asks when it rings as a step.")
                }
            }
            Section {
                Button("Delete Alarm", role: .destructive) {
                    Task { await model.deleteRoutine(routine) }
                    dismiss()
                }
                .accessibilityIdentifier("delete-routine")
            }
        }
    }

    /// Change on a step, from the editor. An alarm that rings once takes none.
    private var changeStep: ((EditableStep) -> Void)? {
        guard !draft.schedule.ringsOnce else { return nil }
        return { step in
            editingException = .new(
                from: CivilDate(Date(), in: .current), step: changeTargets.first { $0.id == step.id })
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let separatingNote {
                    Section {
                        Text(separatingNote)
                            .accessibilityIdentifier("separating-note")
                    }
                }
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("routine-time")
                Section {
                    Picker("Repeats", selection: $choice) {
                        Text("No repeat").tag(RepeatChoice.once)
                        Text("Days of the week").tag(RepeatChoice.weekdays)
                        Text("Every…").tag(RepeatChoice.interval)
                    }
                    .accessibilityIdentifier("routine-repeat")
                    // The days stay in reach with no repeat chosen: one tap on a day sets a weekly alarm.
                    if choice != .interval {
                        DayButtons(days: $days)
                    }
                    if choice == .weekdays {
                        EveryRow(amount: $weeks, id: "routine-weeks") {
                            Text(RoutineUnit.weeks.name(weeks))
                        }
                    }
                    if choice == .interval {
                        EveryRow(decimal: $every, id: "routine-every") {
                            Picker("Unit", selection: $unit) {
                                ForEach(RoutineUnit.allCases, id: \.self) { unit in
                                    Text(unit.name(every == 1 ? 1 : 2)).tag(unit)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .accessibilityIdentifier("routine-every-unit")
                        }
                    }
                    if choice == .interval || (choice == .weekdays && weeks > 1) {
                        // Side by side, or the date under its word when the text is large.
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Text("Starting")
                                Spacer(minLength: 8)
                                startPicker
                            }
                            VStack(alignment: .leading) {
                                Text("Starting")
                                startPicker
                            }
                        }
                    }
                    ForEach(intervalProblem.map { [$0] } ?? draft.repeatProblems, id: \.self) { problem in
                        Text(problem).foregroundStyle(.red)
                    }
                } header: {
                    Text("Repeat")
                } footer: {
                    Text(draft.repeatNote(today: CivilDate(Date(), in: .current)))
                        .accessibilityIdentifier("repeat-note")
                }
                Section {
                    TextField("Label", text: $label, prompt: Text(RoutineDraft.defaultLabel))
                        .accessibilityIdentifier("routine-label")
                    Stepper("Snooze: \(snoozeMinutes) min", value: $snoozeMinutes, in: 1...30)
                }
                StepsEditorSection(
                    steps: $steps, routineLabel: label,
                    existing: chainable, addExisting: absorb,
                    absorbed: absorbed.filter { alarm in steps.contains(where: { $0.id == alarm.id }) },
                    existingNote: chainingNote,
                    change: changeStep)
                ExceptionsSection(
                    exceptions: $exceptions, schedule: draft.schedule, steps: changeTargets,
                    editing: $editingException)
                if let stepRefusal {
                    Text(stepRefusal).foregroundStyle(.red)
                }
                ForEach(RoutineStep.problems(steps.map(\.step)), id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
                routineActions
                if let error = model.routineError {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle(separating != nil ? "Separate Alarm" : routine == nil ? "Add Alarm" : "Edit Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let draft = draft
                        let absorbed = absorbed
                        Task {
                            if let separating {
                                await model.separate(separating.step, from: separating.parent, as: draft)
                            } else {
                                // The picked alarms go only once their steps are saved.
                                await model.saveRoutine(id: routine?.id, draft, absorbing: absorbed)
                            }
                        }
                        dismiss()
                    }
                    .disabled(!draft.problems.isEmpty)
                    .accessibilityIdentifier("save-routine")
                }
            }
            .sheet(item: $editingException) { editing in
                ExceptionSheet(
                    editing: editing, schedule: draft.schedule, routineDays: days.sorted(), steps: changeTargets,
                    others: exceptions,
                    save: { exception in exceptions = RoutineException.saving(exception, in: exceptions) },
                    delete: { id in exceptions.removeAll { $0.id == id } })
            }
            .onAppear { model.clearRoutineError() }
            // A day tapped with no repeat chosen makes it days of the week.
            // The last day taken off makes it no repeat again.
            .onChange(of: days) { _, chosen in
                if choice == .once, !chosen.isEmpty { choice = .weekdays }
                if choice == .weekdays, chosen.isEmpty { choice = .once }
            }
            .onChange(of: choice) { _, chosen in
                if chosen == .once, !days.isEmpty { days = [] }
            }
        }
    }

    /// The alarms that can be added as steps: none while this one repeats
    /// by interval, and never one that does.
    private var chainable: [Routine] {
        guard choice != .interval else { return [] }
        return model.routines.filter { alarm in
            alarm.id != routine?.id && RoutineChaining.canChain(alarm)
                && !absorbed.contains(where: { $0.id == alarm.id })
        }
    }

    /// Why no existing alarm is offered as a step, when there is one to offer.
    private var chainingNote: String? {
        guard choice == .interval, model.routines.contains(where: { $0.id != routine?.id }) else { return nil }
        return RoutineChaining.intervalReason
    }

    private var startPicker: some View {
        DatePicker("Starting", selection: $starts, displayedComponents: .date)
            .labelsHidden()
            .accessibilityIdentifier("routine-starts")
    }

    /// Midnight on a "yyyy-MM-dd" date in the phone's zone. Nil when it is not one.
    /// The steps a change can be for, as the change sheet names them.
    private var changeTargets: [ExceptionSheet.Target] {
        steps.map { step in
            ExceptionSheet.Target(
                id: step.id, label: step.label.isEmpty ? RoutineStep.defaultLabel : step.label,
                offsetMinutes: step.after.minutes)
        }
    }

    private static func date(of text: String?) -> Date? {
        guard let text, let day = CivilDate(iso: text) else { return nil }
        return Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
    }

    /// Puts an existing alarm into the steps at the time it rings.
    private func absorb(_ alarm: Routine) {
        let current = self.draft
        let shape = Routine(
            id: routine?.id ?? UUID(), label: label, hour: current.hour, minute: current.minute, days: current.days,
            steps: steps.map(\.step), repeatMode: current.repeatMode, every: current.every, unit: current.unit,
            startsOn: current.startsOn)
        switch RoutineChaining.subordinate(alarm, under: shape) {
        case .success(let made):
            steps = made.steps.map(EditableStep.init)
            absorbed.append(alarm)
            stepRefusal = nil
        case .failure(let refusal):
            stepRefusal = refusal.message
        }
    }

    private var draft: RoutineDraft {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        var draft = RoutineDraft(
            label: label, hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: [],
            enabled: routine?.enabled ?? separating?.parent.enabled ?? true, snoozeMinutes: snoozeMinutes,
            steps: steps.map(\.step))
        // An edit sends the whole list, so a deleted one goes. A new alarm sends one only when it has any.
        // A deleted step takes its changes with it.
        let kept = exceptions.filter { change in change.stepID.map { id in steps.contains { $0.id == id } } ?? true }
        draft.exceptions = routine != nil || !kept.isEmpty ? kept : nil
        let start = CivilDate(starts, in: .current).iso
        // A day just tapped counts at once, before the menu follows it.
        let shown: RepeatChoice = choice == .once && !days.isEmpty ? .weekdays : choice
        switch shown {
        case .once:
            break
        case .weekdays:
            draft.days = days.sorted()
            draft.every = weeks
            draft.startsOn = weeks > 1 ? start : nil
        case .interval:
            // 1.5 hours goes as 90 minutes. One abera.tech cannot store goes
            // as 0, which Save refuses.
            let typed = TypedInterval(every, unit)
            draft.repeatMode = .interval
            draft.every = typed.problem == nil ? typed.every : 0
            draft.unit = typed.unit
            draft.startsOn = start
        }
        return draft
    }

    /// Why the interval typed cannot be stored, such as 1.5 days.
    private var intervalProblem: String? {
        choice == .interval ? TypedInterval(every, unit).problem : nil
    }
}

/// "Every", a typed number, and its unit: "Every 97 minutes". On one line
/// at the standard text sizes, the number and unit under the word at the
/// accessibility sizes, and each on its own line at the three largest.
///
/// The layout follows the text size alone. It was a ViewThatFits. At
/// Accessibility L, clearing the number made the unit read "hours", one
/// letter wider than "hour", the row changed layout, the new field had no
/// keyboard, and the digits typed next went nowhere (CI, 2026-11-30). The
/// one-line layout also broke "hour" into "hou" and "r".
struct EveryRow<Trailing: View>: View {
    @Binding var amount: Double
    /// Takes a decimal, with the region's mark: every 1.5 hours.
    let decimal: Bool
    let id: String
    let unit: Trailing
    /// What the field shows. Empty is 1, shown as a grey 1, so a typed
    /// number replaces it and never lands beside a 1 already there.
    @State private var text: String
    /// Wide enough for 999 at the text size in use, or 16.65.
    @ScaledMetric(relativeTo: .body) private var wholeWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var decimalWidth: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var textSize

    /// Whole numbers: every 2 weeks.
    init(amount: Binding<Int>, id: String, @ViewBuilder unit: () -> Trailing) {
        self.init(
            amount: Binding(get: { Double(amount.wrappedValue) }, set: { amount.wrappedValue = Int($0) }),
            decimal: false, id: id, unit: unit)
    }

    /// A decimal: every 1.5 hours.
    init(decimal: Binding<Double>, id: String, @ViewBuilder unit: () -> Trailing) {
        self.init(amount: decimal, decimal: true, id: id, unit: unit)
    }

    private init(amount: Binding<Double>, decimal: Bool, id: String, @ViewBuilder unit: () -> Trailing) {
        _amount = amount
        self.decimal = decimal
        _text = State(initialValue: amount.wrappedValue == 1 ? "" : DecimalAmount.text(amount.wrappedValue))
        self.id = id
        self.unit = unit()
    }

    /// Wider only once a mark is typed. A fixed wide field squeezed the
    /// unit at XXXL text, and "months" wrapped beside 999 (CI, 2026-12-16).
    private var fieldWidth: CGFloat {
        decimal && text.contains(where: { !$0.isWholeNumber }) ? decimalWidth : wholeWidth
    }

    var body: some View {
        if textSize >= .accessibility3 {
            VStack(alignment: .leading) {
                Text("Every")
                field
                unit
            }
        } else if textSize.isAccessibilitySize {
            VStack(alignment: .leading) {
                Text("Every")
                HStack {
                    field
                    unit
                    Spacer(minLength: 0)
                }
            }
        } else {
            HStack {
                Text("Every")
                field
                unit
                Spacer(minLength: 0)
            }
        }
    }

    private var field: some View {
        TextField("Every", text: $text, prompt: Text("1"))
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.trailing)
            // Plain, as every other number field in the editor. The bordered
            // box drew solid black in dark mode with a dim number (2026-12-15).
            .frame(width: fieldWidth)
            .accessibilityIdentifier("\(id)-amount")
            .onChange(of: text) { _, typed in
                // Digits only, four at most, so a paste of "30 min" keeps
                // 30. With a decimal, one mark and two places after it.
                let kept =
                    decimal
                    ? DecimalAmount.clean(String(typed.prefix(8))) : String(typed.filter(\.isWholeNumber).prefix(4))
                if kept != typed { text = kept }
                amount = kept.isEmpty ? 1 : decimal ? DecimalAmount.value(kept) : Double(kept) ?? 1
            }
    }
}

/// Seven round buttons, Monday to Sunday, as ISO weekdays 1 to 7.
struct DayButtons: View {
    @Binding var days: Set<Int>
    var idPrefix = "day"
    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]
    private static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    /// The circle grows with the text up to 44 pt, the most seven circles
    /// can take in a row on an iPhone. The letter stops growing at
    /// Accessibility M, where it still fits the circle. At Accessibility
    /// XXXL the letters ran past 36 pt circles (2026-12-15). VoiceOver
    /// reads each day's full name.
    @ScaledMetric(relativeTo: .headline) private var scaledSide: CGFloat = 36
    private var side: CGFloat { min(scaledSide, 44) }

    var body: some View {
        HStack {
            ForEach(1...7, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    if on { days.remove(day) } else { days.insert(day) }
                } label: {
                    Text(Self.letters[day - 1])
                        .font(.headline)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(width: side, height: side)
                        .background(on ? Color.accentColor : Color.secondary.opacity(0.15), in: Circle())
                        .foregroundStyle(on ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.names[day - 1])
                .accessibilityValue(on ? "On" : "Off")
                .accessibilityIdentifier("\(idPrefix)-\(day)")
                if day < 7 { Spacer(minLength: 0) }
            }
        }
    }
}

/// "Deleted Wake" and Undo, above the tab bar for 10 seconds after a
/// delete. Undo makes the alarm again with its steps.
struct UndoDeleteBar: View {
    @Bindable var model: AppModel
    let deleted: AppModel.Deleted

    var body: some View {
        HStack(spacing: 12) {
            Text(deleted.text)
                .foregroundStyle(.white)
                .accessibilityIdentifier("deleted-text")
            Spacer(minLength: 0)
            Button {
                Task { await model.undoDelete() }
            } label: {
                Text("Undo").fontWeight(.semibold).lineLimit(1).fixedSize()
            }
            .buttonStyle(.borderless)
            .tint(.yellow)
            .accessibilityIdentifier("undo-delete")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.85), in: Capsule())
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task(id: deleted.at) {
            try? await Task.sleep(for: .seconds(AppModel.undoSeconds))
            model.forgetDeleted(deleted)
        }
    }
}

/// The changes an alarm holds now or later, one line each under its row,
/// so an alarm marked with a change says so in the list. A tap opens the
/// change. Neb asked on 2026-12-17 to mark an alarm or a step with a change
/// in the Alarms tab.
struct ChangeNotes: View {
    let routine: Routine
    let open: (RoutineException) -> Void

    var body: some View {
        let today = CivilDate(Date(), in: .current)
        ForEach(routine.exceptions.filter { ($0.end ?? today) >= today }) { exception in
            Button {
                open(exception)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(name(exception)): \(exception.shownBehavior)")
                        Text(exception.lastsText).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                } icon: {
                    Image(systemName: "calendar.badge.clock").foregroundStyle(.indigo)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 20)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("change-note-\(routine.label)-\(exception.from)")
        }
    }

    private func name(_ exception: RoutineException) -> String {
        guard let id = exception.stepID else { return "Changed" }
        return routine.steps.first { $0.id == id }?.label ?? "A removed step"
    }
}
