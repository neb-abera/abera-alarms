import XCTest

/// Skip on one step for one ring, with Undo, from the step's ⋯ menu and by
/// a swipe right. The circle stays Done. A skipped ring's steps fold under
/// its Skipped line. Neb picked these on 2026-12-22 (1A and 5A), after he
/// could not skip tretinoin on a night he wanted to.
@MainActor
final class StepSkipUITests: AlarmsUITestCase {
    private func first(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// The list scrolled until `element` shows above the tab bar. A row
    /// behind the floating tab bar counts as hittable.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bar = app.tabBars.firstMatch
        for _ in 0..<6 {
            guard !element.isHittable || (bar.exists && element.frame.maxY > bar.frame.minY - 8) else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
    }

    private func openSteps(_ app: XCUIApplication, _ label: String) {
        let toggle = app.descendants(matching: .any)["steps-toggle-\(label)"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(toggle, in: app)
        let state = toggle.value as? String
        if state == "Open" { return }
        if state == "Closed" { tapRow(toggle, in: app) }
        XCTAssertTrue(poll(5) { toggle.value as? String == "Open" }, "\(label) steps did not open")
    }

    func testTheStepMenuSkipsAStepThisTimeAndUndoTakesItBack() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let check = first(app, "check-Take medication-")
        XCTAssertTrue(check.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(check, in: app)
        let more = first(app, "more-step-Take medication-")
        // Undo puts back the line as it was. Before 6:05 it says the step
        // rings, after 6:05 that it rang (CI at 06:40 UTC, 2026-12-26).
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(line.waitForExistence(timeout: 5), app.debugDescription)
        let before = line.label
        tapRow(more, in: app)
        let skip = app.buttons["menu-skip-step"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
        skip.tap()

        XCTAssertTrue(waitFor(line, labelContaining: "Skipped this time"), line.label)
        XCTAssertTrue(line.label.contains("Does not ring"), line.label)
        // The circle stays Done: it checks the step off.
        XCTAssertEqual(check.label, "Check off Take medication")
        // The alarm's line counts the skip apart from Done.
        let morning = routine(app, "Morning")
        XCTAssertTrue(waitFor(morning, labelContaining: "1 skipped"), morning.label)
        XCTAssertTrue(morning.label.contains("0 of "), morning.label)
        let undo = first(app, "undo-skip-Take medication-")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)

        // The menu offers Undo Skip and no second Skip, and its Undo Skip
        // takes the skip back. The test leaves the menu by an item: at 23:30
        // the menu covered the whole bar, and a tap to close it landed on
        // Select (simulator, 2026-12-25).
        tapRow(more, in: app)
        let undoInMenu = app.buttons["menu-undo-skip-step"]
        XCTAssertTrue(undoInMenu.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["menu-skip-step"].exists)
        undoInMenu.tap()
        XCTAssertTrue(poll(5) { line.label == before }, "\(line.label), was \(before)")
        XCTAssertTrue(waitForGone(undo), app.debugDescription)

        // Skipped again, the row's own Undo takes it back too.
        tapRow(more, in: app)
        XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
        skip.tap()
        XCTAssertTrue(waitFor(line, labelContaining: "Skipped this time"), line.label)
        tapRow(undo, in: app)
        XCTAssertTrue(poll(5) { line.label == before }, "\(line.label), was \(before)")
        XCTAssertTrue(waitForGone(undo), app.debugDescription)
    }

    func testASwipeRightSkipsAStepAndItsCircleChecksItOff() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(line, in: app)
        line.swipeRight()
        // The swipe's own Skip, by its id: the alarm's Done, Skip, and Delay
        // line also has a Skip when its ring is the next (CI, 23:16 UTC,
        // 2026-12-25).
        let skip = app.buttons["swipe-skip-step"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
        skip.tap()
        XCTAssertTrue(waitFor(line, labelContaining: "Skipped this time"), line.label)

        // A tap on the circle of a skipped step checks it off.
        let check = first(app, "check-Take medication-")
        tapRow(check, in: app)
        XCTAssertTrue(poll(5) { check.label == "Undo Take medication" }, check.label)
        XCTAssertTrue(waitFor(line, labelContaining: "Done "), line.label)
        XCTAssertFalse(first(app, "undo-skip-Take medication-").exists)
    }

    func testASkippedRingFoldsItsStepsUnderOneLine() {
        let app = launch("-demo-ring-soon", tab: nil)
        let skip = app.buttons["ring-skip-Gym"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(skip, in: app)
        tapRow(skip, in: app)
        let fold = app.descendants(matching: .any)["ring-skipped-steps-Gym"].firstMatch
        XCTAssertTrue(fold.waitForExistence(timeout: 10), app.debugDescription)
        // The skipped ring's own steps: Gym has one, Stretch.
        XCTAssertEqual(fold.label, "1 step, it will not ring")
        // On Alarms the row lists the next ring, so the line opens nothing
        // and is no button. A button there opened nothing (2026-12-25).
        XCTAssertFalse(app.buttons["ring-skipped-steps-Gym"].exists, app.debugDescription)
    }

    /// On the Agenda the row lists the skipped ring itself, so its fold
    /// line opens the steps that will not ring (5A).
    func testOnTheAgendaASkippedRingsLineOpensItsFoldedSteps() {
        let app = launch("-demo-ring-soon", tab: "Agenda")
        let skip = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND identifier ENDSWITH '-skip'")
        ).firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 15), app.debugDescription)
        scrollTo(skip, in: app)
        tapRow(skip, in: app)
        let fold = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'day-ring-Gym-' AND identifier ENDSWITH '-skipped-steps'")
        ).firstMatch
        XCTAssertTrue(fold.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(fold.label, "1 step, it will not ring")
        let stretch = first(app, "day-step-Stretch-")
        XCTAssertFalse(stretch.exists, "a skipped ring's steps start folded")
        scrollTo(fold, in: app)
        tapRow(fold, in: app)
        XCTAssertTrue(stretch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(fold.label, "Hide steps")
    }
}
