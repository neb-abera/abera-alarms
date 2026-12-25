import XCTest

/// The Home Screen widgets, added and read through Springboard as on the
/// phone: long-press the Home Screen, Edit, Add Widget, search for aberaTech,
/// pick the widget. Each test reads the widget with the app open, taps it
/// to open the app, then reads it again with the app closed.
///
/// The Lock Screen widgets are not driven here. XCUITest has no public way
/// to lock the simulator or to open the Lock Screen's Customize editor.
/// They draw the same entries from the same snapshot, which AlarmCore's
/// WidgetSnapshotTests cover.
@MainActor
final class WidgetUITests: XCTestCase {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// Starts the demo, which writes the widgets' snapshot, then goes home.
    private func launchDemo() -> XCUIApplication {
        let app = aberaAlarms()
        app.launchArguments = ["-demo"]
        start(app, in: self)
        // The Calendar tab is up once the demo's first sync is done, and the
        // snapshot is written at its end.
        let calendar = app.tabBars.buttons["Calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 30), app.debugDescription)
        // The app opens on the Day tab. The calendar rows are on Calendar.
        calendar.tap()
        XCTAssertTrue(
            poll(15) { app.descendants(matching: .any)["alarm-standup"].exists }, app.debugDescription)
        XCUIDevice.shared.press(.home)
        return app
    }

    private func poll(_ timeout: TimeInterval, _ holds: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !holds() {
            if Date() >= deadline { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return true
    }

    /// The first element on the Home Screen whose label holds `text`.
    private func onHomeScreen(_ text: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Long-press, Edit, Add Widget, search, then swipe to the named widget.
    /// The gallery shows the app's widgets one size per page.
    private func addWidget(named name: String) {
        // The bottom of the first page, above the Dock, is empty on a
        // simulator.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 1.5)
        let editHomeScreen = springboard.buttons["Edit Home Screen"].firstMatch
        if editHomeScreen.waitForExistence(timeout: 2) { editHomeScreen.tap() }
        let add = springboard.buttons["Add Widget"].firstMatch
        if !add.waitForExistence(timeout: 3) {
            let edit = springboard.buttons["Edit"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "no Edit button:\n\(springboard.debugDescription)")
            edit.tap()
        }
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add Widget:\n\(springboard.debugDescription)")
        add.tap()

        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no widget search:\n\(springboard.debugDescription)")
        search.tap()
        // The gallery lists the app by its Home Screen name, aberaTech since
        // the two apps became one (2026-12-25). "Alarms" found nothing then.
        search.typeText("aberaTech")
        // The app's own row in the results, not the Clock app's alarm widget.
        let row = springboard.cells.matching(NSPredicate(format: "label ==[c] 'aberaTech'")).firstMatch
        let fallback = springboard.buttons.matching(NSPredicate(format: "label ==[c] 'aberaTech'")).firstMatch
        XCTAssertTrue(
            poll(10) { row.exists || fallback.exists }, "no aberaTech in the search:\n\(springboard.debugDescription)")
        (row.exists ? row : fallback).tap()

        // One widget size per page: Next alarm first, then Countdown. A
        // title on a page not shown yet is not in the tree, so swipe to it.
        let title = springboard.staticTexts[name].firstMatch
        XCTAssertTrue(
            title.waitForExistence(timeout: 10) || springboard.staticTexts["Next alarm"].exists,
            "no widget gallery:\n\(springboard.debugDescription)")
        for _ in 0..<6 where !(title.exists && title.isHittable) {
            springboard.swipeLeft()
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertTrue(title.exists && title.isHittable, "no \(name) widget:\n\(springboard.debugDescription)")
        #if arch(x86_64)
            // On an Intel Mac the iOS 26.5 simulator's SpringBoard crashes in
            // -[SBHRippleSimulation clear] when Add Widget places a widget: it
            // builds the ripple on an empty grid. A drop skips the ripple
            // under Reduce Motion, which scripts/test-app.sh turns on there, so
            // the widget is dragged from the gallery onto the Home Screen.
            let top = title.frame.maxY / springboard.frame.height
            let from = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (top + 0.88) / 2))
            let to = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06))
            from.press(forDuration: 2.0, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 2.0)
        #else
            // The gallery's Add Widget runs in another process, which the query
            // often cannot read (kAXErrorServerNotFound in CI on 2026-11-15).
            // The run's recording shows it centered, 90% down the screen.
            let place = springboard.buttons["Add Widget"].firstMatch
            if place.waitForExistence(timeout: 3) {
                place.tap()
            } else {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.904)).tap()
            }
        #endif
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() }
    }

    /// Takes the widget off the Home Screen, so the next test starts clean.
    private func removeWidget(showing text: String) {
        XCUIDevice.shared.press(.home)
        let widget = onHomeScreen(text)
        guard widget.waitForExistence(timeout: 5) else { return }
        widget.press(forDuration: 1.5)
        let remove = springboard.buttons["Remove Widget"].firstMatch
        guard remove.waitForExistence(timeout: 5) else { return }
        remove.tap()
        let confirm = springboard.alerts.buttons["Remove"].firstMatch
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
    }

    /// Reads the widget, taps it to open the app, then closes the app and
    /// reads it again: the widget draws from the snapshot with no app running.
    private func check(_ app: XCUIApplication, shows texts: [String]) {
        // The empty state, when the widget cannot read the app group.
        XCTAssertFalse(
            onHomeScreen("Open aberaTech to load").waitForExistence(timeout: 5), "the widget read no snapshot")
        // 20 s was too short on the Xcode 27 runner (CI, 2026-12-14).
        for text in texts {
            XCTAssertTrue(
                onHomeScreen(text).waitForExistence(timeout: 45),
                "the widget does not show \(text) with the app open:\n\(springboard.debugDescription)")
        }
        onHomeScreen(texts[0]).tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "a tap on the widget did not open the app")
        XCUIDevice.shared.press(.home)
        app.terminate()
        for text in texts {
            XCTAssertTrue(
                onHomeScreen(text).waitForExistence(timeout: 20),
                "the widget does not show \(text) with the app closed:\n\(springboard.debugDescription)")
        }
    }

    /// The demo's next ring: Standup, an hour after launch, or Wake when its
    /// weekday 05:30 comes within that hour. Then either can be first:
    /// Standup has a place, and its leave-by alarm rings at a travel
    /// estimate. At 05:08 UTC on 2026-12-24 the widget showed "Leave for
    /// Standup" at 05:24 (CI, Xcode 27), and the test had expected Wake.
    private var nextDemoAlarms: [String] {
        let now = Date()
        let calendar = Calendar.current
        let wake = (0..<8).compactMap { day -> Date? in
            guard let date = calendar.date(byAdding: .day, value: day, to: now),
                let at = calendar.date(bySettingHour: 5, minute: 30, second: 0, of: date),
                at > now, (2...6).contains(calendar.component(.weekday, from: at))
            else { return nil }
            return at
        }.min()!
        return wake < now.addingTimeInterval(3600) ? ["Wake", "Standup"] : ["Standup"]
    }

    func testTheNextAlarmWidgetShowsTheNextRingOnTheHomeScreen() {
        // Adding a widget through Springboard ran past 2 minutes on the
        // Xcode 27 runner (CI, 2026-12-14), as the Lock Screen tests did.
        executionTimeAllowance = 240
        let app = launchDemo()
        let candidates = nextDemoAlarms
        addTeardownBlock { @MainActor in self.removeWidget(showing: "Next alarm") }
        addWidget(named: "Next alarm")
        let title = springboard.staticTexts["widget-next-alarm-title"].firstMatch
        let read = title.waitForExistence(timeout: 45) ? title.label : ""
        let shown = candidates.first { read.contains($0) } ?? candidates[0]
        check(app, shows: [shown])
    }

    /// With no countdown chosen, the widget shows the next to come: the
    /// demo's Home, 41 days out, in its own zone, Asia/Amman.
    func testTheCountdownWidgetShowsTheNextCountdownOnTheHomeScreen() {
        // Adding a widget through Springboard ran past 2 minutes on the
        // Xcode 27 runner (CI, 2026-12-14), as the Lock Screen tests did.
        executionTimeAllowance = 240
        let app = launchDemo()
        addTeardownBlock { @MainActor in self.removeWidget(showing: "Asia/Amman") }
        addWidget(named: "Countdown")
        check(app, shows: ["41 days", "Home", "Asia/Amman"])
    }
}
