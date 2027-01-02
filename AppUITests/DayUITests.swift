import XCTest

/// The Agenda tab, changes to an alarm or a step, and an event's reminders,
/// each reached through a control on the screen. `-demo-day` puts Get ready
/// 20 minutes after launch, Shower inside Team sync, Dress ending too late
/// for Office visit, and Dentist with two reminders and its time to leave.
/// `-demo-exception` gives Run a change for 3 days from tomorrow, an off day,
/// a change that ended, and Stretch off for the 2 rings after the off day.
/// Neb asked on 2026-12-15 and on 2026-12-17.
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

    /// The phone's own short time, as the Agenda writes it.
    func clock(_ hour: Int, _ minute: Int) -> String {
        Calendar.current.date(from: DateComponents(hour: hour, minute: minute))!
            .formatted(date: .omitted, time: .shortened)
    }

    /// Scrolls the Agenda until the element can be tapped: down first, then
    /// back up. The list builds only the rows near the screen, so a row
    /// below the fold does not exist yet.
    /// `fast` swipes cover the eight days in few steps. A slow swipe does
    /// not jump past a short row between two the test already found.
    /// A row counts as reached only once it clears the tab bar. A row half
    /// under the bar is hittable at its center, and a tap near its top
    /// landed on the Agenda tab, which scrolled the list back to the top
    /// (CI at 07:59 UTC, 2026-12-21). Where a row stops depends on the hour,
    /// since the day's rings at fixed times sit above or below it.
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 12, fast: Bool = true) {
        let list = app.collectionViews.firstMatch
        let velocity: XCUIGestureVelocity = fast ? .fast : .default
        let tab = app.tabBars.buttons.firstMatch
        let bottom = tab.exists ? tab.frame.minY : app.windows.firstMatch.frame.maxY - 80
        let bar = app.navigationBars.firstMatch
        let top = bar.exists ? bar.frame.maxY : 120
        // A row taller than half the screen, at the largest text, never
        // clears the bar whole: its top 120 points above the bar will do.
        // A row under the navigation bar is not clear either. It still reads
        // as hittable, and a tap there goes to the bar, which scrolls the
        // list to its top: the Lunch event's menu never opened (CI, Xcode
        // 27, 14:55 and 15:50 UTC, 2026-12-23).
        func clear() -> Bool {
            let frame = element.frame
            guard frame.minY >= top else { return false }
            return frame.maxY <= bottom || (frame.height > bottom / 2 && frame.minY < bottom - 120)
        }
        // Once the list has built the row, quarter-screen drags toward it.
        // A fast swipe moves about a screen: it built the reminder row off
        // screen, the next swipe carried it past, and the swipes back
        // jumped over it again (CI at 08:01 UTC, 2026-12-21).
        func reached() -> Bool {
            for _ in 0..<8 {
                guard element.exists else { return false }
                // Place first: asking whether a button far below the screen
                // is hittable failed the test (simulator, 2026-12-31).
                if clear() && element.isHittable { return true }
                // Above the screen or under the navigation bar: drag down.
                // Below the screen or under the tab bar: drag up.
                nudge(app, up: element.frame.minY >= top)
            }
            return element.exists && clear() && element.isHittable
        }
        for _ in 0..<swipes {
            if reached() { return }
            list.swipeUp(velocity: velocity)
        }
        for _ in 0..<(swipes * 2) {
            if reached() { return }
            list.swipeDown(velocity: velocity)
        }
    }

    func revealRow(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        // The same test of reached as scrollTo: hittable alone let a row
        // under the tab bar through.
        _ = element.waitForExistence(timeout: 3)
        scrollTo(element, in: app)
        return element.exists && element.isHittable
    }

    /// The flag on a step or ring whose text holds `text`.
    func conflict(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'conflict-routine:' AND label CONTAINS %@", text)
        ).firstMatch
    }

    /// Opens the change sheet for an alarm with a swipe right on its row, then Change.
    func openChange(_ label: String, in app: XCUIApplication) {
        let row = routine(app, label)
        // The Alarms list is in the order the alarms next ring, so a row's
        // place depends on the hour. After 07:00 Commute sorts last.
        scrollTo(row, in: app)
        row.swipeRight()
        let change = app.buttons["Change"]
        if change.waitForExistence(timeout: 5) {
            change.tap()
        } else {
            // The long press holds the same: at the largest text the row is
            // taller than the screen and a swipe may land on its text.
            row.press(forDuration: 1.2)
            let menu = app.buttons["context-change"]
            XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
            menu.tap()
        }
        XCTAssertTrue(app.buttons["save-exception"].waitForExistence(timeout: 5), app.debugDescription)
    }

    // MARK: The Agenda

    func testTheAppOpensOnTheAgenda() {
        continueAfterFailure = false
        let app = aberaAlarms()
        app.launchArguments = ["-demo", "-reset-steps-open"]
        start(app, in: self)
        let agenda = app.tabBars.buttons["Agenda"]
        XCTAssertTrue(agenda.waitForExistence(timeout: 15))
        XCTAssertTrue(agenda.isSelected)
        XCTAssertTrue(app.navigationBars["Agenda"].exists)
        // Five tabs, each one tap, and Countdowns under More (Neb's option A,
        // 2026-12-25).
        for tab in ["Alarms", "Timer", "Calendar", "More"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, tab)
        }
        XCTAssertFalse(app.tabBars.buttons["Day"].exists)
    }

    /// A step on the Agenda is renamed from the page its tap opens. The
    /// name reaches abera.tech and holds across a relaunch. Neb asked on
    /// 2026-12-19.
    func testAStepIsRenamedFromItsPageOnTheAgenda() {
        let app = launch("-demo-day", "-demo-keep-fresh", tab: "Agenda")
        let shower = starting(app, "day-step-Shower-")
        XCTAssertTrue(revealRow(shower, in: app), app.debugDescription)
        tapRow(shower, in: app)
        let name = app.textFields["step-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        replace(name, with: "Cold shower\n", in: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(starting(app, "day-step-Cold shower-").waitForExistence(timeout: 5), app.debugDescription)

        RunLoop.current.run(until: Date().addingTimeInterval(3))
        app.terminate()
        app.launchArguments = ["-demo", "-demo-keep"]
        app.launch()
        open("Agenda", in: app)
        XCTAssertTrue(revealRow(starting(app, "day-step-Cold shower-"), in: app), app.debugDescription)
    }

    func testRingsStepsRemindersTheTimeToLeaveAndEventsShowInTheOrderTheyGoOff() {
        let app = launch("-demo-day", tab: "Agenda")
        let ring = starting(app, "day-ring-Get ready-")
        let shower = starting(app, "day-step-Shower-")
        let sync = any(app, "day-event-sync")
        let leave = any(app, "leave-by")
        let hour = any(app, "day-note-dentist#60")
        let quarter = any(app, "day-note-dentist#15")
        let dentist = any(app, "day-event-dentist")
        XCTAssertTrue(revealRow(ring, in: app), app.debugDescription)
        // Get ready at 20 with its steps under it, Shower at 30 among them,
        // then Team sync at 30. A ring's steps sit under the ring, which
        // opens and closes them (option C, 2026-12-21). Each pair is compared
        // where both rows are built. DayTimelineTests checks the whole order.
        scrollTo(shower, in: app)
        XCTAssertTrue(ring.exists, app.debugDescription)
        XCTAssertLessThan(ring.frame.minY, shower.frame.minY)
        scrollTo(sync, in: app)
        XCTAssertTrue(shower.exists, app.debugDescription)
        XCTAssertLessThan(shower.frame.minY, sync.frame.minY)
        scrollTo(leave, in: app)
        XCTAssertTrue(leave.label.contains("Leave for Office visit"), leave.label)
        XCTAssertTrue(leave.label.contains("40 min drive from here"), leave.label)
        // The dentist's two reminders, then the event.
        scrollTo(hour, in: app)
        XCTAssertTrue(hour.label.contains("Reminder 1 h before"), hour.label)
        scrollTo(quarter, in: app)
        XCTAssertTrue(
            dentist.exists
                || {
                    scrollTo(dentist, in: app); return dentist.exists
                }(), app.debugDescription)
        scrollTo(quarter, in: app)
        if dentist.exists { XCTAssertLessThan(quarter.frame.minY, dentist.frame.minY) }
        XCTAssertTrue(quarter.label.contains("Reminder 15 min before"), quarter.label)
    }

    func testEveryDayOfTheWeekIsOneListWithItsOwnHeading() {
        let app = launch(tab: "Agenda")
        let today = any(app, "agenda-day-\(day(0))")
        XCTAssertTrue(today.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(today.label.hasPrefix("Today"), today.label)
        let last = any(app, "agenda-day-\(day(7))")
        scrollTo(last, in: app, swipes: 30)
        XCTAssertTrue(last.exists, app.debugDescription)
        XCTAssertFalse(any(app, "agenda-day-\(day(8))").exists)
        // No day strip or arrows: the days run on in one list.
        XCTAssertFalse(app.buttons["day-next"].exists)
        XCTAssertFalse(app.buttons["day-chip-\(day(0))"].exists)
    }

    func testAReminderHasDoneSkipAndDelayOfItsOwn() {
        let app = launch("-demo-day", tab: "Agenda")
        let hour = any(app, "day-note-dentist#60")
        XCTAssertTrue(revealRow(hour, in: app), app.debugDescription)
        // Delay opens the same sheet an alarm's Delay does, with a number to
        // type. It moves the reminder 10 minutes, and says from when. The buttons sit
        // under the row's text, so scroll to the button itself.
        let delay = app.buttons["note-dentist#60-delay"]
        scrollTo(delay, in: app, fast: false)
        delay.tap()
        let field = app.textFields["delay-span-amount"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        keep(app, "Delay on a reminder")
        // Dentist starts 60 minutes after this reminder and ends 60 after that.
        replace(field, with: "180", in: app)
        XCTAssertTrue(any(app, "delay-problem").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["delay-save"].isEnabled)
        replace(field, with: "10", in: app)
        XCTAssertTrue(any(app, "delay-preview").waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["delay-save"].tap()
        // The delay moves the reminder 10 minutes later, below the Leave
        // row, and the list may not have built it there: scroll to it again
        // (simulator, 2026-12-21).
        let delayed = any(app, "day-note-dentist#60")
        XCTAssertTrue(
            poll(15) {
                if !delayed.exists { self.scrollTo(delayed, in: app, swipes: 2, fast: false) }
                return delayed.exists && delayed.label.contains("Delayed from")
            }, app.debugDescription)
        // Skip on the second, then Undo.
        let skip = app.buttons["note-dentist#15-skip"]
        scrollTo(skip, in: app, fast: false)
        skip.tap()
        let mark = any(app, "note-dentist#15-mark")
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"), app.debugDescription)
        app.buttons["note-dentist#15-undo"].tap()
        XCTAssertTrue(app.buttons["note-dentist#15-done"].waitForExistence(timeout: 5), app.debugDescription)
        // Done leaves it listed, marked Done, with nothing left to ring.
        app.buttons["note-dentist#15-done"].tap()
        XCTAssertTrue(waitFor(any(app, "note-dentist#15-mark"), labelContaining: "Done"), app.debugDescription)
        XCTAssertFalse(app.buttons["note-dentist#15-delay"].exists)
    }

    func testAStepInAMeetingIsFlaggedOnBothRowsAndOneTapDelaysItPastTheMeeting() {
        let app = launch("-demo-day", tab: "Agenda")
        let flag = conflict(app, containing: "Rings during Team sync")
        XCTAssertTrue(revealRow(flag, in: app), app.debugDescription)
        let meeting = any(app, "conflict-event-sync")
        scrollTo(meeting, in: app)
        XCTAssertTrue(meeting.label.contains("1 alarm rings during it"), meeting.label)

        let delay = starting(app, "fix-delay-routine:")
        scrollTo(delay, in: app)
        tapRow(delay, in: app)
        // The delay moves the ring and every step past the meeting: no flag is left.
        XCTAssertTrue(waitForGone(conflict(app, containing: "Rings during")), app.debugDescription)
        XCTAssertFalse(any(app, "conflict-event-sync").exists)
        // The Alarms tab shows the ring delayed too.
        open("Alarms", in: app)
        let row = routine(app, "Get ready")
        XCTAssertTrue(waitFor(row, labelContaining: "Delayed"), app.debugDescription)
    }

    func testSkipThisRingClearsTheFlag() {
        let app = launch("-demo-day", tab: "Agenda")
        let skip = starting(app, "fix-skip-routine:")
        XCTAssertTrue(revealRow(skip, in: app), app.debugDescription)
        tapRow(skip, in: app)
        XCTAssertTrue(waitForGone(conflict(app, containing: "Rings during")), app.debugDescription)
        let mark = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-Get ready-' AND identifier ENDSWITH '-mark'")
        ).firstMatch
        scrollTo(mark, in: app)
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"))
    }

    func testARoutineThatEndsTooLateToLeaveIsMovedEarlierInOneTap() {
        let app = launch("-demo-day", tab: "Agenda")
        let late = starting(app, "conflict-routine:")
        XCTAssertTrue(revealRow(late, in: app), app.debugDescription)
        let earlier = starting(app, "fix-earlier-")
        scrollTo(earlier, in: app)
        XCTAssertTrue(earlier.exists, app.debugDescription)
        // Dress ends at 45, leave at 50 less 10 to spare: 5 minutes over.
        XCTAssertTrue(earlier.label.contains("This Day"), earlier.label)
        tapRow(earlier, in: app)
        // The ring's line says it moved, and from when.
        let ring = starting(app, "day-ring-Get ready-")
        scrollTo(ring, in: app)
        XCTAssertTrue(waitFor(ring, labelContaining: "Changed. Normally"), app.debugDescription)
        XCTAssertFalse(starting(app, "fix-earlier-").exists)
    }

    func testDoneAndACheckOffOnTheAgendaShowOnTheAlarmsTab() {
        let app = launch("-demo-day", tab: "Agenda")
        let check = starting(app, "day-check-Shower-")
        XCTAssertTrue(revealRow(check, in: app), app.debugDescription)
        tapRow(check, in: app)
        XCTAssertTrue(waitFor(check, labelContaining: "Undo Shower"))
        let done = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-Get ready-' AND identifier ENDSWITH '-done'")
        ).firstMatch
        scrollTo(done, in: app)
        done.tap()
        let mark = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-Get ready-' AND identifier ENDSWITH '-mark'")
        ).firstMatch
        XCTAssertTrue(revealRow(mark, in: app), app.debugDescription)
        XCTAssertTrue(waitFor(mark, labelContaining: "Done"), app.debugDescription)
        open("Alarms", in: app)
        XCTAssertTrue(waitFor(any(app, "ring-mark-Get ready"), labelContaining: "Done"), app.debugDescription)
    }

    /// Marks Gym on the Agenda, after a delay of `delay` minutes when it is
    /// not nil, and reads its open step Stretch. Neb's iPhone on 24 Dec 2026
    /// at 21:24: night routine delayed 2 h and marked Done, and its open
    /// step still read Coming, "Rings today at 23:34".
    private func markGymAndReadStretch(_ mark: String, delay: Int?) throws -> String {
        let app = launch("-demo-ring-soon", tab: "Agenda")
        let ring = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND NOT identifier CONTAINS '-more'"))
            .firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 15), app.debugDescription)
        let line = ring.identifier
        // Gym rings 2 minutes after launch. A delay must keep it on today.
        let latest = TestClock.now.addingTimeInterval(TimeInterval((delay ?? 0) + 5) * 60)
        try XCTSkipIf(!Calendar.current.isDateInToday(latest), "Gym's ring would leave today")
        if let delay {
            let button = app.buttons["\(line)-delay"]
            scrollTo(button, in: app)
            tapRow(button, in: app)
            let choice = app.buttons["delay-\(delay)"]
            XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
            choice.tap()
        }
        let chevron = app.buttons["\(line)-steps"]
        XCTAssertTrue(revealRow(chevron, in: app), app.debugDescription)
        if chevron.value as? String == "Closed" { tapRow(chevron, in: app) }
        let stretch = starting(app, "day-step-Stretch-")
        XCTAssertTrue(revealRow(stretch, in: app), app.debugDescription)
        XCTAssertTrue(stretch.label.contains("Coming"), stretch.label)
        keep(app, "before \(mark)\(delay.map { ", delayed \($0) min" } ?? "")")
        // Done and Skip sit on the row only for the soonest ring of all the
        // alarms. A delay can hand that to another alarm, so then they come
        // from the row's menu (simulator, 2026-12-25).
        let button = app.buttons["\(line)-\(mark)"]
        if button.exists {
            XCTAssertTrue(revealRow(button, in: app), app.debugDescription)
            tapRow(button, in: app)
        } else {
            let more = app.buttons["\(line)-more"]
            XCTAssertTrue(revealRow(more, in: app), app.debugDescription)
            tapRow(more, in: app)
            let item = app.buttons["menu-\(mark)"]
            XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
            item.tap()
        }
        XCTAssertTrue(waitFor(any(app, "\(line)-mark"), labelContaining: mark == "done" ? "Done" : "Skipped"))
        // A skipped ring folds its steps unless they were opened by hand
        // (5A, 2026-12-22). Its line opens them again.
        let fold = app.buttons["\(line)-skipped-steps"]
        if mark == "skip", fold.waitForExistence(timeout: 5), fold.label != "Hide steps" {
            XCTAssertTrue(revealRow(fold, in: app), app.debugDescription)
            tapRow(fold, in: app)
        }
        XCTAssertTrue(revealRow(stretch, in: app), app.debugDescription)
        XCTAssertTrue(poll(5) { stretch.label.contains("Not done") }, stretch.label)
        keep(app, "after \(mark)\(delay.map { ", delayed \($0) min" } ?? "")")
        return stretch.label
    }

    /// A screenshot kept in the result bundle, for the pull request's
    /// before and after.
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAnOpenStepOfADelayedRingMarkedDoneDoesNotSayItRings() throws {
        let label = try markGymAndReadStretch("done", delay: 30)
        XCTAssertTrue(label.contains("Not checked off. Does not ring"), label)
        XCTAssertFalse(label.contains("Coming"), label)
        XCTAssertFalse(label.contains("Rings "), label)
    }

    func testAnOpenStepOfARingMarkedDoneDoesNotSayItRings() throws {
        let label = try markGymAndReadStretch("done", delay: nil)
        XCTAssertTrue(label.contains("Not checked off. Does not ring"), label)
        XCTAssertFalse(label.contains("Coming"), label)
    }

    func testAnOpenStepOfADelayedRingSkippedDoesNotSayItRings() throws {
        let label = try markGymAndReadStretch("skip", delay: 30)
        XCTAssertTrue(label.contains("Not checked off. Does not ring"), label)
        XCTAssertFalse(label.contains("Coming"), label)
    }

    func testAnOpenStepOfARingSkippedDoesNotSayItRings() throws {
        let label = try markGymAndReadStretch("skip", delay: nil)
        XCTAssertTrue(label.contains("Not checked off. Does not ring"), label)
        XCTAssertFalse(label.contains("Coming"), label)
    }

    /// On the Agenda too, a tap on an alarm with steps opens its editor and
    /// its chevron opens and closes the steps (option B, Neb, 2026-12-23).
    func testATapOnAnAlarmWithStepsOnTheAgendaOpensItsEditorAndTheChevronItsSteps() {
        let app = launch("-demo-ring-soon", tab: "Agenda")
        let ring = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND NOT identifier ENDSWITH '-more'"))
            .firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 15), app.debugDescription)
        let chevron = app.buttons["\(ring.identifier)-steps"]
        scrollTo(chevron, in: app)
        XCTAssertTrue(chevron.exists, "Gym has steps: \(app.debugDescription)")
        let before = chevron.value as? String
        tapRow(chevron, in: app)
        XCTAssertTrue(poll(5) { chevron.value as? String != before }, "the chevron did not toggle the steps")
        XCTAssertFalse(app.buttons["save-routine"].exists, "the chevron opened the editor")

        scrollTo(ring, in: app)
        tapRow(ring, in: app, at: CGVector(dx: 0.5, dy: 0.3))
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.textFields["routine-label"].value as? String, "Gym")
    }

    func testTheEventTypeMenuWorksFromTheAgendaAndTheCalendarTabShowsIt() {
        let app = launch(tab: "Agenda")
        let menu = app.buttons["day-event-type-lunch"]
        scrollTo(menu, in: app, swipes: 20)
        XCTAssertTrue(menu.exists, app.debugDescription)
        tapRow(menu, in: app)
        let off = app.buttons["Off"]
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        off.tap()
        XCTAssertTrue(waitFor(app.buttons["day-event-type-lunch"], labelContaining: "Off"))
        open("Calendar", in: app)
        XCTAssertTrue(waitFor(app.buttons["type-lunch"], labelContaining: "Off"))
    }

    func testATapOnAReminderOpensItsEventWithEveryReminderAndOneMoreCanBeAdded() {
        let app = launch("-demo-day", tab: "Agenda")
        let hour = any(app, "day-note-dentist#60")
        XCTAssertTrue(revealRow(hour, in: app), app.debugDescription)
        tapRow(hour, in: app)
        let first = app.textFields["event-lead-0-amount"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(first.value as? String, "1")
        XCTAssertEqual(app.textFields["event-lead-1-amount"].value as? String, "15")
        XCTAssertEqual(app.switches["event-leave-by"].value as? String, "1")
        let add = app.buttons["add-lead"]
        reach(add, in: app)
        add.tap()
        XCTAssertTrue(app.textFields["event-lead-2-amount"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]), app.debugDescription)
        // The new reminder, half of the earliest, 7 minutes before: its own row.
        let added = any(app, "day-note-dentist#7")
        scrollTo(added, in: app)
        XCTAssertTrue(added.exists, app.debugDescription)
        XCTAssertTrue(added.label.contains("Reminder 7 min before"), added.label)
    }

    /// Neb's defaults, 2026-12-17: a virtual event rings 10 and 2 minutes
    /// before; one in person rings Get ready 30 minutes before the time to
    /// leave, which arrives 15 minutes early.
    func testAVirtualEventRingsTenAndTwoMinutesBeforeAndOneTapMakesItInPerson() {
        let app = launch("-demo-day", tab: "Agenda")
        let ten = any(app, "day-note-video#10")
        XCTAssertTrue(revealRow(ten, in: app), app.debugDescription)
        XCTAssertTrue(ten.label.contains("Reminder 10 min before"), ten.label)
        let two = any(app, "day-note-video#2")
        scrollTo(two, in: app)
        XCTAssertTrue(two.exists, app.debugDescription)
        // The row says which it picked, and one tap switches it.
        let mode = app.buttons["day-event-mode-video"]
        scrollTo(mode, in: app)
        XCTAssertTrue(mode.label.hasPrefix("Virtual, found from the event"), mode.label)
        tapRow(mode, in: app)
        XCTAssertTrue(waitFor(app.buttons["day-event-mode-video"], labelContaining: "In person"), app.debugDescription)
        XCTAssertTrue(waitForGone(any(app, "day-note-video#10")), app.debugDescription)
        let ready = any(app, "day-note-video#ready")
        scrollTo(ready, in: app)
        XCTAssertTrue(ready.exists, app.debugDescription)
        XCTAssertTrue(ready.label.contains("Get ready for Video call"), ready.label)
    }

    func testAnEventInPersonRingsGetReadyThenLeaveWithDoneSkipAndDelay() {
        let app = launch("-demo-day", tab: "Agenda")
        let ready = any(app, "day-note-dentist#ready")
        XCTAssertTrue(revealRow(ready, in: app), app.debugDescription)
        XCTAssertTrue(ready.label.contains("Get ready for Dentist"), ready.label)
        XCTAssertTrue(app.buttons["note-dentist#ready-done"].exists, app.debugDescription)
        // Leave, 15 minutes early less the 40 minute trip, with the same buttons.
        let skip = app.buttons["note-dentist#leave-skip"]
        scrollTo(skip, in: app, swipes: 6, fast: false)
        XCTAssertTrue(skip.exists, app.debugDescription)
        skip.tap()
        XCTAssertTrue(waitFor(any(app, "note-dentist#leave-mark"), labelContaining: "Skipped"), app.debugDescription)
        // The leaving settings hold the 15 and the 30.
        app.buttons["travel-settings"].tap()
        let arrival = app.textFields["arrival-buffer-amount"]
        XCTAssertTrue(arrival.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(arrival.value as? String, "15")
        XCTAssertEqual(app.textFields["get-ready-amount"].value as? String, "30")
    }

    func testWithLocationOffTheAgendaAsksForAHomeAddressAndThenUsesIt() {
        let app = launch("-demo-day", "-demo-location-denied", tab: "Agenda")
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

    /// The time to leave shows before Maps answers, from the trip the alarm
    /// is set by. The row came in after the Agenda and moved every row under
    /// it down (iPhone, 2026-12-30).
    func testTheTimeToLeaveShowsBeforeMapsAnswers() {
        let app = launch("-demo-day", "-demo-maps-waiting", tab: "Agenda")
        let leave = any(app, "leave-by")
        XCTAssertTrue(revealRow(leave, in: app), app.debugDescription)
        XCTAssertTrue(leave.label.contains("40 min drive from here"), leave.label)
    }

    /// The app opens with a warning over the days. It crashed there: the
    /// Agenda scrolled to a day in the update that added it (nightly run,
    /// 2026-12-30).
    func testTheAppOpensWithAWarningOverTheAgenda() {
        let app = launch("-demo-day", "-demo-calendar-refused", tab: "Agenda")
        XCTAssertTrue(revealRow(starting(app, "day-ring-Get ready-"), in: app), app.debugDescription)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// A tap on an event's title opens its editor.
    func testTappingAnEventOnTheAgendaOpensItsEditor() {
        let app = launch(tab: "Agenda")
        let row = any(app, "day-event-lunch")
        scrollTo(row, in: app, swipes: 20)
        XCTAssertTrue(row.exists, app.debugDescription)
        // Clear of the bar: at y 97 under a bar ending at 116, the touch
        // went to the bar (simulator, 2026-12-21).
        reach(row, in: app)
        // A touch on the row's title, as a finger gives it. XCUITest's tap
        // on this row's element opened nothing in 6 runs of 6, where touches
        // at the same point opened the editor every time (simulator pass of
        // 2026-12-19).
        // Once the list has stopped: a tap while it still slides stops it
        // and opens nothing (simulator, 2026-12-21).
        var last = CGRect.null
        _ = poll(3) {
            let now = row.frame
            defer { last = now }
            return now == last
        }
        tapRow(row, in: app, at: CGVector(dx: 0.3, dy: 0.25))
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(title.value as? String, "Lunch")
    }

    /// Ring until stopped from the type menu opens the editor with the
    /// first reminder ready for its number.
    func testRingUntilStoppedOnTheAgendaAsksForTheFirstReminder() {
        let app = launch(tab: "Agenda")
        let menu = app.buttons["day-event-type-lunch"]
        scrollTo(menu, in: app, swipes: 20)
        XCTAssertTrue(menu.exists, app.debugDescription)
        tapRow(menu, in: app)
        let ring = app.buttons["Ring until stopped"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        ring.tap()
        XCTAssertTrue(app.textFields["event-lead-0-amount"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// Maps has no origin: the event's row says it has no time to leave.
    func testWithLocationOffTheEventSaysItHasNoTimeToLeave() {
        let app = launch("-demo-day", "-demo-location-denied", tab: "Agenda")
        let problem = any(app, "travel-problem")
        scrollTo(problem, in: app)
        XCTAssertTrue(problem.waitForExistence(timeout: 10), app.debugDescription)
        // Icon and words read as one line.
        XCTAssertTrue(problem.label.contains("No time to leave"), problem.label)
    }

    /// A step that rests today says so, and the day a change turns an alarm
    /// off opens that alarm, with its changes, on a tap.
    func testTheAgendaShowsARestingStepAndAnOffDayOpensTheAlarm() {
        let app = launch("-demo-alternate", "-demo-exception", tab: "Agenda")
        let resting = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-resting-'")
        ).firstMatch
        scrollTo(resting, in: app, swipes: 20)
        XCTAssertTrue(resting.exists, app.debugDescription)
        XCTAssertTrue(resting.label.contains("Not this time"), resting.label)
        let off = any(app, "day-off-Run-\(day(4))")
        scrollTo(off, in: app, swipes: 25)
        XCTAssertTrue(off.exists, app.debugDescription)
        tapRow(off, in: app)
        let add = app.buttons["add-exception"]
        reach(add, in: app)
        XCTAssertTrue(add.exists, app.debugDescription)
    }

    func testTheEndOfTheListSaysWhichEventsAreNotLoaded() {
        let app = launch(tab: "Agenda")
        let note = any(app, "events-horizon")
        scrollTo(note, in: app, swipes: 30)
        XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(note.label.contains("not loaded yet"), note.label)
    }

    // MARK: Changes

    func testAChangeMovesTheRingOnItsDaysTurnsItOffAndTheAlarmSaysSo() {
        let app = launch("-demo-exception", tab: "Agenda")
        // Tomorrow: 04:45, changed, and Stretch moves with it.
        let tomorrow = any(app, "day-ring-Run-\(day(1))T05:30")
        scrollTo(tomorrow, in: app)
        XCTAssertTrue(tomorrow.exists, app.debugDescription)
        XCTAssertTrue(tomorrow.label.contains(clock(4, 45)), tomorrow.label)
        XCTAssertTrue(tomorrow.label.contains("Changed. Normally"), tomorrow.label)
        openRing("day-ring-Run-\(day(1))T05:30", in: app)
        let stretch = any(app, "day-step-Stretch-\(day(1))T05:30")
        scrollTo(stretch, in: app)
        XCTAssertTrue(stretch.label.contains(clock(4, 55)), stretch.label)
        // The off day says so, with how long the change lasts.
        let off = any(app, "day-off-Run-\(day(4))")
        scrollTo(off, in: app, swipes: 20)
        XCTAssertTrue(off.exists, app.debugDescription)
        // The Alarms tab lists each change still to come under the alarm.
        open("Alarms", in: app)
        let note = any(app, "change-note-Run-\(day(1))")
        reach(note, in: app)
        XCTAssertTrue(note.label.contains("Rings at \(clock(4, 45))"), note.label)
        XCTAssertTrue(any(app, "change-note-Run-\(day(5))").label.contains("For the next 2 rings"))
        XCTAssertFalse(any(app, "change-note-Run-\(day(-3))").exists)
    }

    func testAStepChangedForTheNextRingsIsLeftOutThenComesBack() {
        let app = launch("-demo-exception", tab: "Agenda")
        // Stretch is off for the 2 rings from the day after the off day.
        let ring = any(app, "day-ring-Run-\(day(5))T05:30")
        scrollTo(ring, in: app, swipes: 25)
        XCTAssertTrue(ring.exists, app.debugDescription)
        openRing("day-ring-Run-\(day(5))T05:30", in: app)
        XCTAssertFalse(any(app, "day-step-Stretch-\(day(5))T05:30").exists)
        let seventh = any(app, "day-ring-Run-\(day(7))T05:30")
        scrollTo(seventh, in: app, swipes: 25)
        openRing("day-ring-Run-\(day(7))T05:30", in: app)
        let back = any(app, "day-step-Stretch-\(day(7))T05:30")
        scrollTo(back, in: app, swipes: 25)
        XCTAssertTrue(back.exists, app.debugDescription)
    }

    func testASwipeOnAnAlarmChangesItForTheNextRingsAndDeletingItBringsTheTimeBack() {
        let app = launch("-demo-exception", tab: "Alarms")
        openChange("Commute", in: app)
        // Commute rings on weekdays and holds a change that adds the next
        // Saturday. The next 9 rings take that Saturday: the sheet says Save
        // replaces its change, or, when they run past the Saturday after it,
        // that one change cannot hold them and Save waits (Neb, 2026-12-25).
        let count = app.textFields["exception-count"]
        replace(count, with: "9", in: app)
        let replaces = any(app, "exception-replaces")
        let tooLong = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Choose fewer rings'")).firstMatch
        XCTAssertTrue(poll(5) { replaces.exists || tooLong.exists }, app.debugDescription)
        // The refusal wins: from a Friday afternoon the 9 rings run past the
        // next Saturday (simulator, 13:30 ET, Friday 2026-12-25). Save stays
        // off, and no line promises that Save replaces anything.
        if tooLong.exists {
            XCTAssertFalse(app.buttons["save-exception"].isEnabled)
            XCTAssertFalse(replaces.exists, replaces.label)
        } else {
            XCTAssertTrue(replaces.label.contains("Save replaces it with"), replaces.label)
            XCTAssertTrue(app.buttons["save-exception"].isEnabled)
        }
        // For the next ring, an hour early, then back to normal. The next
        // ring is the one he will hear at any hour: "for the next day" at
        // 14:38 on a Friday covered only the 07:00 that had rung (simulator,
        // 2026-12-25).
        replace(count, with: "1", in: app)
        let preview = any(app, "exception-preview")
        XCTAssertTrue(waitFor(preview, labelContaining: "for the next ring, "), preview.label)
        XCTAssertTrue(preview.label.contains("Rings at \(clock(6, 0))"), preview.label)
        XCTAssertTrue(preview.label.contains(commuteAfter(preview.label)), preview.label)
        XCTAssertTrue(app.buttons["save-exception"].isEnabled, app.debugDescription)
        app.buttons["save-exception"].tap()
        let note = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'change-note-Commute-' AND label CONTAINS 'For the next ring'")
        ).firstMatch
        reach(note, in: app)
        XCTAssertTrue(note.exists, app.debugDescription)
        // Open it from the note and delete it.
        tapRow(note, in: app)
        let delete = app.buttons["delete-exception"]
        reach(delete, in: app)
        delete.tap()
        XCTAssertTrue(waitForGone(note), app.debugDescription)
    }

    /// What Commute does after the one ring `preview` names. The demo adds the
    /// next Saturday at 08:00, so a Friday ring is followed by that change. From
    /// 07:00 on a Thursday to 07:00 on Friday the next ring is Friday's, and
    /// both tests failed (CI, Thursday 2026-12-31).
    private func commuteAfter(_ preview: String) -> String {
        preview.contains("next ring, Fri ")
            ? "then rings at \(clock(8, 0)) from Sat " : "then rings at \(clock(7, 0)) again"
    }

    /// Off for the next ring takes the ring he would hear next, and a change
    /// on that ring gives way with a line that says so. Neb chose this on
    /// 2026-12-25 ("1: the next real ring"), after Save stayed off on a
    /// Friday evening because Saturday held a change.
    func testOffForTheNextRingTakesTheNextRealRingAndSaysWhatItReplaces() {
        let app = launch("-demo-exception", tab: "Alarms")
        openChange("Commute", in: app)
        keepShot(app, "before off")
        app.segmentedControls["exception-kind"].buttons["Off"].tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(waitFor(preview, labelContaining: "Off for the next ring, "), preview.label)
        XCTAssertTrue(preview.label.contains(" at "), "the ring's day and time: \(preview.label)")
        XCTAssertTrue(preview.label.contains(commuteAfter(preview.label)), preview.label)
        // From after 07:00 on a Friday to 08:00 on Saturday, the next ring is
        // the Saturday the demo adds, and its change gives way.
        let replaces = any(app, "exception-replaces")
        if preview.label.contains("next ring, Sat ") {
            XCTAssertTrue(replaces.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(
                replaces.label.contains("is changed to \(clock(8, 0)). Save replaces it with Off."), replaces.label)
        }
        XCTAssertFalse(any(app, "exception-problem").exists, app.debugDescription)
        keepShot(app, "after off")
        let save = app.buttons["save-exception"]
        XCTAssertTrue(save.isEnabled, app.debugDescription)
        save.tap()
        XCTAssertTrue(waitForGone(save), app.debugDescription)
    }

    /// A screenshot kept in the result bundle, for the pull request's
    /// before and after.
    private func keepShot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAStepChangeFromTheStepsMenuNamesTheStep() {
        let app = launch("-demo-exception", tab: "Alarms")
        let row = routine(app, "Run")
        scrollTo(row, in: app)
        // Steps start open on the day the alarm rings and closed after, so
        // open them only when closed. A tap at any hour closed them once
        // Run had rung that day (CI at 07:55 UTC, 2026-12-21).
        let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'steps-toggle-Run'")).firstMatch
        if toggle.exists && toggle.value as? String == "Closed" { toggle.tap() }
        let more = starting(app, "more-step-Stretch-")
        reach(more, in: app)
        XCTAssertTrue(more.exists, app.debugDescription)
        tapRow(more, in: app)
        let change = app.buttons["menu-change-step"]
        XCTAssertTrue(change.waitForExistence(timeout: 5), app.debugDescription)
        change.tap()
        XCTAssertTrue(app.navigationBars["Change Stretch"].waitForExistence(timeout: 5), app.debugDescription)
        app.segmentedControls["exception-kind"].buttons["Rings after"].tap()
        let offset = app.textFields["exception-offset-amount"]
        replace(offset, with: "20", in: app)
        app.segmentedControls["exception-unit"].buttons["days"].tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(waitFor(preview, labelContaining: "Stretch rings 20 min after"), preview.label)
        app.buttons["save-exception"].tap()
        let note = starting(app, "change-note-Run-\(day(0))")
        reach(note, in: app)
        XCTAssertTrue(note.label.contains("Stretch: Rings 20 min after"), note.label)
    }

    /// A change's summary names the change that follows it. In build 408
    /// it said the normal time came back the next day, though a saved
    /// change already moved that day (2026-12-19).
    func testAChangeSummaryNamesTheChangeAfterIt() {
        let app = launch("-demo-exception", tab: "Alarms")
        openChange("Run", in: app)
        // Run is at 04:45 from tomorrow: a change for today ends into it.
        replace(app.textFields["exception-count"], with: "1", in: app)
        app.segmentedControls["exception-unit"].buttons["days"].tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(waitFor(preview, labelContaining: "then rings at \(clock(4, 45)) from "), preview.label)
        XCTAssertFalse(preview.label.contains("\(clock(5, 30)) again"), preview.label)
    }

    func testTheAlarmEditorListsChangesAndAddsOne() {
        let app = launch("-demo-exception", tab: "Alarms")
        let run = routine(app, "Run")
        scrollTo(run, in: app)
        edit("Run", in: app)
        let add = app.buttons["add-exception"]
        reach(add, in: app)
        add.tap()
        let preview = any(app, "exception-preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.label.contains("Rings at \(clock(4, 30))"), preview.label)
        app.segmentedControls["exception-lasts"].buttons["Until"].tap()
        XCTAssertTrue(any(app, "exception-until-time").waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["save-exception"].tap()
        let listed = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'exception-' AND label CONTAINS 'Until'"))
        reach(listed.firstMatch, in: app)
        XCTAssertTrue(listed.firstMatch.exists, app.debugDescription)
    }

    func testAnExceptionCanAddADayTheAlarmSkips() {
        let app = launch("-demo-exception", tab: "Agenda")
        // Commute rings Monday to Friday at 07:00. Its change adds the next Saturday at 08:00.
        let saturday = Calendar.current.nextDate(
            after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!
        let date = iso(saturday)
        let added = any(app, "day-ring-Commute-\(date)T07:00")
        scrollTo(added, in: app, swipes: 30)
        XCTAssertTrue(added.exists, app.debugDescription)
        XCTAssertTrue(added.label.contains(clock(8, 0)), added.label)
        open("Alarms", in: app)
        // Last on the list after 07:00, when Commute next rings tomorrow.
        let commute = routine(app, "Commute")
        scrollTo(commute, in: app)
        tapRow(commute, in: app)
        let row = any(app, "exception-0")
        reach(row, in: app)
        XCTAssertTrue(row.label.contains("Rings at \(clock(8, 0))"), row.label)
        tapRow(row, in: app)
        let saturdayButton = app.buttons["exception-day-6"]
        XCTAssertTrue(saturdayButton.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(saturdayButton.value as? String, "On")
        XCTAssertEqual(app.buttons["exception-day-1"].value as? String, "Off")
    }

    func testAChangeShowsBeforeAberaTechAnswersAndSaysItIsSending() {
        // Every change waits 10 minutes for abera.tech.
        let app = launch("-demo-exception", "-demo-held", tab: "Alarms")
        openChange("Commute", in: app)
        // Rings at, for the next ring: it reaches a ring he will hear at any
        // hour. Off for today after its 07:00 covered only a ring that had
        // rung, and Off on the Saturday the demo adds saves no change of its
        // own (Neb's "the next real ring", 2026-12-25).
        XCTAssertTrue(poll(5) { app.buttons["save-exception"].isEnabled }, app.debugDescription)
        app.buttons["save-exception"].tap()
        // The row sorts by its next ring and can move out of the rows the
        // list has built (CI, 05:28 to 06:32 UTC, 2026-12-23). Scroll to it.
        let note = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'change-note-Commute-' AND label CONTAINS 'For the next ring'")
        ).firstMatch
        if !note.waitForExistence(timeout: 5) { scrollTo(note, in: app) }
        XCTAssertTrue(note.exists, app.debugDescription)
        XCTAssertTrue(any(app, "routine-sync-Commute").waitForExistence(timeout: 10), app.debugDescription)
    }

    /// A one-time alarm takes no change for a day: its editor says so, and
    /// in build 470 the Day tab still offered "Change for This Day…", which
    /// opened a sheet that could not save (2026-12-21). The row's menu and
    /// its swipe offer none.
    func testAOneTimeAlarmOffersNoChangeForThisDay() {
        let app = launch(tab: "Alarms")
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        reach(app.textFields["routine-label"], in: app)
        app.textFields["routine-label"].tap()
        app.textFields["routine-label"].typeText("Once")
        save.tap()
        XCTAssertTrue(routine(app, "Once").waitForExistence(timeout: 10), app.debugDescription)
        // A new alarm rings at 06:00, today or tomorrow.
        let calendar = Calendar.current
        let now = Date()
        let six = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: now)!
        let date = iso(six > now ? six : calendar.date(byAdding: .day, value: 1, to: six)!)
        open("Agenda", in: app)
        let ring = any(app, "day-ring-Once-\(date)T06:00")
        XCTAssertTrue(revealRow(ring, in: app), app.debugDescription)
        let more = app.buttons["day-ring-Once-\(date)T06:00-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        tapRow(more, in: app)
        XCTAssertTrue(app.buttons["menu-edit"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["menu-change"].exists, app.debugDescription)
        app.buttons["menu-edit"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(revealRow(ring, in: app), app.debugDescription)
        ring.swipeRight()
        XCTAssertFalse(app.buttons["Change"].waitForExistence(timeout: 2), app.debugDescription)
    }

    /// On 2026-12-17 an Off change for one day, limited to weekdays that
    /// left that day out, saved. It changed no day, and the editor listed
    /// the day as "Off". Save now waits for a day the change covers.
    func testAChangeThatCoversNoDayCannotBeSaved() {
        let app = launch("-demo-exception", tab: "Alarms")
        let run = routine(app, "Run")
        scrollTo(run, in: app)
        edit("Run", in: app)
        let add = app.buttons["add-exception"]
        reach(add, in: app)
        add.tap()
        XCTAssertTrue(any(app, "exception-preview").waitForExistence(timeout: 5), app.debugDescription)
        app.segmentedControls["exception-kind"].buttons["Off"].tap()
        // Today alone, by its dates.
        app.segmentedControls["exception-lasts"].buttons["Dates"].tap()
        let limited = app.switches["exception-limited"]
        reach(limited, in: app)
        limited.switches.firstMatch.tap()
        // No day buttons came after this tap once, and the search for one
        // dragged the sheet closed (CI, Xcode 27, 2026-12-31).
        if !waitFor(limited, value: "1") { limited.switches.firstMatch.tap() }
        XCTAssertTrue(waitFor(limited, value: "1"), app.debugDescription)
        // One day, the day of Run's next real ring, which a new change starts
        // from since 2026-12-25: today before Run's 05:30 and tomorrow after
        // it. ISO weekday: Monday 1 to Sunday 7.
        let calendar = Calendar.current
        let now = TestClock.now
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let ringsToday = minute < 5 * 60 + 30
        let ringDay = ringsToday ? now : calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let weekday = (calendar.component(.weekday, from: ringDay) + 5) % 7 + 1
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
        // Its own weekday back on, the change covers one day and saves. Once
        // that day's Run has rung, the day covers only a ring that has rung,
        // and Save waits for that reason instead (Neb's "the next real ring",
        // simulator, 16:15 on Friday 2026-12-25).
        reach(only, in: app)
        only.tap()
        let rung = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'only rings that have rung'"))
            .firstMatch
        if rung.waitForExistence(timeout: 3) {
            XCTAssertFalse(save.isEnabled)
        } else {
            XCTAssertTrue(save.isEnabled)
            XCTAssertFalse(any(app, "exception-problem").exists)
        }
    }

    // MARK: The list stays where he left it

    /// The Agenda opens at the next thing to go off once. Back from another
    /// tab, it is where he had scrolled it. Neb said on 2026-12-29 that the
    /// list jumped around.
    func testTheAgendaIsWhereHeLeftItAfterAnotherTab() {
        let app = launch("-demo-day", tab: "Agenda")
        XCTAssertTrue(starting(app, "day-ring-Get ready-").waitForExistence(timeout: 10), app.debugDescription)
        let tomorrow = any(app, "agenda-day-\(day(1))")
        scrollTo(tomorrow, in: app, swipes: 20, fast: false)
        settle(tomorrow)
        let left = tomorrow.frame
        open("Alarms", in: app)
        open("Agenda", in: app)
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5), "the list moved away from tomorrow")
        settle(tomorrow)
        XCTAssertEqual(tomorrow.frame.minY, left.minY, accuracy: 2)
    }

    /// A visit to More left the list where it was, and his way back sent it to
    /// the top, 5 of 5 times (iPhone, 2026-12-30). iOS 27 did it and iOS 26
    /// did not. A second tap on Agenda still goes to the top.
    func testTheAgendaIsWhereHeLeftItAfterMore() {
        let app = launch("-demo-day", tab: "Agenda")
        let first = starting(app, "day-ring-Get ready-")
        XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
        let tomorrow = any(app, "agenda-day-\(day(1))")
        scrollTo(tomorrow, in: app, swipes: 20, fast: false)
        settle(tomorrow)
        let left = tomorrow.frame
        let more = app.tabBars.buttons["More"]
        for visit in ["the More list", "Countdowns", "More, with Countdowns open"] {
            if visit == "Countdowns" { open("Countdowns", in: app) } else { more.tap() }
            XCTAssertTrue(waitForGone(tomorrow), visit)
            open("Agenda", in: app)
            XCTAssertTrue(tomorrow.waitForExistence(timeout: 5), "\(visit) moved the list away from tomorrow")
            // The scroll to the top starts after the list is back.
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
            settle(tomorrow)
            XCTAssertEqual(tomorrow.frame.minY, left.minY, accuracy: 2, visit)
        }
        app.swipeUp(velocity: .slow)
        settle(app.tabBars.firstMatch)
        open("Agenda", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 5), "a second tap did not go to the top")
        settle(first)
        XCTAssertTrue(first.isHittable, "a second tap did not go to the top")
    }

    /// An edit that fails says so above the tab bar, on whatever day he is
    /// looking at, and no row moves. The line at the top of the list pushed
    /// each row down 70 points (simulator, 2026-12-29).
    func testAFailedEditSaysSoAboveTheTabBarAndMovesNoRow() {
        let app = launch("-demo-invited", tab: "Agenda")
        let row = any(app, "day-event-lunch")
        scrollTo(row, in: app, swipes: 20)
        reach(row, in: app)
        settle(row)
        let before = row.frame
        tapRow(row, in: app, at: CGVector(dx: 0.3, dy: 0.25))
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        title.tap()
        title.typeText("1")
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]))
        let error = any(app, "edit-error")
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(error.isHittable)
        XCTAssertGreaterThan(error.frame.minY, app.windows.firstMatch.frame.midY)
        XCTAssertLessThanOrEqual(error.frame.maxY, app.tabBars.firstMatch.frame.minY)
        settle(row)
        XCTAssertEqual(row.frame.minY, before.minY, accuracy: 2)

        app.buttons["dismiss-error"].tap()
        XCTAssertTrue(waitForGone(error))
        XCTAssertFalse(any(app, "sync-error").exists, "the same error came back under another name")
    }

    /// A change to an alarm or a countdown that abera.tech refuses says so
    /// once, in the bar. A row at the top of the list said it too, and
    /// Dismiss left that one (code review, 2026-12-30).
    func testARefusedAlarmOrCountdownSaysSoOnceAndMovesNoRow() {
        let alarms = launch("-demo-steps", "-demo-refused", tab: nil)
        let toggle = alarms.switches["routine-switch-Wake"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        settle(toggle)
        var before = toggle.frame
        tapRow(toggle.switches.firstMatch, in: alarms)
        assertSaidOnce("routine-error", over: toggle, at: before, in: alarms)
        alarms.terminate()

        let countdowns = launch("-demo-refused", tab: "Countdowns")
        let home = any(countdowns, "countdown-Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10), countdowns.debugDescription)
        settle(home)
        before = home.frame
        countdowns.buttons["add-countdown"].tap()
        let label = countdowns.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.tap()
        label.typeText("Leave")
        countdowns.buttons["save-countdown"].tap()
        // The editor opens again with what was typed and the reason.
        let reason = countdowns.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'refused'")
        ).firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 10), countdowns.debugDescription)
        let cancel = countdowns.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), countdowns.debugDescription)
        cancel.tap()
        XCTAssertTrue(waitForGone(cancel))
        assertSaidOnce("countdown-error", over: home, at: before, in: countdowns)
    }

    private func assertSaidOnce(
        _ id: String, over row: XCUIElement, at before: CGRect, in app: XCUIApplication, line: UInt = #line
    ) {
        let error = any(app, id)
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription, line: line)
        XCTAssertFalse(any(app, "sync-error").exists, "the refusal shows twice", line: line)
        settle(row)
        XCTAssertEqual(row.frame.minY, before.minY, accuracy: 2, line: line)
        let dismiss = app.buttons["dismiss-error"]
        XCTAssertTrue(dismiss.exists, app.debugDescription, line: line)
        dismiss.tap()
        XCTAssertTrue(waitForGone(error), line: line)
        XCTAssertFalse(any(app, "sync-error").exists, "the refusal came back", line: line)
    }

    /// At his text size and at Accessibility L the error's words and its
    /// Dismiss button stay on the screen, above the tab bar. A refresh that
    /// fails again says so again.
    func testTheOfflineLineFitsAtLargeTextAndComesBackOnARefresh() {
        for size in ["UICTContentSizeCategoryXXXL", "UICTContentSizeCategoryAccessibilityL"] {
            let app = launch("-demo-offline", "-UIPreferredContentSizeCategoryName", size, tab: "Agenda")
            let error = any(app, "sync-error")
            XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
            let dismiss = app.buttons["dismiss-error"]
            let width = app.windows.firstMatch.frame.width
            XCTAssertGreaterThanOrEqual(error.frame.minX, 0, size)
            XCTAssertLessThanOrEqual(error.frame.maxX, dismiss.frame.minX + 1, size)
            XCTAssertLessThanOrEqual(dismiss.frame.maxX, width, size)
            XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44, size)
            XCTAssertLessThanOrEqual(error.frame.maxY, app.tabBars.firstMatch.frame.minY, size)
            dismiss.tap()
            XCTAssertTrue(waitForGone(error), size)
            // A swipe is too short to refresh.
            let list = app.collectionViews.firstMatch
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(
                    forDuration: 0.05,
                    thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            XCTAssertTrue(error.waitForExistence(timeout: 10), "\(size): a refresh that failed said nothing")
            app.terminate()
        }
    }

    // MARK: Large text

    func agendaFits(at size: String) {
        let app = launch("-demo-day", "-UIPreferredContentSizeCategoryName", size, tab: "Agenda")
        XCTAssertTrue(revealRow(starting(app, "day-ring-Get ready-"), in: app), app.debugDescription)
        let width = app.windows.firstMatch.frame.width
        let height = app.windows.firstMatch.frame.height
        let list = app.collectionViews.firstMatch
        // The Agenda's own controls, each on screen, inside the width.
        let controls = list.buttons.matching(
            NSPredicate(
                format:
                    "identifier BEGINSWITH 'fix-' OR identifier BEGINSWITH 'day-ring-' OR identifier BEGINSWITH 'note-' OR identifier BEGINSWITH 'day-check-' OR identifier BEGINSWITH 'set-home' OR identifier BEGINSWITH 'allow-location'"
            ))
        var seen = 0
        for _ in 0..<6 {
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
        // Each fix keeps its words on one line: no taller than the other.
        let delay = starting(app, "fix-delay-routine:")
        scrollTo(delay, in: app)
        let skip = starting(app, "fix-skip-routine:")
        XCTAssertEqual(delay.frame.height, skip.frame.height, accuracy: 2, "\(size): a fix wrapped")
    }

    func testTheAgendaFitsAtXXXLText() {
        agendaFits(at: "UICTContentSizeCategoryXXXL")
    }

    func testTheAgendaFitsAtAccessibilityLargeText() {
        agendaFits(at: "UICTContentSizeCategoryAccessibilityL")
    }

    /// A ring still to come has nothing to say of being heard, and its
    /// buttons start where its words end. An empty line put them 26 points
    /// lower (simulator, 2027-01-01).
    func testNoEmptyLineSitsAboveDoneSkipAndDelay() {
        let app = launch("-demo-day", tab: "Agenda")
        let done = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-' AND identifier ENDSWITH '-done'")
        ).firstMatch
        XCTAssertTrue(revealRow(done, in: app), app.debugDescription)
        let line = any(app, String(done.identifier.dropLast("-done".count)))
        XCTAssertFalse(any(app, "\(line.identifier)-heard").exists, app.debugDescription)
        let more = app.buttons["\(line.identifier)-more"]
        let words = max(line.frame.maxY, more.frame.maxY)
        keep(app, "the next ring's buttons")
        // The stack's own space is 8 points.
        XCTAssertLessThanOrEqual(done.frame.minY - words, 9, "an empty line sits above the buttons")
    }

    /// At the largest size the row with a clash was twice as tall as its
    /// content and slid past the left edge (simulator, 2026-12-31).
    func testARowWithAClashFitsAtTheLargestText() {
        let app = launch(
            "-demo-day", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            tab: "Agenda")
        // The row that holds a fix. From 21:10 the demo day is tomorrow, and
        // today's ring at 08:20 has passed and offers none (CI, 2026-12-31).
        XCTAssertTrue(revealRow(starting(app, "fix-earlier-"), in: app), app.debugDescription)
        let row = app.cells.containing(NSPredicate(format: "identifier BEGINSWITH 'fix-earlier-'")).firstMatch
        func part(_ id: String) -> XCUIElement {
            row.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", id)).firstMatch
        }
        let ring = app.descendants(matching: .any)[part("day-ring-Get ready-").identifier].firstMatch
        XCTAssertTrue(revealRow(ring, in: app), app.debugDescription)
        XCTAssertLessThan(ring.frame.minY - row.frame.minY, 40, "the row starts with an empty area")
        let width = app.windows.firstMatch.frame.width
        let height = app.windows.firstMatch.frame.height
        XCTAssertLessThan(part("day-step-Shower-").frame.height, height, "a step's status is squeezed")
        for id in ["day-ring-Get ready-", "fix-earlier-", "fix-delay-", "fix-skip-", "day-more-step-"] {
            let frame = part(id).frame
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(id) is cut off")
            XCTAssertLessThanOrEqual(frame.maxX, width, "\(id) is cut off")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheChangeSheetFitsAtAccessibilityLargeText() {
        let app = launch(
            "-demo-exception", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
            tab: "Alarms")
        // From the editor: at this size an alarm's row is taller than the screen.
        let commute = routine(app, "Commute")
        scrollTo(commute, in: app)
        tapRow(commute, in: app)
        let add = app.buttons["add-exception"]
        reach(add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons["save-exception"].waitForExistence(timeout: 5), app.debugDescription)
        let width = app.windows.firstMatch.frame.width
        let save = app.buttons["save-exception"]
        for id in ["exception-kind", "exception-lasts", "exception-unit", "exception-count"] {
            let element = any(app, id)
            reach(element, in: app)
            XCTAssertTrue(element.exists, "\(id)\n\(app.debugDescription)")
            XCTAssertLessThanOrEqual(element.frame.maxX, width + 1, id)
            XCTAssertGreaterThanOrEqual(element.frame.minX, 0, id)
        }
        XCTAssertLessThanOrEqual(save.frame.maxX, width + 1)
    }

    // MARK: Every alarm offers the same

    /// Opens ⋯ on a row and reads what it offers for the ring: the words of
    /// Done and Skip, which name the ring, and Delay. An item that is gray
    /// or not there reads as "none".
    private func offers(_ line: String, in app: XCUIApplication) -> [String] {
        let more = app.buttons["\(line)-more"]
        XCTAssertTrue(revealRow(more, in: app), "\(line)\n\(app.debugDescription)")
        tapRow(more, in: app)
        XCTAssertTrue(app.buttons["menu-edit"].waitForExistence(timeout: 5), app.debugDescription)
        let words = ["menu-done", "menu-skip", "menu-delay"].map { id in
            let item = app.buttons[id]
            return item.exists && item.isEnabled ? item.label : "none"
        }
        keep(app, "menu of \(line)")
        closeMenu(in: app)
        XCTAssertTrue(waitForGone(app.buttons["menu-edit"]), app.debugDescription)
        return words
    }

    /// Neb's iPhone, 2027-01-01 at 20:00: "water grass" and "take out trash
    /// and recycle bins" could not be skipped or delayed on the Alarms tab,
    /// and the two alarms above them could. Every alarm offers all three,
    /// for the same ring, on both tabs.
    func testAlarmsWithNoStepsOfferTheSameOnBothTabs() {
        offersMatch(["Water grass": 24 - 0.05, "Trash bins": 73])
    }

    /// Two tests: together they took 210 s on the MacBook, of 300 allowed.
    func testAlarmsWithStepsOfferTheSameOnBothTabs() {
        offersMatch(["Wake up": 13, "Night routine": 25.5])
    }

    /// `hours` is how far off each alarm's next ring is. The skipped ones
    /// are on the ring after.
    private func offersMatch(_ hours: [String: Double]) {
        let now = TestClock.now
        let app = launch("-demo-every-alarm", tab: nil)
        XCTAssertTrue(routine(app, "Wake up").waitForExistence(timeout: 10), app.debugDescription)
        keep(app, "Alarms")
        var alarms: [String: [String]] = [:]
        for label in hours.keys.sorted() {
            alarms[label] = offers("routine-\(label)", in: app)
            XCTAssertFalse(alarms[label]!.contains("none"), "\(label): \(alarms[label]!)")
        }
        open("Agenda", in: app)
        for (label, ahead) in hours.sorted(by: { $0.value < $1.value }) {
            let ring = starting(app, "day-ring-\(label)-\(iso(now.addingTimeInterval(ahead * 3600)))")
            XCTAssertTrue(revealRow(ring, in: app), "\(label)\n\(app.debugDescription)")
            XCTAssertEqual(offers(ring.identifier, in: app), alarms[label], label)
        }
    }

    /// Skip on an alarm 73 hours off, from its ⋯ menu. Its next ring is then
    /// 10 days off, past the 8 days abera.tech takes, so the three show gray
    /// until Undo.
    func testAWeeklyAlarmIsSkippedDaysAheadAndUndone() {
        let app = launch("-demo-every-alarm", tab: nil)
        let clock = ringClock(app, "Trash bins")
        let more = app.buttons["routine-Trash bins-more"]
        XCTAssertTrue(revealRow(more, in: app), app.debugDescription)
        XCTAssertTrue(clock.label.contains("Rings in 3 days"), clock.label)
        tapRow(more, in: app)
        XCTAssertTrue(app.buttons["menu-skip"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["menu-skip"].tap()
        let mark = any(app, "ring-mark-Trash bins")
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"), app.debugDescription)
        XCTAssertTrue(waitFor(clock, labelContaining: "Rings in 10 days"), clock.label)
        XCTAssertEqual(offers("routine-Trash bins", in: app), ["none", "none", "none"])

        let undo = app.buttons["ring-undo-Trash bins"]
        XCTAssertTrue(revealRow(undo, in: app), app.debugDescription)
        tapRow(undo, in: app)
        XCTAssertTrue(waitFor(clock, labelContaining: "Rings in 3 days"), clock.label)
        XCTAssertFalse(offers("routine-Trash bins", in: app).contains("none"))
    }

    /// An alarm with no steps keeps its buttons while it rings. Water grass
    /// moved to the next day the second it rang.
    func testAnAlarmWithNoStepsKeepsItsButtonsWhileItRings() {
        let app = launch("-demo-every-alarm", "-demo-grass-rings", tab: nil)
        let done = app.buttons["ring-done-Water grass"]
        XCTAssertTrue(revealRow(done, in: app), app.debugDescription)
        for id in ["skip", "delay"] { XCTAssertTrue(app.buttons["ring-\(id)-Water grass"].exists, id) }
        let clock = ringClock(app, "Water grass")
        XCTAssertTrue(clock.label.contains("Rang "), clock.label)
        keep(app, "Water grass rings")
        tapRow(done, in: app)
        XCTAssertTrue(waitFor(any(app, "ring-mark-Water grass"), labelContaining: "Done for"), app.debugDescription)
        XCTAssertTrue(waitFor(clock, labelContaining: "Rings in "), clock.label)
    }

    /// The Agenda with an alarm that rings every minute: 10,678 rings over
    /// the 8 days. On 2026-12-21 it held the app at full CPU for about 30 s
    /// at launch and again each minute, and a test of it ran 116 s against
    /// 35 s on the one-day Day tab. The app answers within 40 s of launch
    /// and within 1 s of the minute's tick.
    func testTheAgendaWithARingEveryMinuteAnswersQuickly() {
        let started = Date()
        let app = launch("-demo-interval-soon", tab: "Agenda")
        let water = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Water-'")).firstMatch
        XCTAssertTrue(water.waitForExistence(timeout: 40), app.debugDescription)
        let launched = Date().timeIntervalSince(started)
        XCTAssertLessThan(launched, 40, "launch to the first ring took \(launched) s")

        // Just after the next minute's tick, one read of the screen waits
        // for the app to be idle.
        let now = Date()
        let tick = Calendar.current.dateInterval(of: .minute, for: now)!.end
        RunLoop.current.run(until: tick.addingTimeInterval(0.5))
        let asked = Date()
        XCTAssertTrue(app.tabBars.buttons["Agenda"].exists)
        let answered = Date().timeIntervalSince(asked)
        XCTAssertLessThan(answered, 1, "the app took \(answered) s to answer after the minute's tick")
        print("agenda-every-minute launch \(launched) s, tick \(answered) s")
    }
}
