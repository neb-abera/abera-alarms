import AlarmCore
import PhotosUI
import SwiftUI
import UIKit

/// The steps of a routine in its editor: each with a label and its time
/// after the item before it, typed as a number with its unit.
struct StepsEditorSection: View {
    @Binding var steps: [EditableStep]
    let routineLabel: String
    /// Alarms that can be made steps of this one, and what to do with one picked.
    var existing: [Routine] = []
    var addExisting: (Routine) -> Void = { _ in }
    /// Alarms picked here, deleted as alarms on Save.
    var absorbed: [Routine] = []
    /// Why no existing alarm can be added, when none can.
    var existingNote: String?

    var body: some View {
        Section {
            ForEach($steps) { $step in
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Step", text: $step.label, prompt: Text(RoutineStep.defaultLabel))
                        .accessibilityIdentifier("step-label-\(index(of: step))")
                    SpanField(
                        title: "After \(previousLabel(before: step))", span: $step.after,
                        id: "step-after-\(index(of: step))")
                    EveryDaysField(step: $step, id: "step-every-\(index(of: step))")
                    // Each in view and one tap: delete (Neb, 2026-12-02), and
                    // move a place up or down (Neb, 2026-12-03). Side by side,
                    // then the moves on one line and Delete below, then one
                    // per line. A word never breaks: build 335 wrapped them at
                    // the default size and showed "M / ove / Up" at
                    // Accessibility XXXL (2026-12-15).
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { stepButtons(step, whole: true) }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 16) { moveButtons(step, whole: true) }
                            deleteButton(step, whole: true)
                        }
                        VStack(alignment: .leading, spacing: 8) { stepButtons(step, whole: false) }
                    }
                    .buttonStyle(.borderless)
                }
            }
            .onDelete { steps.remove(atOffsets: $0) }
            .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            Button {
                steps.append(EditableStep(label: "", after: TimeSpan(5, .minutes)))
            } label: {
                Label("Add Step", systemImage: "plus.circle")
            }
            .disabled(steps.count >= RoutineStep.maxSteps)
            .accessibilityIdentifier("add-step")
            if !existing.isEmpty {
                Menu {
                    ForEach(existing) { alarm in
                        Button("\(alarm.label), \(RoutineText.time(hour: alarm.hour, minute: alarm.minute))") {
                            addExisting(alarm)
                        }
                    }
                } label: {
                    Label("Add an Existing Alarm as a Step", systemImage: "arrow.turn.down.right")
                }
                .disabled(steps.count >= RoutineStep.maxSteps)
                .accessibilityIdentifier("add-existing-step")
            }
            if let existingNote {
                Text(existingNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("add-existing-blocked")
            }
            ForEach(absorbed) { alarm in
                Text("\(alarm.label) becomes a step at its own time and stops being an alarm of its own when you save.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Steps")
        } footer: {
            Text(
                steps.isEmpty
                    ? "A step rings after the alarm, such as Take medication 5 minutes later. Check one off and it does not ring that day. The next day every step is set again."
                    : "Each step rings its time after the one above it. A step every 2 days rings every other day from its first day, and on a day it does not ring it takes no time. Check one off and it does not ring until the next time the alarm rings. Move Up and Move Down change the order, and each step keeps its own time after the one above it."
            )
        }
    }

    /// The three buttons. `whole` keeps each on one line at its own width,
    /// so a layout that cannot hold them gives way to the next one.
    @ViewBuilder
    private func stepButtons(_ step: EditableStep, whole: Bool) -> some View {
        moveButtons(step, whole: whole)
        deleteButton(step, whole: whole)
    }

    @ViewBuilder
    private func moveButtons(_ step: EditableStep, whole: Bool) -> some View {
        let at = index(of: step)
        Button {
            move(step, .up)
        } label: {
            StepButtonLabel(text: "Move Up", symbol: "arrow.up", whole: whole)
        }
        .disabled(!StepOrder.canMove(at: at, .up, count: steps.count))
        .accessibilityIdentifier("move-step-up-\(at)")
        Button {
            move(step, .down)
        } label: {
            StepButtonLabel(text: "Move Down", symbol: "arrow.down", whole: whole)
        }
        .disabled(!StepOrder.canMove(at: at, .down, count: steps.count))
        .accessibilityIdentifier("move-step-down-\(at)")
    }

    private func deleteButton(_ step: EditableStep, whole: Bool) -> some View {
        Button(role: .destructive) {
            let id = step.id
            steps.removeAll { $0.id == id }
        } label: {
            StepButtonLabel(text: "Delete Step", symbol: "trash", whole: whole)
        }
        .accessibilityIdentifier("delete-step-\(index(of: step))")
    }

    private func move(_ step: EditableStep, _ direction: StepOrder.Direction) {
        guard let at = steps.firstIndex(where: { $0.id == step.id }) else { return }
        withAnimation { _ = StepOrder.move(&steps, at: at, direction) }
    }

    private func index(of step: EditableStep) -> Int {
        steps.firstIndex { $0.id == step.id } ?? 0
    }

    private func previousLabel(before step: EditableStep) -> String {
        let at = index(of: step)
        guard at > 0 else { return routineLabel.isEmpty ? RoutineDraft.defaultLabel : routineLabel }
        let previous = steps[at - 1].label.trimmingCharacters(in: .whitespaces)
        return previous.isEmpty ? RoutineStep.defaultLabel : previous
    }
}

/// A step as the editor holds it, with its offset as a typed span, and
/// how many days apart it rings with its first day.
struct EditableStep: Identifiable, Equatable {
    var id = UUID()
    var label: String
    var after: TimeSpan
    /// 1 rings at every ring of the alarm.
    var everyDays = 1
    /// The first day it rings when `everyDays` is above 1. Today for a new step.
    var startsOn = Calendar.current.startOfDay(for: Date())

    init(label: String, after: TimeSpan) {
        self.label = label
        self.after = after
    }

    init(_ step: RoutineStep) {
        id = step.id
        label = step.label
        after = TimeSpan(minutes: step.offsetMinutes)
        everyDays = step.everyDays
        if let first = step.startsOn.flatMap({ StepDays.date($0) }) { startsOn = first }
    }

    var step: RoutineStep {
        RoutineStep(
            id: id, label: label, offsetMinutes: min(after.minutes, RoutineStep.maxOffsetMinutes + 1),
            everyDays: everyDays, startsOn: everyDays > 1 ? StepDays.text(startsOn) : nil)
    }
}

/// "Rings every [1] day", typed, and the first day once it is more than 1.
struct EveryDaysField: View {
    @Binding var step: EditableStep
    let id: String

    var body: some View {
        LabeledContent("Rings every") {
            HStack {
                TextField(
                    "Rings every",
                    // 1 shows as an empty field with a grey 1, so a typed
                    // number replaces it rather than landing beside it.
                    text: Binding(
                        get: { step.everyDays == 1 ? "" : String(step.everyDays) },
                        set: { step.everyDays = max(1, TimeSpan.amount(typed: $0)) }),
                    prompt: Text("1")
                )
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80)
                .accessibilityIdentifier("\(id)-amount")
                Text(step.everyDays == 1 ? "day" : "days")
            }
        }
        if step.everyDays > 1 {
            DatePicker("First day", selection: $step.startsOn, displayedComponents: .date)
                .accessibilityIdentifier("\(id)-from")
        }
    }
}

/// Under an alarm on the Alarms tab: Done, Skip, and Delay for its coming
/// ring, or the mark on a ring with Undo. Delay moves the ring and its
/// steps later, for that ring alone. Done keeps that ring from
/// sounding. Skip keeps its steps from ringing too. The next ring is set.
struct RingControlRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    let control: AppModel.RingControl
    /// Opens the Delay sheet for a ring. The Alarms tab holds the sheet,
    /// beside its other sheets. It was held by this row, inside the list.
    /// On the iOS 27 simulator the Delay tap then opened nothing once the
    /// list had gained its "could not be set" section above the row
    /// (CI, 2026-11-30 and 2026-12-02).
    var delay: (RoutineCycle) -> Void = { _ in }
    /// "ring" on the Alarms tab, "day-ring" on the Day tab, so a test names the row it means.
    var idPrefix = "ring"

    var body: some View {
        switch control {
        case .mark(let cycle):
            // The words never wrap. At a large text size the time moves above
            // the buttons. "Done" broke into "Don" and "e" on Neb's iPhone
            // (2026-11-21), where the text is larger than the simulator's.
            // Delay takes its own line when three buttons do not fit. At
            // Neb's text size Delay ran past the screen's edge (2026-11-23).
            // The time shows whole: beside the buttons only when it fits on
            // one line there, else above them on as many lines as it takes.
            // At Accessibility XXXL it read "Wed, Dec 16…" and Skip ran past
            // the edge (2026-12-15), so the last layout stacks every button.
            ViewThatFits(in: .horizontal) {
                HStack {
                    time(cycle, whole: true)
                    Spacer()
                    markButtons(cycle)
                    delayButton(cycle)
                }
                VStack(alignment: .leading, spacing: 8) {
                    time(cycle, whole: false)
                    HStack {
                        markButtons(cycle)
                        delayButton(cycle)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    time(cycle, whole: false)
                    HStack { markButtons(cycle) }
                    delayButton(cycle)
                }
                VStack(alignment: .leading, spacing: 8) {
                    time(cycle, whole: false)
                    markButtons(cycle)
                    delayButton(cycle)
                }
            }
            .padding(.leading, 20)
        case .marked(let cycle, let outcome):
            HStack {
                Label(
                    outcome.status == .done
                        ? "Done for \(StepText.when(cycle.at))" : "Skipped \(StepText.when(cycle.at))",
                    systemImage: outcome.status == .done ? "checkmark.circle.fill" : "forward.fill"
                )
                .font(.subheadline)
                .foregroundStyle(outcome.status == .done ? Color.green : Color.orange)
                // One element. iOS 26.5 read the icon apart, as "Selected" (CI, 2026-11-21).
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("\(idPrefix)-mark-\(routine.label)")
                Spacer()
                Button {
                    Task { await model.unmark(routine, cycle: cycle) }
                } label: {
                    Text("Undo").lineLimit(1).fixedSize()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("\(idPrefix)-undo-\(routine.label)")
            }
            .padding(.leading, 20)
        }
    }
}

extension RingControlRow {
    /// `whole` holds each line at its full width on one line. Otherwise the
    /// words wrap and every one shows.
    fileprivate func time(_ cycle: RoutineCycle, whole: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(StepText.when(cycle.at))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .wholeWords(whole)
            // A delayed ring names the time it was planned for, and whether
            // that time rang. On 2026-12-19 "Delayed 30 min" alone left Neb
            // thinking one alarm had rung twice for no reason.
            if let words = cycle.delayText(
                in: routine, state: model.state ?? AlertsState(), now: Date(), calendar: .current)
            {
                Text(words)
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .wholeWords(whole)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(idPrefix)-time-\(routine.label)")
    }

    @ViewBuilder
    fileprivate func markButtons(_ cycle: RoutineCycle) -> some View {
        // Words alone, which a button never trades for its icon. Build 234
        // showed Done and Skip as icons only on Neb's iPhone (2026-11-21).
        Button {
            Task { await model.mark(routine, cycle: cycle, .done) }
        } label: {
            Text("Done")
                .fontWeight(.semibold)
                .foregroundStyle(Color.green)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.green)
        .accessibilityIdentifier("\(idPrefix)-done-\(routine.label)")
        Button {
            Task { await model.mark(routine, cycle: cycle, .skipped) }
        } label: {
            Text("Skip")
                .fontWeight(.semibold)
                .foregroundStyle(Color.orange)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .accessibilityIdentifier("\(idPrefix)-skip-\(routine.label)")
    }

    fileprivate func delayButton(_ cycle: RoutineCycle) -> some View {
        Button {
            delay(cycle)
        } label: {
            Text("Delay")
                .fontWeight(.semibold)
                .foregroundStyle(Color.blue)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.blue)
        .accessibilityIdentifier("\(idPrefix)-delay-\(routine.label)")
    }

}

/// Delay one ring of an alarm, and its steps, by a typed number and a unit
/// from the time it rings now: up to 7 days in all. The presets delay in
/// one tap. Neb asked on 2026-11-26 for a number and a unit, after the
/// menu stopped at 3 hours.
struct DelaySheet: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    @Environment(\.dismiss) var dismiss
    @State var span = TimeSpan(30, .minutes)

    private var already: Int { cycle.delay(in: routine) ?? 0 }
    private var planned: Date { cycle.at.addingTimeInterval(-TimeInterval(already * 60)) }
    private var total: Int { RoutineDelay.total(adding: span.minutes, to: already) }
    private var problem: String? { RoutineDelay.problem(adding: span.minutes, to: already) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SpanField(title: "Delay by", span: $span, id: "delay-span")
                    if let problem {
                        Text(problem)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("delay-problem")
                    } else {
                        Text(preview)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("delay-preview")
                    }
                } footer: {
                    Text(
                        "Counts from \(StepText.on(cycle.at, now: Date())), when it rings now. "
                            + "Planned for \(StepText.on(planned, now: Date())). At most 7 days after that."
                    )
                }
                Section("In one tap") {
                    ForEach(StepText.delayChoices, id: \.self) { minutes in
                        Button("Delay \(RoutineDelay.words(minutes))") { save(minutes) }
                            .disabled(RoutineDelay.problem(adding: minutes, to: already) != nil)
                            .accessibilityIdentifier("delay-\(minutes)")
                    }
                }
                if already > 0 {
                    Section {
                        Button("Ring at \(StepText.clock(planned)) as planned", systemImage: "arrow.uturn.backward") {
                            Task { await model.undelay(routine, cycle: cycle) }
                            dismiss()
                        }
                        .accessibilityIdentifier("delay-clear")
                    }
                }
            }
            .navigationTitle("Delay \(routine.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("delay-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Delay") { save(span.minutes) }
                        .disabled(problem != nil)
                        .accessibilityIdentifier("delay-save")
                }
            }
        }
    }

    /// "Rings today, Thu 26 Nov at 14:00, and its 4 steps after it."
    private var preview: String {
        let at = planned.addingTimeInterval(TimeInterval(total * 60))
        let steps = cycle.steps.count
        let tail = steps == 0 ? "" : steps == 1 ? ", and its step after it" : ", and its \(steps) steps after it"
        return "Rings \(StepText.on(at, now: Date()))\(tail)."
    }

    private func save(_ minutes: Int) {
        guard RoutineDelay.problem(adding: minutes, to: already) == nil else { return }
        let total = RoutineDelay.total(adding: minutes, to: already)
        Task { await model.delay(routine, cycle: cycle, minutes: total) }
        dismiss()
    }
}

/// A routine's steps, indented under it on the Alarms tab, for the time
/// under way, or the next time once its steps have rung out. The circle
/// checks a step off in one tap. A tap on the step adds a note or a photo.
/// The button at the end of the row moves it up or down, makes it an alarm
/// of its own, or deletes it. A swipe separates or deletes it. Holding a
/// step lifts it, to drag to another place among its alarm's steps.
struct StepRows: View {
    @Bindable var model: AppModel
    let routine: Routine
    var ticking = true
    let open: (RoutineCycle, RoutineCycle.StepRing) -> Void
    /// Opens the editor that sets the step's own time and repeat as an alarm.
    var separate: (RoutineStep) -> Void = { _ in }
    /// The step whose name is a text field on its row, if any.
    @State private var renaming: UUID?

    /// Each step is its own row, so each swipes on its own. Only the time
    /// line under a step ticks. The rows are in the alarm's own order,
    /// resting steps among them, so a drag reports places in that order.
    /// Neb asked on 2026-12-13 to drag a step by holding it.
    var body: some View {
        if let cycle = model.shownCycle(routine, at: Date()) {
            let rings = Dictionary(cycle.steps.map { ($0.step.id, $0) }, uniquingKeysWith: { first, _ in first })
            ForEach(routine.steps) { step in
                if let ring = rings[step.id] {
                    row(cycle, ring)
                } else {
                    resting(cycle, step)
                }
            }
            .onMove { source, destination in
                guard let from = source.first, source.count == 1 else { return }
                Task { await model.moveStep(in: routine, from: from, to: destination) }
            }
        }
    }

    /// A step that sits this ring out, such as tretinoin on a night serum
    /// night: no circle to check, and the day it rings next. Neb said on
    /// 2026-11-29 that he could not see his two routines had become one.
    private func resting(_ cycle: RoutineCycle, _ step: RoutineStep) -> some View {
        let day = cycle.plannedDay(calendar: .current) ?? cycle.at
        return HStack(alignment: .top) {
            Image(systemName: "arrow.turn.down.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Image(systemName: "circle.dashed")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                StepNameText(
                    label: step.label, struck: false, renaming: renamingBinding(step),
                    id: "\(step.label)-\(cycle.stamp)"
                ) { name in
                    Task { await model.renameStep(step, in: routine, to: name) }
                }
                Text("Not this time. \(step.restingWords(on: day) ?? "")")
                    .font(.caption)
            }
            .accessibilityElement(children: renaming == step.id ? .contain : .combine)
            .accessibilityIdentifier("resting-step-\(step.label)-\(cycle.stamp)")
            Spacer()
            // The same button as a step that rings this time, so a resting
            // step can move, separate, or go (Neb, 2026-12-03).
            Menu {
                Button("Rename", systemImage: "pencil") { renaming = step.id }
                    .accessibilityIdentifier("menu-rename-step")
                moveButtons(step)
                Button("Make a Separate Alarm", systemImage: "arrow.uturn.left") { separate(step) }
                Button("Delete Step", systemImage: "trash", role: .destructive) {
                    Task { await model.deleteStep(step, from: routine) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("More for \(step.label)")
            .accessibilityIdentifier("more-resting-step-\(step.label)-\(cycle.stamp)")
        }
        .padding(.leading, 20)
        .foregroundStyle(.secondary)
    }

    private func row(_ cycle: RoutineCycle, _ ring: RoutineCycle.StepRing) -> some View {
        let done = model.completion(routine, ring)
        return HStack(alignment: .top) {
            Image(systemName: "arrow.turn.down.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Button {
                Task {
                    if done == nil {
                        await model.completeStep(routine, cycle: cycle, step: ring.step)
                    } else {
                        await model.undoStep(routine, cycle: cycle, step: ring.step)
                    }
                }
            } label: {
                TimelineView(Ticking.schedule(ticking)) { context in
                    let status = StepStatus.of(ringAt: ring.at, done: done != nil, now: context.date)
                    Image(systemName: done == nil ? "circle" : "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(StepText.color(status, idle: .secondary))
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(done == nil ? "Check off \(ring.step.label)" : "Undo \(ring.step.label)")
            .accessibilityIdentifier("check-\(ring.step.label)-\(cycle.stamp)")
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    StepNameText(
                        label: ring.step.label, struck: done != nil,
                        renaming: renamingBinding(ring.step), id: "\(ring.step.label)-\(cycle.stamp)"
                    ) { name in
                        Task { await model.renameStep(ring.step, in: routine, to: name) }
                    }
                    TimelineView(Ticking.schedule(ticking)) { context in
                        let status = StepText.status(ring, done: done, now: context.date)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            StatusTag(status: status)
                            Text(StepText.line(ring: ring, done: done, now: context.date))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(StepText.color(status, idle: .secondary))
                        }
                    }
                }
                // The field stays its own element while it is open, so
                // VoiceOver and a UI test reach it.
                .accessibilityElement(children: renaming == ring.step.id ? .contain : .combine)
                .accessibilityIdentifier("step-\(ring.step.label)-\(cycle.stamp)")
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture { if renaming != ring.step.id { open(cycle, ring) } }
            // In view on the row: Neb could not find the swipe or the long
            // press that separate and delete a step (2026-12-02).
            Menu {
                // Rename makes the name a field on the row, as Files does
                // (Neb chose the menu over a pencil on each row, 2026-12-19).
                Button("Rename", systemImage: "pencil") { renaming = ring.step.id }
                    .accessibilityIdentifier("menu-rename-step")
                Button("Note or Photo", systemImage: "square.and.pencil") { open(cycle, ring) }
                moveButtons(ring.step)
                Button("Make a Separate Alarm", systemImage: "arrow.uturn.left") { separate(ring.step) }
                    .accessibilityIdentifier("menu-separate-step")
                Button("Delete Step", systemImage: "trash", role: .destructive) {
                    Task { await model.deleteStep(ring.step, from: routine) }
                }
                .accessibilityIdentifier("menu-delete-step")
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("More for \(ring.step.label)")
            .accessibilityIdentifier("more-step-\(ring.step.label)-\(cycle.stamp)")
        }
        .padding(.leading, 20)
        .foregroundStyle(routine.enabled ? .primary : .secondary)
        .swipeActions {
            Button("Delete", role: .destructive) {
                Task { await model.deleteStep(ring.step, from: routine) }
            }
            Button("Separate") { separate(ring.step) }
                .tint(.blue)
        }
        // No long-press menu: holding a step lifts it to drag. The button
        // at the end of the row holds every item that menu held.
    }

    private func renamingBinding(_ step: RoutineStep) -> Binding<Bool> {
        Binding(get: { renaming == step.id }, set: { renaming = $0 ? step.id : nil })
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

/// A routine's steps for the cycle under way and the next one. The circle
/// checks a step off in one tap. A tap on the step adds a note or a photo.
struct ChecklistView: View {
    @Bindable var model: AppModel
    let routineID: UUID
    @State private var opened: Opened?

    struct Opened: Identifiable {
        var cycle: RoutineCycle
        var ring: RoutineCycle.StepRing
        var id: String { ring.key }
    }

    private var routine: Routine? { model.routines.first { $0.id == routineID } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            List {
                if let routine {
                    let cycles = RoutineCycle.around(routine, now: context.date, calendar: .current)
                    if let current = cycles.current {
                        section(routine, current, title: "This time", now: context.date)
                    }
                    if let next = cycles.next {
                        section(routine, next, title: "Next time", now: context.date)
                    }
                    if model.waitingCompletions > 0 {
                        Label(
                            "\(model.waitingCompletions) check-off(s) set on this phone, waiting for a connection to reach abera.tech.",
                            systemImage: "icloud.slash"
                        )
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("completions-waiting")
                    }
                    if let error = model.stepError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("step-error")
                    }
                } else {
                    Text("This alarm was deleted.").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(routine?.label ?? "Steps")
        .refreshable { await model.sync() }
        .sheet(item: $opened) { opened in
            if let routine {
                CompletionSheet(model: model, routine: routine, cycle: opened.cycle, ring: opened.ring)
            }
        }
    }

    @ViewBuilder
    private func section(_ routine: Routine, _ cycle: RoutineCycle, title: String, now: Date) -> some View {
        Section {
            ForEach(cycle.steps) { ring in
                let done = model.completion(routine, ring)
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
                    .accessibilityIdentifier("check-\(ring.step.label)-\(cycle.stamp)")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ring.step.label)
                            .strikethrough(done != nil)
                        Text(StepText.line(ring: ring, done: done, now: now))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("step-\(ring.step.label)-\(cycle.stamp)")
                    Spacer()
                    Image(systemName: "square.and.pencil").foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .onTapGesture { opened = Opened(cycle: cycle, ring: ring) }
            }
        } header: {
            Text("\(title): \(routine.label) at \(StepText.when(cycle.at))")
        }
    }
}

/// A step's status in a colored capsule: Rang in orange, Coming in blue,
/// Done in green. The color and the word both say it.
struct StatusTag: View {
    let status: StepStatus

    var body: some View {
        Text(status.rawValue)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(StepText.color(status, idle: .blue), in: Capsule())
            .accessibilityLabel(status.rawValue)
    }
}

enum StepText {
    static func status(_ ring: RoutineCycle.StepRing, done: RoutineCompletion?, now: Date) -> StepStatus {
        StepStatus.of(ringAt: ring.at, done: done != nil, now: now)
    }

    /// Orange for rung and not checked off, green for done, `idle` for coming.
    static func color(_ status: StepStatus, idle: Color) -> Color {
        switch status {
        case .rang: .orange
        case .done: .green
        case .coming: idle
        }
    }

    /// "Thu 26 Nov, 6:00 AM".
    static func when(_ date: Date) -> String {
        "\(RingDay.date(date, calendar: .current)) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// The delays the menu offers. A UI test adds 2 minutes, to hear a
    /// moved ring through iOS without waiting 15.
    static var delayChoices: [Int] {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demo-delay-minute") { return [2] + RoutineDelay.choices }
        #endif
        return RoutineDelay.choices
    }

    /// "08:30", in the phone's own clock style.
    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "today, Sun 22 Nov at 21:31", "Tue 24 Nov at 21:31".
    static func on(_ date: Date, now: Date) -> String {
        "\(RingDay.word(date, now: now, calendar: .current)) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    static func line(ring: RoutineCycle.StepRing, done: RoutineCompletion?, now: Date) -> String {
        if let done {
            // The ring's day is said once when it is the day it was done.
            let ring =
                Calendar.current.isDate(ring.at, inSameDayAs: done.completedAt)
                ? "at \(ring.at.formatted(date: .omitted, time: .shortened))" : on(ring.at, now: now)
            return "Done \(on(done.completedAt, now: now)). Does not ring \(ring)."
        }
        return ring.at > now ? "Rings \(on(ring.at, now: now))" : "Rang \(on(ring.at, now: now)), not checked off"
    }
}

/// Checks a step off with a note and a photo, to show later what was done.
struct CompletionSheet: View {
    @Bindable var model: AppModel
    let routine: Routine
    let cycle: RoutineCycle
    let ring: RoutineCycle.StepRing
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var photo: Data?
    @State private var removePhoto = false
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var storedPhoto: Data?
    @State private var photoError: String?
    /// The step's name, saved when the field is left. Neb asked on
    /// 2026-12-19 to rename a step from the page its tap opens.
    @State private var name = ""

    private var done: RoutineCompletion? { model.completion(routine, ring) }

    private func saveName() {
        let name = name
        Task { await model.renameStep(ring.step, in: routine, to: name) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Step name", text: $name)
                        .submitLabel(.done)
                        .onSubmit(saveName)
                        .accessibilityIdentifier("step-name-field")
                }
                Section {
                    LabeledContent("Rings", value: ring.at.formatted(date: .abbreviated, time: .shortened))
                    if let done {
                        LabeledContent(
                            "Done", value: done.completedAt.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                Section("Note") {
                    TextField("What you did, such as the medication and dose", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("completion-note")
                }
                Section {
                    if let shown = photo ?? (removePhoto ? nil : storedPhoto), let image = UIImage(data: shown) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .accessibilityLabel("Photo")
                            .accessibilityIdentifier("completion-photo")
                        Button("Remove Photo", role: .destructive) {
                            photo = nil
                            removePhoto = true
                        }
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            camera = true
                        } label: {
                            Label("Take Photo", systemImage: "camera")
                        }
                        .accessibilityIdentifier("take-photo")
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label("Choose Photo", systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("choose-photo")
                    if let photoError {
                        Text(photoError).foregroundStyle(.red)
                    }
                } header: {
                    Text("Photo")
                } footer: {
                    Text("abera.tech keeps check-offs, notes and photos for two weeks, then deletes them.")
                }
                if done != nil {
                    Section {
                        Button("Undo Check-off", role: .destructive) {
                            Task { await model.undoStep(routine, cycle: cycle, step: ring.step) }
                            dismiss()
                        }
                        .accessibilityIdentifier("undo-completion")
                    }
                }
            }
            .navigationTitle(name.isEmpty ? ring.step.label : name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if name.isEmpty { name = ring.step.label } }
            // Cancel, Check Off, or a swipe down: a changed name is kept.
            .onDisappear(perform: saveName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // "Done" read as closing the sheet (2026-12-15).
                    Button(done == nil ? "Check Off" : "Save") {
                        let note = note
                        let photo = photo
                        let removePhoto = removePhoto
                        Task {
                            await model.completeStep(
                                routine, cycle: cycle, step: ring.step, note: note, photo: photo,
                                removePhoto: removePhoto && photo == nil)
                        }
                        dismiss()
                    }
                    .disabled(note.count > CompletionDraft.maxNoteLength)
                    .accessibilityIdentifier("save-completion")
                }
            }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    use(data.flatMap(UIImage.init(data:)))
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in use(image) }
                    .ignoresSafeArea()
            }
            .task {
                // The status carries the note and whether a photo is kept, offline too.
                guard let done else { return }
                if note.isEmpty { note = done.note ?? "" }
                if done.hasPhoto, let id = done.id { storedPhoto = await model.photo(id) }
            }
        }
    }

    private func use(_ image: UIImage?) {
        guard let image, let jpeg = ProofPhoto.jpeg(image) else {
            photoError = "That photo could not be read."
            return
        }
        photoError = nil
        photo = jpeg
        removePhoto = false
    }
}

/// A photo sized for proof: at most 1600 pixels on its long side, JPEG,
/// under abera.tech's 2 MB cap.
enum ProofPhoto {
    static let longSide: CGFloat = 1600

    static func jpeg(_ image: UIImage) -> Data? {
        let scale = min(1, longSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        for quality in [0.7, 0.5, 0.3] {
            if let data = resized.jpegData(compressionQuality: quality), data.count <= CompletionDraft.maxPhotoBytes {
                return data
            }
        }
        return nil
    }
}

/// The camera, for a photo taken on the spot.
struct CameraPicker: UIViewControllerRepresentable {
    let taken: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            parent.taken(info[.originalImage] as? UIImage)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Two weeks of steps, newest first, for the weekend's check: how often
/// each step was done, then each day with what was done and what was missed.
struct HistoryView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var history: RoutineHistory?
    @State private var error: String?
    @State private var shown: ShownPhoto?

    struct ShownPhoto: Identifiable {
        var id: UUID
        var title: String
    }

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("history-error")
                }
                if let history {
                    if history.cycles.isEmpty {
                        Text("No steps in the last two weeks. Add steps to an alarm in its editor.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("history-empty")
                    } else {
                        Section("Last \(history.days) days") {
                            ForEach(history.tally(now: Date())) { row in
                                LabeledContent(row.label, value: "\(row.done) of \(row.of)")
                                    .accessibilityIdentifier("tally-\(row.label)")
                            }
                        }
                        ForEach(history.cycles) { cycle in
                            Section {
                                ForEach(cycle.steps) { step in
                                    HistoryStepRow(model: model, cycle: cycle, step: step) { id in
                                        shown = ShownPhoto(id: id, title: step.label)
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(
                                        "\(cycle.label), \(StepText.when(cycle.at))"
                                            + (cycle.outcome?.status == .done ? ", done" : ""))
                                    Spacer()
                                    Text(cycle.doneText(now: Date()))
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("history-\(cycle.label)-\(cycle.cycle)")
                            }
                        }
                    }
                } else if error == nil {
                    ProgressView()
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(item: $shown) { photo in
                PhotoView(model: model, id: photo.id, title: photo.title)
            }
        }
    }

    private func load() async {
        switch await model.history() {
        case .success(let read):
            history = read
            error = nil
        case .failure(let failure):
            error =
                failure == .offline
                ? "No connection to abera.tech. History needs one." : AppModel.describe(failure)
        }
    }
}

struct HistoryStepRow: View {
    @Bindable var model: AppModel
    let cycle: RoutineHistory.Cycle
    let step: RoutineHistory.Step
    let showPhoto: (UUID) -> Void

    /// Done, skipped with its alarm, still to ring, or missed.
    private var icon: String {
        if step.completion != nil { return "checkmark.circle.fill" }
        if cycle.skipped { return "forward.circle" }
        return step.at > Date() ? "circle" : "xmark.circle"
    }

    private var color: Color {
        if step.completion != nil { return .green }
        if cycle.skipped || step.at > Date() { return .secondary }
        return .red
    }

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: icon)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.label)
                if let done = step.completion {
                    Text("Done \(StepText.on(done.completedAt, now: Date()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let note = done.note {
                        Text(note).font(.caption)
                    }
                } else if step.at > Date() {
                    Text("Rings \(StepText.on(step.at, now: Date()))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(
                        cycle.skipped
                            ? "Skipped with its alarm."
                            : "Missed. It rang at \(step.at.formatted(date: .omitted, time: .shortened))."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history-step-\(step.label)-\(cycle.cycle)")
            Spacer()
            if let done = step.completion, done.hasPhoto {
                Button {
                    showPhoto(done.id)
                } label: {
                    Image(systemName: "photo")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Photo of \(step.label)")
                .accessibilityIdentifier("history-photo-\(step.label)-\(cycle.cycle)")
            }
        }
    }
}

struct PhotoView: View {
    @Bindable var model: AppModel
    let id: UUID
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel("Photo of \(title)")
                        .accessibilityIdentifier("history-photo-full")
                } else if failed {
                    Text("The photo could not be loaded.").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                // waits: a stored photo is read, and nothing is edited.
                if let data = await model.photo(id), let read = UIImage(data: data) {
                    image = read
                } else {
                    failed = true
                }
            }
        }
    }
}

/// Opens and closes an alarm's steps in one tap, and says how many of the
/// ring's steps are done. Open by default when the ring is today.
struct StepsToggleRow: View {
    @Bindable var model: AppModel
    let routine: Routine
    let open: Bool

    var body: some View {
        let cycle = model.shownCycle(routine, at: Date())
        let done = cycle?.steps.filter { model.completion(routine, $0) != nil }.count ?? 0
        // Only the steps of this ring count: one that sits it out cannot be done.
        let total = cycle?.steps.count ?? routine.steps.count
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { model.toggleSteps(routine, at: Date()) }
        } label: {
            HStack {
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .foregroundStyle(.secondary)
                // No count beside "0 of 5 done": a step that rests this
                // time made "Show 6 steps" read as a mismatch (2026-12-15).
                Text(open ? "Hide steps" : "Show steps")
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                Spacer()
                Text("\(done) of \(total) done")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(done == total ? Color.green : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 20)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier("steps-toggle-\(routine.label)")
    }
}

/// Asks when an alarm rings once it is a step of another: at its own time,
/// or a set time after the alarm or one of its steps. Neb asked on
/// 2026-12-02 for the offset to be asked for.
struct MakeStepSheet: View {
    enum Mode: Hashable {
        case ownTime, after
    }

    @Bindable var model: AppModel
    let child: Routine
    let parent: Routine
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode
    /// Nil for the alarm itself, or the step to ring after.
    @State private var anchor: UUID?
    @State private var span = TimeSpan(5, .minutes)

    init(model: AppModel, child: Routine, parent: Routine) {
        self.model = model
        self.child = child
        self.parent = parent
        _mode = State(initialValue: RoutineChaining.ownTimeMinutes(of: child, under: parent) == nil ? .after : .ownTime)
    }

    private var placement: RoutineChaining.Placement {
        mode == .ownTime ? .ownTime : .after(anchor: anchor, minutes: span.minutes)
    }

    private var result: Result<RoutineDraft, RoutineChaining.Refusal> {
        RoutineChaining.subordinate(child, under: parent, placement)
    }

    private var refusal: String? {
        if case .failure(let refusal) = result { return refusal.message }
        return nil
    }

    private var anchorLabel: String {
        parent.steps.first { $0.id == anchor }?.label ?? parent.label
    }

    /// What Make It a Step will do, in one line of times and days.
    private var summary: String {
        guard case .success(let draft) = result, let index = draft.steps.firstIndex(where: { $0.id == child.id })
        else { return "" }
        let minutes = RoutineStep.cumulativeMinutes(draft.steps)[index]
        let after = MakeStepSheet.words(minutes)
        let end = "It stops being an alarm of its own, and its steps move with it. Make it a separate alarm to undo."
        if parent.repeatMode == .interval {
            return
                "\(child.label) rings \(after) after \(parent.label), each time it rings: \(parent.repeatText). \(end)"
        }
        let at = parent.hour * 60 + parent.minute + minutes
        let time = RoutineText.time(hour: (at / 60) % 24, minute: at % 60)
        return
            "\(child.label) rings at \(time), \(after) after \(parent.label), on \(parent.label)'s days: \(parent.repeatText). \(end)"
    }

    /// "5 min", "2 h", or "21 h 30 min". It read "1290 minutes" (2026-12-15).
    static func words(_ minutes: Int) -> String { RoutineDelay.words(minutes) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if RoutineChaining.ownTimeMinutes(of: child, under: parent) != nil {
                        choice(
                            .ownTime, "At its own time, \(RoutineText.time(hour: child.hour, minute: child.minute))",
                            id: "make-step-own-time")
                        choice(.after, "A set time after another item", id: "make-step-after")
                    } else {
                        Text(RoutineChaining.noOwnTimeReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("make-step-no-own-time")
                    }
                    if mode == .after {
                        Picker("After", selection: $anchor) {
                            Text(parent.label).tag(UUID?.none)
                            ForEach(parent.steps) { step in
                                Text(step.label).tag(UUID?.some(step.id))
                            }
                        }
                        .accessibilityIdentifier("make-step-anchor")
                        SpanField(title: "By", span: $span, id: "make-step-by")
                    }
                    if let refusal {
                        Text(refusal).foregroundStyle(.red)
                    }
                } header: {
                    Text("When \(child.label) rings as a step of \(parent.label)")
                } footer: {
                    Text(summary)
                        .accessibilityIdentifier("make-step-summary")
                }
            }
            .navigationTitle("Make a Step")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make It a Step") {
                        let placement = placement
                        Task { await model.subordinate(child, under: parent, placement) }
                        dismiss()
                    }
                    .disabled(refusal != nil)
                    .accessibilityIdentifier("confirm-make-step")
                }
            }
        }
    }

    private func choice(_ value: Mode, _ title: String, id: String) -> some View {
        Button {
            mode = value
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if mode == value {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(mode == value ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

extension View {
    /// `whole` keeps a control on one line at its own width, for a layout
    /// in a `ViewThatFits` that gives way when it does not fit. Otherwise
    /// its words wrap onto as many lines as they need, each word whole.
    @ViewBuilder
    func wholeWords(_ whole: Bool) -> some View {
        if whole {
            self.lineLimit(1).fixedSize()
        } else {
            self.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A step button's icon and words. A Label in a stacked layout drew the
/// icon alone, 40 pt wide (2026-12-15), so the words are a Text of their own.
private struct StepButtonLabel: View {
    let text: String
    let symbol: String
    let whole: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
            Text(text).wholeWords(whole)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}

/// A step's name on its row, or the field that renames it in place after
/// Rename in the step's menu. Neb asked on 2026-12-19: a tap on a step
/// opened its check-off sheet, which had no name field. Return or a tap
/// away saves. A blank name keeps the old one.
struct StepNameText: View {
    let label: String
    let struck: Bool
    @Binding var renaming: Bool
    /// "<label>-<stamp>", as the row's other controls name it.
    let id: String
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        if renaming {
            TextField("Step name", text: $text)
                .submitLabel(.done)
                .focused($focused)
                .onAppear {
                    text = label
                    focused = true
                }
                .onSubmit(finish)
                .onChange(of: focused) { _, now in if !now { finish() } }
                .accessibilityLabel("Name of \(label)")
                .accessibilityIdentifier("rename-field-\(id)")
        } else {
            Text(label).strikethrough(struck)
        }
    }

    private func finish() {
        guard renaming else { return }
        renaming = false
        save(text)
    }
}
