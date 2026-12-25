import AlarmCore
import SwiftUI

/// Where an alarm row sits. The row is the same on both tabs. Alarms adds
/// its list's own extras: the on/off switch, Delete, selection, and the
/// alarm's changes listed under it.
enum AlarmRowPlace {
    case agenda, alarms
}

/// What the row's taps open. The tab holds the sheets.
struct AlarmRowActions {
    var edit: () -> Void
    /// The Delay sheet for one ring.
    var delay: (RoutineCycle) -> Void
    /// Change for a While, for the alarm (nil) or one step.
    var change: (RoutineStep?) -> Void
    /// A step's note or photo.
    var openStep: (RoutineCycle, RoutineCycle.StepRing) -> Void
    /// Makes a step an alarm of its own.
    var separate: (RoutineStep) -> Void = { _ in }
    /// Move to… or Copy to… another alarm, or another place in this one.
    var place: (RoutineStep, StepMoves.Kind) -> Void = { _, _ in }
    /// Steps, This Time and Next.
    var checklist: (() -> Void)?
    /// Alarms only: Delete, by a swipe and in the menu.
    var delete: (() -> Void)?
    /// Alarms only: a change listed under the alarm, opened to edit.
    var openChange: ((RoutineException) -> Void)?
}

/// The one view that draws an alarm, on the Agenda and on the Alarms tab
/// alike. Neb chose option C on 2026-12-21: each alarm is one line with ⋯
/// for every action, and only the ring under way or next gets Done, Skip,
/// and Delay as buttons, on one slim line. A tap on the line opens the
/// editor and the chevron opens the steps (option B, 2026-12-23). He had said at 20:20 on 2026-12-19 that the Day view
/// could not collapse steps, that each alarm took too much room, and that
/// the same alarm had different actions on the two tabs.
/// `scripts/check-alarm-row.sh` fails if a second view draws an alarm.
struct AlarmRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    /// The ring the row is about: the day's ring on the Agenda, the ring
    /// the list shows on Alarms.
    let cycle: RoutineCycle?
    let place: AlarmRowPlace
    let actions: AlarmRowActions
    /// The Agenda's changed ring: its usual time.
    var normal: Date?
    /// What clashes with the ring, and with each step by the step ring's key.
    var conflicts: [DayConflict] = []
    var stepConflicts: [String: [DayConflict]] = [:]
    var conflictID = ""
    /// False when the ring is silenced: off, or skipped.
    var sounds = true
    var ticking = true
    /// Alarms' Select mode: the circle that selects the alarm.
    var selection: (on: Bool, toggle: () -> Void)?
    /// Alarms' Make a Step of… menu.
    var others: [Routine] = []
    var makeStep: (Routine) -> Void = { _ in }

    private var now: Date { Date() }
    private var selecting: Bool { selection != nil }

    /// At the accessibility text sizes the time sits above the name. Beside
    /// it, at Accessibility L, the name had about 60 pt and "Gym" broke
    /// into "Gy" and "m" (simulator, 2026-12-21).
    @Environment(\.dynamicTypeSize) private var typeSize
    private var stacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        header
        if place == .alarms, !selecting, let openChange = actions.openChange {
            ChangeNotes(routine: routine, open: openChange)
        }
        if !selecting, let cycle, !routine.steps.isEmpty,
            model.stepsOpen(routine, cycle: cycle, at: now, flagged: !stepConflicts.isEmpty)
        {
            AlarmStepRows(
                model: model, routine: routine, cycle: cycle, place: place, ticking: ticking,
                conflicts: stepConflicts, conflictID: conflictID, actions: actions)
        }
    }

    // MARK: The line

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if stacked {
                // At the accessibility sizes the line takes the row's whole
                // width and the controls sit on their own line under it.
                // Beside them, at the largest size, the line had 136 pt and
                // a word broke across two lines (CI, 2026-12-21).
                line
                    .contentShape(Rectangle())
                    .onTapGesture { if !selecting { tapLine() } }
                    .allowsHitTesting(!selecting)
                HStack(alignment: .center, spacing: 10) {
                    controls
                }
            } else {
                // The controls line up with the top of the line, so a status line
                // under it that comes or goes never moves the switch (2026-12-19).
                HStack(alignment: .top, spacing: 10) {
                    selectionButton
                    line
                        .contentShape(Rectangle())
                        .onTapGesture { if !selecting { tapLine() } }
                        .allowsHitTesting(!selecting)
                    rowButtons
                    alarmSwitch
                }
            }
            // Under the line at full width: beside the switch it wrapped one
            // word to a line (simulator, 2026-12-21).
            if place == .alarms {
                underName(status)
            } else {
                underName(heardLine)
            }
            if !selecting {
                if let marked {
                    markLine(marked.cycle, marked.outcome)
                }
                if let ring, isCurrent(ring) {
                    strip(ring)
                }
                ForEach(conflicts, id: \.self) { conflict in
                    if let cycle {
                        ConflictBox(
                            model: model, routine: routine, cycle: cycle, at: cycle.at, conflict: conflict,
                            id: conflictID, change: { _, _ in actions.change(nil) })
                    }
                }
            }
        }
        .foregroundStyle(routine.enabled ? .primary : .secondary)
        .swipeActions {
            if let delete = actions.delete {
                Button("Delete", role: .destructive, action: delete)
            }
        }
        // A swipe right changes the alarm for a while, and shows or hides its steps.
        .swipeActions(edge: .leading) {
            if routine.repeats {
                Button("Change") { actions.change(nil) }
                    .tint(.indigo)
            }
            if !routine.steps.isEmpty, cycle != nil {
                Button(open ? "Hide Steps" : "Show Steps") { toggle() }
                    .tint(.blue)
            }
        }
        .contextMenu { menuItems(context: true) }
    }

    /// Select mode's circle, then ⋯, the steps arrow, and the switch, on
    /// their own line at the accessibility sizes.
    @ViewBuilder
    private var controls: some View {
        selectionButton
        rowButtons
        Spacer(minLength: 0)
        alarmSwitch
    }

    @ViewBuilder
    private var selectionButton: some View {
        if let selection {
            Button(action: selection.toggle) {
                Image(systemName: selection.on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selection.on ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(selection.on ? "Selected \(routine.label)" : "Select \(routine.label)")
            .accessibilityIdentifier("select-routine-\(routine.label)")
        }
    }

    @ViewBuilder
    private var rowButtons: some View {
        if !selecting {
            more
            if !routine.steps.isEmpty, cycle != nil { stepsButton }
        }
    }

    /// The Agenda: "Heard at 06:51" once the ring was stopped, anywhere,
    /// or "Rang unheard at 06:45" once its stop window ended with no stop.
    /// A fact from the same record the Alarms tab reads, never a status
    /// (Neb's pick A, 2026-12-22).
    @ViewBuilder
    private var heardLine: some View {
        if let cycle {
            TimelineView(Ticking.schedule(ticking)) { context in
                if let text = cycle.heardText(in: model.state ?? AlertsState(), now: context.date, calendar: .current) {
                    Text(text)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("\(lineID)-heard")
                }
            }
        }
    }

    @ViewBuilder
    private var alarmSwitch: some View {
        if place == .alarms {
            Toggle(
                "\(routine.label) on",
                isOn: Binding(
                    get: { routine.enabled },
                    set: { on in Task { await model.setRoutine(routine, enabled: on) } })
            )
            .labelsHidden()
            .disabled(selecting)
            .accessibilityIdentifier("routine-switch-\(routine.label)")
        }
    }

    /// The time, the alarm, and one line under it.
    private var line: some View {
        // The line reads as one element that holds still. The status under
        // it ticks as its own element: a line rebuilt each second made each
        // UI test about 10 times slower (simulator, 2026-12-21).
        lineContent
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lineWords)
            .accessibilityIdentifier(lineID)
    }

    /// A delayed ring names the time it was planned for, and whether that
    /// time rang. On 2026-12-19 "Delayed 30 min" alone left Neb thinking
    /// one alarm had rung twice for no reason.
    private var delayWords: String? {
        ring?.delayText(in: routine, state: model.state ?? AlertsState(), now: Date(), calendar: .current)
    }

    /// "07:30, wake up, Every day, 5 steps, Delayed 10 min".
    private var lineWords: String {
        var words = [timeText, routine.label, summary]
        if let delayWords { words.append(delayWords) }
        if let normal { words.append("Changed. Normally \(DayText.time(normal)).") }
        return words.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var lineContent: some View {
        Group {
            if stacked {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timeText)
                            .font(.body.monospacedDigit().weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        names
                    }
                    Spacer(minLength: 4)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    timeColumn(
                        Text(timeText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7))
                    names
                    Spacer(minLength: 4)
                }
            }
        }
        .opacity(sounds ? 1 : 0.55)
    }

    /// The name and the words under it.
    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Whole, on as many lines as it takes. On Alarms, beside the
            // menu, the arrow, and the switch, "take out trash and recycle
            // bins" ended in "..." (simulator, 2026-12-21).
            Text(routine.label)
                .strikethrough(!sounds)
                .fixedSize(horizontal: false, vertical: true)
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let delayWords {
                Text(delayWords)
                    .font(.caption)
                    .foregroundStyle(.blue)
            }
            if let normal {
                Text("Changed. Normally \(DayText.time(normal)).")
                    .font(.caption)
                    .foregroundStyle(.blue)
            }
        }
    }

    /// Alarms: the line that says a change is on its way to abera.tech, or
    /// when the alarm rings next.
    @ViewBuilder
    private var status: some View {
        // One line at a time, swapped with no animation. In the list, an
        // animated swap crossfaded the whole row, and Rings in drew over the
        // sync line for a moment (2026-12-21).
        Group {
            if let status = model.syncStatus(routine) {
                RoutineSyncLine(status: status)
                    .accessibilityIdentifier("routine-sync-\(routine.label)")
            } else if routine.enabled {
                TimelineView(Ticking.schedule(ticking)) { context in
                    let state = model.state ?? AlertsState()
                    if let clock = RingClock.text(for: routine, in: state, at: context.date) {
                        // A ring that has rung with steps left is orange, with Rang beside it.
                        // Once heard it is a plain fact, "Heard at 06:51", and no status (Neb's
                        // pick A, 2026-12-22).
                        let underWay = AlarmList.underWay(routine, in: state, now: context.date, calendar: .current)
                        let rang = underWay.map { state.stop(of: $0.key) == nil } ?? false
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if rang { StatusTag(status: .rang) }
                            Text(clock)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(rang ? Color.orange : Color.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("routine-clock-\(routine.label)")
                    }
                }
            }
        }
        .transaction { $0.animation = nil }
    }

    /// The chevron that opens and closes the steps.
    private var stepsButton: some View {
        Button(action: toggle) {
            Image(systemName: "chevron.right")
                .rotationEffect(.degrees(open ? 90 : 0))
                .foregroundStyle(.secondary)
                .frame(minWidth: 32, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(open ? "Hide steps of \(routine.label)" : "Show steps of \(routine.label)")
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(place == .alarms ? "steps-toggle-\(routine.label)" : "\(lineID)-steps")
    }

    /// ⋯: every action on the alarm, on both tabs.
    private var more: some View {
        Menu {
            menuItems(context: false)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .frame(minWidth: 32, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("More for \(routine.label)")
        .accessibilityIdentifier("\(lineID)-more")
    }

    @ViewBuilder
    private func menuItems(context: Bool) -> some View {
        if let ring, ring.outcome(in: model.state ?? AlertsState()) == nil {
            Button("Done for \(StepText.when(ring.at))", systemImage: "checkmark.circle") {
                Task { await model.mark(routine, cycle: ring, .done) }
            }
            .accessibilityIdentifier("menu-done")
            Button("Skip \(StepText.when(ring.at))", systemImage: "forward") {
                Task { await model.mark(routine, cycle: ring, .skipped) }
            }
            .accessibilityIdentifier("menu-skip")
            Button("Delay…", systemImage: "clock.arrow.circlepath") { actions.delay(ring) }
                .accessibilityIdentifier("menu-delay")
        }
        if let marked {
            Button("Undo \(marked.outcome.status == .done ? "Done" : "Skip")", systemImage: "arrow.uturn.backward") {
                Task { await model.unmark(routine, cycle: marked.cycle) }
            }
            .accessibilityIdentifier("menu-undo")
        }
        if routine.repeats {
            Button("Change for a While…", systemImage: "calendar.badge.clock") { actions.change(nil) }
                .accessibilityIdentifier(context ? "context-change" : "menu-change")
        }
        Button("Edit", systemImage: "pencil", action: actions.edit)
            .accessibilityIdentifier("menu-edit")
        if !routine.steps.isEmpty, cycle != nil {
            Button(open ? "Hide Steps" : "Show Steps", systemImage: "list.bullet.indent") { toggle() }
            if let checklist = actions.checklist {
                Button("Steps, This Time and Next", systemImage: "checklist", action: checklist)
                    .accessibilityIdentifier("open-checklist")
            }
        }
        if !others.isEmpty {
            Menu("Make a Step of…", systemImage: "arrow.turn.down.right") {
                ForEach(others) { parent in
                    Button("\(parent.label), \(RoutineText.time(hour: parent.hour, minute: parent.minute))") {
                        makeStep(parent)
                    }
                }
            }
            .accessibilityIdentifier("make-step-of")
        }
        if let delete = actions.delete {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                .accessibilityIdentifier(context ? "context-delete" : "menu-delete")
        }
    }

    // MARK: Done, Skip, and Delay

    /// One slim line of buttons, for the ring under way or next. Each has a
    /// 44 pt hit region around a smaller shape.
    private func strip(_ ring: RoutineCycle) -> some View {
        // Under the name when it fits, else from the row's edge, and one
        // per line at the largest text. At Accessibility L the indented
        // line ran 0.7 pt past the screen (simulator, 2026-12-21).
        ViewThatFits(in: .horizontal) {
            underName(HStack(spacing: 8) { stripButtons(ring) })
            HStack(spacing: 8) { stripButtons(ring) }
            VStack(alignment: .leading, spacing: 4) { stripButtons(ring) }
        }
    }

    @ViewBuilder
    private func stripButtons(_ ring: RoutineCycle) -> some View {
        stripButton("Done", .green, id: "done") { Task { await model.mark(routine, cycle: ring, .done) } }
        stripButton("Skip", .orange, id: "skip") { Task { await model.mark(routine, cycle: ring, .skipped) } }
        stripButton("Delay", .blue, id: "delay") { actions.delay(ring) }
    }

    private func stripButton(_ title: String, _ tint: Color, id: String, action: @escaping () -> Void) -> some View {
        // Words alone, which a button never trades for its icon. Build 234
        // showed Done and Skip as icons only on Neb's iPhone (2026-11-21).
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(tint)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityIdentifier(ids(id))
    }

    /// What a Done or Skip left, with Undo. A skipped ring's steps fold
    /// under one line that says none of them rings, and a tap shows them
    /// (Neb's pick 5A, 2026-12-22).
    private func markLine(_ cycle: RoutineCycle, _ outcome: RoutineOutcome) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            markLabel(cycle, outcome)
            if outcome.status == .skipped, !cycle.steps.isEmpty {
                // The steps that would have rung that time. The tap opens them
                // where the row lists that ring: the Agenda's day. On Alarms
                // the row has moved on to the next ring, so the line only says it.
                let words = Self.foldWords(cycle.steps.count)
                if cycle.key == self.cycle?.key {
                    let open = model.stepsOpen(routine, cycle: cycle, at: now)
                    Button {
                        model.toggleSteps(routine, cycle: cycle, at: now)
                    } label: {
                        HStack {
                            Text(words)
                            Spacer()
                            Image(systemName: open ? "chevron.down" : "chevron.right")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .padding(.leading, 20)
                    .accessibilityLabel(open ? "Hide steps" : words)
                    .accessibilityIdentifier(ids("skipped-steps"))
                } else {
                    Text(words)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                        .accessibilityIdentifier(ids("skipped-steps"))
                }
            }
        }
    }

    /// "7 steps, none will ring".
    static func foldWords(_ count: Int) -> String {
        count == 1 ? "1 step, it will not ring" : "\(count) steps, none will ring"
    }

    private func markLabel(_ cycle: RoutineCycle, _ outcome: RoutineOutcome) -> some View {
        HStack {
            Label(
                outcome.status == .done ? "Done for \(StepText.when(cycle.at))" : "Skipped \(StepText.when(cycle.at))",
                systemImage: outcome.status == .done ? "checkmark.circle.fill" : "forward.fill"
            )
            .font(.subheadline)
            .foregroundStyle(outcome.status == .done ? Color.green : Color.orange)
            // One element. iOS 26.5 read the icon apart, as "Selected" (CI, 2026-11-21).
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(ids("mark"))
            Spacer()
            Button {
                Task { await model.unmark(routine, cycle: cycle) }
            } label: {
                Text("Undo").lineLimit(1).fixedSize().frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier(ids("undo"))
        }
        .padding(.leading, 20)
    }

    // MARK: State

    /// The ring that Done, Skip, and Delay act on.
    private var ring: RoutineCycle? {
        guard routine.enabled else { return nil }
        switch place {
        case .agenda:
            return cycle
        case .alarms:
            for control in model.ringControls(routine, at: now) {
                if case .mark(let cycle) = control { return cycle }
            }
            return nil
        }
    }

    /// The ring marked Done or Skipped, kept with its Undo for 12 hours.
    private var marked: (cycle: RoutineCycle, outcome: RoutineOutcome)? {
        guard routine.enabled, let state = model.state else { return nil }
        switch place {
        case .agenda:
            guard let cycle, let outcome = cycle.outcome(in: state) else { return nil }
            return (cycle, outcome)
        case .alarms:
            for control in model.ringControls(routine, at: now) {
                if case .marked(let cycle, let outcome) = control { return (cycle, outcome) }
            }
            return nil
        }
    }

    private func isCurrent(_ ring: RoutineCycle) -> Bool {
        ring.outcome(in: model.state ?? AlertsState()) == nil && model.currentRings(at: now).contains(ring.key)
    }

    private var open: Bool {
        guard let cycle else { return false }
        return model.stepsOpen(routine, cycle: cycle, at: now, flagged: !stepConflicts.isEmpty)
    }

    private func toggle() {
        guard let cycle else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            model.toggleSteps(routine, cycle: cycle, at: now, flagged: !stepConflicts.isEmpty)
        }
    }

    /// A tap on the line opens the alarm's editor, on both tabs. The
    /// chevron opens and closes the steps. Neb chose this (option B) on
    /// 2026-12-23, after he could not open "wake up" or "night routine"
    /// to edit them: under option C a tap on an alarm with steps opened
    /// its steps.
    private func tapLine() {
        actions.edit()
    }

    /// The time column, as wide as the widest time this phone writes
    /// ("22:58" or "10:58 PM"), so every name starts at the same place. A
    /// fixed 76 pt left the name about 100 pt on Alarms (2026-12-21). At the
    /// largest text it stops at 110 pt and the time shrinks to fit.
    private func timeColumn<V: View>(_ time: V) -> some View {
        UpTo(width: 110) {
            ZStack(alignment: .leading) {
                ForEach([10, 22], id: \.self) { hour in
                    Text(RoutineText.time(hour: hour, minute: 58))
                        .lineLimit(1)
                        .fixedSize()
                        .hidden()
                }
                time
            }
            .font(.body.monospacedDigit().weight(.semibold))
        }
    }

    /// A line under the name, starting where the name starts.
    @ViewBuilder
    private func underName<V: View>(_ content: V) -> some View {
        if stacked {
            content
        } else {
            HStack(alignment: .top, spacing: 10) {
                timeColumn(EmptyView())
                    .frame(height: 0)
                    .accessibilityHidden(true)
                content
            }
        }
    }

    private var timeText: String {
        if let cycle { return DayText.time(cycle.at) }
        return RoutineText.time(hour: routine.hour, minute: routine.minute)
    }

    /// "Every day, 5 steps, 1 of 5 done, 1 skipped". The count is of this ring's
    /// steps: one that sits it out cannot be done.
    private var summary: String {
        // The Agenda's day heading already says when it rings.
        var text = place == .alarms ? routine.repeatText : ""
        guard !routine.steps.isEmpty else { return text.isEmpty ? "Alarm" : text }
        let rings = cycle?.steps ?? []
        let total = cycle == nil ? routine.steps.count : rings.count
        // A skipped step is answered but not done (Neb's pick 1A, 2026-12-22).
        let answers = cycle == nil ? [] : rings.compactMap { model.completion(routine, $0) }
        let skipped = answers.filter(\.skipped).count
        let done = answers.count - skipped
        var parts = text.isEmpty ? [] : [text]
        parts.append("\(total) step\(total == 1 ? "" : "s")")
        if done > 0 || skipped > 0 || open { parts.append("\(done) of \(total) done") }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        text = parts.joined(separator: ", ")
        return text
    }

    /// "routine-Wake" on Alarms, "day-ring-Wake-<stamp>" on the Agenda, so
    /// a test names the row it means.
    private var lineID: String {
        switch place {
        case .alarms: "routine-\(routine.label)"
        case .agenda: "day-ring-\(routine.label)-\(cycle?.stamp ?? "")"
        }
    }

    /// "ring-done-Wake" on Alarms, "day-ring-Wake-<stamp>-done" on the Agenda.
    private func ids(_ what: String) -> String {
        switch place {
        case .alarms: "ring-\(what)-\(routine.label)"
        case .agenda: "\(lineID)-\(what)"
        }
    }
}

/// An alarm's steps for one ring, indented under it, on both tabs. The
/// circle checks a step off in one tap. A tap on the step adds a note or a
/// photo. Its ⋯ changes it for a while, moves it, makes it an alarm of its
/// own, or deletes it. Holding a step lifts it, to drag among its alarm's
/// steps (Neb, 2026-12-13).
struct AlarmStepRows: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    let place: AlarmRowPlace
    var ticking = true
    var conflicts: [String: [DayConflict]] = [:]
    var conflictID = ""
    let actions: AlarmRowActions

    /// "" on Alarms, "day-" on the Agenda.
    private var prefix: String { place == .agenda ? "day-" : "" }
    /// The step whose name is a text field on its row, if any.
    @State private var renaming: UUID?

    var body: some View {
        let rings = Dictionary(cycle.steps.map { ($0.step.id, $0) }, uniquingKeysWith: { first, _ in first })
        ForEach(routine.steps) { step in
            if let ring = rings[step.id] {
                row(ring)
            } else {
                resting(step)
            }
        }
        .onMove { source, destination in
            guard let from = source.first, source.count == 1 else { return }
            Task { await model.moveStep(in: routine, from: from, to: destination) }
        }
    }

    /// A step that sits this ring out, such as tretinoin on a night serum
    /// night: no circle to check, and the day it rings next. Neb said on
    /// 2026-11-29 that he could not see his two routines had become one.
    private func resting(_ step: RoutineStep) -> some View {
        let day = cycle.plannedDay(calendar: .current) ?? cycle.at
        return HStack(alignment: .top) {
            Image(systemName: "circle.dashed")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                StepNameText(
                    label: step.label, struck: false, renaming: renamingBinding(step),
                    id: "\(prefix)\(step.label)-\(cycle.stamp)"
                ) { name in
                    Task { await model.renameStep(step, in: routine, to: name) }
                }
                Text("Not this time. \(step.restingWords(on: day) ?? "")")
                    .font(.caption)
            }
            .accessibilityElement(children: renaming == step.id ? .contain : .combine)
            .accessibilityIdentifier("\(prefix)resting-step-\(step.label)-\(cycle.stamp)")
            Spacer()
            // The same button as a step that rings this time, so a resting
            // step can move, separate, or go (Neb, 2026-12-03).
            Menu {
                Button("Rename", systemImage: "pencil") { renaming = step.id }
                    .accessibilityIdentifier("menu-rename-step")
                moveButtons(step)
                placeButtons(step)
                Button("Make a Separate Alarm", systemImage: "arrow.uturn.left") { actions.separate(step) }
                Button("Delete Step", systemImage: "trash", role: .destructive) {
                    Task { await model.delete(.step(step, of: routine)) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("More for \(step.label)")
            .accessibilityIdentifier("\(prefix)more-resting-step-\(step.label)-\(cycle.stamp)")
        }
        .padding(.leading, 28)
        .foregroundStyle(.secondary)
    }

    /// Whether this ring is marked Done or Skipped: its open steps ring no more.
    private var answered: Bool { cycle.outcome(in: model.state ?? AlertsState()) != nil }

    private func row(_ ring: RoutineCycle.StepRing) -> some View {
        let done = model.completion(routine, ring)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Button {
                    Task { await model.tapCircle(routine, cycle: cycle, step: ring.step) }
                } label: {
                    TimelineView(Ticking.schedule(ticking)) { context in
                        let status = StepText.status(ring, done: done, answered: answered, now: context.date)
                        Image(systemName: StepText.symbol(done))
                            .font(.title2)
                            .foregroundStyle(StepText.color(status, idle: .secondary))
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(StepText.circleLabel(done, ring.step.label))
                .accessibilityIdentifier("\(prefix)check-\(ring.step.label)-\(cycle.stamp)")
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        StepNameText(
                            label: ring.step.label, struck: done != nil,
                            renaming: renamingBinding(ring.step), id: "\(prefix)\(ring.step.label)-\(cycle.stamp)"
                        ) { name in
                            Task { await model.renameStep(ring.step, in: routine, to: name) }
                        }
                        TimelineView(Ticking.schedule(ticking)) { context in
                            let status = StepText.status(ring, done: done, answered: answered, now: context.date)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                StatusTag(status: status)
                                Text(StepText.line(ring: ring, done: done, answered: answered, now: context.date))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(StepText.color(status, idle: .secondary))
                            }
                        }
                        if let change = routine.stepChange(ring.step.id, forStamp: cycle.stamp) {
                            Text("Changed: \(change.behaviorText.lowercased()), \(change.lastsText.lowercased())")
                                .font(.caption)
                                .foregroundStyle(.blue)
                        }
                    }
                    // The field stays its own element while it is open, so
                    // VoiceOver and a UI test reach it.
                    .accessibilityElement(children: renaming == ring.step.id ? .contain : .combine)
                    .accessibilityIdentifier("\(prefix)step-\(ring.step.label)-\(cycle.stamp)")
                    Spacer()
                    // Undo stays on the line while the step is skipped, as on
                    // an alarm's Skip (Neb's pick 1A, 2026-12-22).
                    if done?.skipped == true {
                        Button("Undo") { Task { await model.undoStep(routine, cycle: cycle, step: ring.step) } }
                            .buttonStyle(.borderless)
                            .font(.callout)
                            // The row's own style is primary. Undo reads as a button in blue.
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Undo skip of \(ring.step.label)")
                            .accessibilityIdentifier("\(prefix)undo-skip-\(ring.step.label)-\(cycle.stamp)")
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { if renaming != ring.step.id { actions.openStep(cycle, ring) } }
                // In view on the row: Neb could not find the swipe or the long
                // press that separate and delete a step (2026-12-02).
                Menu {
                    // Rename makes the name a field on the row, as Files does
                    // (Neb chose the menu over a pencil on each row, 2026-12-19).
                    Button("Rename", systemImage: "pencil") { renaming = ring.step.id }
                        .accessibilityIdentifier("menu-rename-step")
                    skipButton(ring, done)
                    Button("Note or Photo", systemImage: "square.and.pencil") { actions.openStep(cycle, ring) }
                    if routine.repeats {
                        Button("Change for a While…", systemImage: "calendar.badge.clock") {
                            actions.change(ring.step)
                        }
                        .accessibilityIdentifier("menu-change-step")
                    }
                    moveButtons(ring.step)
                    placeButtons(ring.step)
                    Button("Make a Separate Alarm", systemImage: "arrow.uturn.left") { actions.separate(ring.step) }
                        .accessibilityIdentifier("menu-separate-step")
                    Button("Delete Step", systemImage: "trash", role: .destructive) {
                        Task { await model.delete(.step(ring.step, of: routine)) }
                    }
                    .accessibilityIdentifier("menu-delete-step")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(minWidth: 32, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("More for \(ring.step.label)")
                .accessibilityIdentifier("\(prefix)more-step-\(ring.step.label)-\(cycle.stamp)")
            }
            ForEach(conflicts[ring.key] ?? [], id: \.self) { conflict in
                ConflictBox(
                    model: model, routine: routine, cycle: cycle, at: ring.at, conflict: conflict,
                    id: "\(conflictID)-\(ring.step.label)", change: { _, _ in actions.change(ring.step) })
            }
        }
        .padding(.leading, 28)
        .foregroundStyle(routine.enabled ? .primary : .secondary)
        .swipeActions {
            Button("Delete", role: .destructive) {
                Task { await model.delete(.step(ring.step, of: routine)) }
            }
            Button("Separate") { actions.separate(ring.step) }
                .tint(.blue)
        }
        // A swipe right skips the step for this ring, or takes the skip back.
        .swipeActions(edge: .leading) {
            if done?.skipped == true {
                Button("Undo Skip", systemImage: "arrow.uturn.backward") {
                    Task { await model.undoStep(routine, cycle: cycle, step: ring.step) }
                }
                .tint(.blue)
                .accessibilityIdentifier("swipe-undo-skip-step")
            } else if done == nil {
                Button("Skip", systemImage: "forward") {
                    Task { await model.skipStep(routine, cycle: cycle, step: ring.step) }
                }
                .tint(.orange)
                .accessibilityIdentifier("swipe-skip-step")
            }
        }
        // No long-press menu: holding a step lifts it to drag. The button
        // at the end of the row holds every item that menu held.
    }

    /// Skip This Time, or Undo Skip once skipped. A checked-off step
    /// offers neither: its circle takes the check back.
    @ViewBuilder
    private func skipButton(_ ring: RoutineCycle.StepRing, _ done: RoutineCompletion?) -> some View {
        if done?.skipped == true {
            Button("Undo Skip", systemImage: "arrow.uturn.backward") {
                Task { await model.undoStep(routine, cycle: cycle, step: ring.step) }
            }
            .accessibilityIdentifier("menu-undo-skip-step")
        } else if done == nil {
            Button("Skip This Time", systemImage: "forward") {
                Task { await model.skipStep(routine, cycle: cycle, step: ring.step) }
            }
            .accessibilityIdentifier("menu-skip-step")
        }
    }

    private func renamingBinding(_ step: RoutineStep) -> Binding<Bool> {
        Binding(get: { renaming == step.id }, set: { renaming = $0 ? step.id : nil })
    }

    /// Move to… and Copy to…, one sheet for both (Neb's pick 2A, 2026-12-22).
    @ViewBuilder
    private func placeButtons(_ step: RoutineStep) -> some View {
        Button("Move to\u{2026}", systemImage: "arrow.right.doc.on.clipboard") { actions.place(step, .move) }
            .accessibilityIdentifier("menu-move-step-to")
        Button("Copy to\u{2026}", systemImage: "doc.on.doc") { actions.place(step, .copy) }
            .accessibilityIdentifier("menu-copy-step-to")
    }

    /// Move Up and Move Down, offered only where the step can go. Neb
    /// could not reorder steps from this menu (2026-12-03).
    @ViewBuilder
    private func moveButtons(_ step: RoutineStep) -> some View {
        let at = routine.steps.firstIndex { $0.id == step.id } ?? 0
        if StepOrder.canMove(at: at, .up, count: routine.steps.count) {
            Button("Move Up", systemImage: "arrow.up") {
                Task { await model.moveStep(step, in: routine, .up) }
            }
            .accessibilityIdentifier("menu-move-step-up")
        }
        if StepOrder.canMove(at: at, .down, count: routine.steps.count) {
            Button("Move Down", systemImage: "arrow.down") {
                Task { await model.moveStep(step, in: routine, .down) }
            }
            .accessibilityIdentifier("menu-move-step-down")
        }
    }
}

/// Takes its content's own width, up to `width`. A frame with a maximum
/// width takes every point offered up to it, and the time column took
/// 110 pt on every row (simulator, 2026-12-21).
private struct UpTo: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let w = min(width, own)
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
        }
    }

    /// The time's baseline, so it lines up with the name beside it.
    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let first = subviews.first else { return nil }
        return bounds.minY + first.dimensions(in: ProposedViewSize(bounds.size))[guide]
    }
}
