import XCTest

/// The buttons on the workout's Lock Screen card, tapped through iOS in
/// Notification Center.
@MainActor
final class LockScreenUITests: AlarmsUITestCase {
    /// Taps Next set on the workout's Live Activity in Notification Center,
    /// where iOS draws the same card as on the Lock Screen, with the app in
    /// the background. On 2026-11-03 none of the card's buttons worked on
    /// Neb's iPhone, and no test had ever tapped one: -demo turned the Live
    /// Activity off.
    func testTheLockScreenCardsNextSetButtonReachesTheApp() {
        lockScreenNextSet(closingTheApp: false)
    }

    /// The same with the app closed, as on a locked phone: iOS launches the
    /// app in the background, with no arguments, to run the button.
    func testTheLockScreenCardsNextSetButtonLaunchesAClosedApp() {
        lockScreenNextSet(closingTheApp: true)
    }

    private func lockScreenNextSet(closingTheApp: Bool) {
        // About 35 s on a warm simulator. First in their shard on the
        // xcode-27 runner, the launch alone took 38 s: one passed at
        // 118.7 s and the other ran past the default 2 minutes (CI, 2026-12-02).
        // The waits below add up to 75 s more on a slow run, so 5 minutes.
        executionTimeAllowance = 300
        let app = aberaAlarms()
        app.launchArguments = ["-demo", "-demo-lock-screen", "-reset-lock-screen"]
        start(app, in: self)
        app.launchArguments = ["-demo", "-demo-lock-screen"]
        open("Timer", in: app)
        let set = app.descendants(matching: .any)["workout-set"].firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 10))
        app.buttons["workout-start"].tap()
        XCTAssertTrue(waitForChange(workoutClock(app), from: "0:00"), "the clock did not start")

        XCUIDevice.shared.press(.home)
        if closingTheApp { app.terminate() }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
        let middle = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7))
        top.press(forDuration: 0.1, thenDragTo: middle)
        // With notifications allowed, iOS asks on the card itself: "Allow
        // Live Activities from Alarms?" Until it is answered the card's
        // buttons do nothing. CI's system shard failed both tests on
        // 2026-12-23 with the question on the card, once the base class
        // answered the notification prompt Allow (#143). Before that XCTest
        // refused it, and the card never asked.
        let allowLive = springboard.buttons["Allow"].firstMatch
        if allowLive.waitForExistence(timeout: 5) { allowLive.tap() }
        let next = springboard.buttons["Next set"].firstMatch
        if !next.waitForExistence(timeout: 15) {
            XCTFail("no Next set button in Notification Center:\n\(springboard.debugDescription)")
            return
        }
        next.tap()
        let card = springboard.staticTexts["Set 2"].firstMatch
        // A cold launch on the Xcode 27 runner has taken over a minute. With
        // the app running, iOS ran the intent 18.5 s and 33 s after the tap
        // there (CI, 2026-12-14), past the 15 s this waited then.
        if !card.waitForExistence(timeout: closingTheApp ? 60 : 45) {
            XCTFail("the card did not move to Set 2:\n\(springboard.debugDescription)")
        }

        guard !closingTheApp else { return }
        // iOS may have ended the app in the background, so activate can
        // relaunch it on its first tab.
        app.activate()
        if app.tabBars.buttons["Timer"].waitForExistence(timeout: 10) { app.tabBars.buttons["Timer"].tap() }
        XCTAssertTrue(waitFor(set, labelContaining: "Set 2", timeout: 30), set.label)
        let last = app.descendants(matching: .any)["lock-screen-last"].firstMatch
        guard last.waitForExistence(timeout: 5), last.label.contains("Next set at") else {
            XCTFail("the Timer tab does not show the Lock Screen press:\n\(app.debugDescription)")
            return
        }
    }
}
