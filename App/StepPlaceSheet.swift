import AlarmCore
import SwiftUI

/// Move to… and Copy to… for one step: one sheet, with Move or Copy
/// picked at the top (Neb's pick 2A, 2026-12-22). The step lands right
/// after the step it follows, its own minutes after it, shown and
/// changeable here, with every new time listed before Move (3B). The steps
/// after it keep their own minutes, and in the alarm it leaves the steps
/// after it close the gap (4A).
struct StepPlaceSheet: View {
    @Bindable var model: AppModel
    let step: RoutineStep
    let sourceID: UUID
    @State var kind: StepMoves.Kind
    @State private var targetID: UUID
    @State private var anchor: UUID??
    @State private var gap: Int
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, step: RoutineStep, source: Routine, kind: StepMoves.Kind) {
        self.model = model
        self.step = step
        self.sourceID = source.id
        _kind = State(initialValue: kind)
        let other = model.orderedRoutines(at: AppClock.now).first { $0.id != source.id }
        // A copy goes to another alarm first. A move starts where the step is.
        _targetID = State(initialValue: kind == .copy ? (other?.id ?? source.id) : source.id)
        _anchor = State(initialValue: nil)
        _gap = State(initialValue: step.offsetMinutes)
    }

    private var source: Routine? { model.routines.first { $0.id == sourceID } }
    private var target: Routine? { model.routines.first { $0.id == targetID } }

    /// The item the step follows: the one picked, else the last place in
    /// the target, or the step's own place when it moves within its alarm.
    private var chosenAnchor: UUID? {
        if let anchor { return anchor }
        guard let source, let target else { return nil }
        if kind == .move, source.id == target.id { return StepMoves.currentAnchor(of: step.id, in: source) }
        return StepMoves.anchors(for: step.id, kind, from: source, in: target).last ?? nil
    }

    private var plan: Result<StepMoves.Plan, RoutineChaining.Refusal>? {
        guard let source, let target else { return nil }
        return StepMoves.place(step.id, kind, from: source, to: target, after: chosenAnchor, gap: gap)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Move or copy", selection: $kind) {
                        Text("Move").tag(StepMoves.Kind.move)
                        Text("Copy").tag(StepMoves.Kind.copy)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("place-kind")
                }
                Section("To") {
                    ForEach(model.orderedRoutines(at: AppClock.now)) { alarm in
                        choice(
                            "\(alarm.label), \(RoutineText.time(hour: alarm.hour, minute: alarm.minute))",
                            picked: alarm.id == targetID, id: "place-to-\(alarm.label)"
                        ) {
                            targetID = alarm.id
                            anchor = nil
                        }
                    }
                }
                if let source, let target {
                    Section("After") {
                        let times = clockTimes(target, target.steps)
                        ForEach(StepMoves.anchors(for: step.id, kind, from: source, in: target), id: \.self) { item in
                            let index = item.flatMap { id in target.steps.firstIndex { $0.id == id } }
                            let name = index.map { target.steps[$0].label } ?? "\(target.label)'s own ring"
                            let time =
                                index.map { times[$0] } ?? RoutineText.time(hour: target.hour, minute: target.minute)
                            choice("\(name), \(time)", picked: item == chosenAnchor, id: "place-after-\(name)") {
                                anchor = .some(item)
                            }
                        }
                    }
                    Section {
                        Stepper(value: $gap, in: 0...RoutineStep.maxOffsetMinutes) {
                            Text("\(gap) min after \(anchorName(target))")
                        }
                        .accessibilityIdentifier("place-gap")
                    } footer: {
                        Text(
                            "It keeps its own \(step.offsetMinutes) min unless you change it here. The steps after it keep theirs."
                        )
                    }
                    newTimes(target)
                }
            }
            .navigationTitle("\(kind.rawValue) \u{201C}\(step.label)\u{201D}")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(kind.rawValue) { Task { await save() } }
                        .disabled(saving || (try? plan?.get()) == nil)
                        .accessibilityIdentifier("place-save")
                }
            }
        }
    }

    @ViewBuilder
    private func newTimes(_ target: Routine) -> some View {
        switch plan {
        case .success(let plan)?:
            Section("New times in \(target.label)") {
                let times = clockTimes(target, plan.target)
                ForEach(Array(plan.target.enumerated()), id: \.element.id) { index, item in
                    LabeledContent(item.label, value: times[index])
                        .fontWeight(item.id == plan.placed.id ? .semibold : .regular)
                        .foregroundStyle(item.id == plan.placed.id ? Color.accentColor : Color.primary)
                        .accessibilityIdentifier("place-time-\(item.label)")
                }
            }
        case .failure(let refusal)?:
            Text(refusal.message).foregroundStyle(.red).accessibilityIdentifier("place-refusal")
        case nil:
            EmptyView()
        }
    }

    private func choice(_ title: String, picked: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if picked { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
        }
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func anchorName(_ target: Routine) -> String {
        guard let id = chosenAnchor, let item = target.steps.first(where: { $0.id == id }) else {
            return "\(target.label)'s own ring"
        }
        return item.label
    }

    /// Each step's clock time from its alarm's ring.
    private func clockTimes(_ routine: Routine, _ steps: [RoutineStep]) -> [String] {
        RoutineStep.cumulativeMinutes(steps).map {
            let at = routine.hour * 60 + routine.minute + $0
            return RoutineText.time(hour: at / 60 % 24, minute: at % 60)
        }
    }

    /// The sheet closes at the tap, and the alarms show the step in its
    /// new place at once, as every change does, while abera.tech is told.
    /// The plan was checked before Move was on. A refusal from abera.tech
    /// shows on the Alarms tab, as for any alarm change. Waiting here held
    /// the sheet open through a move's two saves.
    private func save() async {
        saving = true
        let anchor = chosenAnchor
        dismiss()
        _ = await model.placeStep(step.id, kind, from: sourceID, to: targetID, after: anchor, gap: gap)
    }
}
