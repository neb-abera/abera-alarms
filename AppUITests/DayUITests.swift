import XCTest

/// The Day tab and routine exceptions, each reached through a control on
/// the screen. `-demo-day` puts Get ready 20 minutes after launch, Shower
/// inside Team sync, and Dress ending too late for Office visit. `-demo-exception`
/// gives Run a change for the next 3 days, an off day, and a change that ended.
/// Neb asked for both on 2026-12-15.
final class DayUITests: AlarmsUITestCase {
    /// A swipe takes 6 to 9 s on the Xcode 27 runner, and a Day test
    /// scrolls the list many times. The default 2 minutes ran out on
    /// 2026-12-16 with every row found.
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 300
    }

    // MARK: Helpers

    func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func starting(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    func iso(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    func day(_ offset: Int, from date: Date = Date()) -> String {
        iso(Calendar.current.date(byAdding: .day, value: offset, to: date)!)
    }

    /// Taps the chip of the date `date` falls on, so a test near midnight
    /// still finds its rows.
    /// The chips sit at the top of the list, so a list scrolled down has
    /// not built them: swipe back up until the chip is there.
    func show(_ isoDay: String, in app: XCUIApplication) {
        let chip = app.buttons["day-chip-\(isoDay)"]
        if !chip.waitForExistence(timeout: 3) {
            let list = app.collectionViews.firstMatch
            for _ in 0..<8 where !chip.exists { list.swipeDown() }
        }
        XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
        // The strip scrolls sideways, and a chip past its edge takes no tap.
        // On CI in UTC on 2026-12-19 Wed 23 sat at x 370 to 447 in a strip
        // ending at 370, and its tap left Sun 20 showing.
        let strip = app.scrollViews.containing(.button, identifier: "day-chip-\(isoDay)").firstMatch
        for _ in 0..<6 {
            let inside = strip.frame.insetBy(dx: 4, dy: 0)
            if chip.frame.minX >= inside.minX && chip.frame.maxX <= inside.maxX { break }
            if chip.frame.maxX > inside.maxX {
                strip.swipeLeft(velocity: .slow)
            } else {
                strip.swipeRight(velocity: .slow)
            }
        }
        chip.tap()
        XCTAssertTrue(poll(5) { chip.isSelected }, app.debugDescription)
    }

    /// Scrolls the day's list until the element can be tapped.
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            list.swipeUp()
        }
        for _ in 0..<8 {
            if element.exists && element.isHittable { break }
            list.swipeDown()
        }
        // A row under the tab bar's hard edge reads as hittable, but a tap
        // there misses it. Shower sat at y 767 under a bar at 791, and its
        // page never opened (CI, 2026-12-21 00:32 UTC). Short drags lift it
        // clear without jumping past it.
        let bar = app.tabBars.firstMatch
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        for _ in 0..<4 where element.exists && bar.exists && element.frame.maxY > bar.frame.minY - 8 {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -180)))
        }
    }

    /// Waits for a row of the day, scrolling to it: the list builds only
    /// the rows near the screen, so a row below the fold does not exist yet.
    func revealRow(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 3) && element.isHittable { return true }
        scrollTo(element, in: app)
        return element.exists
    }

    /// The flag on a step or ring whose text holds `text`.
    func conflict(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'conflict-routine:' AND label CONTAINS %@", text)
        ).firstMatch
    }

    /// The demo day's start, by the rule of Demo.dayStart: the launch, or
    /// 08:00 the next day when the day's rows would pass midnight.
    func demoStart(_ launched: Date) -> Date {
        let calendar = Calendar.current
        if calendar.isDate(launched.addingTimeInterval(170 * 60), inSameDayAs: launched) { return launched }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: launched))!
        return tomorrow.addingTimeInterval(8 * 3600)
    }

    /// The day of `-demo-day`'s rows: Get ready rings 20 minutes after the start.
    func demoDay(_ app: XCUIApplication, launched: Date) {
        show(iso(demoStart(launched).addingTimeInterval(20 * 60)), in: app)
    }

    // MARK: The Day tab

    func testTheAppOpensOnTheDayTab() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset-steps-open"]
        start(app, in: self)
        let day = app.tabBars.buttons["Day"]
        XCTAssertTrue(day.waitForExistence(timeout: 15))
        XCTAssertTrue(day.isSelected)
        XCTAssertTrue(app.navigationBars["Day"].exists)
        // The other tabs stay as they were.
        // Five tabs, each one tap. The date calculator is a button on Countdowns.
        for tab in ["Alarms", "Timer", "Calendar", "Countdowns"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, tab)
        }
    }

    /// A step on the Day tab is renamed from the page its tap opens. The
    /// name reaches abera.tech and holds across a relaunch. Neb asked on
    /// 2026-12-19.
    func testAStepIsRenamedFromItsPageOnTheDayTab() {
        let launched = Date()
        let app = launch("-demo-day", "-demo-keep-fresh", tab: "Day")
        demoDay(app, launched: launched)
        let shower = starting(app, "day-step-Shower-")
        scrollTo(shower, in: app)
        XCTAssertTrue(shower.waitForExistence(timeout: 10), app.debugDescription)
        shower.tap()
        let name = app.textFields["step-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        replace(name, with: "Cold shower\n", in: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(starting(app, "day-step-Cold shower-").waitForExistence(timeout: 5), app.debugDescription)

        RunLoop.current.run(until: Date().addingTimeInterval(3))
        app.terminate()
        app.launchArguments = ["-demo", "-demo-keep"]
        app.launch()
        demoDay(app, launched: launched)
        let kept = starting(app, "day-step-Cold shower-")
        scrollTo(kept, in: app)
        XCTAssertTrue(kept.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testRingsStepsEventsAndTheTimeToLeaveShowInTimeOrder() {
        let launched = Date()
        let app = launch("-demo-day", tab: "Day")
        demoDay(app, launched: launched)
        let ring = starting(app, "day-ring-Get ready-")
        let shower = starting(app, "day-step-Shower-")
        let dress = starting(app, "day-step-Dress-")
        let sync = any(app, "day-event-sync")
        let leave = any(app, "leave-by")
        let office = any(app, "day-event-office")
        XCTAssertTrue(revealRow(ring, in: app), app.debugDescription)
        // Get ready 20, then Team sync at 30. Compared here, where the list
        // has just built both rows: scrolling back to Get ready later can
        // leave it at the bottom edge with Team sync not built.
        XCTAssertTrue(sync.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertLessThan(ring.frame.minY, sync.frame.minY)
        for element in [shower, sync, dress, leave, office] {
            scrollTo(element, in: app)
            XCTAssertTrue(element.exists, app.debugDescription)
        }
        // Team sync and Shower at 30, in that order, compared where both
        // rows are built. DayTimelineTests checks the whole order.
        scrollTo(shower, in: app)
        XCTAssertTrue(sync.exists, app.debugDescription)
        XCTAssertLessThan(sync.frame.minY, shower.frame.minY)
        scrollTo(leave, in: app)
        XCTAssertTrue(leave.label.contains("Leave by"), leave.label)
        XCTAssertTrue(leave.label.contains("40 min drive from here"), leave.label)
        // The all-day Holiday is listed and raises no flag. It sits at the
        // top of the day, so its row is built only once the list is back there.
        // Swipe toward the top only: scrollTo goes down first, and 8 wasted
        // swipes cost over a minute on the Xcode 27 runner.
        let holiday = any(app, "day-event-holiday")
        for _ in 0..<8 where !(holiday.exists && holiday.isHittable) {
            app.collectionViews.firstMatch.swipeDown()
        }
        XCTAssertTrue(holiday.exists, app.debugDescription)
        XCTAssertFalse(any(app, "conflict-event-holiday").exists)
    }

    func testAStepInAMeetingIsFlaggedOnBothRowsAndOneTapDelaysItPastTheMeeting() {
        let launched = Date()
        let app = launch("-demo-day", tab: "Day")
        demoDay(app, launched: launched)
        let flag = conflict(app, containing: "Rings during Team sync")
        XCTAssertTrue(revealRow(flag, in: app), app.debugDescription)
        let meeting = any(app, "conflict-event-sync")
        scrollTo(meeting, in: app)
        XCTAssertTrue(meeting.label.contains("1 alarm rings during it"), meeting.label)

        let delay = starting(app, "fix-delay-routine:")
        scrollTo(delay, in: app)
        delay.tap()
        // The delay moves the ring and every step past the meeting: no flag is left.
        XCTAssertTrue(waitForGone(conflict(app, containing: "Rings during")), app.debugDescription)
        XCTAssertFalse(any(app, "conflict-event-sync").exists)
        // The Alarms tab shows the ring delayed too.
        open("Alarms", in: app)
        let time = any(app, "ring-time-Get ready")
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed"), app.debugDescription)
    }

    func testSkipThisRingClearsTheFlag() {
        let launched = Date()
        let app = launch("-demo-day", tab: "Day")
        demoDay(app, launched: launched)
        let skip = starting(app, "fix-skip-routine:")
        XCTAssertTrue(revealRow(skip, in: app), app.debugDescription)
        skip.tap()
        XCTAssertTrue(waitForGone(conflict(app, containing: "Rings during")), app.debugDescription)
        let mark = any(app, "day-ring-mark-Get ready")
        scrollTo(mark, in: app)
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"))
    }

    func testARoutineThatEndsTooLateToLeaveIsMovedEarlierInOneTap() {
        let launched = Date()
        let app = launch("-demo-day", tab: "Day")
        demoDay(app, launched: launched)
        let late = starting(app, "conflict-routine:")
        XCTAssertTrue(revealRow(late, in: app), app.debugDescription)
        let earlier = starting(app, "fix-earlier-")
        scrollTo(earlier, in: app)
        XCTAssertTrue(earlier.exists, app.debugDescription)
        // Dress ends at 45, leave at 50 less 10 to spare: 5 minutes over.
        XCTAssertTrue(earlier.label.contains("This Day"), earlier.label)
        earlier.tap()
        let changed = starting(app, "day-exception-Get ready-")
        scrollTo(changed, in: app)
        XCTAssertTrue(changed.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(starting(app, "fix-earlier-").exists)
    }

    func testDoneAndACheckOffOnTheDayTabShowOnTheAlarmsTab() {
        let launched = Date()
        let app = launch("-demo-day", tab: "Day")
        demoDay(app, launched: launched)
        let check = starting(app, "day-check-Shower-")
        XCTAssertTrue(revealRow(check, in: app), app.debugDescription)
        check.tap()
        XCTAssertTrue(waitFor(check, labelContaining: "Undo Shower"))
        let done = app.buttons["day-ring-done-Get ready"]
        scrollTo(done, in: app)
        done.tap()
        let mark = any(app, "day-ring-mark-Get ready")
        XCTAssertTrue(revealRow(mark, in: app), app.debugDescription)
        XCTAssertTrue(waitFor(mark, labelContaining: "Done"), app.debugDescription)
        open("Alarms", in: app)
        XCTAssertTrue(waitFor(any(app, "ring-mark-Get ready"), labelContaining: "Done"), app.debugDescription)
    }

    func testTheEventTypeMenuWorksFromTheDayTabAndTheCalendarTabShowsIt() {
        let launched = Date()
        let app = launch(tab: "Day")
        // The demo Lunch starts 130 minutes after launch, so after 21:50 it
        // falls on the next day. CI ran at 21:36 UTC on 2026-12-16 and found
        // no Lunch on the day it showed.
        show(iso(launched.addingTimeInterval(130 * 60)), in: app)
        let menu = app.buttons["day-event-type-lunch"]
        scrollTo(menu, in: app)
        XCTAssertTrue(menu.exists, app.debugDescription)
        menu.tap()
        let off = app.buttons["Off"]
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        off.tap()
        XCTAssertTrue(waitFor(app.buttons["day-event-type-lunch"], labelContaining: "Off"))
        open("Calendar", in: app)
        XCTAssertTrue(waitFor(app.buttons["type-lunch"], labelContaining: "Off"))
    }

    /// Maps has no origin: the event's row says it has no time to leave.
    func testWithLocationOffTheEventSaysItHasNoTimeToLeave() {
        executionTimeAllowance = 300
        let launched = Date()
        let app = launch("-demo-day", "-demo-location-denied", tab: "Day")
        demoDay(app, launched: launched)
        let home = app.buttons["set-home-address"]
        scrollTo(home, in: app)
        XCTAssertTrue(home.waitForExistence(timeout: 10), app.debugDescription)
        let problem = any(app, "travel-problem")
        XCTAssertTrue(problem.waitForExistence(timeout: 10), app.debugDescription)
        // Icon and words read as one line.
        XCTAssertTrue(problem.label.contains("No time to leave"), problem.label)
    }

    /// A step that rests today says so on the Day tab, and an alarm a
    /// change turns off opens that change from its Change button.
    func testTheDayShowsARestingStepAndOpensTheChangeThatTurnedAnAlarmOff() {
        executionTimeAllowance = 300
        let app = launch("-demo-alternate", "-demo-exception", tab: "Day")
        let resting = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-resting-'")
        ).firstMatch
        var seen = resting.waitForExistence(timeout: 5)
        if !seen {
            show(day(1), in: app)
            seen = resting.waitForExistence(timeout: 5)
        }
        if !seen { scrollTo(resting, in: app) }
        XCTAssertTrue(resting.exists, app.debugDescription)
        XCTAssertTrue(resting.label.contains("rests today"), resting.label)

        show(day(4), in: app)
        XCTAssertTrue(any(app, "day-off-Run-\(day(4))").waitForExistence(timeout: 5), app.debugDescription)
        let change = app.buttons["day-off-change-Run"]
        scrollTo(change, in: app)
        change.tap()
        XCTAssertTrue(any(app, "exception-preview").waitForExistence(timeout: 5), app.debugDescription)
    }

    /// The Day tab keeps its own editor: the Calendar list's sheet is not on
    /// screen there.
    func testTappingAnEventOnTheDayTabOpensItsEditor() {
        let launched = Date()
        let app = launch(tab: "Day")
        // Lunch starts 130 minutes after launch: tomorrow, late in the evening.
        show(iso(launched.addingTimeInterval(130 * 60)), in: app)
        let row = any(app, "day-event-lunch")
        scrollTo(row, in: app)
        XCTAssertTrue(row.exists, app.debugDescription)
        // A touch on the row's title, as a finger gives it. XCUITest's tap
        // on this row's element opened nothing in 6 runs of 6, Eastern and
        // UTC, where touches at the same point and on each line opened the
        // editor every time (simulator pass of 2026-12-19).
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25)).tap()
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(title.value as? String, "Lunch")
    }

    func testRingUntilStoppedOnTheDayTabAsksForTheLead() {
        let launched = Date()
        let app = launch(tab: "Day")
        // Lunch starts 130 minutes after launch: tomorrow, late in the evening.
        show(iso(launched.addingTimeInterval(130 * 60)), in: app)
        let menu = app.buttons["day-event-type-lunch"]
        scrollTo(menu, in: app)
        XCTAssertTrue(menu.exists, app.debugDescription)
        menu.tap()
        let ring = app.buttons["Ring until stopped"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        ring.tap()
        XCTAssertTrue(app.textFields["event-lead-amount"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testWithLocationOffTheDayAsksForAHomeAddressAndThenUsesIt() {
        executionTimeAllowance = 300
        let launched = Date()
        let app = launch("-demo-day", "-demo-location-denied", tab: "Day")
        demoDay(app, launched: launched)
        let home = app.buttons["set-home-address"]
        scrollTo(home, in: app)
        XCTAssertTrue(home.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["allow-location"].exists)
        app.buttons["set-home-address"].tap()
        let field = app.descendants(matching: .any)["home-address"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("10 Home Rd")
        app.buttons["save-travel"].tap()
        let leave = any(app, "leave-by")
        scrollTo(leave, in: app)
        XCTAssertTrue(waitFor(leave, labelContaining: "from home", timeout: 10), app.debugDescription)
    }

    func testTheDateStripAndTheArrowsMoveBetweenDays() {
        let app = launch(tab: "Day")
        XCTAssertTrue(app.buttons["day-chip-\(day(0))"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["day-previous"].isEnabled)
        app.buttons["day-next"].tap()
        XCTAssertTrue(poll(5) { app.buttons["day-chip-\(self.day(1))"].isSelected })
        app.buttons["day-chip-\(day(7))"].tap()
        XCTAssertFalse(app.buttons["day-next"].isEnabled)
        app.buttons["day-previous"].tap()
        XCTAssertTrue(poll(5) { app.buttons["day-chip-\(self.day(6))"].isSelected })
    }

    func testADayPastTheEventsHorizonSaysItsEventsAreNotLoaded() {
        let app = launch(tab: "Day")
        show(day(7), in: app)
        let note = any(app, "events-horizon")
        scrollTo(note, in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(note.label.contains("not loaded yet"), note.label)
        show(day(0), in: app)
        XCTAssertTrue(waitForGone(any(app, "events-horizon")))
    }

    // MARK: Exceptions

    func testAChangeMovesTheRingOnItsDaysTurnsItOffAndAnEndedOneNoLongerApplies() {
        let app = launch("-demo-exception", tab: "Day")
        // Tomorrow: 04:45, changed, Stretch moves with it.
        show(day(1), in: app)
        let tomorrow = any(app, "day-ring-Run-\(day(1))T05:30")
        scrollTo(tomorrow, in: app)
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(tomorrow.label.contains("04:45"), tomorrow.label)
        XCTAssertTrue(any(app, "day-exception-Run-\(day(1))T05:30").exists)
        // Each row is revealed before it is read: the list builds only the
        // rows near the screen, and Stretch sat below it (CI on #105, 15:25).
        let stretch = any(app, "day-step-Stretch-\(day(1))T05:30")
        XCTAssertTrue(revealRow(stretch, in: app), app.debugDescription)
        XCTAssertTrue(stretch.label.contains("04:55"), stretch.label)
        // The day after the range: off.
        show(day(4), in: app)
        XCTAssertTrue(revealRow(any(app, "day-off-Run-\(day(4))"), in: app), app.debugDescription)
        // Back to 05:30 after it, and today, whose change ended yesterday.
        show(day(5), in: app)
        let after = any(app, "day-ring-Run-\(day(5))T05:30")
        XCTAssertTrue(revealRow(after, in: app), app.debugDescription)
        XCTAssertTrue(after.label.contains("05:30"), after.label)
        XCTAssertFalse(any(app, "day-exception-Run-\(day(5))T05:30").exists)
    }

    func testChangeForThisDayIsOneTapFromTheDayAndFillsInTheDate() {
        let app = launch("-demo-exception", tab: "Day")
        show(day(5), in: app)
        let change = app.buttons["day-change-Run-\(day(5))T05:30"]
        scrollTo(change, in: app)
        XCTAssertTrue(change.exists, app.debugDescription)
        change.tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.label.contains("1 day"), preview.label)
        app.segmentedControls["exception-kind"].buttons["Off"].tap()
        app.buttons["save-exception"].tap()
        XCTAssertTrue(any(app, "day-off-Run-\(day(5))").waitForExistence(timeout: 5), app.debugDescription)
        // The editor on the Alarms tab lists it too.
        open("Alarms", in: app)
        openRoutine(app, "Run")
        let listed = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'exception-' AND label CONTAINS 'Off'")
        )
        reach(listed.element(boundBy: 1), in: app)
        XCTAssertGreaterThanOrEqual(listed.count, 2, app.debugDescription)
    }

    /// On 2026-12-17 an Off change for one day, limited to weekdays that
    /// left that day out, saved. It changed no day, and the editor listed
    /// the day as "Off". Save now waits for a day the change covers.
    /// A change's summary names the change that follows it. In build 408
    /// it said the normal time came back the next day, though a saved
    /// change already moved that day (2026-12-19).
    func testAChangeSummaryNamesTheChangeAfterIt() {
        let app = launch("-demo-exception", tab: "Day")
        let date = day(0)
        let change = app.buttons["day-change-Run-\(date)T05:30"]
        scrollTo(change, in: app)
        XCTAssertTrue(change.exists, app.debugDescription)
        change.tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(preview.label.contains("then 04:45 from "), preview.label)
        XCTAssertFalse(preview.label.contains("05:30 again"), preview.label)
    }

    func testAChangeThatCoversNoDayCannotBeSaved() {
        let app = launch("-demo-exception", tab: "Day")
        let date = day(5)
        show(date, in: app)
        let change = app.buttons["day-change-Run-\(date)T05:30"]
        scrollTo(change, in: app)
        XCTAssertTrue(change.exists, app.debugDescription)
        change.tap()
        XCTAssertTrue(any(app, "exception-preview").waitForExistence(timeout: 5), app.debugDescription)
        app.segmentedControls["exception-kind"].buttons["Off"].tap()
        let limited = app.switches["exception-limited"]
        reach(limited, in: app)
        limited.switches.firstMatch.tap()
        // ISO weekday of the date: Monday 1 to Sunday 7.
        let weekday =
            (Calendar.current.component(.weekday, from: Calendar.current.date(byAdding: .day, value: 5, to: Date())!)
                + 5) % 7 + 1
        let only = app.buttons["exception-day-\(weekday)"]
        reach(only, in: app)
        XCTAssertEqual(only.value as? String, "On", app.debugDescription)
        only.tap()
        let save = app.buttons["save-exception"]
        XCTAssertFalse(save.isEnabled, "Save stays on for a change that covers no day")
        let problem = any(app, "exception-problem")
        reach(problem, in: app)
        XCTAssertTrue(problem.exists, app.debugDescription)
        XCTAssertTrue(problem.label.contains("is changed. Choose other dates or weekdays."), problem.label)
        // Its own weekday back on, the change covers one day and saves.
        reach(only, in: app)
        only.tap()
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(any(app, "exception-problem").exists)
    }

    func testAnExceptionAddedInTheEditorMovesTheRingAndDeletingItBringsTheTimeBack() {
        let app = launch("-demo-exception", tab: "Alarms")
        openRoutine(app, "Run")
        let add = app.buttons["add-exception"]
        reach(add, in: app)
        add.tap()
        // A new change starts on today, an hour early: 04:30.
        let preview = any(app, "exception-preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.label.contains("Rings at 04:30"), preview.label)
        app.buttons["save-exception"].tap()
        app.buttons["save-routine"].tap()
        open("Day", in: app)
        show(day(0), in: app)
        let today = any(app, "day-ring-Run-\(day(0))T05:30")
        scrollTo(today, in: app)
        XCTAssertTrue(waitFor(today, labelContaining: "04:30"), app.debugDescription)

        open("Alarms", in: app)
        openRoutine(app, "Run")
        let delete = app.buttons["delete-exception-1"]
        reach(delete, in: app)
        delete.tap()
        app.buttons["save-routine"].tap()
        open("Day", in: app)
        // Scroll first: at 00:40 the demo Lunch sits above 05:30 and the Run
        // row was below the screen, not built (CI on #105, 2026-12-17).
        let back = any(app, "day-ring-Run-\(day(0))T05:30")
        scrollTo(back, in: app)
        XCTAssertTrue(waitFor(back, labelContaining: "05:30", timeout: 10), app.debugDescription)
    }

    func testAnExceptionCanAddADayTheAlarmSkips() {
        let app = launch("-demo-exception", tab: "Day")
        // Commute rings Monday to Friday at 07:00. Its change adds the next Saturday at 08:00.
        let saturday = Calendar.current.nextDate(
            after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!
        let date = iso(saturday)
        show(date, in: app)
        let added = any(app, "day-ring-Commute-\(date)T07:00")
        scrollTo(added, in: app)
        XCTAssertTrue(added.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(added.label.contains("08:00"), added.label)
        // The editor names it by its weekday, and the sheet offers the weekdays.
        open("Alarms", in: app)
        openRoutine(app, "Commute")
        let row = any(app, "exception-0")
        reach(row, in: app)
        XCTAssertTrue(row.label.contains("Rings at 08:00"), row.label)
        row.tap()
        let saturdayButton = app.buttons["exception-day-6"]
        XCTAssertTrue(saturdayButton.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(saturdayButton.value as? String, "On")
        XCTAssertEqual(app.buttons["exception-day-1"].value as? String, "Off")
    }

    func testAChangeShowsBeforeAberaTechAnswersAndSaysItIsSending() {
        // Every change waits 10 minutes for abera.tech.
        let app = launch("-demo-exception", "-demo-held", tab: "Day")
        show(day(5), in: app)
        let change = app.buttons["day-change-Run-\(day(5))T05:30"]
        scrollTo(change, in: app)
        change.tap()
        app.segmentedControls["exception-kind"].buttons["Off"].tap()
        app.buttons["save-exception"].tap()
        XCTAssertTrue(any(app, "day-off-Run-\(day(5))").waitForExistence(timeout: 5), app.debugDescription)
        open("Alarms", in: app)
        XCTAssertTrue(any(app, "routine-sync-Run").waitForExistence(timeout: 10), app.debugDescription)
    }

    // MARK: Large text

    func dayFits(at size: String) {
        executionTimeAllowance = 300
        let launched = Date()
        let app = launch("-demo-day", "-UIPreferredContentSizeCategoryName", size, tab: "Day")
        demoDay(app, launched: launched)
        XCTAssertTrue(revealRow(starting(app, "day-ring-Get ready-"), in: app), app.debugDescription)
        let width = app.windows.firstMatch.frame.width
        let height = app.windows.firstMatch.frame.height
        let list = app.collectionViews.firstMatch
        // The Day tab's own controls, each on screen, inside the width.
        let controls = list.buttons.matching(
            NSPredicate(
                format:
                    "identifier BEGINSWITH 'fix-' OR identifier BEGINSWITH 'day-ring-' OR identifier BEGINSWITH 'day-change-' OR identifier BEGINSWITH 'day-check-' OR identifier BEGINSWITH 'set-home' OR identifier BEGINSWITH 'allow-location'"
            ))
        var seen = 0
        for _ in 0..<5 {
            for button in controls.allElementsBoundByIndex where button.exists {
                let frame = button.frame
                guard frame.width > 0, frame.minY > 0, frame.maxY < height else { continue }
                seen += 1
                XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(size): \(button.identifier) is cut off")
                XCTAssertLessThanOrEqual(frame.maxX, width + 1, "\(size): \(button.identifier) is cut off")
            }
            list.swipeUp()
        }
        XCTAssertGreaterThan(seen, 4, "\(size): too few controls were checked")
        // Each fix keeps its words on one line: no taller than Done.
        let delay = starting(app, "fix-delay-routine:")
        scrollTo(delay, in: app)
        let skip = starting(app, "fix-skip-routine:")
        XCTAssertEqual(delay.frame.height, skip.frame.height, accuracy: 2, "\(size): a fix wrapped")
    }

    func testTheDayFitsAtXXXLText() {
        dayFits(at: "UICTContentSizeCategoryXXXL")
    }

    func testTheDayFitsAtAccessibilityLargeText() {
        dayFits(at: "UICTContentSizeCategoryAccessibilityL")
    }

    func testTheExceptionSheetFitsAtAccessibilityLargeText() {
        let app = launch(
            "-demo-exception", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
            tab: "Day")
        show(day(5), in: app)
        let change = app.buttons["day-change-Run-\(day(5))T05:30"]
        scrollTo(change, in: app)
        XCTAssertTrue(change.exists, app.debugDescription)
        let width = app.windows.firstMatch.frame.width
        XCTAssertLessThanOrEqual(change.frame.maxX, width + 1)
        change.tap()
        let save = app.buttons["save-exception"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        for id in ["exception-kind", "exception-limited"] {
            let element = any(app, id)
            reach(element, in: app)
            XCTAssertTrue(element.exists, "\(id)\n\(app.debugDescription)")
            XCTAssertLessThanOrEqual(element.frame.maxX, width + 1, id)
            XCTAssertGreaterThanOrEqual(element.frame.minX, 0, id)
        }
        XCTAssertLessThanOrEqual(save.frame.maxX, width + 1)
    }
}
