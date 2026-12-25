import Foundation
import Testing

@testable import AlarmCore

/// Moving and copying steps between alarms, and the one time rule for a
/// step that lands or leaves (Neb's picks 3B and 4A, 2026-12-22). The two
/// routines are his, as abera.tech held them at 21:45 on 2026-12-21.
@Suite struct StepMovesTests {
    static func routine(_ label: String, _ hour: Int, _ minute: Int, _ steps: [(String, Int)]) -> Routine {
        Routine(
            id: UUID(), label: label, hour: hour, minute: minute, days: [1, 2, 3, 4, 5, 6, 7],
            steps: steps.map { RoutineStep(label: $0.0, offsetMinutes: $0.1) })
    }

    let wake = routine(
        "wake up", 6, 50,
        [
            ("Wash face and brush teeth", 5), ("Vitamin C serum", 3), ("Sunscreen moisturizer", 5), ("Step", 5),
            ("medication", 2), ("rogaine & conditioner", 5), ("feet care", 5),
        ])
    let night = routine(
        "night routine", 21, 30,
        [
            ("Wash face", 1), ("Hyaluronic cream", 3), ("Tretinoin cream, on dry skin", 24), ("Under eye cream", 5),
            ("Murad moisturizer (purple jar)", 3), ("Lip night cream", 1), ("rogaine & conditioner", 5),
            ("body lotion", 5), ("Feet care", 5),
        ])

    func clock(_ routine: Routine, _ steps: [RoutineStep]) -> [String] {
        RoutineStep.cumulativeMinutes(steps).map {
            let at = routine.hour * 60 + routine.minute + $0
            return String(format: "%02d:%02d", at / 60 % 24, at % 60)
        }
    }

    func id(_ label: String, in routine: Routine) -> UUID { routine.steps.first { $0.label == label }!.id }

    /// The page's example: body lotion to wake up after Sunscreen, 5 min.
    @Test func aMovedStepRingsItsGapAfterTheStepAboveItAndTheStepsAfterItFollow() throws {
        let plan = try StepMoves.place(
            id("body lotion", in: night), .move, from: night, to: wake,
            after: id("Sunscreen moisturizer", in: wake), gap: 5
        ).get()
        #expect(plan.target.map(\.label)[3] == "body lotion")
        #expect(
            clock(wake, plan.target) == ["06:55", "06:58", "07:03", "07:08", "07:13", "07:15", "07:20", "07:25"])
        // 4A: Feet care closes the gap and rings at 22:17, not 22:22.
        #expect(!plan.source.contains { $0.label == "body lotion" })
        #expect(clock(night, plan.source).last == "22:17")
        #expect(plan.placed.id == id("body lotion", in: night))
    }

    @Test func theGapCanBeChangedBeforeMove() throws {
        let plan = try StepMoves.place(
            id("body lotion", in: night), .move, from: night, to: wake,
            after: id("Sunscreen moisturizer", in: wake), gap: 2
        ).get()
        #expect(clock(wake, plan.target)[3] == "07:05")
        #expect(clock(wake, plan.target).last == "07:22")
    }

    @Test func aCopyIsItsOwnStepAndTheSourceKeepsEveryStep() throws {
        let lotion = id("body lotion", in: night)
        let plan = try StepMoves.place(lotion, .copy, from: night, to: wake, after: nil, gap: 0).get()
        #expect(plan.source == night.steps)
        #expect(plan.placed.id != lotion)
        #expect(plan.placed.label == "body lotion")
        #expect(plan.target.first == plan.placed)
        #expect(clock(wake, plan.target).first == "06:50")
    }

    @Test func aCopyKeepsItsEveryFewDays() throws {
        var night = night
        night.steps[2].everyDays = 2
        night.steps[2].startsOn = "2026-11-27"
        let plan = try StepMoves.place(night.steps[2].id, .copy, from: night, to: wake, after: nil, gap: 3).get()
        #expect(plan.placed.everyDays == 2 && plan.placed.startsOn == "2026-11-27")
    }

    @Test func aMoveWithinTheAlarmKeepsEveryOtherStepsGap() throws {
        let medication = id("medication", in: wake)
        let plan = try StepMoves.place(medication, .move, from: wake, to: wake, after: nil, gap: 2).get()
        #expect(plan.source == plan.target)
        #expect(plan.target.map(\.label).first == "medication")
        #expect(plan.target.count == wake.steps.count)
        #expect(clock(wake, plan.target) == ["06:52", "06:57", "07:00", "07:05", "07:10", "07:15", "07:20"])
    }

    @Test func aStepThatLeavesClosesItsGap() {
        let left = StepMoves.leaving(id("body lotion", in: night), from: night.steps)
        #expect(left.count == night.steps.count - 1)
        #expect(clock(night, left).last == "22:17")
    }

    @Test func refusesWhatTheBoundsRefuse() {
        let lotion = id("body lotion", in: night)
        #expect(StepMoves.place(UUID(), .move, from: night, to: wake, after: nil, gap: 5) == .failure(.noSuchStep))
        #expect(StepMoves.place(lotion, .move, from: night, to: wake, after: UUID(), gap: 5) == .failure(.noSuchStep))
        #expect(StepMoves.place(lotion, .move, from: night, to: night, after: lotion, gap: 5) == .failure(.noSuchStep))
        #expect(StepMoves.place(lotion, .move, from: night, to: wake, after: nil, gap: 1441) == .failure(.tooLate))
        #expect(StepMoves.place(lotion, .move, from: night, to: wake, after: nil, gap: -1) == .failure(.tooLate))
        // Wake up's steps take 30 min, so 1411 more passes 24 hours.
        #expect(StepMoves.place(lotion, .move, from: night, to: wake, after: nil, gap: 1411) == .failure(.tooLate))
        #expect(StepMoves.place(lotion, .move, from: night, to: wake, after: nil, gap: 1410) != .failure(.tooLate))
        var full = wake
        full.steps = (0..<RoutineStep.maxSteps).map { RoutineStep(label: "S\($0)", offsetMinutes: 1) }
        #expect(StepMoves.place(lotion, .copy, from: night, to: full, after: nil, gap: 5) == .failure(.tooManySteps))
        // A move within a full alarm adds nothing.
        #expect(
            StepMoves.place(full.steps[3].id, .move, from: full, to: full, after: nil, gap: 1)
                != .failure(.tooManySteps))
    }

    @Test func thePlacesOfferedLeaveOutTheStepItselfWithinItsAlarm() {
        let lotion = id("body lotion", in: night)
        let within = StepMoves.anchors(for: lotion, .move, from: night, in: night)
        #expect(within.count == night.steps.count)
        #expect(!within.contains(lotion))
        #expect(StepMoves.anchors(for: lotion, .copy, from: night, in: night).contains(lotion))
        #expect(StepMoves.anchors(for: lotion, .move, from: night, in: wake).count == wake.steps.count + 1)
        #expect(StepMoves.currentAnchor(of: lotion, in: night) == id("rogaine & conditioner", in: night))
        #expect(StepMoves.currentAnchor(of: night.steps[0].id, in: night) == nil)
    }

    /// Requirement 5: after any move, copy, or reorder, no step rings before
    /// the step above it, the placed step rings its gap after its anchor,
    /// every other step in the target keeps its own gap, and the source
    /// closes the gap. Every step of both routines, into every place of
    /// each, both kinds, at its own gap and at none.
    @Test func everyStepIntoEveryPlaceKeepsTheTimesInSequence() throws {
        var checked = 0
        for source in [wake, night] {
            for target in [wake, night] {
                for step in source.steps {
                    for kind in [StepMoves.Kind.move, .copy] {
                        for anchor in StepMoves.anchors(for: step.id, kind, from: source, in: target) {
                            for gap in [0, step.offsetMinutes] {
                                let plan = try StepMoves.place(
                                    step.id, kind, from: source, to: target, after: anchor, gap: gap
                                ).get()
                                try check(
                                    plan, step: step, kind: kind, source: source, target: target,
                                    anchor: anchor, gap: gap)
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        #expect(checked > 500)
    }

    private func check(
        _ plan: StepMoves.Plan, step: RoutineStep, kind: StepMoves.Kind, source: Routine, target: Routine,
        anchor: UUID?, gap: Int
    ) throws {
        let times = RoutineStep.cumulativeMinutes(plan.target)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 <= $1 })
        let at = try #require(plan.target.firstIndex { $0.id == plan.placed.id })
        let above = at == 0 ? 0 : times[at - 1]
        #expect(times[at] == above + gap)
        if let anchor { #expect(plan.target[at - 1].id == anchor) } else { #expect(at == 0) }
        // Every other step keeps its own gap after the item above it.
        let others = plan.target.filter { $0.id != plan.placed.id }
        let before =
            source.id == target.id && kind == .move
            ? StepMoves.leaving(step.id, from: source.steps) : target.steps
        #expect(others.map(\.offsetMinutes) == before.map(\.offsetMinutes))
        #expect(others.map(\.id) == before.map(\.id))
        if source.id != target.id {
            #expect(plan.source == (kind == .move ? StepMoves.leaving(step.id, from: source.steps) : source.steps))
        }
        #expect(RoutineStep.problems(plan.target).isEmpty)
        #expect(RoutineStep.problems(plan.source).isEmpty)
    }
}
