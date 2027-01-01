import XCTest

/// The app under test, with its os_log kept off its console. xcodebuild
/// launches the app with OS_ACTIVITY_DT_MODE=YES, which copies every
/// os_log line to stderr, a pseudo-terminal that xcodebuild reads.
/// XCTest logs each attribute it reads inside the app, 500 to 3,300 lines
/// a second. On a loaded CI runner xcodebuild read slowly, each write
/// waited, and the app's main thread stopped answering: a tap took 16 s
/// and a 10 s wait ran 78 s (CI run 50766887314, 2026-12-21). The app's
/// own log still reaches the unified log, where scripts/test-app.sh reads
/// it. scripts/check-app-launch.sh keeps every test on this function.
@MainActor
func aberaAlarms() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = "NO"
    // UI_TEST_TZ runs the app in another time zone, to try the tests at
    // another hour: TEST_RUNNER_TZ and TEST_RUNNER_UI_TEST_TZ on the
    // xcodebuild command move the test runner and the app together.
    if let zone = ProcessInfo.processInfo.environment["UI_TEST_TZ"] { app.launchEnvironment["TZ"] = zone }
    return app
}

/// True once an app launched by this test runner process had its process ID.
@MainActor private var aLaunchHadItsProcessID = false

/// Waits for midnight before a launch too close to it that sets an alarm
/// minutes ahead (-demo-ring-soon, -demo-step-soon, -demo-interval-soon).
/// From 23:57:40 that ring is tomorrow's, so its steps start closed and a
/// test cannot find them (CI, 23:59 UTC, 2026-12-24 and 2026-12-31). The
/// app sets the ring up to 140 s ahead, and a launch takes under 30 s.
@MainActor
private func waitOutMidnight(_ app: XCUIApplication, in test: XCTestCase) {
    guard app.launchArguments.contains(where: { $0.hasSuffix("-soon") }),
        let today = Calendar.current.dateInterval(of: .day, for: TestClock.now)
    else { return }
    let left = today.end.timeIntervalSince(TestClock.now)
    guard left < 170 else { return }
    test.executionTimeAllowance = max(test.executionTimeAllowance, 300)
    Thread.sleep(forTimeInterval: left + 1)
}

/// Launches the app for `test`. The first launch of each test runner process may
/// wait up to 3 minutes for its process ID, and relaunches while it
/// waits. Every later launch is a plain `launch()`.
///
/// Each xcodebuild run installs the app again at its first launch. On
/// the Xcode 27 simulator the app then ran and drew its screen, but
/// testmanagerd reported no app state for 144 s, so XCUITest failed
/// with "does not have a process ID" after 60 s. The retry hit the same
/// wait. The first test of the run failed that way on 2026-11-30,
/// 2026-12-04, and 2026-12-16, each time right after the warm-up run,
/// which absorbs this wait for its own run only. Every later launch in
/// the same run had its process ID in under 1 s.
@MainActor
func start(_ app: XCUIApplication, in test: XCTestCase) {
    waitOutMidnight(app, in: test)
    guard !aLaunchHadItsProcessID else {
        app.launch()
        return
    }
    // Three launches of 95 s each at most, inside the 5 minutes that
    // xcodebuild allows a test.
    test.executionTimeAllowance = max(test.executionTimeAllowance, 300)
    let stops = test.continueAfterFailure
    test.continueAfterFailure = true
    let options = XCTExpectedFailure.Options()
    options.isStrict = false
    let deadline = Date().addingTimeInterval(180)
    var running = false
    repeat {
        XCTExpectFailure("The first launch of a run can wait for its process ID", options: options) {
            app.launch()
            running = app.wait(for: .runningForeground, timeout: 20)
        }
    } while !running && Date() < deadline
    test.continueAfterFailure = stops
    XCTAssertTrue(running, "The app had no process ID 3 minutes after its first launch")
    aLaunchHadItsProcessID = running
}

/// What the UI test classes share: the launch in `-demo` mode, and the
/// helpers that find an element, scroll to it, and wait for it. It holds no
/// test, because XCTest runs a test of this class once in every subclass.
/// scripts/ui-shards.sh fails when one is added here.
@MainActor
class AlarmsUITestCase: XCTestCase {
    /// Answers a system prompt with Allow when it blocks a tap. Without a
    /// monitor XCTest taps the prompt's cancel button, Don't Allow, and
    /// alarms stay refused for every later test of the install. On main's
    /// Xcode 26.5 steps shard (CI run 51248424505, 2026-12-23) the alarm
    /// prompt came up during launch()'s tap on the Alarms tab and XCTest
    /// refused it. Four ring tests then skipped and both LeaveAtOnce tests
    /// waited for a ring that was never set. No test wants a refusal.
    /// `setUpWithError` runs even where a subclass overrides `setUp`.
    override func setUpWithError() throws {
        try super.setUpWithError()
        // XCTest calls the handler on the main thread.
        addUIInterruptionMonitor(withDescription: "a system prompt, answered Allow") { alert in
            MainActor.assumeIsolated {
                let allow = alert.buttons["Allow"]
                guard allow.exists else { return false }
                allow.tap()
                return true
            }
        }
    }

    /// Starts the app in -demo mode. A paired start opens the Calendar tab
    /// unless `tab` names another one, or nil for Alarms. The app itself
    /// opens on Day since 2026-12-15.
    func launch(_ arguments: String..., tab: String? = "Calendar") -> XCUIApplication {
        continueAfterFailure = false
        let app = aberaAlarms()
        // Each test starts from the default open and closed steps.
        app.launchArguments = ["-demo", "-reset-steps-open"] + arguments
        start(app, in: self)
        if !arguments.contains("-demo-unpaired") { open(tab ?? "Alarms", in: app) }
        return app
    }

    /// Closes an open ⋯ menu with a tap on the navigation bar, at a point
    /// clear of the menu and of the bar's own buttons. A tap in the list
    /// went through to the rows behind the menu, and a fixed tap at 12% of
    /// the window landed on Rename once a step's menu grew Move to and Copy
    /// to (CI, iOS 27, 2026-12-25). A tap at the bar's middle landed on Undo
    /// Skip when the row sat near the top and the menu covered the bar
    /// (simulator, 23:28, 2026-12-25).
    func closeMenu(in app: XCUIApplication) {
        let bar = app.navigationBars.firstMatch
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'menu-'"))
            .allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty }
        let menu = items.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let controls = bar.buttons.allElementsBoundByIndex.filter(\.exists).map(\.frame)
        let frame = bar.frame
        let y = frame.minY + min(frame.height, 54) / 2
        let clear = [0.5, 0.3, 0.7, 0.15, 0.85].map { frame.minX + frame.width * $0 }.first { x in
            let point = CGPoint(x: x, y: y)
            return !menu.insetBy(dx: -12, dy: -12).contains(point)
                && !controls.contains { $0.insetBy(dx: -8, dy: -8).contains(point) }
        }
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: clear ?? frame.minX + 24, dy: y)).tap()
    }

    func open(_ tab: String, in app: XCUIApplication) {
        // The date calculator opens from the Countdowns tab since 2026-12-16.
        if tab == "Dates" {
            open("Countdowns", in: app)
            let calculator = app.buttons["date-calculator"]
            XCTAssertTrue(calculator.waitForExistence(timeout: 10), app.debugDescription)
            calculator.tap()
            return
        }
        let button = app.tabBars.buttons[tab]
        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(poll(15) { button.exists || more.exists })
        if button.exists {
            button.tap()
            return
        }
        // Six tabs since the Day tab: iOS lists the last two under More.
        more.tap()
        let row = app.cells.staticTexts[tab].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        tapRow(row, in: app)
    }

    /// Opens a unit menu and picks an option, never the other unit menu's own button.
    func choose(_ option: String, from menu: String, in app: XCUIApplication) {
        app.buttons[menu].firstMatch.tap()
        let item = app.buttons.matching(
            NSPredicate(format: "label == %@ AND NOT (identifier ENDSWITH '-unit')", option)
        ).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
        item.tap()
    }

    func poll(_ timeout: TimeInterval, _ holds: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !holds() {
            if Date() >= deadline { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return true
    }

    /// Waits until the element has stopped moving.
    func settle(_ element: XCUIElement) {
        var last = CGRect.null
        _ = poll(3) {
            let now = element.frame
            defer { last = now }
            return now == last
        }
    }

    func waitForGone(_ element: XCUIElement) -> Bool {
        poll(5) { !element.exists }
    }

    func waitFor(_ element: XCUIElement, labelContaining text: String, timeout: TimeInterval = 5) -> Bool {
        poll(timeout) { element.exists && element.label.contains(text) }
    }

    func routine(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)["routine-\(label)"].firstMatch
    }

    /// The line under an alarm that says when it rings next, or that it rang.
    func ringClock(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)["routine-clock-\(label)"].firstMatch
    }

    /// Opens an alarm's editor from its row's ⋯ menu. A tap on the line
    /// opens it too (option B, 2026-12-23).
    func edit(_ label: String, in app: XCUIApplication) {
        let more = app.buttons["routine-\(label)-more"]
        reach(more, in: app)
        tapRow(more, in: app)
        let edit = app.buttons["menu-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
        edit.tap()
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// Opens a ring's steps on the Agenda, by the chevron on its row, when they are closed.
    func openRing(_ ringID: String, in app: XCUIApplication) {
        let chevron = app.buttons["\(ringID)-steps"]
        if chevron.exists, chevron.value as? String == "Closed" { chevron.tap() }
    }

    /// Taps a list row, or a control on one, once it sits clear of the tab
    /// bar. The tab view's hard scroll edge takes touches on what lies under
    /// it, while XCUITest still reads a row there as hittable. Commute
    /// (y 722 to 857) and Shower (y 767, bar at 791) were tapped there on
    /// CI on 2026-12-20 and 2026-12-21, and nothing opened. Short drags lift
    /// the row without jumping past it. A row that cannot clear the bar
    /// fails here, since a person could not reach it either. A bar under a
    /// sheet is not hittable, and its rows are left alone.
    /// scripts/check-row-taps.sh fails a test that taps a row another way.
    func tapRow(_ row: XCUIElement, in app: XCUIApplication, at offset: CGVector? = nil) {
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.tabBars.firstMatch
        if bar.exists && bar.isHittable && !bar.frame.isEmpty {
            let edge = bar.frame.minY - 8
            let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            for _ in 0..<6 where row.frame.maxY > edge {
                middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -180)))
            }
            XCTAssertLessThanOrEqual(
                row.frame.maxY, edge, "\(row) stays under the tab bar:\n\(app.debugDescription)")
        }
        if let offset {
            row.coordinate(withNormalizedOffset: offset).tap()
        } else {
            row.tap()
        }
    }

    /// One short drag of the alarm editor, about a quarter of the screen,
    /// so no row is jumped over. It starts above the keyboard and in the
    /// form's left margin, clear of the time wheel. A full swipe moved the
    /// form past the start date at large text (CI, 2026-11-25). A drag down
    /// the right edge took hold of the scroll bar while it still showed, and
    /// sent the form back to its top (CI, Xcode 27, 2026-12-31).
    func nudge(_ app: XCUIApplication, up: Bool) {
        let form = app.collectionViews.firstMatch
        let low = form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.50))
        let high = form.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.25))
        if up {
            low.press(forDuration: 0.05, thenDragTo: high)
        } else {
            high.press(forDuration: 0.05, thenDragTo: low)
        }
    }

    /// The editor scrolled down until its form has built `element`. A form
    /// builds only the rows on screen, and the repeat rows pushed the steps
    /// below it. An element already built costs one query: a `for where`
    /// loop asked 24 times, 3 to 6 s for each control (CI, 2026-11-25).
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists { return }
            nudge(app, up: true)
        }
    }

    /// The editor scrolled until `element` can be tapped: down the form
    /// first, then back up it. `above` looks up the form first, for a
    /// control known to be over the rows on screen.
    func reach(_ element: XCUIElement, in app: XCUIApplication, above: Bool = false) {
        // Ten down: the alarm editor gained Change on each step and the Changes
        // section on 2026-12-17, and six quarter screens no longer reach its end.
        // Clear of the bottom edge, where a tap on the last row of the
        // editor landed on nothing (simulator, 2026-12-17).
        let bottom = app.windows.firstMatch.frame.maxY - 80
        // Clear of the sheet's own bar too. A control scrolled under it still
        // reads as hittable, and its tap goes to the bar: Move Down after Move
        // Up sat at y 73 and did nothing (CI, Xcode 27, 2026-12-21). The bar
        // of the screen behind a sheet is not hittable and does not count.
        let bars = app.navigationBars.allElementsBoundByIndex.filter(\.isHittable)
        let top = bars.map(\.frame.maxY).max() ?? 0
        // A control in the bar itself, as Save is, is reached where it is.
        // Counted as under the bar, the drags pulled the event editor down
        // (simulator, 2026-12-21).
        let id = element.exists ? element.identifier : ""
        let inBar = !id.isEmpty && bars.contains { $0.descendants(matching: .any)[id].exists }
        func under() -> Bool { !inBar && element.exists && element.frame.minY < top }
        // Place first: isHittable can fail the test for a button off the
        // screen (simulator, 2026-12-31).
        func reached() -> Bool {
            element.exists && !under() && element.frame.maxY < bottom && element.isHittable
        }
        for _ in 0..<10 {
            if reached() { return }
            let before = element.exists ? element.frame : .null
            nudge(app, up: !above && !under())
            // The form's last row stays where it is at the end of the form,
            // and may sit inside that margin: Delete Event under the event's
            // Reminders (simulator, 2026-12-19). Dragging on would turn and
            // pull the sheet down.
            if element.exists && !under() && element.frame == before
                && element.frame.midY < app.windows.firstMatch.frame.maxY && element.isHittable
            {
                return
            }
        }
        for _ in 0..<(above ? 6 : 10) {
            if reached() { return }
            nudge(app, up: above && !under())
        }
    }

    /// True once the element's label is no longer `old`.
    func waitForChange(_ element: XCUIElement, from old: String, timeout: TimeInterval = 5) -> Bool {
        poll(timeout) { element.exists && element.label != old }
    }

    func workoutClock(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["workout-clock"].firstMatch
    }

    /// Clears a text field and types into it.
    func replace(_ field: XCUIElement, with text: String, in app: XCUIApplication) {
        // A text that ends in Return leaves the field, so it is typed once
        // and not read back.
        let checked = !text.hasSuffix("\n")
        for attempt in 0..<3 {
            field.tap()
            if attempt == 0 {
                field.press(forDuration: 1)
                if app.menuItems["Select All"].waitForExistence(timeout: 2) {
                    app.menuItems["Select All"].tap()
                    field.typeText(text)
                } else {
                    erase(field, thenType: text)
                }
            } else {
                // The caret goes to the end first. At Accessibility L the
                // tap left it before the 1, the deletes removed nothing,
                // and 2 became 21 (CI, 2026-11-27).
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
                erase(field, thenType: text)
            }
            if !checked || poll(2, { field.value as? String == text }) { return }
        }
    }

    func erase(_ field: XCUIElement, thenType text: String) {
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + text)
    }

    func waitFor(_ element: XCUIElement, value: String) -> Bool {
        poll(5) { element.exists && element.value as? String == value }
    }
}
