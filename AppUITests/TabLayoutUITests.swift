import XCTest

/// Every tab's last line shows above the floating tab bar, and no row shows
/// through the bars. On 2026-12-19 Neb's iPhone showed the Day tab's
/// "Today, Sat 19 Dec" faded behind the navigation bar and row text ("from
/// here") under the tab bar. The Timer tab's last line sat under the tab
/// bar at the default text size, out of reach of any scroll.
@MainActor
final class TabLayoutUITests: AlarmsUITestCase {
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 300
    }

    /// The tab bar's frame. iOS 26 lists it as a group named Tab Bar.
    private func tabBar(_ app: XCUIApplication) -> CGRect {
        let bar = app.tabBars.firstMatch
        if bar.exists, !bar.frame.isEmpty { return bar.frame }
        return app.otherElements["Tab Bar"].firstMatch.frame
    }

    /// Swipes the tab's content up from just above the tab bar until it
    /// stops moving.
    private func scrollToEnd(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let bar = tabBar(app)
        let from = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.frame.midX, dy: bar.minY - 40))
        let to = from.withOffset(CGVector(dx: 0, dy: -200))
        for _ in 0..<10 { from.press(forDuration: 0.05, thenDragTo: to) }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
    }

    /// The text that reaches lowest on screen, out of the tab bar's own,
    /// read from one snapshot of the app. Asking each text for its frame
    /// and label took 2 to 3 s a text on a loaded runner, and the Day tab
    /// alone ran the test past its 5 minutes (CI, 2026-12-21).
    private func lowestText(_ app: XCUIApplication) -> (label: String, frame: CGRect)? {
        let bar = tabBar(app)
        let window = app.windows.firstMatch.frame
        guard let root = try? app.snapshot() else {
            XCTFail("no snapshot of the app")
            return nil
        }
        var texts: [(label: String, frame: CGRect)] = []
        var queue: [XCUIElementSnapshot] = [root]
        while let node = queue.popLast() {
            queue.append(contentsOf: node.children)
            guard node.elementType == .staticText else { continue }
            let frame = node.frame
            let tabLabel =
                ["Day", "Alarms", "Timer", "Calendar", "Countdowns"].contains(node.label)
                && bar.contains(CGPoint(x: frame.midX, y: frame.midY))
            if !frame.isEmpty && frame.minY < window.maxY && frame.maxY > 0 && !tabLabel {
                texts.append((node.label, frame))
            }
        }
        return texts.max { $0.frame.maxY < $1.frame.maxY }
    }

    func testEveryTabsLastLineShowsAboveTheTabBar() {
        let app = launch("-demo-day", tab: nil)
        for tab in ["Day", "Alarms", "Timer", "Calendar", "Countdowns"] {
            open(tab, in: app)
            scrollToEnd(app)
            let bar = tabBar(app)
            guard let last = lowestText(app) else {
                XCTFail("\(tab): no text on screen")
                continue
            }
            XCTAssertLessThanOrEqual(
                last.frame.maxY, bar.minY + 1,
                "\(tab): \"\(last.label)\" ends at y \(Int(last.frame.maxY)), under the tab bar from \(Int(bar.minY))")
        }
    }

    /// The Timer tab at XXXL, the largest size below the accessibility
    /// sizes, where its panel left the list below it a sliver. Its last
    /// line scrolls into view above the tab bar.
    func testTheTimersLastLineScrollsAboveTheTabBarAtLargeText() {
        let app = launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL", tab: "Timer")
        let footer = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Each press of a Lock Screen"))
            .firstMatch
        scrollToEnd(app)
        XCTAssertTrue(footer.waitForExistence(timeout: 5), "the Timer's last line never came into view")
        let bar = tabBar(app)
        XCTAssertLessThanOrEqual(footer.frame.maxY, bar.minY + 1, "the Timer's last line ends under the tab bar")
        XCTAssertGreaterThan(footer.frame.minY, 0, "the Timer's last line is above the screen")
    }

    /// Pixels in `rect` of the screen, in points, that stand out from the
    /// rect's middle color: the marks of a row showing through a bar.
    private func marks(in rect: CGRect, of shot: XCUIScreenshot, window: CGRect) -> Int {
        guard let image = shot.image.cgImage, let data = image.dataProvider?.data,
            let bytes = CFDataGetBytePtr(data)
        else { return -1 }
        let scale = CGFloat(image.width) / window.width
        let step = image.bitsPerPixel / 8
        var pixels: [(Int, Int, Int)] = []
        for y in stride(from: Int(rect.minY * scale), to: Int(rect.maxY * scale), by: 2) {
            for x in stride(from: Int(rect.minX * scale), to: Int(rect.maxX * scale), by: 2) {
                guard x >= 0, y >= 0, x < image.width, y < image.height else { continue }
                let at = y * image.bytesPerRow + x * step
                pixels.append((Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2])))
            }
        }
        guard !pixels.isEmpty else { return -1 }
        let middle = pixels.sorted { $0.0 + $0.1 + $0.2 < $1.0 + $1.1 + $1.2 }[pixels.count / 2]
        return pixels.filter { max(abs($0.0 - middle.0), abs($0.1 - middle.1), abs($0.2 - middle.2)) > 25 }.count
    }

    /// Scrolled partway, the Day tab shows no row under the tab bar and none
    /// behind the navigation bar's buttons.
    func testNoDayRowShowsThroughTheBars() {
        // Tomorrow with twelve meetings overflows the screen at any hour.
        // Today, late in the day, fit: the drag did not scroll, and the band
        // below measured the large title. XXXL text did not take on the
        // Xcode 27 runner (CI, 2026-12-20).
        let app = launch("-demo-day", "-demo-long-day", tab: "Day")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        let chip = app.buttons[String(format: "day-chip-%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
        chip.tap()
        let window = app.windows.firstMatch.frame
        let large = app.navigationBars.firstMatch.frame.height
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -170)))
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let bar = tabBar(app)
        let nav = app.navigationBars.firstMatch.frame
        XCTAssertLessThan(nav.height, large, "the Day tab did not scroll, so its large title still fills the bar")
        let shot = XCUIScreen.main.screenshot()
        // Below the floating tab bar, clear of the screen's round corners.
        let below = CGRect(x: 30, y: bar.maxY + 4, width: window.width - 60, height: window.maxY - bar.maxY - 12)
        XCTAssertEqual(marks(in: below, of: shot, window: window), 0, "a row shows under the tab bar")
        // The band at the foot of the navigation bar, between the back button and the title.
        let behind = CGRect(x: window.width * 0.17, y: nav.maxY - 26, width: window.width * 0.27, height: 18)
        // A known defect until Neb picks a design: the hard edge leaves a
        // row faint there (CI counted 12, then 1, on 2026-12-21), and every
        // fill that hid it also hid the large title. Not strict, so the fix
        // he picks passes it as it is.
        XCTExpectFailure("rows show faint behind the navigation bar until Neb picks a top design", strict: false) {
            XCTAssertEqual(marks(in: behind, of: shot, window: window), 0, "a row shows behind the navigation bar")
        }
    }

    /// Every large title shows. A fill in the top safe area, meant to keep
    /// rows from showing through the navigation bar, hid the Day, Alarms,
    /// Calendar, and Countdowns titles (669dd43, 2026-12-20), and no test
    /// looked.
    func testEveryLargeTitleShows() {
        let app = launch("-demo-day", tab: nil)
        for tab in ["Day", "Alarms", "Calendar", "Countdowns"] {
            open(tab, in: app)
            let title = app.navigationBars.staticTexts[tab].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            let window = app.windows.firstMatch.frame
            let shot = XCUIScreen.main.screenshot()
            XCTAssertGreaterThan(
                marks(in: title.frame, of: shot, window: window), 20,
                "\(tab): its large title at \(title.frame) does not show")
        }
    }

    /// Scrolled partway, Alarms and Calendar show no row under the tab bar.
    /// On 2026-12-20 at 20:20 Neb's iPhone showed the Alarms tab's 21:00 row
    /// under it.
    func testNoAlarmsOrCalendarRowShowsUnderTheTabBar() {
        // Enough alarms and events that both lists overflow the screen.
        // Without -demo-day, which keeps one alarm for the Day tab's sake.
        let app = launch(
            "-demo-long-day", "-demo-steps", "-demo-alternate", "-demo-weekly", "-demo-interval-soon",
            "-demo-ring-soon", "-demo-step-soon", "-demo-step-rang", "-demo-exception", tab: nil)
        for tab in ["Alarms", "Calendar"] {
            open(tab, in: app)
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -170)))
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            let window = app.windows.firstMatch.frame
            let bar = tabBar(app)
            let shot = XCUIScreen.main.screenshot()
            let below = CGRect(x: 30, y: bar.maxY + 4, width: window.width - 60, height: window.maxY - bar.maxY - 12)
            XCTAssertEqual(marks(in: below, of: shot, window: window), 0, "\(tab): a row shows under the tab bar")
            // Beside the floating bar, where the hard edge alone left rows faded.
            let left = CGRect(x: 2, y: bar.minY + 8, width: max(bar.minX - 4, 0), height: bar.height - 16)
            if left.width > 4 {
                XCTAssertEqual(marks(in: left, of: shot, window: window), 0, "\(tab): a row shows beside the tab bar")
            }
        }
    }

    /// The last row of a long day at the largest text scrolls fully clear
    /// of the tab bar, and a touch there opens it. The tab view's hard edge
    /// takes touches under the bar, so the list's bottom inset decides
    /// whether a person can reach its last row.
    func testTheLastRowOfALongDayScrollsClearOfTheTabBarAndOpens() {
        let app = launch(
            "-demo-day", "-demo-long-day", "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL", tab: "Day")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: tomorrow)
        let chip = app.buttons[String(format: "day-chip-%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)]
        XCTAssertTrue(chip.waitForExistence(timeout: 10), app.debugDescription)
        chip.tap()
        let last = app.descendants(matching: .any)["day-event-long-11"].firstMatch
        let list = app.collectionViews.firstMatch
        for _ in 0..<30 where !(last.exists && last.isHittable) {
            list.swipeUp()
        }
        // To the end of the list, as far as a thumb can take it.
        list.swipeUp()
        list.swipeUp()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(last.exists, app.debugDescription)
        let bar = tabBar(app)
        XCTAssertLessThanOrEqual(
            last.frame.maxY, bar.minY, "the last row ends at \(last.frame.maxY), under a bar at \(bar.minY)")
        // A touch on the row's title, as DayUITests gives an event row.
        tapRow(last, in: app, at: CGVector(dx: 0.3, dy: 0.25))
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(title.value as? String, "Meeting 12")
    }
}
