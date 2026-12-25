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
        XCTAssertTrue(waitFor(clock, labelContaining: "Heard at "), clock.label)
        XCTAssertTrue(clock.label.contains("step to go") || clock.label.contains("steps to go"), clock.label)
        // A fact, not a decision: no Skip, no Done, and Done and Skip are still offered.
        XCTAssertFalse(app.descendants(matching: .any)["ring-mark-Gym"].exists, app.debugDescription)
        keep(app, "after: Alarms")

        open("Agenda", in: app)
        let heard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND identifier ENDSWITH '-heard'"))
            .firstMatch
        XCTAssertTrue(heard.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(heard.label.hasPrefix("Heard at "), heard.label)
        keep(app, "after: Agenda")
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
