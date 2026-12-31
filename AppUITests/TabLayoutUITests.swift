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
    /// stops moving: the lowest text ends at the same place after one more
    /// round of swipes. Ten swipes left the Agenda at "Sat 2 Jan",
    /// mid list, and a read 1 s after the last swipe caught its last line
    /// still settling (CI, Xcode 27, 2026-12-26).
    private func scrollToEnd(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let bar = tabBar(app)
        let from = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.frame.midX, dy: bar.minY - 40))
        let to = from.withOffset(CGVector(dx: 0, dy: -200))
        var last: CGFloat?
        for round in 0..<6 {
            for _ in 0..<(round == 0 ? 10 : 3) { from.press(forDuration: 0.05, thenDragTo: to) }
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            // The place only: a countdown's text changes while it stands still.
            let now = lowestText(app)?.frame.maxY
            print("TabLayout scroll round \(round): lowest text ends at \(now ?? -1)")
            if let now, let last, abs(now - last) < 1 { return }
            last = now
        }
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
                ["Agenda", "Alarms", "Timer", "Calendar", "More"].contains(node.label)
                && bar.contains(CGPoint(x: frame.midX, y: frame.midY))
            if !frame.isEmpty && frame.minY < window.maxY && frame.maxY > 0 && !tabLabel {
                texts.append((node.label, frame))
            }
        }
        return texts.max { $0.frame.maxY < $1.frame.maxY }
    }

    func testEveryTabsLastLineShowsAboveTheTabBar() {
        let app = launch("-demo-day", tab: nil)
        for tab in ["Agenda", "Alarms", "Timer", "Calendar", "Countdowns"] {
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

    /// Scrolled partway, the Agenda shows no row under the tab bar. The top
    /// keeps the hard scroll edge, so a row shows faint behind the navigation
    /// bar's buttons. testEveryTitleShows guards the top.
    func testNoDayRowShowsThroughTheBars() {
        // Twelve meetings tomorrow overflow the screen at any hour.
        // Today, late in the day, fit: the drag did not scroll, and the band
        // below measured the large title. XXXL text did not take on the
        // Xcode 27 runner (CI, 2026-12-20).
        let app = launch("-demo-day", "-demo-long-day", tab: "Agenda")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        // The Agenda lists every day in one list, so tomorrow's twelve
        // meetings sit below today's rows (option C, 2026-12-21).
        let window = app.windows.firstMatch.frame
        // The Agenda opens scrolled to the next thing to go off, so a row
        // moving up shows that it scrolled (simulator, 2026-12-22).
        // A row in the middle of the screen, which the drag keeps built.
        // The first row by identifier was off the screen and gone after
        // the drag (simulator, 2026-12-22).
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'day-'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        let middle = rows.allElementsBoundByIndex.first {
            $0.exists && $0.frame.minY > window.height * 0.3 && $0.frame.maxY < window.height * 0.7
        }
        let probe = app.descendants(matching: .any)[middle?.identifier ?? ""].firstMatch
        XCTAssertTrue(probe.exists, "no row sits in the middle of the screen:\n\(app.debugDescription)")
        let before = probe.frame.minY
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -170)))
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let bar = tabBar(app)
        XCTAssertLessThan(probe.frame.minY, before - 50, "the Agenda did not scroll")
        let shot = XCUIScreen.main.screenshot()
        // Below the floating tab bar, clear of the screen's round corners.
        let below = CGRect(x: 30, y: bar.maxY + 4, width: window.width - 60, height: window.maxY - bar.maxY - 12)
        XCTAssertEqual(marks(in: below, of: shot, window: window), 0, "a row shows under the tab bar")
    }

    /// The Agenda and Calendar show their small titles, and Countdowns its
    /// large one. Alarms shows none, since its buttons cut the title to
    /// "Al..." (Neb's iPhone, 2026-11-21). A fill in the top safe area once
    /// hid the titles (669dd43, 2026-12-20), and no test looked.
    func testEveryTitleShows() {
        let app = launch("-demo-day", tab: nil)
        for tab in ["Agenda", "Alarms", "Calendar", "Countdowns"] {
            open(tab, in: app)
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 10), app.debugDescription)
            let title = app.navigationBars.staticTexts[tab].firstMatch
            guard tab != "Alarms" else {
                XCTAssertFalse(title.exists, app.debugDescription)
                continue
            }
            XCTAssertTrue(title.waitForExistence(timeout: 10), app.debugDescription)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            let window = app.windows.firstMatch.frame
            let shot = XCUIScreen.main.screenshot()
            XCTAssertGreaterThan(
                marks(in: title.frame, of: shot, window: window), 20,
                "\(tab): its title at \(title.frame) does not show")
        }
    }

    /// Left near its top, a list is in the same place when he comes back. iOS
    /// opened a folded large title again on the way back and moved every row
    /// down 52 points (iPhone, 2026-12-31). Neb chose small titles that day.
    func testAListLeftNearItsTopStaysThere() {
        let app = launch(
            "-demo-long-day", "-demo-steps", "-demo-alternate", "-demo-weekly", "-demo-exception", tab: nil)
        for (tab, rows) in [("Agenda", "day-"), ("Alarms", "routine-"), ("Calendar", "alarm-")] {
            open(tab, in: app)
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            for _ in 0..<2 { app.swipeDown() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            // At the screen's edge, clear of the rows' buttons.
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6))
            start.press(
                forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -62)), withVelocity: .slow,
                thenHoldForDuration: 0.5)
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            let window = app.windows.firstMatch.frame
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", rows)).allElementsBoundByIndex
                .first { $0.frame.minY > window.height * 0.25 && $0.frame.maxY < window.height * 0.8 }
            let probe = app.descendants(matching: .any)[row?.identifier ?? "none"].firstMatch
            XCTAssertTrue(probe.exists, "\(tab): no row in the middle\n\(app.debugDescription)")
            let left = probe.frame.minY
            open("Timer", in: app)
            open(tab, in: app)
            XCTAssertTrue(probe.waitForExistence(timeout: 5), "\(tab): \(probe) is gone")
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            print("TabLayout \(tab): \(row?.identifier ?? "") left at \(left), back at \(probe.frame.minY)")
            XCTAssertEqual(probe.frame.minY, left, accuracy: 2, "\(tab): the rows moved")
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
    ///
    /// Without -demo-day. Its Get ready rings 20 minutes after launch every
    /// day, so after 19:40 its rows sort below Meeting 12 and the meeting is
    /// no longer the last row. CI run 50862795783 launched at 20:50.
    func testTheLastRowOfALongDayScrollsClearOfTheTabBarAndOpens() {
        let app = launch(
            "-demo-long-day", "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL", tab: "Agenda")
        // Tomorrow's meetings sit below today's rows on the Agenda.
        let last = app.descendants(matching: .any)["day-event-long-11"].firstMatch
        let list = app.collectionViews.firstMatch
        // Slow swipes, so none carries the row past the screen unbuilt. The
        // Agenda goes on past tomorrow: fast swipes to the end of the list
        // jumped over Meeting 12 (simulator, 2026-12-22). tapRow lifts it
        // clear of the tab bar and fails if it cannot.
        for _ in 0..<60 where !last.exists {
            list.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(last.exists, app.debugDescription)
        // A touch on the row's title, as DayUITests gives an event row.
        tapRow(last, in: app, at: CGVector(dx: 0.3, dy: 0.25))
        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(title.value as? String, "Meeting 12")
    }
}
