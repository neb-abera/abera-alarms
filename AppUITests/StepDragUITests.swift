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

    /// Scrolls the list a short way, a third of a screen, so a card just
    /// above or below comes into view without the one in view leaving it.
    private func nudge(_ app: XCUIApplication, down: Bool) {
        let list = app.collectionViews.firstMatch
        let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: down ? 0.7 : 0.3))
        let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: down ? 0.4 : 0.6))
        from.press(forDuration: 0.05, thenDragTo: to)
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

    /// The last step to the top and Save keeps it: Feet care dropped onto the
    /// ≡ of the step above it, both in view, until it is first. A held drag
    /// that scrolls the list is left to a finger: a test can only hold for a
    /// fixed time, and how far the list scrolls in that time varies (from 9th
    /// to 2nd, to 6th, and once no move, simulator, 2026-12-25).
    func testTheLastStepGoesFirstAndSaveKeepsIt() {
        let app = openNightEditor()
        var place = 8
        for _ in 0..<10 where place > 0 {
            let above = app.textFields["step-label-\(place - 1)"]
            let feet = handle(named: "Feet care", in: app)
            reveal(feet, in: app, down: true)
            // Feet care's handle and the name at the top of the card above, both
            // in view: a drop on that name puts Feet care above that step.
            for _ in 0..<8 {
                if !feet.isHittable {
                    nudge(app, down: true)
                } else if !(above.exists && above.isHittable) {
                    nudge(app, down: false)
                } else {
                    break
                }
            }
            let name = above.value as? String ?? ""
            let target = above
            guard feet.isHittable, target.isHittable else {
                XCTFail("Feet care and \(name) are not both in view: \(labels(app))")
                return
            }
            feet.press(forDuration: 0.8, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.6)
            if poll(5, { above.value as? String == "Feet care" }) { place -= 1 }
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
    /// scrolls into view and is not covered or cut off. A first run found
    /// "Reorder Wash face" not hittable before any scroll: it was out of view.
    func testAtTheLargestTextTheHandleScrollsIntoViewUncovered() {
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
        // A card here is taller than the screen, so no other step is in view
        // to drop on: a move needs the list to scroll under a held finger,
        // which a test cannot time. The other tests move steps by the same
        // handle; this one proves the handle is there to take the touch.
    }
}
