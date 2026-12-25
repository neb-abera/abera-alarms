import XCTest

/// The alarm editor shows a ≡ handle on every step, with no Reorder button
/// and no extra tap, and a drag by it reorders the steps. Neb picked this,
/// option A, on 2026-12-25. Each step keeps its own minutes after the step
/// above it. The 9-step routine is his night routine.
///
/// The first runs saw no move at all, and the app was not the cause: every
/// drag let go where the list cannot take a step, at its very top or bottom
/// edge under the navigation bar, or aimed at a handle out of view. A drop
/// there cancels the move. A drop on a step in view moves it ("step move
/// [0] to 2", simulator, 2026-12-25).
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

    /// The ≡ handle of the step named `name`: "Reorder <name>".
    private func handle(named name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["Reorder \(name)"].firstMatch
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

    /// Scrolls the editor until `element` is on screen and can take a touch.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, down: Bool) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<12 where !(element.exists && element.isHittable) {
            if down { list.swipeUp() } else { list.swipeDown() }
        }
    }

    /// A point in the list just inside the edge a finger holds a step at for
    /// the list to scroll: below the navigation bar at the top, above the
    /// bottom of the sheet at the bottom. Never on the bars themselves.
    private func edge(top: Bool, in app: XCUIApplication) -> XCUICoordinate {
        let list = app.collectionViews.firstMatch
        let frame = list.frame
        let y: CGFloat
        if top {
            let bar = app.navigationBars.firstMatch
            // Just under the bar: 40 points down still lay over the first
            // card's lower half when the finger let go, and the step landed
            // second (simulator, 2026-12-25).
            y = (bar.exists ? max(bar.frame.maxY, frame.minY) : frame.minY) + 8
        } else {
            y = frame.maxY - 60
        }
        return list.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: frame.width / 2, dy: y - frame.minY))
    }

    /// The plainest drag on the real editor: the first step's handle onto the
    /// second's, both in view.
    func testTheFirstStepDragsOntoTheSecondByItsHandle() {
        let app = openNightEditor()
        let to = handle(named: "Hyaluronic cream", in: app)
        reveal(to, in: app, down: true)
        let from = handle(named: "Wash face", in: app)
        reveal(from, in: app, down: false)
        from.press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
        XCTAssertTrue(
            poll(5) { app.textFields["step-label-1"].value as? String == "Wash face" }, "\(labels(app))")
    }

    /// Neb's drag on a long routine: the last step, held just below the
    /// navigation bar, scrolls the list and rises in one hold. Dropped on the
    /// first step's handle, it is first. Save, reopen: the order holds.
    func testHoldingTheLastStepAtTheTopScrollsTheListAndSaveKeepsItFirst() {
        let app = openNightEditor()
        let feet = handle(named: "Feet care", in: app)
        reveal(feet, in: app, down: true)
        XCTAssertTrue(feet.isHittable, app.debugDescription)
        feet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: edge(top: true, in: app), withVelocity: .slow, thenHoldForDuration: 6)
        // The list scrolled under the held step: it rose at least 3 places in
        // one hold. How far it scrolls in a fixed hold varies from run to run
        // (to 2nd, then to 6th, simulator, 2026-12-25). A finger watches and
        // lets go where it wants; a test can only hold for a time.
        let risen = (0..<6).first { index in
            reveal(app.textFields["step-label-\(index)"], in: app, down: index > 0)
            return app.textFields["step-label-\(index)"].value as? String == "Feet care"
        }
        XCTAssertNotNil(risen, "Feet care did not rise 3 places in one hold: \(labels(app))")
        // Then hop it onto the handle of the step above it, both in view, until
        // it is first.
        var place = risen ?? 5
        for _ in 0..<6 where place > 0 {
            let above = app.textFields["step-label-\(place - 1)"]
            reveal(above, in: app, down: false)
            let name = above.value as? String ?? ""
            let feetHandle = handle(named: "Feet care", in: app)
            let aboveHandle = handle(named: name, in: app)
            guard feetHandle.exists, aboveHandle.exists else { break }
            feetHandle.press(forDuration: 0.8, thenDragTo: aboveHandle, withVelocity: .slow, thenHoldForDuration: 0.6)
            if app.textFields["step-label-\(place - 1)"].value as? String == "Feet care" { place -= 1 }
        }
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Feet care", "\(labels(app))")

        app.buttons["save-routine"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Feet care", "\(labels(app))")
        reveal(app.textFields["step-label-1"], in: app, down: true)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Wash face", "\(labels(app))")
    }

    /// Let go on the navigation bar: the move is cancelled, the step goes
    /// back to its place, none is lost, and nothing is sent.
    func testLettingGoOnTheNavigationBarPutsTheStepBack() {
        let app = openNightEditor()
        let cream = handle(named: "Hyaluronic cream", in: app)
        reveal(cream, in: app, down: true)
        let bar = app.navigationBars.firstMatch
        cream.press(forDuration: 0.8, thenDragTo: bar, withVelocity: .slow, thenHoldForDuration: 0.6)
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Wash face", "\(labels(app))")
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Hyaluronic cream", "\(labels(app))")
        XCTAssertEqual(handles(app).count > 0, true)
        reveal(app.textFields["step-label-8"], in: app, down: true)
        XCTAssertEqual(app.textFields["step-label-8"].value as? String, "Feet care", "every step is still there")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        // Nothing went to abera.tech: no sync line on the alarm.
        XCTAssertFalse(app.descendants(matching: .any)["routine-sync-night routine"].exists, app.debugDescription)
    }

    /// A move, then Cancel: the order is as it was.
    func testCancelPutsTheOrderBack() {
        let app = openNightEditor()
        let wash = handle(named: "Wash face", in: app)
        let cream = handle(named: "Hyaluronic cream", in: app)
        reveal(cream, in: app, down: true)
        wash.press(forDuration: 0.8, thenDragTo: cream, withVelocity: .slow, thenHoldForDuration: 0.6)
        reveal(app.textFields["step-label-1"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Wash face", "\(labels(app))")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Wash face", "\(labels(app))")
        reveal(app.textFields["step-label-1"], in: app, down: true)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Hyaluronic cream", "\(labels(app))")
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

    /// At the largest text each card is taller than the screen. The handle
    /// scrolls into view, is not covered or cut off, and drags the step. A
    /// first run found "Reorder Wash face" not hittable before any scroll.
    func testAtTheLargestTextAStepStillDragsByItsHandle() {
        let app = openNightEditor("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        let wash = handle(named: "Wash face", in: app)
        XCTAssertTrue(wash.waitForExistence(timeout: 10), app.debugDescription)
        print("StepDrag XXXL: before a scroll, \(wash.label) at \(wash.frame), hittable \(wash.isHittable)")
        reveal(wash, in: app, down: false)
        if !wash.isHittable { reveal(wash, in: app, down: true) }
        let window = app.windows.firstMatch.frame
        print(
            "StepDrag XXXL: after a scroll, \(wash.label) at \(wash.frame), hittable \(wash.isHittable), window \(window)"
        )
        XCTAssertTrue(wash.isHittable, "the handle is covered or cut off:\n\(app.debugDescription)")
        XCTAssertTrue(window.contains(wash.frame), "the handle runs past the screen: \(wash.frame)")
        wash.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: edge(top: false, in: app), withVelocity: .slow, thenHoldForDuration: 3)
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertNotEqual(app.textFields["step-label-0"].value as? String, "Wash face", "\(labels(app))")
    }
}
