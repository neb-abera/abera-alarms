import Foundation
import Testing

@testable import AlarmCore

/// The day view's timeline: rings, steps and events in time order, resting
/// steps and off dates shown, rings inside a meeting flagged on both rows,
/// the time to leave for the first event with a place, and a morning
/// routine that ends too late for it. Neb asked for this on 2026-12-15.
@Suite struct DayTimelineTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }

    let wakeID = UUID(uuidString: "0D8C6F1E-3F6E-4A53-9D53-8F1B2A7C4D10")!
    let shower = RoutineStep(
        id: UUID(uuidString: "5A1E0000-0000-4000-8000-000000000001")!, label: "Shower", offsetMinutes: 10)
    let dress = RoutineStep(
        id: UUID(uuidString: "5A1E0000-0000-4000-8000-000000000002")!, label: "Dress", offsetMinutes: 15)
    let vitaminC = RoutineStep(
        id: UUID(uuidString: "5A1E0000-0000-4000-8000-000000000003")!, label: "Vitamin C", offsetMinutes: 0,
        everyDays: 2,
        startsOn: "2026-12-15")
    let wed = CivilDate(year: 2026, month: 12, day: 16)!
    let thu = CivilDate(year: 2026, month: 12, day: 17)!

    func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func wake(_ exceptions: [RoutineException] = []) -> Routine {
        Routine(
            id: wakeID, label: "Get ready", hour: 7, minute: 0, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [shower, dress, vitaminC], exceptions: exceptions)
    }

    func event(_ key: String, _ start: Date, _ end: Date?, location: String? = nil) -> PlannedAlert {
        PlannedAlert(
            key: key, title: key, location: location, startsAt: start, alertAt: start.addingTimeInterval(-900),
            endsAt: end)
    }

    func titles(_ plan: DayPlan) -> [String] {
        plan.items.map { item in
            switch item.kind {
            case .ring(let routine, _, _): "ring \(routine.label)"
            case .step(_, _, let step): "step \(step.step.label)"
            case .resting(_, _, let step): "resting \(step.label)"
            case .off(let routine, _, _): "off \(routine.label)"
            case .event(let event, _): "event \(event.title)"
            case .notification(let event, let note): "note \(event.title) \(note.text)"
            case .leaveBy: "leave"
            }
        }
    }

    @Test func ringsStepsAndEventsMergeInTimeOrderWithRestingStepsShown() {
        let state = AlertsState(
            configured: true, alerts: [event("Standup", at(16, 9, 0), at(16, 9, 30))], routines: [wake()])
        let plan = DayTimeline.plan(state: state, day: wed, now: at(16, 0, 0), calendar: calendar)
        // Vitamin C rings on the 15th and 17th: the 16th rests it.
        // The event's reminder sits at the time it rings, before the event.
        #expect(
            titles(plan) == [
                "ring Get ready", "resting Vitamin C", "step Shower", "step Dress", "note Standup 15 min before",
                "event Standup",
            ])
        #expect(
            plan.items.map(\.at) == [
                at(16, 7, 0), at(16, 7, 0), at(16, 7, 10), at(16, 7, 25), at(16, 8, 45), at(16, 9, 0),
            ])
        #expect(!plan.items[1].sounds)
    }

    @Test func aStepInsideAMeetingIsFlaggedOnBothRows() {
        let state = AlertsState(
            configured: true, alerts: [event("Sync", at(16, 7, 5), at(16, 7, 20))], routines: [wake()])
        let plan = DayTimeline.plan(state: state, day: wed, now: at(16, 0, 0), calendar: calendar)
        let showerRow = plan.items.first {
            $0.id.hasSuffix(shower.id.uuidString.lowercased()) && !$0.id.contains("resting")
        }
        #expect(showerRow?.conflicts.count == 1)
        let meeting = plan.items.first { $0.id == "event-Sync" }
        #expect(meeting?.conflicts == [.ringsInside(count: 1)])
        // The ring at 07:00 and Dress at 07:25 are outside 07:05 to 07:20.
        #expect(plan.items.first { $0.id.hasSuffix("T07:00") }?.conflicts.isEmpty == true)
    }

    @Test func aRingAtTheMeetingsEndIsOutsideItAndOneAtItsStartIsInside() {
        let ends = AlertsState(
            configured: true, alerts: [event("Brief", at(16, 6, 0), at(16, 7, 0))], routines: [wake()])
        #expect(
            DayTimeline.plan(state: ends, day: wed, now: at(16, 0, 0), calendar: calendar).items.allSatisfy {
                $0.conflicts.isEmpty
            })
        let starts = AlertsState(
            configured: true, alerts: [event("Brief", at(16, 7, 0), at(16, 7, 5))], routines: [wake()])
        let plan = DayTimeline.plan(state: starts, day: wed, now: at(16, 0, 0), calendar: calendar)
        #expect(plan.items.first { $0.id.hasSuffix("T07:00") }?.conflicts.count == 1)
    }

    @Test func aRingThatWillNotSoundRaisesNoFlag() {
        let meeting = event("Sync", at(16, 6, 55), at(16, 7, 30))
        let skipped = AlertsState(
            configured: true, alerts: [meeting], routines: [wake()],
            routineOutcomes: [
                RoutineOutcome(routineId: wakeID, cycle: "2026-12-16T07:00", status: .skipped, at: at(15, 22, 0))
            ])
        #expect(
            DayTimeline.plan(state: skipped, day: wed, now: at(16, 0, 0), calendar: calendar).items.allSatisfy {
                $0.conflicts.isEmpty
            })
        let checked = AlertsState(
            configured: true, alerts: [meeting], routines: [wake()],
            routineCompletions: [
                RoutineCompletion(
                    routineId: wakeID, stepId: shower.id, cycle: "2026-12-16T07:00", completedAt: at(16, 6, 50))
            ])
        let plan = DayTimeline.plan(state: checked, day: wed, now: at(16, 0, 0), calendar: calendar)
        #expect(
            plan.items.filter { !$0.conflicts.isEmpty }.map(\.id).contains {
                $0.contains(shower.id.uuidString.lowercased())
            } == false)
    }

    @Test func anAllDayEventAndAnEventWithNoEndAreNotMeetings() {
        let allDay = event("Holiday", at(16, 0, 0), at(17, 0, 0))
        let open = event("Reminder", at(16, 7, 0), nil)
        let state = AlertsState(configured: true, alerts: [allDay, open], routines: [wake()])
        let plan = DayTimeline.plan(state: state, day: wed, now: at(16, 0, 0), calendar: calendar)
        #expect(plan.items.allSatisfy { $0.conflicts.isEmpty })
        #expect(DayTimeline.isAllDay(allDay, calendar: calendar))
        #expect(plan.items.first?.id == "event-Holiday")
    }

    @Test func leaveByIsTheFirstPlacesStartLessTheTripAndALateRoutineIsFlagged() {
        let office = event("Office", at(16, 8, 30), at(16, 9, 30), location: "1 Main St")
        var state = AlertsState(configured: true, alerts: [office], routines: [wake()])
        // No time to arrive early: ArrivalBufferTests covers that.
        state.phone.arrivalBufferMinutes = 0
        let trip = ["Office": TravelEstimate(seconds: 60 * 60, origin: .here)]
        // Leave by 07:30. Dress ends at 07:25, 10 minutes of buffer needs 07:20: 5 minutes over.
        let plan = DayTimeline.plan(
            state: state, day: wed, now: at(16, 0, 0), calendar: calendar, travel: trip, bufferMinutes: 10)
        let leave = plan.items.first { if case .leaveBy = $0.kind { true } else { false } }
        #expect(leave?.at == at(16, 7, 30))
        #expect(plan.firstPlace?.key == "Office")
        let ring = plan.items.first { $0.id.hasSuffix("T07:00") }
        #expect(ring?.conflicts == [.lateForLeave(leaveBy: at(16, 7, 30), overrunMinutes: 5)])
        // With 5 minutes of buffer it is on time.
        let relaxed = DayTimeline.plan(
            state: state, day: wed, now: at(16, 0, 0), calendar: calendar, travel: trip, bufferMinutes: 5)
        #expect(relaxed.items.first { $0.id.hasSuffix("T07:00") }?.conflicts.isEmpty == true)
    }

    @Test func anEarlierExceptionClearsTheLateFlagAndShowsTheNormalTime() {
        let office = event("Office", at(16, 8, 30), at(16, 9, 30), location: "1 Main St")
        let trip = ["Office": TravelEstimate(seconds: 60 * 60, origin: .home)]
        var base = AlertsState(configured: true, alerts: [office], routines: [wake()])
        base.phone.arrivalBufferMinutes = 0
        let late = DayTimeline.plan(state: base, day: wed, now: at(16, 0, 0), calendar: calendar, travel: trip)
        guard case .ring(let routine, let cycle, _) = late.items.first(where: { $0.id.hasSuffix("T07:00") })!.kind
        else {
            Issue.record("no ring")
            return
        }
        let fix = DayTimeline.earlier(routine, cycle, by: 5, calendar: calendar)
        #expect(fix.from == "2026-12-16" && fix.to == "2026-12-16" && fix.hour == 6 && fix.minute == 55)
        var fixed = AlertsState(configured: true, alerts: [office], routines: [wake([fix])])
        fixed.phone.arrivalBufferMinutes = 0
        let plan = DayTimeline.plan(state: fixed, day: wed, now: at(16, 0, 0), calendar: calendar, travel: trip)
        let ring = plan.items.first { $0.id.hasSuffix("T07:00") }
        #expect(ring?.at == at(16, 6, 55))
        #expect(ring?.conflicts.isEmpty == true)
        if case .ring(_, _, let normal) = ring!.kind { #expect(normal == at(16, 7, 0)) }
    }

    @Test func anOffDateShowsOneOffRowAndNoRings() {
        let state = AlertsState(configured: true, routines: [wake([.off(from: "2026-12-16", to: "2026-12-16")])])
        let plan = DayTimeline.plan(state: state, day: wed, now: at(16, 0, 0), calendar: calendar)
        #expect(titles(plan) == ["off Get ready"])
    }

    @Test func aNightRoutinesStepAfterMidnightShowsOnTheNextDay() {
        let night = Routine(
            id: wakeID, label: "Night", hour: 23, minute: 50, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(id: shower.id, label: "Floss", offsetMinutes: 20)])
        let plan = DayTimeline.plan(
            state: AlertsState(configured: true, routines: [night]), day: wed, now: at(16, 0, 0), calendar: calendar)
        #expect(titles(plan) == ["step Floss", "ring Night"])
        #expect(plan.items.first?.at == at(16, 0, 10))
    }

    @Test func theDelayThatClearsAMeetingCountsToItsEndAndIsHeldToSevenDays() {
        let meeting = event("Sync", at(16, 7, 0), at(16, 8, 0))
        #expect(DayTimeline.delayToClear(at(16, 7, 10), meeting: meeting) == 50)
        #expect(DayTimeline.delayToClear(at(16, 7, 10), meeting: meeting, delayedAlready: 15) == 65)
        let long = event("Trip", at(16, 7, 0), at(30, 8, 0))
        #expect(DayTimeline.delayToClear(at(16, 7, 10), meeting: long) == RoutineDelay.minutes.upperBound)
    }

    @Test func daysListsEachDateFromTheFirst() {
        let plans = DayTimeline.days(
            state: AlertsState(configured: true, routines: [wake()]), from: wed, count: 3, now: at(16, 0, 0),
            calendar: calendar)
        #expect(plans.map(\.day.iso) == ["2026-12-16", "2026-12-17", "2026-12-18"])
        #expect(TravelEstimate(seconds: 65 * 60, origin: .here).text == "1 h 5 min")
        #expect(TravelEstimate(seconds: 40 * 60, origin: .here).text == "40 min")
    }

    @Test func aRingDelayedPastTwoDaysShowsOnItsNewDay() {
        // Monday's 07:00 ring, 3 days later. A delay can be 7 days.
        var routine = wake()
        routine.days = [1]
        let delay = RoutineDelay(routineId: wakeID, cycle: "2026-12-14T07:00", minutes: 3 * 1440, at: at(14, 7, 0))
        let plan = DayTimeline.plan(
            state: AlertsState(configured: true, routines: [routine], routineDelays: [delay]), day: thu,
            now: at(16, 0, 0), calendar: calendar)
        #expect(titles(plan).prefix(3) == ["ring Get ready", "resting Vitamin C", "step Shower"])
        #expect(plan.items.first?.at == at(17, 7, 0))
    }

    @Test func everyStepOfAnHourlyAlarmShowsAfterMidnight() {
        // 6 steps an hour apart: the last one rings 6 hours after its alarm.
        let steps = (1...6).map { RoutineStep(label: "Step \($0)", offsetMinutes: 60) }
        let hourly = Routine(
            id: wakeID, label: "Hourly", hour: 0, minute: 0, days: [], steps: steps, repeatMode: .interval, every: 1,
            unit: .hours, startsOn: "2026-12-14")
        let plan = DayTimeline.plan(
            state: AlertsState(configured: true, routines: [hourly]), day: wed, now: at(16, 0, 0), calendar: calendar)
        // Every hour of the day has the ring and each of the 6 steps.
        #expect(plan.items.count == 24 * 7)
    }

    @Test func anAlarmThatRingsOnceShowsOnOneDay() {
        // No save time, as an older server sends it.
        let once = Routine(id: wakeID, label: "Once", hour: 7, minute: 0, days: [])
        let plans = DayTimeline.days(
            state: AlertsState(configured: true, routines: [once]), from: wed, count: 8, now: at(16, 0, 0),
            calendar: calendar)
        #expect(plans.map(\.items.count) == [1, 0, 0, 0, 0, 0, 0, 0])
    }

    @Test func eachDayOfASpanMatchesThatDayPlannedAlone() {
        let night = Routine(
            id: UUID(), label: "Night", hour: 23, minute: 50, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [RoutineStep(label: "Floss", offsetMinutes: 20)])
        let state = AlertsState(
            configured: true,
            alerts: [
                event("Sync", at(17, 7, 5), at(17, 7, 30)),
                event("Range", at(18, 9, 0), at(18, 10, 0), location: "Range"),
            ],
            routines: [wake([.off(from: "2026-12-19", to: "2026-12-19")]), night])
        let travel = ["Range": TravelEstimate(seconds: 7200, origin: .here)]
        let span = DayTimeline.days(
            state: state, from: wed, count: 8, now: at(16, 0, 0), calendar: calendar, travel: travel)
        for (offset, plan) in span.enumerated() {
            let alone = DayTimeline.plan(
                state: state, day: wed.adding(days: offset)!, now: at(16, 0, 0), calendar: calendar, travel: travel)
            #expect(plan == alone)
        }
        #expect(span.contains { day in day.items.contains { !$0.conflicts.isEmpty } })
    }

    @Test func theDelayForAStepClearsTheWholeRingAndNeverPushesTheRingIntoTheMeeting() {
        // Ring 07:20, Shower 07:30, Dress 07:45, meeting 07:30 to 07:40.
        let meeting = event("Sync", at(16, 7, 30), at(16, 7, 40))
        let times = [at(16, 7, 20), at(16, 7, 30), at(16, 7, 45)]
        // 10 minutes clears Shower but puts the ring at 07:30. 20 clears all three.
        #expect(DayTimeline.delayToClear(times, meeting: meeting) == 20)
        #expect(DayTimeline.delayToClear([at(16, 7, 30)], meeting: meeting) == 10)
        #expect(DayTimeline.delayToClear(times, meeting: meeting, delayedAlready: 5) == 25)
    }
}

/// Several reminders on one event, each on the day and at the time it
/// rings, with Done, Skip, and Delay of its own. Neb asked on 2026-12-17.
@Suite struct EventNotificationTimelineTests {
    let base = DayTimelineTests()

    func dentist(_ notes: [EventNotification]) -> PlannedAlert {
        PlannedAlert(
            key: "dentist", title: "Dentist", location: "1 Main St", startsAt: base.at(17, 10, 0),
            alertAt: base.at(17, 9, 0), endsAt: base.at(17, 11, 0), notifications: notes, leaveBy: false)
    }

    @Test func eachReminderIsARowInTheOrderItRings() {
        let notes = [
            EventNotification(key: "dentist#15", leadMinutes: 15, alertAt: base.at(17, 9, 45)),
            EventNotification(key: "dentist#60", leadMinutes: 60, alertAt: base.at(17, 9, 0)),
        ]
        let state = AlertsState(configured: true, alerts: [dentist(notes)], routines: [])
        let plan = DayTimeline.plan(state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar)
        #expect(base.titles(plan) == ["note Dentist 1 h before", "note Dentist 15 min before", "event Dentist"])
        #expect(plan.items.allSatisfy { $0.sounds })
    }

    @Test func aDelayedReminderMovesAndADoneOneStaysListedSilent() {
        let notes = [
            EventNotification(key: "dentist#60", leadMinutes: 60, alertAt: base.at(17, 9, 0), acknowledged: true),
            EventNotification(
                key: "dentist#15", leadMinutes: 15, alertAt: base.at(17, 9, 45), delayedTo: base.at(17, 9, 50)),
        ]
        let state = AlertsState(configured: true, alerts: [dentist(notes)], routines: [])
        let plan = DayTimeline.plan(state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar)
        #expect(plan.items.map(\.at) == [base.at(17, 9, 0), base.at(17, 9, 50), base.at(17, 10, 0)])
        #expect(plan.items.map(\.sounds) == [false, true, true])
    }

    @Test func aReminderADayAheadIsOnTheDayBefore() {
        let notes = [EventNotification(key: "dentist#1440", leadMinutes: 1440, alertAt: base.at(16, 10, 0))]
        let state = AlertsState(configured: true, alerts: [dentist(notes)], routines: [])
        let before = DayTimeline.plan(state: state, day: base.wed, now: base.at(16, 0, 0), calendar: base.calendar)
        #expect(base.titles(before) == ["note Dentist 1 day before"])
        let day = DayTimeline.plan(state: state, day: base.thu, now: base.at(16, 0, 0), calendar: base.calendar)
        #expect(base.titles(day) == ["event Dentist"])
    }

    @Test func anEventWithNoAlertHasNoReminderRows() {
        var event = dentist([])
        event.type = AlertType.none
        let state = AlertsState(configured: true, alerts: [event], routines: [])
        let plan = DayTimeline.plan(state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar)
        #expect(base.titles(plan) == ["event Dentist"])
    }

    @Test func anOlderServerGivesOneReminderUnderTheEventsKey() {
        let event = dentist([])
        #expect(event.allNotifications.map(\.key) == ["dentist"])
        #expect(event.leads == [60])
        #expect(EventNotification.leadText(90) == "1 h 30 min before")
        #expect(EventEdit.leadProblems([60, 15, 0, 5, 10, 30]).contains("An event holds at most 5 reminders."))
        #expect(EventEdit.leadProblems([15, 15]) == ["Two reminders are at the same time."])
    }
}

/// Time to leave for each event that rings it, not only the first with a place.
@Suite struct LeaveByEveryEventTests {
    let base = DayTimelineTests()

    @Test func aLaterEventThatRingsItsTimeToLeaveGetsItsOwnRow() {
        let office = PlannedAlert(
            key: "office", title: "Office", location: "1 Main St", startsAt: base.at(17, 9, 0),
            alertAt: base.at(17, 8, 45), type: AlertType.none, endsAt: base.at(17, 10, 0))
        let dentist = PlannedAlert(
            key: "dentist", title: "Dentist", location: "2 Oak Ave", startsAt: base.at(17, 14, 0),
            alertAt: base.at(17, 13, 45), type: AlertType.notification, endsAt: base.at(17, 15, 0), leaveBy: true)
        var state = AlertsState(configured: true, alerts: [office, dentist], routines: [])
        state.phone.arrivalBufferMinutes = 0
        let travel = [
            "office": TravelEstimate(seconds: 1800, origin: .here),
            "dentist": TravelEstimate(seconds: 1200, origin: .here),
        ]
        let plan = DayTimeline.plan(
            state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar, travel: travel)
        #expect(plan.places.map(\.key) == ["office", "dentist"])
        let leaves = plan.items.filter { if case .leaveBy = $0.kind { true } else { false } }
        #expect(leaves.map(\.at) == [base.at(17, 8, 30), base.at(17, 13, 40)])
        // The first rings only when its event says so. The dentist's does.
        #expect(leaves.map(\.sounds) == [false, true])
    }
}

/// Neb's rule for an event in person, 2026-12-17: arrive 15 minutes early,
/// leave by the trip before that, and get ready 30 minutes before leaving.
/// A virtual event rings 10 and 2 minutes before. Each is on the Agenda.
@Suite struct ArrivalBufferTests {
    let base = DayTimelineTests()

    @Test func anEventInPersonGetsReadyAndLeavesFromTheArrivalBufferAndTheTrip() {
        let clinic = PlannedAlert(
            key: "clinic", title: "Clinic", location: "2 Oak Ave", startsAt: base.at(17, 10, 0),
            alertAt: base.at(17, 9, 50), type: AlertType.alarm, endsAt: base.at(17, 11, 0), remindersSet: false)
        #expect(clinic.effectiveMode == .inPerson)
        let state = AlertsState(configured: true, alerts: [clinic], routines: [])
        let plan = DayTimeline.plan(
            state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar,
            travel: ["clinic": TravelEstimate(seconds: 25 * 60, origin: .here)])
        // 10:00 less 15 to arrive early, less a 25 minute trip: leave 09:20, get ready 08:50.
        // Its own reminder, 10 minutes before, stays: Pushover sends it too.
        #expect(base.titles(plan) == ["note Clinic Get ready", "leave", "note Clinic 10 min before", "event Clinic"])
        #expect(
            plan.items.map(\.at) == [base.at(17, 8, 50), base.at(17, 9, 20), base.at(17, 9, 50), base.at(17, 10, 0)])
        #expect(plan.items.prefix(2).allSatisfy { $0.sounds })
    }

    @Test func aVirtualEventRingsTenAndTwoMinutesBeforeAndSaysItIsVirtual() {
        let call = PlannedAlert(
            key: "call", title: "Call", location: "Microsoft Teams Meeting", startsAt: base.at(17, 10, 0),
            alertAt: base.at(17, 9, 50), type: AlertType.notification, endsAt: base.at(17, 10, 30),
            remindersSet: false)
        #expect(call.effectiveMode == .virtual)
        let state = AlertsState(configured: true, alerts: [call], routines: [])
        let plan = DayTimeline.plan(state: state, day: base.thu, now: base.at(17, 0, 0), calendar: base.calendar)
        #expect(base.titles(plan) == ["note Call 10 min before", "note Call 2 min before", "event Call"])
        // A Teams meeting is never the first place to leave for.
        #expect(plan.firstPlace == nil)
    }

    @Test func theOwnersChoiceOfModeWinsOverTheLocation() {
        var room = PlannedAlert(
            key: "room", title: "Room", location: "Conference room B", startsAt: base.at(17, 10, 0),
            alertAt: base.at(17, 9, 50), remindersSet: false)
        #expect(room.effectiveMode == .inPerson)
        room.mode = .virtual
        #expect(room.allNotifications.map(\.key) == ["room#10", "room#2"])
        #expect(!room.leaveBy)
        var link = PlannedAlert(
            key: "l", title: "L", location: nil, startsAt: base.at(17, 10, 0), alertAt: base.at(17, 9, 50),
            meetingLink: true)
        #expect(link.detectedMode == .virtual)
        link.meetingLink = false
        #expect(link.detectedMode == .virtual)
        #expect(EventMode.isMeetingLink("https://us02web.zoom.us/j/123"))
        #expect(!EventMode.isMeetingLink("1 Main St"))
    }

    @Test func remindersTheOwnerSetReplaceTheDefaults() {
        let call = PlannedAlert(
            key: "call", title: "Call", location: "zoom.us/j/1", startsAt: base.at(17, 10, 0),
            alertAt: base.at(17, 9, 30),
            notifications: [EventNotification(key: "call#30", leadMinutes: 30, alertAt: base.at(17, 9, 30))],
            remindersSet: true)
        #expect(call.allNotifications.map(\.key) == ["call#30"])
    }

    @Test func theArrivalBufferAndGetReadyLeadAreSettingsWithBounds() throws {
        let json = #"{"phoneSound":"default","arrivalBufferMinutes":500,"getReadyMinutes":-3}"#
        let settings = try JSONDecoder().decode(PhoneSettings.self, from: Data(json.utf8))
        #expect(settings.arrivalBufferMinutes == PhoneSettings.maxArrivalBufferMinutes)
        #expect(settings.getReadyMinutes == 0)
        let old = try JSONDecoder().decode(PhoneSettings.self, from: Data(#"{"phoneSound":"default"}"#.utf8))
        #expect(old.arrivalBufferMinutes == 15 && old.getReadyMinutes == 30)
    }
}
