import XCTest

/// Every screen and button, driven through the app with abera.tech and
/// AlarmKit in memory (`-demo`, App/Demo.swift).
@MainActor
final class AlarmsUITests: AlarmsUITestCase {
    static let link = "aberaalarms://pair#token=aat_" + String(repeating: "D", count: 43)

    private func row(_ app: XCUIApplication, _ key: String) -> XCUIElement {
        app.descendants(matching: .any)["alarm-\(key)"]
    }

    /// One side of the Show picker, scrolled back into view. It is the
    /// list's top row, and a list drops a row scrolled off screen. After
    /// 17:20 UTC the demo's dinner falls on the next day, its section
    /// pushes the row down, and tapping it scrolls the picker away.
    private func show(_ side: String, in app: XCUIApplication) {
        let button = app.segmentedControls.buttons[side]
        for _ in 0..<5 {
            guard !button.exists else { break }
            app.collectionViews.firstMatch.swipeDown()
        }
        button.tap()
    }

    // MARK: Pairing

    func testPairingWithAPastedLinkShowsTheAlarms() {
        let app = launch("-demo-unpaired")
        let field =
            app.textViews["pairing-link"].exists ? app.textViews["pairing-link"] : app.textFields["pairing-link"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(Self.link)
        app.buttons["pair"].tap()
        open("Calendar", in: app)
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Set on this phone"].firstMatch.exists)
    }

    func testALinkWithABadTokenIsRefused() {
        let app = launch("-demo-unpaired")
        let field =
            app.textViews["pairing-link"].exists ? app.textViews["pairing-link"] : app.textFields["pairing-link"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("aberaalarms://pair#token=aat_short")
        app.buttons["pair"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pairing-error"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(row(app, "standup").exists)
    }

    func testATokenTheServerRefusesIsRefused() {
        let app = launch("-demo-unpaired")
        let field =
            app.textViews["pairing-link"].exists ? app.textViews["pairing-link"] : app.textFields["pairing-link"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("aberaalarms://pair#token=aat_" + String(repeating: "X", count: 43))
        app.buttons["pair"].tap()
        let error = app.descendants(matching: .any)["pairing-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("refused"))
    }

    // MARK: The list

    func testTheListOpensOnAllEventsAndAlarmsShowsOnlyAlarms() {
        let app = launch()
        XCTAssertTrue(row(app, "lunch").waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "dinner").exists)
        XCTAssertTrue(app.segmentedControls.buttons["All events"].isSelected)

        show("Alarms", in: app)
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "pt|1").exists)
        XCTAssertFalse(row(app, "lunch").exists)
        XCTAssertFalse(row(app, "dinner").exists)
        XCTAssertTrue(app.staticTexts["1 notification(s) go through Pushover only."].exists)
    }

    // MARK: Type

    func testMakingAnEventAnAlarmSetsItOnThePhone() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        show("All events", in: app)
        let type = app.buttons["type-dinner"]
        XCTAssertTrue(type.waitForExistence(timeout: 5))
        type.tap()
        app.buttons["Ring until stopped"].tap()
        // The editor asks how long before the start. Cancel keeps the alarm.
        let cancel = app.navigationBars["Edit Event"].buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(waitFor(type, labelContaining: "Ring until stopped"))
        // The menu checks the choice in use. Build 408 showed no check
        // (2026-12-19).
        type.tap()
        let untilStopped = app.buttons["Ring until stopped"]
        XCTAssertTrue(untilStopped.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(untilStopped.isSelected, app.debugDescription)
        XCTAssertFalse(app.buttons["Ring once"].isSelected, app.debugDescription)
        untilStopped.tap()
        let cancelAgain = app.navigationBars["Edit Event"].buttons["Cancel"]
        XCTAssertTrue(cancelAgain.waitForExistence(timeout: 5), app.debugDescription)
        cancelAgain.tap()

        show("Alarms", in: app)
        let dinner = row(app, "dinner")
        XCTAssertTrue(dinner.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(dinner, labelContaining: "Set on this phone"))
    }

    /// A new rule cannot be saved blank. In build 335 a new rule looked at
    /// the organizer, where blank matches every event that has one, and
    /// rang until stopped, so one Save made every such event ring
    /// (2026-12-15).
    func testABlankNewRuleCannotBeSaved() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["menu"].tap()
        app.buttons["Rules"].tap()
        let add = app.buttons["add-rule"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["rule-1-field"].firstMatch.label.contains("Title contains"), app.debugDescription)
        XCTAssertFalse(app.buttons["save-rules"].isEnabled, "a blank rule could be saved")
        let text = app.textFields["rule-1-text"]
        text.tap()
        text.typeText("Flight")
        XCTAssertTrue(app.buttons["save-rules"].isEnabled)
    }

    func testARuleMakesAnEventAnAlarmOnThePhone() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["menu"].tap()
        app.buttons["Rules"].tap()

        let add = app.buttons["add-rule"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        app.buttons["rule-1-field"].tap()
        app.buttons["Title contains"].tap()
        let text = app.textFields["rule-1-text"]
        text.tap()
        text.typeText("DINNER")
        app.buttons["rule-1-type"].tap()
        app.buttons["Ring until stopped"].tap()
        app.buttons["save-rules"].tap()

        XCTAssertTrue(waitForGone(add))
        show("Alarms", in: app)
        let dinner = row(app, "dinner")
        XCTAssertTrue(dinner.waitForExistence(timeout: 10))
        XCTAssertTrue(waitFor(dinner, labelContaining: "Set on this phone"))

        // The rule is kept: it is on the screen the next time.
        app.buttons["menu"].tap()
        app.buttons["Rules"].tap()
        XCTAssertTrue(app.textFields["rule-1-text"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["rule-1-text"].value as? String, "DINNER")
    }

    func testMakingAnAlarmNoneTakesItOffThePhone() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        show("Alarms", in: app)
        let type = app.buttons["type-standup"]
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        type.tap()
        app.buttons["Off"].tap()
        XCTAssertTrue(row(app, "pt|1").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForGone(row(app, "standup")))
    }

    // MARK: Ready to ring

    func testANewPhoneStaysOnSetupUntilATestAlarmIsHeard() {
        let app = launch("-demo-unready", tab: nil)
        let check = app.descendants(matching: .any)["check-test"]
        XCTAssertTrue(check.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Ready to Ring"].exists)
        XCTAssertFalse(app.tabBars.buttons["Calendar"].isHittable)

        app.buttons["ring-test"].tap()
        XCTAssertTrue(app.staticTexts["test-rings-at"].waitForExistence(timeout: 5))
        app.buttons["heard-test"].tap()

        XCTAssertTrue(waitForGone(app.navigationBars["Ready to Ring"]), app.debugDescription)
        open("Calendar", in: app)
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
    }

    func testBackgroundRefreshOffHoldsSetupWithASettingsLink() {
        let app = launch("-demo-refresh-off", tab: nil)
        let check = app.descendants(matching: .any)["check-backgroundRefresh"]
        XCTAssertTrue(check.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["open-settings-backgroundRefresh"].exists)
        XCTAssertTrue(app.navigationBars["Ready to Ring"].exists)
    }

    func testATestAlarmRingsFromTheAlarmsTabInOneTap() {
        let app = launch(tab: nil)
        let button = app.buttons["test-alarm"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let rings = app.descendants(matching: .any)["test-rings-at"]
        XCTAssertTrue(rings.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["heard-test"].tap()
        XCTAssertTrue(waitForGone(rings))
    }

    /// The test alarm's card comes into view from anywhere on the list.
    /// In build 408 it sat at the top, off screen once the list was
    /// scrolled, and the bell seemed to do nothing (2026-12-19).
    func testATestAlarmTappedFarDownTheListShowsItsCard() {
        let app = launch("-demo-ring-soon", "-demo-weekly", tab: nil)
        let button = app.buttons["test-alarm"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCTAssertTrue(routine(app, "Gym").waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<4 { app.collectionViews.firstMatch.swipeUp() }
        button.tap()
        let heard = app.buttons["heard-test"]
        XCTAssertTrue(heard.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(poll(5) { heard.isHittable }, "the test alarm card is out of view")
        heard.tap()
    }

    func testASilentTestAlarmShowsTheVolumeSettingAndRingsAgain() {
        let app = launch(tab: nil)
        let button = app.buttons["test-alarm"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let missed = app.buttons["missed-test"]
        XCTAssertTrue(missed.waitForExistence(timeout: 5), app.debugDescription)
        missed.tap()
        XCTAssertTrue(app.descendants(matching: .any)["test-missed-help"].waitForExistence(timeout: 5))
        app.buttons["ring-test-again"].tap()
        XCTAssertTrue(app.buttons["heard-test"].waitForExistence(timeout: 5))
        app.buttons["heard-test"].tap()
        XCTAssertTrue(waitForGone(app.buttons["heard-test"]))
    }

    func testTheSilentTestHelpCanBeDismissed() {
        let app = launch(tab: nil)
        let button = app.buttons["test-alarm"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        XCTAssertTrue(app.buttons["missed-test"].waitForExistence(timeout: 5))
        app.buttons["missed-test"].tap()
        let help = app.descendants(matching: .any)["test-missed-help"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        app.buttons["dismiss-test-help"].tap()
        XCTAssertTrue(waitForGone(help))
    }

    func testATimerStartsFromTheAlarmsTabAndCancels() {
        let app = launch(tab: nil)
        let button = app.buttons["new-timer"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let amount = app.textFields["timer-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "10")
        replace(amount, with: "2", in: app)
        let label = app.textFields["timer-label"]
        label.tap()
        label.typeText("Laundry\n")
        app.buttons["start-timer"].tap()

        let row = app.descendants(matching: .any)["timer-row"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("Laundry"), row.label)
        XCTAssertTrue(row.label.contains("1:5") || row.label.contains("2:00"), row.label)
        app.buttons["cancel-timer"].tap()
        XCTAssertTrue(waitForGone(row))
    }

    func testATimerStartsFromTheTimerTabInOneTapAndCancels() {
        let app = launch(tab: "Timer")
        let amount = app.textFields["countdown-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(amount.value as? String, "10")
        typeLength("2", into: amount)
        XCTAssertTrue(app.buttons["countdown-start"].isHittable, "the keyboard moved Start timer off screen")
        XCTAssertTrue(app.buttons["countdown-keyboard-done"].isHittable, "the keyboard has no Done")
        app.buttons["countdown-start"].tap()

        let row = app.descendants(matching: .any)["countdown-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("1:5") || row.label.contains("2:00"), row.label)
        XCTAssertTrue(waitForChange(row, from: row.label), "the timer did not count down")
        XCTAssertEqual(app.buttons["countdown-cancel"].label, "Cancel")
        app.buttons["countdown-cancel"].tap()
        XCTAssertTrue(waitForGone(row))
        XCTAssertTrue(app.buttons["countdown-start"].waitForExistence(timeout: 5))
    }

    /// The timer runs to zero: the row reads Ringing and its button Stop.
    func testATimerOnTheTimerTabRunsToZeroAndStops() {
        let app = launch(tab: "Timer")
        startCountdown(app, seconds: 3)
        let row = app.descendants(matching: .any)["countdown-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(waitFor(row, labelContaining: "Ringing", timeout: 10), row.label)
        XCTAssertEqual(app.buttons["countdown-cancel"].label, "Stop")
        app.buttons["countdown-cancel"].tap()
        XCTAssertTrue(waitForGone(row))
    }

    /// The timer rings through iOS, as on the phone: AlarmKit counts down,
    /// shows its alert over the Home Screen, and Stop there ends it. Back in
    /// the app the row is gone. No test had run a timer to its ring until
    /// Neb asked on 2026-11-14.
    func testATimerRingsThroughIOSAndStopsThere() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-real-timer", tab: "Timer")
        startCountdown(app, seconds: 8)
        // The first timer asks for permission to set alarms.
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 3)
        if asked { allow.tap() }
        let row = app.descendants(matching: .any)["countdown-row"].firstMatch
        if !row.waitForExistence(timeout: 10) {
            // The iOS 27.0 simulator denies alarms 0.6 s after the tap and
            // shows no prompt (CI, 2026-11-15: AlarmKit error 1,
            // authorization denied). simctl has no grant for alarms. The
            // ring runs on the iOS 26.5 simulator and on the phone.
            let refused = app.staticTexts["countdown-error"].exists
            let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            if refused && !asked && ios >= 27 {
                throw XCTSkip("The iOS \(ios) simulator denied alarms without asking")
            }
            XCTFail(app.debugDescription)
            return
        }

        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 30) {
            XCTFail("the timer did not ring:\n\(springboard.debugDescription)")
            return
        }
        stop.tap()
        // The alert takes seconds to leave on a loaded runner.
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the ring")

        app.activate()
        if app.tabBars.buttons["Timer"].waitForExistence(timeout: 10) { app.tabBars.buttons["Timer"].tap() }
        XCTAssertTrue(app.buttons["countdown-start"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(row.exists)
    }

    private func startCountdown(_ app: XCUIApplication, seconds: Int) {
        let amount = app.textFields["countdown-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["countdown-unit"].tap()
        let unit = app.buttons["seconds"].firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 5), app.debugDescription)
        unit.tap()
        typeLength(String(seconds), into: amount)
        app.buttons["countdown-start"].tap()
    }

    /// Types over the timer's length. The field is right-aligned, so a tap
    /// at its right edge puts the cursor after the number.
    private func typeLength(_ text: String, into field: XCUIElement) {
        let old = (field.value as? String) ?? ""
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + text)
        XCTAssertEqual(field.value as? String, text)
    }

    func testAReadyPhoneOpensOnItsTabs() {
        let app = launch(tab: nil)
        XCTAssertTrue(app.tabBars.buttons["Calendar"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.navigationBars["Ready to Ring"].exists)
    }

    // MARK: New event

    func testANewAlarmEventRingsOnThePhone() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        let title = app.textFields["event-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Dentist")
        app.buttons["add-event"].tap()

        let dentist = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'alarm-created-' AND label CONTAINS 'Dentist'")
        ).firstMatch
        XCTAssertTrue(dentist.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitFor(dentist, labelContaining: "Set on this phone"), dentist.label)
    }

    func testANewAlarmNeedsOnlyATime() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        let add = app.buttons["add-event"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        add.tap()

        let made = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'alarm-created-' AND label CONTAINS 'Event'")
        ).firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitFor(made, labelContaining: "Set on this phone"), made.label)
    }

    func testANewEventStartsWithItsAlertOnRingingUntilStopped() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        XCTAssertTrue(app.buttons["add-event"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Starts"].exists)
        XCTAssertFalse(app.staticTexts["Rings at"].exists)
        let alert = app.switches["event-alert"]
        XCTAssertEqual(alert.value as? String, "1")
        XCTAssertTrue(
            app.buttons["event-type"].firstMatch.label.contains("Until stopped"),
            app.buttons["event-type"].firstMatch.label)
        XCTAssertEqual(app.textFields["event-length-amount"].value as? String, "30")
        XCTAssertTrue(
            app.staticTexts["Rings at the start until you stop it, on the phone and through Pushover."].exists)

        alert.switches.firstMatch.tap()
        // The switch's own value: its footer can sit under the keyboard,
        // which the test before this one leaves up on iOS 27.
        XCTAssertTrue(waitFor(alert, value: "0"), alert.debugDescription)
        XCTAssertFalse(app.buttons["event-type"].firstMatch.exists)
        XCTAssertFalse(app.textFields["event-lead-amount"].exists)
    }

    func testANewEventTakesALengthAndLeadInAnyUnit() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["new-event"].tap()
        let title = app.textFields["event-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Flight")
        replace(app.textFields["event-length-amount"], with: "2", in: app)
        choose("hours", from: "event-length-unit", in: app)
        let lead = app.textFields["event-lead-amount"]
        replace(lead, with: "3", in: app)
        choose("hours", from: "event-lead-unit", in: app)
        XCTAssertEqual(lead.value as? String, "3")
        XCTAssertTrue(
            app.buttons["event-lead-unit"].firstMatch.label.contains("hours"),
            app.buttons["event-lead-unit"].firstMatch.label)
        app.buttons["add-event"].tap()

        let flight = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'alarm-created-' AND label CONTAINS 'Flight'")
        ).firstMatch
        // The list builds only the rows on screen: look at the top, then lower down.
        if !flight.waitForExistence(timeout: 10) {
            app.collectionViews.firstMatch.swipeDown()
            for _ in 0..<4 {
                guard !flight.waitForExistence(timeout: 2) else { break }
                app.collectionViews.firstMatch.swipeUp()
            }
        }
        XCTAssertTrue(flight.exists, app.debugDescription)
        flight.tap()
        XCTAssertTrue(app.textFields["edit-length-amount"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["edit-length-amount"].value as? String, "2")
        XCTAssertTrue(
            app.buttons["edit-length-unit"].firstMatch.label.contains("hours"),
            app.buttons["edit-length-unit"].firstMatch.label)
        // The editor lists the reminder as the first of the event's reminders.
        XCTAssertEqual(app.textFields["event-lead-0-amount"].value as? String, "3")
        XCTAssertTrue(
            app.buttons["event-lead-0-unit"].firstMatch.label.contains("hours"),
            app.buttons["event-lead-0-unit"].firstMatch.label)
    }

    /// The Rings picker and the unit menus open in Edit Event as they do
    /// in New event. In build 335 neither opened on an alarm the phone
    /// held, whose row redraws its countdown every second (2026-12-15).
    func testTheEditorsMenusOpenOnAHeldAlarm() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        XCTAssertTrue(poll(10) { standup.label.contains("Set on this phone") }, standup.label)
        tapRow(standup, in: app)
        let rings = app.buttons["event-type"].firstMatch
        XCTAssertTrue(rings.waitForExistence(timeout: 5), app.debugDescription)
        // Past a second, so the row has redrawn at least once.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        rings.tap()
        let once = app.buttons["Once"].firstMatch
        XCTAssertTrue(once.waitForExistence(timeout: 5), "the Rings picker did not open\n\(app.debugDescription)")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertTrue(once.exists, "the Rings picker closed by itself")
        once.tap()
        XCTAssertTrue(waitFor(rings, labelContaining: "Once"), rings.label)
        // The editor of an event lists its reminders: the first one's unit.
        choose("hours", from: "event-lead-0-unit", in: app)
        XCTAssertTrue(waitFor(app.buttons["event-lead-0-unit"].firstMatch, labelContaining: "hours"))
    }

    func testTurningAnEventsAlertOffInTheEditor() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let alert = app.switches["event-alert"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertEqual(alert.value as? String, "1")
        alert.switches.firstMatch.tap()
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]))
        show("All events", in: app)
        XCTAssertTrue(poll(5) { app.buttons["type-standup"].label.hasSuffix("Off") }, app.buttons["type-standup"].label)
    }

    /// Google lets only an event's organizer change it, and abera.tech keeps
    /// the type itself. On 12 Nov 2026 the farewell's alarm was saved this
    /// way, and the editor said the organizer alone could change the event.
    func testANewTypeOnAnEventSomeoneElseOrganizedSaves() {
        let app = launch("-demo-invited")
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let alert = app.switches["event-alert"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.switches.firstMatch.tap()
        app.buttons["save-event"].tap()

        XCTAssertTrue(waitForGone(app.buttons["save-event"]), app.debugDescription)
        show("All events", in: app)
        XCTAssertTrue(poll(5) { app.buttons["type-standup"].label.hasSuffix("Off") }, app.buttons["type-standup"].label)
    }

    func testAStartedEventStaysListedUntilItsEnd() {
        let app = launch("-demo-started")
        let drill = row(app, "drill")
        XCTAssertTrue(drill.waitForExistence(timeout: 10))
        XCTAssertTrue(drill.label.contains("Started"), drill.label)
    }

    func testAnAlarmAcknowledgedInABrowserSaysSo() {
        let app = launch()
        let brief = row(app, "brief")
        XCTAssertTrue(brief.waitForExistence(timeout: 10))
        XCTAssertTrue(brief.label.contains("Acknowledged in a browser"))
    }

    func testAnAlarmAcknowledgedInPushoverSaysSo() {
        let app = launch()
        let formation = row(app, "formation")
        XCTAssertTrue(formation.waitForExistence(timeout: 10))
        XCTAssertTrue(formation.label.contains("Acknowledged in Pushover"), formation.label)
    }

    // MARK: Skip

    func testSkipAndUnskip() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        standup.swipeLeft()
        app.buttons["Skip"].tap()
        XCTAssertTrue(waitFor(standup, labelContaining: "Skipped"))

        standup.swipeLeft()
        app.buttons["Unskip"].tap()
        XCTAssertTrue(waitFor(standup, labelContaining: "Set on this phone"))
    }

    // MARK: Mute

    func testMuteAndUnmute() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["menu"].tap()
        app.buttons["Mute for an hour"].tap()
        let muted = app.descendants(matching: .any)["muted"].firstMatch
        XCTAssertTrue(muted.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(row(app, "standup"), labelContaining: "Muted"))

        // The banner's button. The closed menu holds another "Unmute".
        app.buttons["unmute"].tap()
        XCTAssertTrue(waitFor(row(app, "standup"), labelContaining: "Set on this phone"))
        XCTAssertFalse(muted.exists)
    }

    // MARK: Offline

    func testOfflineSaysTheAlarmsStillRing() {
        let app = launch("-demo-offline")
        let error = app.descendants(matching: .any)["sync-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertTrue(error.label.contains("Offline"))
    }

    // MARK: Unpair

    func testUnpairReturnsToThePairingScreen() {
        let app = launch()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["menu"].tap()
        app.buttons["Unpair this phone"].tap()
        app.buttons["Unpair and remove its alarms"].tap()
        XCTAssertTrue(app.buttons["pair"].waitForExistence(timeout: 5))
    }

    /// Asks again every half second until `holds` is true or `timeout` runs
    /// out. A predicate expectation is not used: on the Xcode 27 runner on
    /// 2026-10-03 one read the calculator total once in 14 s and failed,
    /// and the label it never read again was right.
    /// A PNG of the screen kept in the result bundle, for reading a failure on CI.
    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot(), quality: .medium)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: Edit and delete events

    func testEditingAnEventTitle() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Stand-up")
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitFor(standup, labelContaining: "Stand-up"))
    }

    func testAStartedEventCanBeRenamedInTheEditor() {
        let app = launch("-demo-started")
        let drill = row(app, "drill")
        XCTAssertTrue(drill.waitForExistence(timeout: 10))
        tapRow(drill, in: app)
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "Fire drill, Bldg 2")
        let save = app.buttons["save-event"]
        XCTAssertTrue(save.isEnabled, "Save is off for a started event that keeps its start")
        save.tap()
        XCTAssertTrue(waitFor(drill, labelContaining: "Fire drill, Bldg 2"))
    }

    /// One tap deletes an event that does not repeat, and Undo brings it
    /// back (Neb, 2026-12-21, #131).
    func testDeletingAnEventFromTheEditorIsOneTapWithUndo() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let delete = app.buttons["delete-event"]
        XCTAssertTrue(app.buttons["save-event"].waitForExistence(timeout: 5))
        reach(delete, in: app)
        delete.tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]), "the editor stayed open")
        XCTAssertTrue(waitForGone(standup))
        XCTAssertFalse(app.buttons["Delete All Events"].exists)
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        undo.tap()
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10), app.debugDescription)
    }

    func testDeletingARepeatingEventAsksWhich() {
        let app = launch()
        let pt = row(app, "pt|1")
        XCTAssertTrue(pt.waitForExistence(timeout: 10))
        snap("opened", app)
        // Scroll it clear of the floating tab bar. A swipe that starts on the
        // tab bar moves between tabs: at 22:51 UTC the row sat half under it,
        // and the swipe opened the Alarms tab.
        let bar = app.tabBars.firstMatch
        for _ in 0..<6 {
            guard !pt.isHittable || pt.frame.maxY > bar.frame.minY - 24 else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        snap("scrolled", app)
        XCTAssertTrue(app.tabBars.buttons["Calendar"].isSelected, app.debugDescription)
        // A short swipe shows Delete. A full swipe runs it at once and opens the
        // dialog. Both are ways a person reaches it, so either passes.
        let delete = app.buttons["Delete"].firstMatch
        let one = app.buttons["Delete This Event"]
        for _ in 0..<2 {
            guard !delete.exists && !one.exists && pt.exists else { break }
            pt.swipeLeft()
            _ = poll(5) { delete.exists || one.exists }
            snap("swiped", app)
        }
        if !one.exists {
            XCTAssertTrue(delete.exists, app.debugDescription)
            delete.tap()
        }
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Delete All Events"].waitForExistence(timeout: 5), app.debugDescription)
        one.tap()
        XCTAssertTrue(waitForGone(pt))
        XCTAssertTrue(row(app, "standup").exists)
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        undo.tap()
        XCTAssertTrue(row(app, "pt|1").waitForExistence(timeout: 10), app.debugDescription)
    }

    // MARK: Edits while abera.tech has not answered

    /// Neb saw event edits wait on abera.tech on 2026-12-14. Here abera.tech
    /// holds every change for 10 minutes (`-demo-held`), so whatever the
    /// screen shows came from the tap, not from an answer. The waits allow
    /// for the runner, where one query has taken 14 s.
    func testEventEditsShowAtOnceWhileAberaTechHoldsThem() {
        let app = launch("-demo-held")
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Stand-up")
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]), "Save waited on abera.tech")
        XCTAssertTrue(waitFor(standup, labelContaining: "Stand-up", timeout: 10), standup.label)

        // Deleted from the editor: off the list on the tap.
        let lunch = row(app, "lunch")
        XCTAssertTrue(lunch.waitForExistence(timeout: 5), app.debugDescription)
        tapRow(lunch, in: app)
        let delete = app.buttons["delete-event"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(poll(10) { !lunch.exists }, "the delete waited on abera.tech: \(app.debugDescription)")

        // A new event: listed on the tap, and saying it is on its way.
        app.buttons["new-event"].tap()
        let name = app.textFields["event-title"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Dentist")
        app.buttons["add-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["add-event"]), "Add waited on abera.tech")
        let dentist = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'alarm-pending-' AND label CONTAINS 'Dentist'")
        ).firstMatch
        XCTAssertTrue(dentist.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(dentist.label.contains("Adding to Google Calendar"), dentist.label)
        // Nothing reached the screen from abera.tech: the rename still shows.
        XCTAssertTrue(standup.label.contains("Stand-up"), standup.label)
    }

    /// The mute, a rule, and the sound each change on the tap while
    /// abera.tech holds them.
    func testMuteRulesAndSoundShowAtOnceWhileAberaTechHoldsThem() {
        let app = launch("-demo-held")
        XCTAssertTrue(row(app, "standup").waitForExistence(timeout: 10))
        app.buttons["menu"].tap()
        app.buttons["Mute for an hour"].tap()
        let muted = app.descendants(matching: .any)["muted"].firstMatch
        XCTAssertTrue(muted.waitForExistence(timeout: 10), "the mute waited on abera.tech")
        XCTAssertTrue(waitFor(row(app, "standup"), labelContaining: "Muted", timeout: 10))

        app.buttons["menu"].tap()
        app.buttons["Rules"].tap()
        let add = app.buttons["add-rule"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let text = app.textFields["rule-1-text"]
        text.tap()
        text.typeText("DINNER")
        app.buttons["save-rules"].tap()
        XCTAssertTrue(waitForGone(add), "the rules waited on abera.tech")
        app.buttons["menu"].tap()
        app.buttons["Rules"].tap()
        XCTAssertTrue(app.textFields["rule-1-text"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["rule-1-text"].value as? String, "DINNER")
        app.buttons["Cancel"].tap()

        open("Alarms", in: app)
        let sound = app.buttons["sound-settings"]
        XCTAssertTrue(sound.waitForExistence(timeout: 10))
        sound.tap()
        XCTAssertTrue(app.buttons["Chime"].waitForExistence(timeout: 5))
        app.buttons["Chime"].tap()
        app.buttons["save-sound"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-sound"]), "the sound waited on abera.tech")
        sound.tap()
        XCTAssertTrue(app.buttons["Chime"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Chime"].isSelected)
    }

    /// An edit abera.tech refuses comes back off the screen and says so in
    /// one line. Google lets only the organizer change an event.
    func testARefusedEventEditComesBackAndSaysSo() {
        let app = launch("-demo-invited")
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        tapRow(standup, in: app)
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Stand-up")
        app.buttons["save-event"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-event"]))
        let error = app.descendants(matching: .any)["edit-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(error.label.contains("The change to Standup was not saved."), error.label)
        XCTAssertTrue(error.label.contains("Only the organizer"), error.label)
        XCTAssertTrue(poll(5) { !standup.label.contains("Stand-up") }, standup.label)
    }

    // MARK: Sound and snooze

    func testChoosingTheAlarmSoundAndSnooze() {
        let app = launch(tab: nil)
        let open = app.buttons["sound-settings"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let chime = app.buttons["Chime"]
        XCTAssertTrue(chime.waitForExistence(timeout: 5))
        chime.tap()
        app.steppers["snooze-stepper"].buttons.element(boundBy: 0).tap()
        app.buttons["save-sound"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))

        open.tap()
        XCTAssertTrue(app.buttons["Chime"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Chime"].isSelected)
        XCTAssertTrue(app.staticTexts["Snooze: 8 min"].exists)
    }

    // MARK: Routine alarms

    func testTheAlarmsTabListsRoutinesWithTheirDays() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        XCTAssertTrue(wake.label.contains("Wake, Weekdays"), wake.label)
        XCTAssertTrue(routine(app, "Weekend").label.contains("Weekends"))
    }

    func testAddingARoutineWithDays() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let note = app.staticTexts["repeat-note"]
        XCTAssertTrue(note.label.hasPrefix("No repeat."), note.label)
        app.buttons["day-2"].tap()
        app.buttons["day-4"].tap()
        XCTAssertEqual(note.label, "Repeats: Tue Thu. It rings until you stop it.")
        save.tap()
        let added = routine(app, "Alarm")
        XCTAssertTrue(added.waitForExistence(timeout: 10))
        XCTAssertTrue(added.label.contains("Tue Thu"), added.label)
    }

    /// Neb asked on 2026-11-25 to set an alarm by a number and a unit: every
    /// 97 minutes.
    func testAddingARoutineThatRepeatsEvery97Minutes() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        choose("Every…", from: "routine-repeat", in: app)
        let amount = app.textFields["routine-every-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        // An interval has no days of the week.
        XCTAssertFalse(app.buttons["day-2"].exists)
        replace(amount, with: "97", in: app)
        choose("minutes", from: "routine-every-unit", in: app)
        XCTAssertEqual(amount.value as? String, "97")
        let note = app.staticTexts["repeat-note"]
        reveal(note, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["routine-starts"].firstMatch.exists, app.debugDescription)
        XCTAssertTrue(waitFor(note, labelContaining: "Repeats: Every 97 minutes, from "), note.label)
        XCTAssertTrue(
            note.label.hasSuffix("It rings until you stop it. The phone sets the next rings each time it syncs."),
            note.label)
        save.tap()
        let added = routine(app, "Alarm")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Alarm, Every 97 minutes"), added.label)
        XCTAssertTrue(waitFor(ringClock(app, "Alarm"), labelContaining: "Rings in ", timeout: 15), app.debugDescription)

        // The editor opens on what was saved.
        tapRow(added, in: app)
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(amount.value as? String, "97")
        XCTAssertTrue(
            app.buttons["routine-every-unit"].firstMatch.label.contains("minutes"),
            app.buttons["routine-every-unit"].firstMatch.label)
        reveal(note, in: app)
        XCTAssertTrue(waitFor(note, labelContaining: "Every 97 minutes"), note.label)
    }

    /// Every other week on the days chosen.
    func testAddingARoutineOnDaysEveryTwoWeeks() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let note = app.staticTexts["repeat-note"]
        // A day tapped with no repeat chosen sets days of the week.
        app.buttons["day-2"].tap()
        app.buttons["day-4"].tap()
        XCTAssertEqual(note.label, "Repeats: Tue Thu. It rings until you stop it.")
        let weeks = app.textFields["routine-weeks-amount"]
        XCTAssertTrue(weeks.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(weeks.value as? String, "1")
        // Every week needs no start date.
        XCTAssertFalse(app.descendants(matching: .any)["routine-starts"].firstMatch.exists)
        replace(weeks, with: "2", in: app)
        reveal(note, in: app)
        XCTAssertTrue(waitFor(note, labelContaining: "Repeats: Every 2 weeks on Tue Thu, from "), note.label)
        XCTAssertTrue(app.descendants(matching: .any)["routine-starts"].firstMatch.waitForExistence(timeout: 5))
        save.tap()
        let added = routine(app, "Alarm")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Alarm, Every 2 weeks on Tue Thu"), added.label)
    }

    /// No repeat in the menu takes the days off again.
    func testChoosingNoRepeatClearsTheDays() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        tapRow(wake, in: app)
        let note = app.staticTexts["repeat-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.label, "Repeats: Weekdays. It rings until you stop it.")
        // The menu shows the choice in its label or its value.
        let menu = app.buttons["routine-repeat"].firstMatch
        XCTAssertTrue(
            "\(menu.label) \(menu.value as? String ?? "")".contains("Days of the week"), menu.debugDescription)
        choose("No repeat", from: "routine-repeat", in: app)
        XCTAssertTrue(waitFor(note, labelContaining: "No repeat."), note.label)
        XCTAssertEqual(app.buttons["day-1"].value as? String, "Off")
        XCTAssertFalse(app.textFields["routine-weeks-amount"].exists)
    }

    func testAddingARoutineOfflineSetsItAndSaysItWaits() {
        let app = launch("-demo-offline", tab: nil)
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.buttons["day-6"].tap()
        save.tap()
        let added = routine(app, "Alarm")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Sat"), added.label)
        let waiting = app.descendants(matching: .any)["routines-waiting"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
        XCTAssertTrue(waiting.label.contains("1 change(s)"), waiting.label)
    }

    func testPressAndHoldDeletesAnAlarm() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        wake.press(forDuration: 1.2)
        let delete = app.buttons["context-delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        delete.tap()
        XCTAssertTrue(waitForGone(wake))
        XCTAssertTrue(routine(app, "Weekend").waitForExistence(timeout: 5), app.debugDescription)
    }

    func testSelectingAlarmsDeletesTheSelectedOnes() {
        // Slow, as a phone on a weak connection: Select mode must end at the
        // tap, before abera.tech answers.
        let app = launch("-demo-slow", tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        app.buttons["select-routines"].tap()
        let deleteSelected = app.buttons["delete-selected-routines"]
        XCTAssertTrue(deleteSelected.waitForExistence(timeout: 5))
        XCTAssertFalse(deleteSelected.isEnabled)
        app.buttons["select-routine-Wake"].tap()
        XCTAssertTrue(poll(5) { deleteSelected.isEnabled }, app.debugDescription)
        // One tap, no dialog, and Undo (Neb, 2026-12-21, #131).
        deleteSelected.tap()
        XCTAssertTrue(waitForGone(wake))
        XCTAssertFalse(app.buttons["Delete Alarm"].exists, "no dialog")
        XCTAssertTrue(routine(app, "Weekend").waitForExistence(timeout: 5), app.debugDescription)
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.staticTexts["deleted-text"].label, "Deleted Wake")
        // Select mode ends with the delete. In build 408 it stayed on, and
        // the next tap on Done turned it on again (2026-12-19).
        let select = app.buttons["select-routines"]
        XCTAssertTrue(waitFor(select, labelContaining: "Select", timeout: 3), select.label)
        XCTAssertFalse(app.buttons["delete-selected-routines"].exists, app.debugDescription)
    }

    /// A tap on a repeating alarm with steps opens its editor, and its
    /// chevron opens and closes the steps. Under option C the tap opened
    /// the steps, and Neb could not edit "wake up" or "night routine" from
    /// their rows. He chose option B on 2026-12-23.
    func testATapOnARepeatingAlarmWithStepsOpensItsEditorAndTheChevronItsSteps() {
        let app = launch("-demo-ring-soon", tab: nil)
        let gym = routine(app, "Gym")
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)
        let chevron = app.buttons["steps-toggle-Gym"]
        XCTAssertTrue(chevron.waitForExistence(timeout: 5), "Gym has steps: \(app.debugDescription)")
        reach(chevron, in: app)
        let before = chevron.value as? String
        tapRow(chevron, in: app)
        XCTAssertTrue(poll(5) { chevron.value as? String != before }, "the chevron did not toggle the steps")
        XCTAssertFalse(app.buttons["save-routine"].exists, "the chevron opened the editor")

        reach(gym, in: app)
        tapRow(gym, in: app, at: CGVector(dx: 0.3, dy: 0.2))
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.textFields["routine-label"].value as? String, "Gym")
    }

    func testDeleteAllRemovesEveryAlarm() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["select-routines"].tap()
        let all = app.buttons["delete-all-routines"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        // One tap, no dialog, and Undo brings every alarm back (#131).
        XCTAssertTrue(app.staticTexts["no-routines"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(app.staticTexts["deleted-text"].label, "Deleted 2 alarms")
        app.buttons["undo-delete"].tap()
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(routine(app, "Weekend").waitForExistence(timeout: 5), app.debugDescription)
    }

    func testSwitchingARoutineOffAndOn() {
        let app = launch(tab: nil)
        let toggle = app.switches["routine-switch-Wake"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        tapRow(toggle.switches.firstMatch, in: app)
        XCTAssertTrue(waitFor(toggle, value: "0"))
        // A tap on the switch never opens the editor.
        XCTAssertFalse(app.buttons["save-routine"].exists)
        tapRow(toggle.switches.firstMatch, in: app)
        XCTAssertTrue(waitFor(toggle, value: "1"))
        XCTAssertFalse(app.buttons["save-routine"].exists)
    }

    func testASwitchMovesAtOnceOnASlowConnection() {
        let app = launch("-demo-slow", tab: nil)
        let toggle = app.switches["routine-switch-Wake"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        XCTAssertTrue(waitFor(toggle, value: "1"))
        tapRow(toggle.switches.firstMatch, in: app)
        // The demo server answers after 8 s. The switch reads off while the
        // change is still sending, so it moved before the answer. A 2 s
        // limit failed twice on 2026-10-28 on the Xcode 27 runner, where
        // one query of an element has taken 14 s.
        // Counted by predicate: the line can go between reading that it
        // exists and reading its label, and that read fails the test.
        let line = app.descendants(matching: .any).matching(identifier: "routine-sync-Wake")
        func shows(_ text: String) -> Bool { line.matching(NSPredicate(format: "label CONTAINS %@", text)).count > 0 }
        XCTAssertTrue(
            poll(8) { toggle.value as? String == "0" && shows("Sending") },
            "the switch waited on the server: \(app.debugDescription)")
        // Saved shows for 2 s, then the line goes. A slow runner can miss it.
        XCTAssertTrue(poll(30) { shows("Saved") || line.count == 0 }, app.debugDescription)
        XCTAssertTrue(poll(5) { line.count == 0 }, app.debugDescription)
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testASwitchTappedOfflineStaysAndSaysItWaits() {
        // The offline demo never reached abera.tech, so it starts with no routines.
        let app = launch("-demo-offline", tab: nil)
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        // A tap while the editor sheet is still closing reached no switch on Xcode 26.5.
        XCTAssertTrue(waitForGone(save))
        let toggle = app.switches["routine-switch-Alarm"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitFor(toggle, value: "1"))
        tapRow(toggle.switches.firstMatch, in: app)
        XCTAssertTrue(waitFor(toggle, value: "0"))
        let line = app.descendants(matching: .any)["routine-sync-Alarm"].firstMatch
        XCTAssertTrue(waitFor(line, labelContaining: "Sends when online"), app.debugDescription)
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testEditingThenDeletingARoutine() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        tapRow(wake, in: app)
        let label = app.textFields["routine-label"]
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        // The label sits below the repeat rows.
        reach(label, in: app)
        XCTAssertTrue(label.waitForExistence(timeout: 5), app.debugDescription)
        label.tap()
        label.press(forDuration: 1)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        label.typeText("Gym")
        app.buttons["save-routine"].tap()
        let gym = routine(app, "Gym")
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)

        tapRow(gym, in: app)
        let delete = app.buttons["delete-routine"]
        // It sits below the Steps section.
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        for _ in 0..<5 {
            guard !delete.isHittable else { break }
            app.swipeUp()
        }
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        delete.tap()
        XCTAssertTrue(waitForGone(routine(app, "Gym")))
    }

    // MARK: Countdowns

    private func countdown(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)["countdown-\(label)"].firstMatch
    }

    func testAPassedCountdownSaysSoAndAFutureOneShowsItsZone() {
        let app = launch(tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        XCTAssertTrue(home.label.contains("41 days 0"), home.label)
        XCTAssertTrue(home.label.contains("Asia/Amman"), home.label)
        let arrived = countdown(app, "Arrived")
        XCTAssertTrue(arrived.label.contains("Passed 3 days"), arrived.label)
        XCTAssertTrue(arrived.label.contains("America/New_York"), arrived.label)
    }

    func testAddingACountdownShowsItTicking() {
        let app = launch(tab: "Countdowns")
        XCTAssertTrue(countdown(app, "Home").waitForExistence(timeout: 10))
        app.buttons["add-countdown"].tap()
        let label = app.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.tap()
        label.typeText("Leave")
        XCTAssertTrue(
            app.descendants(matching: .any)["countdown-zone"].firstMatch.label.contains(
                TimeZone.current.identifier))
        app.buttons["save-countdown"].tap()
        let leave = countdown(app, "Leave")
        XCTAssertTrue(leave.waitForExistence(timeout: 10), app.debugDescription)
        let first = leave.label
        // A day ahead, less however long the runner took to save it.
        XCTAssertTrue(first.contains("0 days 23:") || first.contains("1 day 00:00:"), first)
        XCTAssertTrue(waitForChange(leave, from: first), "the clock did not tick: \(first)")
    }

    func testClocksKeepTickingAfterASheetIsCancelled() {
        let app = launch(tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        app.buttons["add-countdown"].tap()
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(waitForGone(cancel))
        let first = home.label
        XCTAssertTrue(waitForChange(home, from: first), "the clock did not tick: \(first)")
    }

    /// The confirm button of a delete dialog sits at the button that opened
    /// it. Hung on the whole form, iOS 26 floated the countdown's dialog
    /// 421 pt and the event's 470 pt above their buttons, over the date
    /// (pass of 2026-12-18).
    private func assertDialogAtItsButton(
        _ app: XCUIApplication, confirm label: String, trigger: XCUIElement, line: UInt = #line
    ) {
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            .first { $0.frame != trigger.frame && $0.isHittable }
        guard let confirm else { return XCTFail(app.debugDescription, line: line) }
        let gap = abs(confirm.frame.midY - trigger.frame.midY)
        XCTAssertLessThan(gap, 200, "the dialog opened \(Int(gap)) pt from its button", line: line)
    }

    /// The editor's Delete Countdown deletes in one tap and closes the
    /// editor, and Undo brings the countdown back (Neb, 2026-12-21, #131).
    func testTheCountdownEditorDeletesInOneTapWithUndo() {
        let app = launch(tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10), app.debugDescription)
        tapRow(home, in: app)
        let delete = app.buttons["delete-countdown"]
        reach(delete, in: app)
        delete.tap()
        XCTAssertTrue(waitForGone(delete), "the editor stayed open")
        XCTAssertTrue(waitForGone(home), "Home is still listed")
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.staticTexts["deleted-text"].label, "Deleted Home")
        undo.tap()
        XCTAssertTrue(countdown(app, "Home").waitForExistence(timeout: 10), app.debugDescription)
    }

    /// A repeating event asks only which to delete, at its button.
    func testTheEventEditorAsksWhichAtItsButtonForARepeatingEvent() {
        let app = launch()
        let pt = row(app, "pt|1")
        XCTAssertTrue(pt.waitForExistence(timeout: 10))
        tapRow(pt, in: app)
        let delete = app.buttons["delete-event"]
        reach(delete, in: app)
        delete.tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Delete which '")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        assertDialogAtItsButton(app, confirm: "Delete This Event", trigger: delete)
    }

    func testEditingACountdownKeepsItsZone() {
        let app = launch(tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        tapRow(home, in: app)
        let label = app.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["countdown-zone"].firstMatch.label.contains("Asia/Amman"))
        replace(label, with: "Flight", in: app)
        app.buttons["save-countdown"].tap()
        let flight = countdown(app, "Flight")
        XCTAssertTrue(flight.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(flight.label.contains("Asia/Amman"), flight.label)
        XCTAssertFalse(countdown(app, "Home").exists)
    }

    func testACountdownWithItsAlarmOnSaysSoAndEditShowsTheSwitchOn() {
        let app = launch(tab: "Countdowns")
        XCTAssertTrue(countdown(app, "Home").waitForExistence(timeout: 10))
        XCTAssertTrue(countdown(app, "Home").label.contains("Alarm at this time"), countdown(app, "Home").label)
        XCTAssertFalse(countdown(app, "Arrived").label.contains("Alarm at this time"))
        app.buttons["add-countdown"].tap()
        let label = app.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.tap()
        // Return closes the keyboard. With it open, the first tap on the
        // switch below only closed the keyboard on iOS 26.5 (abera-alarms #45, #47).
        label.typeText("Flight\n")
        let alarm = app.switches["countdown-alarm"]
        XCTAssertTrue(alarm.waitForExistence(timeout: 5))
        XCTAssertEqual(alarm.value as? String, "0")
        alarm.switches.firstMatch.tap()
        XCTAssertTrue(poll(5) { alarm.value as? String == "1" })
        app.buttons["save-countdown"].tap()
        let flight = countdown(app, "Flight")
        XCTAssertTrue(flight.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(flight.label.contains("Alarm at this time"), flight.label)

        tapRow(flight, in: app)
        let saved = app.switches["countdown-alarm"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "1")
    }

    func testARepeatingCountdownSaysSoAndAddingOneSendsItsRepeat() {
        let app = launch(tab: "Countdowns")
        let anniversary = countdown(app, "Anniversary")
        XCTAssertTrue(anniversary.waitForExistence(timeout: 10))
        XCTAssertTrue(anniversary.label.contains("Every year"), anniversary.label)
        XCTAssertFalse(countdown(app, "Home").label.contains("Every"), countdown(app, "Home").label)

        app.buttons["add-countdown"].tap()
        let label = app.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.tap()
        label.typeText("Birthday")
        let repeats = app.buttons["countdown-repeat"].firstMatch
        XCTAssertTrue(repeats.waitForExistence(timeout: 5))
        repeats.tap()
        let everyWeek = app.buttons["Every week"].firstMatch
        XCTAssertTrue(everyWeek.waitForExistence(timeout: 5))
        everyWeek.tap()
        let every = app.steppers["countdown-every"].firstMatch
        XCTAssertTrue(every.waitForExistence(timeout: 5))
        // A Stepper holds its minus and plus buttons in that order. iOS 27
        // gives the plus no "Increment" identifier, as iOS 26 did.
        XCTAssertTrue(poll(5) { every.buttons.count == 2 }, every.debugDescription)
        every.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            poll(5) { every.label.contains("2 weeks") || every.value as? String == "2" }, every.debugDescription)
        app.buttons["save-countdown"].tap()
        let birthday = countdown(app, "Birthday")
        XCTAssertTrue(birthday.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(birthday.label.contains("Every 2 weeks"), birthday.label)
    }

    func testTheZonePickerListsTheUnitedStatesFirstEastToWest() {
        let app = launch(tab: "Countdowns")
        XCTAssertTrue(countdown(app, "Home").waitForExistence(timeout: 10))
        app.buttons["add-countdown"].tap()
        let zone = app.descendants(matching: .any)["countdown-zone"].firstMatch
        XCTAssertTrue(zone.waitForExistence(timeout: 5))
        zone.tap()
        let zones = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'zone-'"))
        XCTAssertTrue(zones.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(zones.firstMatch.identifier, "zone-America/New_York")
        let order = ["America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles"]
            .map { app.buttons["zone-\($0)"].firstMatch.frame.minY }
        XCTAssertEqual(order, order.sorted(), "\(order)")
    }

    /// A swipe's Delete takes the countdown in one tap, and Undo brings it
    /// back (Neb, 2026-12-21, #131).
    func testDeletingACountdownIsOneTapWithUndo() {
        let app = launch(tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        home.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(waitForGone(countdown(app, "Home")))
        XCTAssertTrue(countdown(app, "Arrived").exists)
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        undo.tap()
        XCTAssertTrue(countdown(app, "Home").waitForExistence(timeout: 10), app.debugDescription)
    }

    /// With no connection the editor closes on Save, then opens again with
    /// what was typed and why. Build 335 closed it, refused the save, and
    /// the countdown was gone (2026-12-15).
    func testARefusedCountdownOpensAgainWithWhatWasTyped() {
        let app = launch("-demo-offline", tab: "Countdowns")
        app.buttons["add-countdown"].tap()
        let save = app.buttons["save-countdown"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let label = app.textFields["countdown-label"]
        label.tap()
        label.typeText("Dentist")
        save.tap()
        let error = app.descendants(matching: .any)["countdown-sheet-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(error.label.contains("Dentist was not saved. No connection"), error.label)
        XCTAssertTrue(save.exists, "the editor did not open again")
        XCTAssertEqual(app.textFields["countdown-label"].value as? String, "Dentist")
        XCTAssertFalse(countdown(app, "Dentist").exists)
    }

    /// A countdown added or deleted shows on the tap while abera.tech holds it.
    func testCountdownEditsShowAtOnceWhileAberaTechHoldsThem() {
        let app = launch("-demo-held", tab: "Countdowns")
        let home = countdown(app, "Home")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        app.buttons["add-countdown"].tap()
        let label = app.textFields["countdown-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.tap()
        label.typeText("Leave")
        app.buttons["save-countdown"].tap()
        XCTAssertTrue(countdown(app, "Leave").waitForExistence(timeout: 10), "Save waited on abera.tech")

        home.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(poll(10) { !home.exists }, "the delete waited on abera.tech: \(app.debugDescription)")
        XCTAssertTrue(countdown(app, "Leave").exists)
    }

    // MARK: Workout timer

    /// The bar holds the two reset buttons and no title. Between them the
    /// title had 30 pt and read "Ti..." on the phone (2026-11-15).
    func testTheTimerTabShowsNoCutOffTitle() {
        let app = launch(tab: "Timer")
        XCTAssertTrue(app.buttons["workout-reset-everything"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["workout-reset-session"].exists)
        XCTAssertFalse(app.navigationBars.staticTexts["Timer"].exists, app.debugDescription)
    }

    func testTheTimerCountsSetsAndTheSessionResets() {
        let app = launch(tab: "Timer")
        let set = app.descendants(matching: .any)["workout-set"].firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 10))
        XCTAssertEqual(set.label, "Set 1")
        XCTAssertEqual(workoutClock(app).label, "0:00")
        XCTAssertFalse(app.buttons["workout-next-set"].isEnabled)

        app.buttons["workout-start"].tap()
        XCTAssertTrue(waitForChange(workoutClock(app), from: "0:00"), "the clock did not start")
        app.buttons["workout-next-set"].tap()
        XCTAssertTrue(waitFor(set, labelContaining: "Set 2"), set.label)
        let done = app.descendants(matching: .any)["workout-done-1"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.label.contains("0:0"), done.label)

        app.buttons["workout-start"].tap()
        XCTAssertTrue(waitFor(app.buttons["workout-start"], labelContaining: "Resume"))
        app.buttons["workout-stop"].tap()
        XCTAssertTrue(waitFor(app.buttons["workout-start"], labelContaining: "Start"))
        XCTAssertEqual(workoutClock(app).label, "0:00")
        XCTAssertTrue(app.descendants(matching: .any)["workout-done-2"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["workout-stop"].isEnabled)
        XCTAssertFalse(app.buttons["workout-next-set"].isEnabled)
        XCTAssertTrue(waitFor(set, labelContaining: "Set 3"), set.label)
        // One tap, no confirmation (Neb, 2026-11-04).
        app.buttons["workout-reset-session"].tap()
        XCTAssertTrue(waitFor(set, labelContaining: "Set 1"), set.label)
        XCTAssertEqual(workoutClock(app).label, "0:00")
        XCTAssertTrue(waitForGone(done))
        XCTAssertTrue(waitFor(app.buttons["workout-start"], labelContaining: "Start"))
    }

    /// The app builds no audio engine at launch. Built in WorkoutVoice.init,
    /// it opened the audio hardware at launch, and a late answer from the
    /// audio server aborted the app (two crashes on 2026-12-15).
    func testTheAppBuildsNoAudioEngineAtLaunch() {
        let app = launch(tab: "Timer")
        let probe = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'audio-engines-'")
        ).firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(probe.identifier, "audio-engines-0")
    }

    func testResetEverythingSaysTheTimeEveryThirtySecondsAgain() {
        let app = launch(tab: "Timer")
        let interval = app.buttons["workout-interval"].firstMatch
        XCTAssertTrue(interval.waitForExistence(timeout: 10))
        interval.tap()
        let off = app.buttons["Off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        off.tap()
        XCTAssertTrue(waitFor(interval, labelContaining: "Off"), interval.label)
        app.buttons["workout-start"].tap()
        app.buttons["workout-reset-everything"].tap()
        XCTAssertTrue(waitFor(interval, labelContaining: "30 s"), interval.label)
        XCTAssertTrue(waitFor(app.buttons["workout-start"], labelContaining: "Start"))
    }

    func testTheSpokenTimeCanBeSwitchedOff() {
        let app = launch(tab: "Timer")
        let interval = app.buttons["workout-interval"].firstMatch
        XCTAssertTrue(interval.waitForExistence(timeout: 10))
        XCTAssertTrue(interval.label.contains("30 s"), interval.label)
        interval.tap()
        let off = app.buttons["Off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5))
        off.tap()
        XCTAssertTrue(app.staticTexts["The timer is silent."].waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(interval, labelContaining: "Off"), interval.label)
    }

    func testTheRestCountsDownAndPlusMinusAndRestartChangeIt() {
        let app = launch(tab: "Timer")
        let clock = app.descendants(matching: .any)["rest-clock"].firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 10))
        XCTAssertEqual(clock.label, "1:30")
        XCTAssertFalse(app.buttons["rest-end"].isEnabled)

        // While none runs, plus and minus change the rest's length.
        app.buttons["rest-plus"].tap()
        XCTAssertTrue(waitFor(clock, labelContaining: "1:45"), clock.label)
        app.buttons["rest-minus"].tap()
        app.buttons["rest-minus"].tap()
        XCTAssertTrue(waitFor(clock, labelContaining: "1:15"), clock.label)

        app.buttons["rest-restart"].tap()
        XCTAssertTrue(waitForChange(clock, from: "1:15"), "the rest did not count down")
        XCTAssertTrue(waitFor(app.buttons["rest-restart"], labelContaining: "Restart"))
        // Plus adds to the running countdown: over the full length.
        app.buttons["rest-plus"].tap()
        XCTAssertTrue(waitFor(clock, labelContaining: "1:2"), clock.label)

        app.buttons["rest-end"].tap()
        XCTAssertTrue(waitFor(clock, labelContaining: "1:15"), clock.label)
        XCTAssertTrue(waitFor(app.buttons["rest-restart"], labelContaining: "Start rest"))
    }

    // MARK: Ring clocks

    func testAnAlarmThatIsOnCountsDownToItsRing() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        let wakeClock = ringClock(app, "Wake")
        XCTAssertTrue(waitFor(wakeClock, labelContaining: "Rings in "), app.debugDescription)
        let first = wakeClock.label
        XCTAssertTrue(waitForChange(wakeClock, from: first), "the clock did not tick: \(first)")
        XCTAssertTrue(routine(app, "Weekend").exists, app.debugDescription)
        XCTAssertFalse(ringClock(app, "Weekend").exists, ringClock(app, "Weekend").label)
    }

    func testACalendarAlarmCountsDownToItsAlert() {
        let app = launch()
        let standup = row(app, "standup")
        XCTAssertTrue(standup.waitForExistence(timeout: 10))
        // The alert is an hour after launch.
        XCTAssertTrue(waitFor(standup, labelContaining: "Rings in 00:"), standup.label)
        let first = standup.label
        XCTAssertTrue(waitForChange(standup, from: first), "the clock did not tick: \(first)")
        let brief = row(app, "brief")
        XCTAssertTrue(brief.label.contains("Acknowledged in a browser"), brief.label)
        XCTAssertFalse(brief.label.contains("Rings in"), brief.label)
    }

    // MARK: Date calculator

    private func result(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testDaysBetweenTwoDates() {
        let app = launch(tab: "Dates")
        let start = app.textFields["calc-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        replace(start, with: "2026-10-01", in: app)
        replace(app.textFields["calc-end"], with: "2026-11-15\n", in: app)
        let total = result(app, "calc-total")
        XCTAssertTrue(waitFor(total, labelContaining: "45 days", timeout: 15), total.label)
        XCTAssertTrue(result(app, "calc-ymd").label.contains("0 years, 1 month, 14 days"))
        XCTAssertTrue(result(app, "calc-weeks").label.contains("6 weeks, 3 days"))
        XCTAssertTrue(result(app, "calc-weekdays").label.contains("32"))
        XCTAssertTrue(result(app, "calc-hours").label.contains("1,080"), result(app, "calc-hours").label)

        let include = app.switches["calc-include-end"]
        include.switches.firstMatch.tap()
        if !waitFor(include, value: "1") { include.switches.firstMatch.tap() }
        XCTAssertTrue(waitFor(include, value: "1"), "the switch did not turn on")
        XCTAssertTrue(waitFor(total, labelContaining: "46 days", timeout: 15), total.label)
        XCTAssertTrue(result(app, "calc-ymd").label.contains("0 years, 1 month, 15 days"))
        XCTAssertTrue(result(app, "calc-weeks").label.contains("6 weeks, 4 days"))
    }

    func testAnEndBeforeTheStartSaysSo() {
        let app = launch(tab: "Dates")
        let start = app.textFields["calc-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        replace(start, with: "2026-12-25", in: app)
        // Return closes the keyboard, so the result rows are on screen.
        replace(app.textFields["calc-end"], with: "2026-10-01\n", in: app)
        let total = result(app, "calc-total")
        XCTAssertTrue(waitFor(total, labelContaining: "85 days before the start", timeout: 15), total.label)
        XCTAssertTrue(result(app, "calc-ymd").label.contains("0 years, 2 months, 24 days"))
        XCTAssertTrue(result(app, "calc-weekdays").label.contains("61"))
    }

    /// The Add or subtract mode with the date set. The number fields start blank.
    private func addMode(_ app: XCUIApplication, date: String) {
        let mode = app.segmentedControls["calc-mode"].buttons["Add or subtract"]
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        mode.tap()
        let base = app.textFields["calc-base"]
        XCTAssertTrue(base.waitForExistence(timeout: 5))
        replace(base, with: date, in: app)
    }

    private func type(_ text: String, into id: String, in app: XCUIApplication) {
        let field = app.textFields[id]
        field.tap()
        field.typeText(text)
    }

    func testAddingWeeksAndDaysToADate() {
        let app = launch(tab: "Dates")
        addMode(app, date: "2026-10-01")
        type("6", into: "calc-weeks-in", in: app)
        type("3", into: "calc-days", in: app)
        let shifted = result(app, "calc-shifted")
        XCTAssertTrue(waitFor(shifted, labelContaining: "Sun 2026-11-15", timeout: 15), shifted.label)
    }

    func testSubtractingAMonthAndADay() {
        let app = launch(tab: "Dates")
        addMode(app, date: "2026-10-01")
        type("-1", into: "calc-months", in: app)
        type("-1", into: "calc-days", in: app)
        let shifted = result(app, "calc-shifted")
        XCTAssertTrue(waitFor(shifted, labelContaining: "Mon 2026-08-31", timeout: 15), shifted.label)
    }
}
