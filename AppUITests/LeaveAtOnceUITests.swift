import XCTest

/// Each tap that sets a ring, then Home at once, as when the phone is
/// locked right after the tap. The ring still comes. Delay then Home lost
/// its moved ring in 3 of 3 simulator runs on 2026-12-19, because iOS
/// suspended the app before AlarmKit had the change.
@MainActor
final class LeaveAtOnceUITests: AlarmsUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        try await super.setUp()
        // A failed run leaves its alarm ringing for the tests after it.
        addTeardownBlock { @MainActor in
            let cleaner = XCUIApplication()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
    }

    func testATimerStartedThenHomeAtOnceStillRings() throws {
        let app = launch("-demo-real-timer", tab: "Timer")
        try allowAlarms(app) {
            setSeconds(app, 8)
            app.buttons["countdown-start"].tap()
        }
        // The first start asked for permission. Start again and leave at once.
        let cancel = app.buttons["countdown-cancel"]
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
        XCTAssertTrue(app.buttons["countdown-start"].waitForExistence(timeout: 5), app.debugDescription)
        setSeconds(app, 8)
        app.buttons["countdown-start"].tap()
        XCUIDevice.shared.press(.home)
        stopRing("the timer", timeout: 40)
    }

    func testATestAlarmThenHomeAtOnceStillRings() throws {
        let app = launch("-demo-real-timer", tab: nil)
        let button = app.buttons["test-alarm"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), app.debugDescription)
        try allowAlarms(app) { button.tap() }
        // The first tap asked for permission. Ring again and leave at once.
        let heard = app.buttons["heard-test"]
        if heard.waitForExistence(timeout: 5) { heard.tap() }
        XCTAssertTrue(button.waitForExistence(timeout: 10), app.debugDescription)
        button.tap()
        XCUIDevice.shared.press(.home)
        stopRing("the test alarm", timeout: 40)
    }

    func testAnAlarmSwitchedOnThenHomeAtOnceStillRings() throws {
        // Gym rings 2 to 3 minutes after launch.
        executionTimeAllowance = 360
        let app = launch("-demo-ring-soon", "-demo-real-alarms", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let gym = app.switches["routine-switch-Gym"]
        XCTAssertTrue(gym.waitForExistence(timeout: 15), app.debugDescription)
        tapSwitch(gym)
        if !poll(10, { (gym.value as? String) == "0" }) {
            // On a fresh simulator the alarm prompt can come after the first tap.
            if allow.waitForExistence(timeout: 5) { allow.tap() }
            if (gym.value as? String) != "0" { tapSwitch(gym) }
        }
        XCTAssertTrue(poll(15) { (gym.value as? String) == "0" }, "Gym did not switch off")
        // Let the off reach AlarmKit, then switch on and leave at once.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        tapSwitch(gym)
        XCUIDevice.shared.press(.home)
        stopRing("Gym", timeout: 240)
    }

    private func tapSwitch(_ row: XCUIElement) {
        row.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Runs the first tap, answers the alarm prompt, and skips where the
    /// iOS 27.0 simulator refuses alarms without asking.
    private func allowAlarms(_ app: XCUIApplication, _ tap: () -> Void) throws {
        tap()
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 3)
        if asked { allow.tap() }
        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if !asked && ios >= 27 && app.staticTexts["countdown-error"].waitForExistence(timeout: 2) {
            throw XCTSkip("The iOS \(ios) simulator denied alarms without asking")
        }
    }

    private func stopRing(_ what: String, timeout: TimeInterval) {
        let stop = springboard.buttons["Stop"].firstMatch
        guard stop.waitForExistence(timeout: timeout) else {
            XCTFail("\(what) did not ring after Home at once:\n\(springboard.debugDescription)")
            return
        }
        // The ring came, which is what each test asks. Stop it by its place
        // on the screen: a tap on the element failed when iOS swapped the
        // button underneath between the look and the tap (2026-12-20).
        for _ in 0..<5 {
            guard stop.exists else { break }
            let spot = stop.frame
            springboard.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: spot.midX, dy: spot.midY)).tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
    }

    private func setSeconds(_ app: XCUIApplication, _ seconds: Int) {
        let amount = app.textFields["countdown-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["countdown-unit"].tap()
        let unit = app.buttons["seconds"].firstMatch
        XCTAssertTrue(unit.waitForExistence(timeout: 5), app.debugDescription)
        unit.tap()
        let old = (amount.value as? String) ?? ""
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + String(seconds))
    }
}
