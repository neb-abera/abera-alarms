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
    return app
}

/// True once an app launched by this test runner process had its process ID.
@MainActor private var aLaunchHadItsProcessID = false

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

    func waitForGone(_ element: XCUIElement) -> Bool {
        poll(5) { !element.exists }
    }

    func waitFor(_ element: XCUIElement, labelContaining text: String, timeout: TimeInterval = 5) -> Bool {
        poll(timeout) { element.exists && element.label.contains(text) }
    }

    func routine(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)["routine-\(label)"].firstMatch
    }

    /// Opens an alarm's editor from the Alarms list.
    func openRoutine(_ app: XCUIApplication, _ label: String) {
        tapRow(routine(app, label), in: app)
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
    /// so no row is jumped over. It starts above the keyboard and at the
    /// form's right edge, clear of the time wheel. A full swipe moved the
    /// form past the start date at large text (CI, 2026-11-25).
    func nudge(_ app: XCUIApplication, up: Bool) {
        let form = app.collectionViews.firstMatch
        let low = form.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.50))
        let high = form.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.25))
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
        for _ in 0..<(above ? 10 : 6) {
            if element.exists && element.isHittable { return }
            nudge(app, up: !above)
        }
        for _ in 0..<(above ? 6 : 10) {
            if element.exists && element.isHittable { return }
            nudge(app, up: above)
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
