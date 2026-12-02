import XCTest

/// The first launch on a fresh simulator. scripts/test-app.sh runs this
/// class alone before the tests and leaves it out of every shard.
@MainActor
final class WarmUpUITests: XCTestCase {
    /// Runs first, by name, and only launches. On a fresh simulator the
    /// first launch under XCUITest took 68 s to idle and the next query
    /// failed with kAXErrorServerNotFound. Booting the simulator and
    /// launching the app with simctl beforehand did not help. On
    /// 2026-11-02 testACalendarAlarmCountsDownToItsAlert, then first, failed
    /// that way in four runs, and all 40 tests passed on retry.
    /// scripts/test-app.sh runs this alone first and ignores its result,
    /// then runs every other test without it.
    func test0WarmUp() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        XCTExpectFailure("A first launch on a fresh simulator can time out", options: options) {
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 30)
        }
    }
}
