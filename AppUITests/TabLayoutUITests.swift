import XCTest

/// Every tab's last line shows above the floating tab bar, and the first
/// header below the navigation bar. On 2026-12-19 Neb's iPhone showed the
/// Day tab's "Today, Sat 19 Dec" faded behind the navigation bar and row
/// text ("from here") under the tab bar. The Timer tab's last paragraph sat
/// under the tab bar at the default text size, where no scroll reached it.
@MainActor
final class TabLayoutUITests: AlarmsUITestCase {
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 300
    }

    /// The texts on screen that the tab bar covers once the tab is
    /// scrolled to its end.
    private func coveredTexts(_ app: XCUIApplication) -> [String] {
        let bar = app.tabBars.firstMatch
        guard bar.exists else { return ["no tab bar"] }
        let top = bar.frame.minY
        let window = app.windows.firstMatch.frame
        return app.staticTexts.allElementsBoundByIndex.compactMap { text in
            let frame = text.frame
            guard !frame.isEmpty, frame.minY < window.maxY, frame.maxY > top + 1, frame.minY < bar.frame.maxY,
                !bar.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) || frame.maxY <= bar.frame.maxY,
                // The tab bar's own labels.
                !bar.staticTexts[text.label].exists
            else { return nil }
            return "\(text.label) at y \(Int(frame.minY))-\(Int(frame.maxY)), bar from \(Int(top))"
        }
    }

    /// Scrolls the tab's list to its end.
    private func scrollToEnd(_ app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        guard list.exists else { return }
        for _ in 0..<8 { list.swipeUp(velocity: .fast) }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
    }

    func testEveryTabsLastLineShowsAboveTheTabBar() {
        let app = launch("-demo-day", tab: nil)
        for tab in ["Day", "Alarms", "Timer", "Calendar", "Countdowns"] {
            open(tab, in: app)
            scrollToEnd(app)
            let covered = coveredTexts(app)
            XCTAssertTrue(covered.isEmpty, "\(tab): the tab bar covers \(covered)")
        }
    }

    /// The Day tab's day heading sits below the navigation bar, scrolled or not.
    func testTheDayHeadingSitsBelowTheNavigationBar() {
        let app = launch("-demo-day", tab: "Day")
        let heading = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Today, ")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.navigationBars.firstMatch
        XCTAssertGreaterThanOrEqual(heading.frame.minY, bar.frame.maxY - 1, "the heading starts under the navigation bar")
    }
}
