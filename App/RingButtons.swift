import AlarmCore
import SwiftUI

/// Done, Skip, and Delay under anything that rings: an alarm's ring and
/// each of an event's reminders. Neb asked on 2026-12-17 for alarms and
/// events to share one design. Until 2027-01-02 a reminder had its own
/// copy, whose Delay was a menu of 5 to 60 minutes with nothing to type.
/// `scripts/check-alarm-row.sh` fails when that copy comes back.
///
/// `lead` is what stands left of the buttons, so they start where the
/// row's name starts.
struct RingButtons<Lead: View>: View {
    /// The accessibility identifier of "done", "skip", and "delay".
    let id: (String) -> String
    let done: () -> Void
    let skip: () -> Void
    /// Opens the Delay sheet.
    let delay: () -> Void
    @ViewBuilder let lead: Lead

    var body: some View {
        // Under the name when it fits, else from the row's edge, and one
        // per line at the largest text. At Accessibility L the indented
        // line ran 0.7 pt past the screen (simulator, 2026-12-21).
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) {
                lead
                HStack(spacing: 8) { buttons }
            }
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 4) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        button("Done", .green, id: "done", action: done)
        button("Skip", .orange, id: "skip", action: skip)
        button("Delay", .blue, id: "delay", action: delay)
    }

    private func button(_ title: String, _ tint: Color, id: String, action: @escaping () -> Void) -> some View {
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
        .accessibilityIdentifier(self.id(id))
    }
}

/// What a Done or Skip left, with Undo: the same under a ring and a
/// reminder. A reminder marked Done has no Undo.
struct RingMark: View {
    let text: String
    let done: Bool
    /// The accessibility identifier of "mark" and "undo".
    let id: (String) -> String
    var leading: CGFloat = 20
    var undo: (() -> Void)?

    var body: some View {
        HStack {
            Label(text, systemImage: done ? "checkmark.circle.fill" : "forward.fill")
                .font(.subheadline)
                .foregroundStyle(done ? Color.green : Color.orange)
                // One element. iOS 26.5 read the icon apart, as "Selected" (CI, 2026-11-21).
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(id("mark"))
            Spacer()
            if let undo {
                Button(action: undo) {
                    Text("Undo").lineLimit(1).fixedSize().frame(minHeight: 44)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier(id("undo"))
            }
        }
        .padding(.leading, leading)
    }
}

/// What the Delay sheet moves: one ring of an alarm, or one reminder of an
/// event. The sheet is the same. The limits and the words are data.
@MainActor
struct DelaySubject {
    let name: String
    /// Under the field: what the delay counts from, and its limit.
    let footer: String
    /// The one-tap delays, in minutes.
    let choices: [Int]
    /// Why that many more minutes cannot be saved, or nil.
    let problem: (Int) -> String?
    /// "Rings today, Thu 26 Nov at 14:00."
    let preview: (Int) -> String
    let save: (Int) -> Void
    /// The time it was planned for, and the tap that puts it back.
    var planned: (at: Date, restore: () -> Void)?

    /// One ring of an alarm, and its steps.
    static func ring(_ cycle: RoutineCycle, of routine: Routine, model: AppModel) -> DelaySubject {
        let already = cycle.delay(in: routine) ?? 0
        let planned = cycle.at.addingTimeInterval(-TimeInterval(already * 60))
        let steps = cycle.steps.count
        let tail = steps == 0 ? "" : steps == 1 ? ", and its step after it" : ", and its \(steps) steps after it"
        return DelaySubject(
            name: routine.label,
            footer: "Counts from \(StepText.on(cycle.at, now: AppClock.now)), when it rings now. "
                + "Planned for \(StepText.on(planned, now: AppClock.now)). At most 7 days after that.",
            choices: StepText.delayChoices,
            problem: { RoutineDelay.problem(adding: $0, to: already) },
            preview: { minutes in
                let total = RoutineDelay.total(adding: minutes, to: already)
                let at = planned.addingTimeInterval(TimeInterval(total * 60))
                return "Rings \(StepText.on(at, now: AppClock.now))\(tail)."
            },
            save: { minutes in
                let total = RoutineDelay.total(adding: minutes, to: already)
                Task { await model.delay(routine, cycle: cycle, minutes: total) }
            },
            planned: already > 0
                ? (planned, { Task { await model.undelay(routine, cycle: cycle) } }) : nil)
    }

    /// One reminder of an event, its get-ready alarm, or its time to leave.
    static func reminder(_ note: EventNotification, of event: PlannedAlert, model: AppModel) -> DelaySubject {
        let last = StepText.on(event.endsAt ?? event.startsAt, now: AppClock.now)
        return DelaySubject(
            name: event.title,
            footer: "Counts from \(StepText.on(note.delayStart(now: AppClock.now), now: AppClock.now)). "
                + (event.endsAt == nil ? "The event starts \(last)." : "The event ends \(last)."),
            choices: EventNotification.delayChoices,
            problem: { note.delayProblem(adding: $0, event: event, now: AppClock.now) },
            preview: { "Rings \(StepText.on(note.delayed(by: $0, now: AppClock.now), now: AppClock.now))." },
            save: { minutes in Task { await model.delay(note, of: event, minutes: minutes) } },
            planned: note.canReturnToPlan(now: AppClock.now)
                ? (note.alertAt, { Task { await model.undelay(note, of: event) } }) : nil)
    }
}
