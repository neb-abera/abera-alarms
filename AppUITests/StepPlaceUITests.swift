import XCTest

/// Move to… and Copy to… on a step, one sheet with the step's own minutes
/// and the new times listed before Move (Neb's picks 2A, 3B, 4A,
/// 2026-12-22). Morning has Take medication and Beauty care. Skincare has
/// his five night steps.
@MainActor
final class StepPlaceUITests: AlarmsUITestCase {
    private func first(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// A row whose id starts with `prefix` and is not `other`.
    private func step(_ app: XCUIApplication, _ prefix: String, not other: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", prefix, other)).firstMatch
    }

    // The list loads only the rows near the screen, so a row is reached
    // before it is counted. A full-screen swipe also carried the toggle off
    // the top at 12:29 (simulator, 2026-12-25), so rows are reached with
    // the shared quarter-screen nudges.
    private func openSteps(_ app: XCUIApplication, _ label: String) {
        let toggle = app.descendants(matching: .any)["steps-toggle-\(label)"].firstMatch
        // The alarm may sit above or below the rows in view: Skincare sorts
        // above Morning before its 21:45 ring and below it after. A tap on
        // the open tab goes to the top of the list, so every row is below.
        // Ten drags down before the first one up took 34 of the test's 120
        // seconds (CI, Xcode 27, 2026-12-31).
        app.tabBars.buttons["Alarms"].tap()
        // isHittable fails the test for a button whose row is still off the
        // screen in a moving list, as Skincare's was during that scroll (CI,
        // Xcode 26.5, 2027-01-01).
        let history = app.buttons["steps-history"]
        XCTAssertTrue(history.waitForExistence(timeout: 5), app.debugDescription)
        settle(history)
        reach(toggle, in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        if toggle.value as? String == "Closed" { tapRow(toggle, in: app) }
        XCTAssertTrue(poll(5) { toggle.value as? String == "Open" }, "\(label) steps did not open")
    }

    private func openPlace(_ app: XCUIApplication, step: String, _ item: String) {
        let more = first(app, "more-step-\(step)-")
        reach(more, in: app)
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        tapRow(more, in: app)
        let menu = app.buttons[item]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
        menu.tap()
        XCTAssertTrue(app.buttons["place-save"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testCopyToPutsTheStepUnderAnotherAlarmAndKeepsTheOriginal() {
        let app = launch("-demo-steps", "-demo-skincare", tab: nil)
        openSteps(app, "Morning")
        let original = first(app, "step-Take medication-")
        reach(original, in: app)
        XCTAssertTrue(original.waitForExistence(timeout: 10), app.debugDescription)
        let underMorning = original.identifier
        openPlace(app, step: "Take medication", "menu-copy-step-to")
        let to = app.buttons["place-to-Skincare"]
        reach(to, in: app)
        to.tap()
        let after = app.buttons["place-after-Night cream"]
        reach(after, in: app)
        after.tap()
        // The new times are listed before Copy: 5 min after Night cream.
        let time = app.descendants(matching: .any)["place-time-Take medication"].firstMatch
        reach(time, in: app)
        XCTAssertTrue(time.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["place-save"].tap()
        XCTAssertTrue(waitForGone(app.buttons["place-save"]), app.debugDescription)

        // Skincare's next ring is tonight before 21:45 and tomorrow after it,
        // when its steps start folded (CI, 23:09 UTC, 2026-12-25). Open them
        // wherever the ring falls. The copy shows under it with its own id,
        // and the original stays under Morning's.
        openSteps(app, "Skincare")
        let copy = step(app, "step-Take medication-", not: underMorning)
        reach(copy, in: app)
        XCTAssertTrue(copy.waitForExistence(timeout: 10), "no copy under Skincare\n\(app.debugDescription)")
        openSteps(app, "Morning")
        let kept = app.descendants(matching: .any)[underMorning].firstMatch
        reach(kept, in: app)
        XCTAssertTrue(kept.waitForExistence(timeout: 10), "the original left Morning\n\(app.debugDescription)")
    }

    func testMoveToTakesTheStepOutOfItsAlarm() {
        let app = launch("-demo-steps", "-demo-skincare", tab: nil)
        openSteps(app, "Morning")
        let before = first(app, "step-Beauty care-")
        reach(before, in: app)
        XCTAssertTrue(before.waitForExistence(timeout: 10), app.debugDescription)
        let underMorning = before.identifier
        openPlace(app, step: "Beauty care", "menu-move-step-to")
        let to = app.buttons["place-to-Skincare"]
        reach(to, in: app)
        to.tap()
        app.buttons["place-save"].tap()
        XCTAssertTrue(waitForGone(app.buttons["place-save"]), app.debugDescription)
        // Beauty care is now under Skincare's next ring, with its own id.
        openSteps(app, "Skincare")
        let moved = step(app, "step-Beauty care-", not: underMorning)
        reach(moved, in: app)
        XCTAssertTrue(moved.waitForExistence(timeout: 10), "Beauty care is not under Skincare\n\(app.debugDescription)")
        // And gone from Morning, whose other step sits where it was.
        openSteps(app, "Morning")
        let medication = first(app, "step-Take medication-")
        reach(medication, in: app)
        XCTAssertTrue(medication.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)[underMorning].exists, "Beauty care stayed under Morning")
    }
}
