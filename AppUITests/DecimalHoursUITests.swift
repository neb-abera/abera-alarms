import XCTest

/// Every field with an hours unit takes a decimal, with the region's
/// decimal mark on the keyboard, and Ring until stopped asks for the lead
/// time at once. Neb reported both on 2026-12-15: "I can't do decimals in
/// hours for alarms. That's a failure." and "it should immediately give me
/// the option to set the alert start duration". A class of its own, so CI
/// runs it apart from AlarmsUITests (scripts/ui-shards.sh).
@MainActor
final class DecimalHoursUITests: AlarmsUITestCase {
    private static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    private func row(_ app: XCUIApplication, _ key: String) -> XCUIElement {
        app.descendants(matching: .any)["alarm-\(key)"]
    }

    private func focused(_ field: XCUIElement) -> Bool {
        (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    private func showAllEvents(_ app: XCUIApplication) {
        let button = app.segmentedControls.buttons["All events"]
        for _ in 0..<5 {
            guard !button.exists else { break }
            app.collectionViews.firstMatch.swipeDown()
        }
        button.tap()
    }

    /// Scrolls down the list, then back up it, until `element` can be
    /// tapped. The list builds only the rows near the screen, and a row the
    /// list sorted below the fold does not exist until it is scrolled to.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 {
            if element.exists && element.isHittable { break }
            list.swipeUp()
        }
        for _ in 0..<10 {
            if element.exists && element.isHittable { break }
            list.swipeDown()
        }
        // A row under the tab bar counts as hittable, and a tap on it goes
        // to the tab bar. At large text the Dinner type button sat at 766 to
        // 813 under a tab bar from 791 (CI Xcode 27, 2026-12-24), and its
        // menu never opened. Drag it a short way up until it clears the bar.
        let bar = app.tabBars.firstMatch
        for _ in 0..<4 where element.exists && bar.exists && element.frame.maxY > bar.frame.minY {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
    }

    /// The field emptied from its end, then `text` typed.
    private func type(_ text: String, into field: XCUIElement) {
        let old = (field.value as? String) ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
        // One key at a time, as a thumb types, each checked before the next.
        // A burst of three keys on Xcode 27 left "1" or "1." in the Delay
        // field (CI, 2026-12-16). A key that never lands still fails here.
        var shown = ""
        for key in text {
            field.typeText(String(key))
            shown.append(key)
            // Polled, with time for a slow runner. A 3 s predicate wait timed
            // out on a CI runner at a third of its usual speed while the field
            // already showed the key (2026-12-19).
            let expected = shown
            XCTAssertTrue(
                poll(10) { (field.value as? String) == expected },
                "\(key) did not land: the field shows \(field.value ?? "nothing")")
        }
    }

    // MARK: Ring until stopped asks for the lead

    func testRingUntilStoppedPutsTheCursorInBeforeTheStart() {
        ringUntilStoppedAsksForTheLead(launch())
    }

    func testRingUntilStoppedPutsTheCursorInBeforeTheStartAtLargeText() {
        ringUntilStoppedAsksForTheLead(launch(Self.largeText[0], Self.largeText[1]))
    }

    /// One tap on Ring until stopped, then the number: the editor is up with
    /// the cursor in the first reminder and the old lead selected, so the keys
    /// typed next replace it.
    private func ringUntilStoppedAsksForTheLead(_ app: XCUIApplication) {
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        showAllEvents(app)
        let type = app.buttons["type-dinner"]
        scrollTo(type, in: app)
        XCTAssertTrue(type.waitForExistence(timeout: 5), app.debugDescription)
        type.tap()
        app.buttons["Ring until stopped"].tap()

        let lead = app.textFields["event-lead-0-amount"]
        XCTAssertTrue(lead.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(poll(5) { self.focused(lead) }, "the cursor is not in the first reminder")
        XCTAssertTrue(app.keyboards.keys["."].exists, "the keyboard has no decimal point")
        XCTAssertEqual(app.switches["event-alert"].value as? String, "1")
        app.typeText("1.5")
        XCTAssertEqual(lead.value as? String, "1.5")
        choose("hours", from: "event-lead-0-unit", in: app)
        let save = app.buttons["save-event"]
        reach(save, in: app, above: true)
        save.tap()
        XCTAssertTrue(waitForGone(lead))
        XCTAssertTrue(waitFor(type, labelContaining: "Ring until stopped"), type.label)

        // The editor opens on what was saved: 1.5 hours.
        let dinner = row(app, "dinner")
        scrollTo(dinner, in: app)
        tapRow(dinner, in: app)
        // At large text the reminders sit below the fold, unbuilt until scrolled to.
        XCTAssertTrue(app.buttons["save-event"].waitForExistence(timeout: 5), app.debugDescription)
        reach(lead, in: app)
        XCTAssertTrue(lead.exists, app.debugDescription)
        XCTAssertEqual(lead.value as? String, "1.5")
        XCTAssertTrue(
            app.buttons["event-lead-0-unit"].firstMatch.label.contains("hours"),
            app.buttons["event-lead-0-unit"].firstMatch.label)
        XCTAssertFalse(focused(lead), "a tap on the event put the cursor in the lead")
    }

    /// The switch turned on in a new event puts the cursor in Before the start.
    func testTurningTheAlertOnPutsTheCursorInBeforeTheStart() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        let alert = app.switches["event-alert"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.switches.firstMatch.tap()
        XCTAssertTrue(waitFor(alert, value: "0"), alert.debugDescription)
        alert.switches.firstMatch.tap()
        let lead = app.textFields["event-lead-amount"]
        XCTAssertTrue(lead.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(poll(5) { self.focused(lead) }, "the cursor is not in Before the start")
        app.typeText("0.5")
        XCTAssertEqual(lead.value as? String, "0.5")
    }

    // MARK: Decimal hours

    func testANewEventTakesDecimalHours() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        let length = app.textFields["event-length-amount"]
        XCTAssertTrue(length.waitForExistence(timeout: 5))
        replace(length, with: "1.5", in: app)
        XCTAssertEqual(length.value as? String, "1.5")
        choose("hours", from: "event-length-unit", in: app)
        let lead = app.textFields["event-lead-amount"]
        replace(lead, with: "2.25", in: app)
        choose("hours", from: "event-lead-unit", in: app)
        XCTAssertTrue(
            app.staticTexts["Rings 2.25 hours before the start until you stop it, on the phone and through Pushover."]
                .waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["add-event"].isEnabled)
    }

    func testATimerRunsForADecimalLength() {
        timer(launch(tab: "Timer"))
    }

    /// At Accessibility L each key typed keeps the keyboard. A typed digit
    /// changes the unit's word, and a layout chosen by fit then rebuilt the
    /// field without its keyboard (CI on Xcode 27, 2026-12-19).
    func testATimerRunsForADecimalLengthAtLargeText() {
        timer(launch(Self.largeText[0], Self.largeText[1], tab: "Timer"))
    }

    private func timer(_ app: XCUIApplication) {
        let amount = app.textFields["countdown-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10), app.debugDescription)
        type("1.5", into: amount)
        XCTAssertEqual(amount.value as? String, "1.5")
        XCTAssertTrue(app.keyboards.keys["."].exists, "the keyboard has no decimal point")
        app.buttons["countdown-start"].tap()
        let row = app.descendants(matching: .any)["countdown-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("1:2") || row.label.contains("1:30"), row.label)
        app.buttons["countdown-cancel"].tap()
        XCTAssertTrue(waitForGone(row))
    }

    func testADelayTakesDecimalHours() {
        delay(launch("-demo-ring-soon", tab: nil), typing: "1.5", mark: ".")
    }

    /// In a region that writes 1,5, the keyboard has a comma and 1,5 hours works.
    func testADelayTakesTheRegionsDecimalMark() {
        delay(launch("-demo-ring-soon", "-AppleLocale", "de_DE", tab: nil), typing: "1,5", mark: ",")
    }

    /// Pills, Floss, and Water ring near launch, so a delay of 1.5 hours
    /// moves Gym below them, off the screen at large text. Wake at 05:30 did
    /// the same on CI at 04:51 (2026-12-21), and the row was never found.
    func testADelayTakesDecimalHoursAtLargeText() {
        let app = launch(
            "-demo-ring-soon", "-demo-step-soon", "-demo-step-rang", "-demo-interval-soon",
            Self.largeText[0], Self.largeText[1], tab: nil)
        delay(app, typing: "1.5", mark: ".")
    }

    private func delay(_ app: XCUIApplication, typing text: String, mark: String) {
        let delay = app.buttons["ring-delay-Gym"]
        scrollTo(delay, in: app)
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        tapRow(delay, in: app)
        let amount = app.textFields["delay-span-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        type(text, into: amount)
        XCTAssertTrue(app.keyboards.keys[mark].exists, "the keyboard has no \(mark)")
        XCTAssertEqual(amount.value as? String, text)
        choose("hours", from: "delay-span-unit", in: app)
        XCTAssertTrue(app.buttons["delay-save"].isEnabled)
        app.buttons["delay-save"].tap()
        // The delay sorts Gym after every alarm that rings sooner.
        let time = routine(app, "Gym")
        scrollTo(time, in: app)
        XCTAssertTrue(time.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 1 h 30 min"), time.label)
    }

    /// Every 1.5 hours goes to abera.tech as every 90 minutes, and the
    /// editor opens on 1.5 hours.
    func testAnAlarmRepeatsEveryOneAndAHalfHours() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        choose("Every…", from: "routine-repeat", in: app)
        let amount = app.textFields["routine-every-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        replace(amount, with: "1.5", in: app)
        choose("hours", from: "routine-every-unit", in: app)
        XCTAssertEqual(amount.value as? String, "1.5")
        let note = app.staticTexts["repeat-note"]
        reveal(note, in: app)
        XCTAssertTrue(waitFor(note, labelContaining: "Repeats: Every 90 minutes, from "), note.label)
        save.tap()
        let added = routine(app, "Alarm")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Alarm, Every 90 minutes"), added.label)

        tapRow(added, in: app)
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(amount.value as? String, "1.5")
        XCTAssertTrue(
            app.buttons["routine-every-unit"].firstMatch.label.contains("hours"),
            app.buttons["routine-every-unit"].firstMatch.label)
    }

    /// Part of a day cannot keep the time on the clock: the editor says so
    /// and Save waits.
    func testPartOfADayIsRefused() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        choose("Every…", from: "routine-repeat", in: app)
        let amount = app.textFields["routine-every-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        replace(amount, with: "1.5", in: app)
        choose("days", from: "routine-every-unit", in: app)
        let problem = app.staticTexts[
            "Days, weeks, months, and years repeat in whole numbers. Use hours for part of a day."]
        reveal(problem, in: app)
        XCTAssertTrue(problem.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(save.isEnabled)
    }
}
