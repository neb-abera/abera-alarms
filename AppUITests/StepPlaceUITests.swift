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

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bar = app.tabBars.firstMatch
        for _ in 0..<8 {
            guard !element.isHittable || (bar.exists && element.frame.maxY > bar.frame.minY - 8) else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
    }

    private func openSteps(_ app: XCUIApplication, _ label: String) {
        let toggle = app.descendants(matching: .any)["steps-toggle-\(label)"].firstMatch
        // The alarm may sit above the rows in view: from the top, swipes go down the list.
        for _ in 0..<6 where !toggle.exists { app.collectionViews.firstMatch.swipeDown() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(toggle, in: app)
        if toggle.value as? String == "Closed" { tapRow(toggle, in: app) }
        XCTAssertTrue(poll(5) { toggle.value as? String == "Open" }, "\(label) steps did not open")
    }

    private func openPlace(_ app: XCUIApplication, step: String, _ item: String) {
        let more = first(app, "more-step-\(step)-")
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let menu = app.buttons[item]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
        menu.tap()
        XCTAssertTrue(app.buttons["place-save"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testCopyToPutsTheStepUnderAnotherAlarmAndKeepsTheOriginal() {
        let app = launch("-demo-steps", "-demo-skincare", tab: nil)
        openSteps(app, "Morning")
        openPlace(app, step: "Take medication", "menu-copy-step-to")
        let to = app.buttons["place-to-Skincare"]
        scrollTo(to, in: app)
        to.tap()
        let after = app.buttons["place-after-Night cream"]
        scrollTo(after, in: app)
        after.tap()
        // The new times are listed before Copy: 5 min after Night cream.
        let time = app.descendants(matching: .any)["place-time-Take medication"].firstMatch
        scrollTo(time, in: app)
        XCTAssertTrue(time.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["place-save"].tap()
        XCTAssertTrue(waitForGone(app.buttons["place-save"]), app.debugDescription)

        // Skincare's steps are open: it rings tonight. The copy shows under
        // its ring, and the original stays under Morning's.
        let copies = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'step-Take medication-'"))
        XCTAssertTrue(poll(10) { copies.count == 2 }, "the original stays under Morning: \(copies.count)")
        let stamps = Set((0..<copies.count).map { copies.element(boundBy: $0).identifier })
        XCTAssertEqual(stamps.count, 2, "one under each alarm's ring: \(stamps)")
    }

    func testMoveToTakesTheStepOutOfItsAlarm() {
        let app = launch("-demo-steps", "-demo-skincare", tab: nil)
        openSteps(app, "Morning")
        let before = first(app, "step-Beauty care-")
        XCTAssertTrue(before.waitForExistence(timeout: 10), app.debugDescription)
        let underMorning = before.identifier
        openPlace(app, step: "Beauty care", "menu-move-step-to")
        let to = app.buttons["place-to-Skincare"]
        scrollTo(to, in: app)
        to.tap()
        app.buttons["place-save"].tap()
        XCTAssertTrue(waitForGone(app.buttons["place-save"]), app.debugDescription)
        // One Beauty care, now under Skincare's ring tonight, not Morning's.
        let beauty = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'step-Beauty care-'"))
        XCTAssertTrue(
            poll(10) { beauty.count == 1 && beauty.element(boundBy: 0).identifier != underMorning },
            "Beauty care left Morning: \(beauty.count)")
    }
}
