import XCTest

/// A ring stopped from SpringBoard says "Heard at" on its line, on Alarms
/// and on the Agenda, and leaves no Skip. Neb chose this on 2026-12-22 ("I
/// accept your recommendation for A"), after a swipe on the lock screen left
/// a Skip on Monday's ring he never made. Only the app's Skip taps make a
/// Skip.
final class HeardAtUITests: AlarmsUITestCase {
    func testARingStoppedFromSpringBoardSaysHeardAtAndLeavesNoSkip() throws {
        executionTimeAllowance = 300
        addTeardownBlock { @MainActor in
            let cleaner = aberaAlarms()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Gym and its step Stretch ring at the minute at least 80 s after
        // launch, so by 200 s after it. iOS rings by the device's clock, so
        // the wait is timed on it too, by uptime, never by the app's clock.
        let launched = ProcessInfo.processInfo.systemUptime
        let app = launch("-demo-ring-soon", "-demo-real-alarms", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        XCTAssertTrue(app.buttons["ring-done-Gym"].waitForExistence(timeout: 10), app.debugDescription)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }
        keep(app, "before: Gym still to ring")

        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        XCTAssertTrue(
            stop.waitForExistence(timeout: max(200 - (ProcessInfo.processInfo.systemUptime - launched), 1)),
            "Gym did not ring:\n\(springboard.debugDescription)")
        // Gym and Stretch ring together: stop each.
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        }

        app.activate()
        let clock = ringClock(app, "Gym")
        // A fact, not a decision: SpringBoard's Stop leaves no Skip or Done.
        XCTAssertTrue(clock.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["ring-mark-Gym"].exists, app.debugDescription)

        // The iOS 26.5 simulator never runs AlarmKit's Stop intent: mobiletimerd
        // performs AcknowledgeRoutineIntent and the app logs "Could not find an
        // intent with identifier AcknowledgeRoutineIntent", with or without the
        // debug dylib, in Release, and with the intent in the widget too
        // (2026-12-25). Neb's iPhone runs it: abera.tech holds his phone stops
        // of 23 to 25 Dec. So the check is an expected failure there, strict
        // on iOS 26 and not on iOS 27, and the log says which way it went.
        // testAStopAbera_techHoldsReadsHeardAtOnBothTabs proves the line.
        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let options = XCTExpectedFailure.Options()
        options.isStrict = ios < 27
        var heardAlarms = false
        var heardAgenda = false
        XCTExpectFailure("The simulator does not run AlarmKit's Stop intent", options: options) {
            heardAlarms = waitFor(clock, labelContaining: "Heard at ")
            XCTAssertTrue(heardAlarms, clock.label)
            keep(app, "after: Alarms")
            open("Agenda", in: app)
            let heard = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND identifier ENDSWITH '-heard'"))
                .firstMatch
            heardAgenda = heard.waitForExistence(timeout: 15) && heard.label.hasPrefix("Heard at ")
            XCTAssertTrue(heardAgenda, app.debugDescription)
            keep(app, "after: Agenda")
        }
        print("HeardAtUITests: SpringBoard Stop recorded on iOS \(ios): Alarms \(heardAlarms), Agenda \(heardAgenda)")
    }

    /// abera.tech holds a stop of Floss's ring from the phone, a minute after
    /// it rang, as a Stop on the Lock Screen leaves it. The ring line says
    /// "Heard at" with that time, on Alarms and on the Agenda, and no Skip or
    /// Done is recorded (Neb's pick A, 2026-12-22).
    func testAStopAbera_techHoldsReadsHeardAtOnBothTabs() throws {
        // The demo dates Floss and its stop from the clock at launch, which
        // TestClock reads the same way while the fixed clock is off.
        let launched = TestClock.now
        // Floss rang 3 minutes before launch. In the first minutes after
        // midnight that ring was yesterday, and the test has nothing to show,
        // as the Gym tests skip when Gym's ring would leave today.
        try XCTSkipIf(
            !Calendar.current.isDate(launched.addingTimeInterval(-240), inSameDayAs: launched),
            "Floss's ring was yesterday")
        let app = launch("-demo-step-rang", "-demo-heard", tab: nil)
        // The app reads its clock between these two times. The minute turned
        // there once, and the line was a minute later than the test's (CI,
        // 2026-12-31).
        let heardAt = [launched, TestClock.now].map { time in
            let ring = Calendar.current.dateInterval(of: .minute, for: time.addingTimeInterval(-180))?.start ?? time
            let parts = Calendar.current.dateComponents([.hour, .minute], from: ring.addingTimeInterval(60))
            return String(format: "Heard at %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }

        let clock = ringClock(app, "Floss")
        XCTAssertTrue(clock.waitForExistence(timeout: 15), app.debugDescription)
        reach(clock, in: app)
        XCTAssertTrue(poll(5) { heardAt.contains { clock.label.contains($0) } }, clock.label)
        XCTAssertTrue(clock.label.contains("steps to go"), clock.label)
        XCTAssertFalse(app.descendants(matching: .any)["ring-mark-Floss"].exists, app.debugDescription)
        keep(app, "Alarms: Floss heard")

        open("Agenda", in: app)
        let heard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Floss-' AND identifier ENDSWITH '-heard'"))
            .firstMatch
        XCTAssertTrue(heard.waitForExistence(timeout: 15), app.debugDescription)
        reach(heard, in: app)
        XCTAssertTrue(heardAt.contains(heard.label), heard.label)
        XCTAssertFalse(
            app.descendants(matching: .any)
                .matching(
                    NSPredicate(format: "identifier BEGINSWITH 'day-ring-Floss-' AND identifier ENDSWITH '-mark'")
                )
                .firstMatch.exists,
            app.debugDescription)
        keep(app, "Agenda: Floss heard")
    }

    /// Nobody stops Floss's ring, and its stop window ends with the Agenda
    /// open. The line says so by itself, within the minute.
    func testARingNobodyStopsSaysSoWithTheAgendaOpen() throws {
        executionTimeAllowance = 300
        let launched = TestClock.now
        try XCTSkipIf(
            !Calendar.current.isDate(launched.addingTimeInterval(-240), inSameDayAs: launched)
                || !Calendar.current.isDate(launched.addingTimeInterval(240), inSameDayAs: launched),
            "Floss's ring would not be today's")
        let app = launch("-demo-step-rang", "-demo-short-window", tab: "Agenda")
        let heard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Floss-' AND identifier ENDSWITH '-heard'"))
            .firstMatch
        let chevron = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Floss-' AND identifier ENDSWITH '-steps'"))
            .firstMatch
        reach(chevron, in: app)
        XCTAssertFalse(heard.exists, app.debugDescription)
        // It rang 3 to 4 minutes before launch.
        XCTAssertTrue(heard.waitForExistence(timeout: 150), app.debugDescription)
        XCTAssertTrue(heard.label.hasPrefix("Rang unheard at "), heard.label)
        keep(app, "Agenda: Floss unheard")
    }

    /// True when the simulator refused the alarms the app set without
    /// asking: the Alarms tab shows "could not be set". Waiting out a ring
    /// that cannot come proves nothing.
    private func alarmsRefusedUnasked(_ app: XCUIApplication, asked: Bool) -> Bool {
        !asked && app.descendants(matching: .any)["check-refused"].waitForExistence(timeout: 10)
    }

    /// A screenshot kept in the result bundle, for the pull request's
    /// before and after.
    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
