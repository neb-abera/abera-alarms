import XCTest

/// The alarm editor shows a ≡ handle on every step, with no Reorder button
/// and no extra tap, and a drag by it reorders the steps. Neb picked this,
/// option A, on 2026-12-25. Each step keeps its own minutes after the step
/// above it. The 9-step routine is his night routine.
@MainActor
final class StepDragUITests: AlarmsUITestCase {
    /// The step names in view, for a failure's message. A list builds only
    /// the rows near the screen, so a row out of view is left out.
    private func labels(_ app: XCUIApplication) -> [String] {
        (0..<9).compactMap { index in
            let field = app.textFields["step-label-\(index)"]
            return field.exists ? "\(index): \(field.value as? String ?? "")" : nil
        }
    }

    private func handles(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
    }

    private func openNightEditor(_ arguments: String...) -> XCUIApplication {
        let app = launch(["-demo-night-routine"] + arguments, tab: nil)
        edit("night routine", in: app)
        let first = app.textFields["step-label-0"]
        let list = app.collectionViews.firstMatch
        for _ in 0..<8 where !first.isHittable { list.swipeUp() }
        XCTAssertTrue(first.waitForExistence(timeout: 5), app.debugDescription)
        return app
    }

    private func launch(_ arguments: [String], tab: String?) -> XCUIApplication {
        switch arguments.count {
        case 1: return launch(arguments[0], tab: tab)
        default: return launch(arguments[0], arguments[1], arguments[2], tab: tab)
        }
    }

    /// The ≡ handle on step `index`'s card: the one level with its name
    /// field or just below it. The handles carry no step name.
    private func handle(_ index: Int, in app: XCUIApplication) -> XCUIElement {
        let field = app.textFields["step-label-\(index)"]
        let all = handles(app).allElementsBoundByIndex
        let below = all.filter { $0.frame.maxY > field.frame.minY }
        return below.min { abs($0.frame.midY - field.frame.midY) < abs($1.frame.midY - field.frame.midY) }
            ?? handles(app).firstMatch
    }

    /// Drags one handle onto another, as a finger does: hold, then move
    /// slowly, then hold before letting go.
    private func drag(_ index: Int, onto other: Int, in app: XCUIApplication, hold: TimeInterval = 0.6) {
        let from = handle(index, in: app)
        let to = handle(other, in: app)
        from.press(forDuration: 0.5, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: hold)
    }

    /// Holds a step's handle, drags it slowly to `target`, holds there for
    /// the list to scroll when the target is at the edge, and drops it.
    private func drag(_ handle: XCUIElement, to target: XCUICoordinate, hold: TimeInterval = 0.6) {
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: hold)
    }

    func testEveryStepShowsAHandleAndNoDeleteCircle() {
        let app = openNightEditor()
        XCTAssertGreaterThan(handles(app).count, 0, app.debugDescription)
        // Edit mode draws a red minus on a row that can be deleted. None shows.
        // The red circle's button is named "Delete" and a step name, never "Delete Step".
        XCTAssertEqual(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete ' AND label != 'Delete Step'")).count,
            0, app.debugDescription)
        // The fields and buttons still take taps.
        let name = app.textFields["step-label-0"]
        name.tap()
        name.typeText(" now")
        XCTAssertEqual(name.value as? String, "Wash face now")
        XCTAssertTrue(app.buttons["Move Down"].firstMatch.isEnabled)
    }

    func testTheLastStepDragsToTheTopAndTheFirstToTheBottomAndSaveKeepsThem() {
        let app = openNightEditor()
        let list = app.collectionViews.firstMatch
        // Last to first: scroll down to Feet care, drag it to the top edge
        // and hold there while the list scrolls up.
        for _ in 0..<6 where !app.textFields["step-label-8"].isHittable { list.swipeUp() }
        let lastHandle = handles(app).element(boundBy: handles(app).count - 1)
        XCTAssertTrue(lastHandle.exists, app.debugDescription)
        drag(lastHandle, to: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)), hold: 4)
        for _ in 0..<8 where !app.textFields["step-label-0"].isHittable { list.swipeDown() }
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Feet care", "\(labels(app))")

        // First to last: Feet care, now first, back to the bottom.
        let firstHandle = handles(app).element(boundBy: 0)
        drag(firstHandle, to: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)), hold: 4)
        for _ in 0..<8 where !app.textFields["step-label-8"].isHittable { list.swipeUp() }
        XCTAssertEqual(app.textFields["step-label-8"].value as? String, "Feet care", "\(labels(app))")
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Wash face")

        // Save, reopen: the order and each step's own minutes hold.
        app.buttons["save-routine"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        for _ in 0..<8 where !app.textFields["step-label-8"].isHittable { list.swipeUp() }
        XCTAssertEqual(app.textFields["step-label-8"].value as? String, "Feet care")
    }

    func testACancelledDragChangesNothing() {
        let app = openNightEditor()
        let list = app.collectionViews.firstMatch
        drag(0, onto: 1, in: app)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Wash face", "\(labels(app))")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        for _ in 0..<8 where !app.textFields["step-label-0"].isHittable { list.swipeUp() }
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Wash face")
    }

    func testAtTheLargestTextAStepStillDragsByItsHandle() {
        let app = openNightEditor("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        XCTAssertGreaterThan(handles(app).count, 0, app.debugDescription)
        let second = app.textFields["step-label-1"]
        let list = app.collectionViews.firstMatch
        for _ in 0..<4 where !second.isHittable { list.swipeUp() }
        drag(0, onto: 1, in: app)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Wash face", "\(labels(app))")
    }
}
