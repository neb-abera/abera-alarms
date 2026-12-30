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
///
/// The app runs the drag since build 590 held a step still under the bar for
/// 5 s and nothing scrolled (Neb's iPhone, 2026-12-26). The edge tests fail
/// on the list's own reorder and pass on the app's.
@MainActor
final class StepDragUITests: AlarmsUITestCase {
    /// A swipe takes 6 to 9 s on the Xcode 27 runner, and these tests read
    /// all 9 names by scrolling. The edge tests took 130 s and 218 s there,
    /// and a scroll test ran past the default 2 minutes on 2026-12-30.
    override func setUp() {
        super.setUp()
        executionTimeAllowance = 300
    }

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

    /// The ≡ handle in the card of the step named `name`. iOS 26 names the
    /// handle "Reorder <name>". iOS 27 names it from another text in the
    /// card, "Reorder After night routine" (CI run 51887047230). So the
    /// handle is found in the card whose name field holds `name`.
    private func handle(named name: String, in app: XCUIApplication) -> XCUIElement {
        let isName = NSPredicate(
            format: "elementType == %d AND value == %@",
            XCUIElement.ElementType.textField.rawValue, name)
        let card = app.cells.containing(isName).firstMatch
        return card.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch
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

    /// The first step's handle onto the second's, both in view: the steps swap,
    /// and Save keeps the new order.
    func testTheFirstStepDragsOntoTheSecondByItsHandle() {
        let app = openNightEditor()
        let to = handle(named: "Hyaluronic cream", in: app)
        reveal(to, in: app, down: true)
        let from = handle(named: "Wash face", in: app)
        reveal(from, in: app, down: false)
        from.press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)
        reveal(app.textFields["step-label-1"], in: app, down: true)
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Wash face", "\(labels(app))")

        // Save, reopen: the order holds.
        app.buttons["save-routine"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        reveal(app.textFields["step-label-0"], in: app, down: false)
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Hyaluronic cream", "\(labels(app))")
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
        // Typed through the shared helper, which types again when the
        // simulator drops keys under load ("Wash face n", 2026-12-25).
        let name = app.textFields["step-label-0"]
        replace(name, with: "Wash face now", in: app)
        XCTAssertEqual(name.value as? String, "Wash face now")
        XCTAssertTrue(app.buttons["Move Down"].firstMatch.isEnabled)
    }

    /// A point at the list's edge, level with the handle `from`: just under
    /// the navigation bar, or just over the bottom of the screen. Neb held a
    /// step there for 5 s on build 590, and the list did not scroll
    /// (iPhone, 2026-12-26).
    private func edge(top: Bool, from: XCUIElement, in app: XCUIApplication) -> XCUICoordinate {
        let window = app.windows.firstMatch
        let y = top ? app.navigationBars.firstMatch.frame.maxY + 12 : window.frame.maxY - 12
        return window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from.frame.midX, dy: y))
    }

    /// The handle of the step whose name field is `name`, found by place:
    /// the first handle below the top of its name field. A lookup by the
    /// card failed to snapshot for the last step (simulator, 2026-12-28).
    private func handle(under name: XCUIElement, in app: XCUIApplication) -> XCUIElement? {
        let top = name.frame.minY
        return handles(app).allElementsBoundByIndex
            .filter { $0.isHittable && $0.frame.midY > top }
            .min { $0.frame.midY < $1.frame.midY }
    }

    /// Drags the list by `dy` points from its middle, on no handle, slowly
    /// and with a pause at the end so the list does not coast. A hold that
    /// began on a coasting list was cancelled (simulator, 2026-12-29).
    private func nudge(_ app: XCUIApplication, by dy: CGFloat) {
        let list = app.collectionViews.firstMatch
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow,
            thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1)
    }

    /// Holds the step at `index` by its handle at an edge for 5 s, and lets go.
    private func hold(_ index: Int, atTop top: Bool, in app: XCUIApplication) {
        let name = app.textFields["step-label-\(index)"]
        // A step taken to the top starts below, and one taken to the bottom above.
        reveal(name, in: app, down: top)
        // The handle sits in the middle of a tall card: bring the card up
        // from the bottom of the screen so the handle shows too.
        let window = app.windows.firstMatch.frame
        if name.frame.midY > window.midY { nudge(app, by: -(name.frame.midY - window.height * 0.3)) }
        guard let from = handle(under: name, in: app) else {
            return XCTFail("no handle in view for step \(index):\n\(app.debugDescription)")
        }
        let to = edge(top: top, from: from, in: app)
        print("StepDrag edge: step \(index) from \(from.frame) to \(to.screenPoint)")
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 5)
    }

    /// The order of the steps, read from the top of the editor down.
    private func order(_ app: XCUIApplication) -> [String] {
        reveal(app.textFields["step-label-0"], in: app, down: false)
        var names: [String] = []
        for index in 0..<9 {
            let field = app.textFields["step-label-\(index)"]
            reveal(field, in: app, down: true)
            names.append(field.value as? String ?? "")
        }
        return names
    }

    private static let night = [
        "Wash face", "Hyaluronic cream", "Tretinoin cream, on dry skin", "Under eye cream",
        "Murad moisturizer (purple jar)", "Lip night cream", "rogaine & conditioner", "body lotion", "Feet care",
    ]

    /// The last step, held just under the bar, rides the list up to the top
    /// in one drag. Save keeps the order, and the steps ring in that order,
    /// each its own minutes after the one above.
    func testTheLastStepHeldUnderTheBarReachesTheTop() {
        let app = openNightEditor()
        hold(8, atTop: true, in: app)
        XCTAssertEqual(order(app), ["Feet care"] + Self.night.dropLast())
        // Each step's time is after the step now above it.
        reveal(app.textFields["step-label-1"], in: app, down: false)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'After Feet care'"))
                .firstMatch.exists, app.debugDescription)

        app.buttons["save-routine"].tap()
        XCTAssertTrue(waitForGone(app.buttons["save-routine"]), app.debugDescription)
        edit("night routine", in: app)
        XCTAssertEqual(order(app), ["Feet care"] + Self.night.dropLast(), "the order saved")
    }

    /// The first step, held just over the bottom, rides the list down to the
    /// end in one drag.
    func testTheFirstStepHeldOverTheBottomReachesTheEnd() {
        let app = openNightEditor()
        hold(0, atTop: false, in: app)
        XCTAssertEqual(order(app), Array(Self.night.dropFirst()) + ["Wash face"])
    }

    /// A quick scroll that starts on a card and not on its handle moves no
    /// step. A mouse drag through iPhone Mirroring moved a step on Neb's
    /// phone (2026-12-28).
    func testAQuickScrollFromACardMovesNoStep() {
        scrollFromACard(holding: 0.05)
    }

    /// A drag from a card after a 0.8 s hold moves no step either.
    func testASlowScrollFromACardMovesNoStep() {
        scrollFromACard(holding: 0.8)
    }

    /// One drag that starts on a card's body, away from the handle, after a
    /// hold of the given seconds. Each hold is its own test, so each reads
    /// the 9 names once.
    private func scrollFromACard(holding hold: TimeInterval) {
        let app = openNightEditor()
        let list = app.collectionViews.firstMatch
        let name = app.textFields["step-label-1"]
        reveal(name, in: app, down: true)
        // The left edge of the card, under the name field: no control there.
        let body = name.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: -6, dy: 60))
        let target = list.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.15))
        body.press(forDuration: hold, thenDragTo: target)
        sleep(1)
        XCTAssertEqual(order(app), Self.night, "a drag after \(hold) s on a card")
    }

    /// At the largest text each card is taller than the screen. The handle
    /// scrolls into view and is not covered or cut off. A first run found
    /// Wash face's handle not hittable before any scroll: it was out of view.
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
