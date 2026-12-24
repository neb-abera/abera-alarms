import XCTest

/// No control in an editor sheet reaches past either edge of the screen,
/// at the default text size and at the accessibility sizes. On 2026-12-21
/// at 19:58 Neb's iPhone drew every other step of his night skincare alarm
/// wider than the screen in Edit Alarm, at the default size: "nder eye
/// cream", "ter Tretinoin cream", and "ngs every 1 da" were cut on the left
/// and "minutes" on the right. The large-text tests measured named buttons
/// one at a time and never a whole row's edges.
@MainActor
final class EditorWidthUITests: AlarmsUITestCase {
    static let sizes = [
        "UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityM",
        "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    /// Kinds a person reads or touches. A list's own containers run wider
    /// than the screen by design and are left out.
    static let kinds: Set<XCUIElement.ElementType> = [
        .staticText, .textField, .secureTextField, .button, .switch, .toggle, .datePicker, .stepper,
        .segmentedControl, .slider, .image, .link, .menuButton, .popUpButton, .textView,
    ]

    private func launch(size: String, _ arguments: [String]) -> XCUIApplication {
        // A launch at Accessibility XXXL took 70 s on the Xcode 26.5 runner (CI, 2026-11-30).
        executionTimeAllowance = 900
        continueAfterFailure = true
        let app = aberaAlarms()
        app.launchArguments =
            ["-demo", "-reset-steps-open", "-UIPreferredContentSizeCategoryName", size] + arguments
        app.launch()
        open("Alarms", in: app)
        return app
    }

    /// Every element of `kinds` on screen now that runs past an edge, read
    /// in one snapshot so a list that moves cannot mix two layouts, and the
    /// screen's names and heights, which stop changing at the list's end.
    private func offenders(in app: XCUIApplication) -> (found: [String], screen: String) {
        guard let root = try? app.snapshot() else { return (["no snapshot"], "") }
        let screen = app.windows.firstMatch.frame
        var found: [String] = []
        var seen = ""
        func walk(_ node: XCUIElementSnapshot) {
            let frame = node.frame
            // iOS dims behind a sheet with an overlay wider than the screen.
            if node.identifier == "AdditionalDimmingOverlay" { return }
            let shown =
                Self.kinds.contains(node.elementType) && frame.width > 0 && frame.height > 0
                && frame.maxY > screen.minY && frame.minY < screen.maxY
            if shown { seen += "\(node.identifier)|\(node.label)|\(Int(frame.minY));" }
            if shown, frame.minX < screen.minX - 0.5 || frame.maxX > screen.maxX + 0.5 {
                let name = node.identifier.isEmpty ? node.label : node.identifier
                found.append(
                    "\(name) at x \(Int(frame.minX)) to \(Int(frame.maxX)) on a \(Int(screen.width)) pt screen")
            }
            node.children.forEach(walk)
        }
        walk(root)
        return (found, seen)
    }

    /// Scrolls the open sheet from top to bottom and fails on each element
    /// that runs past an edge at any point on the way.
    private func checkEveryRow(of sheet: String, at size: String, in app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), "\(sheet): no list\n\(app.debugDescription)")
        var seen: Set<String> = []
        var last = ""
        for page in 0..<40 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let now = offenders(in: app)
            // The default size's screens, kept for the review page.
            if size == Self.sizes[0] {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "\(sheet) \(page)"
                shot.lifetime = .keepAlways
                add(shot)
            }
            for offender in now.found where seen.insert(offender).inserted {
                XCTFail("\(sheet) at \(size): \(offender)")
            }
            if now.screen == last { break }
            last = now.screen
            list.swipeUp(velocity: .slow)
        }
    }

    /// Edit Alarm for an alarm whose steps have long names, as Neb's night
    /// skincare does.
    func testEditAlarmWithLongStepNamesStaysInsideTheScreen() {
        for size in Self.sizes {
            let app = launch(size: size, ["-demo-skincare"])
            let skincare = routine(app, "Skincare")
            // The list is in the order the alarms ring next. After 21:45
            // Skincare rings tomorrow evening, last, and at the large sizes
            // its row sits below the screen, unbuilt until scrolled to
            // (CI at 23:45 UTC, 2026-12-22).
            _ = skincare.waitForExistence(timeout: 15)
            for _ in 0..<8 where !skincare.exists { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
            XCTAssertTrue(skincare.exists, app.debugDescription)
            edit("Skincare", in: app)
            checkEveryRow(of: "Edit Alarm", at: size, in: app)
            app.terminate()
        }
    }

    /// Add Alarm with three new steps.
    func testAddAlarmWithStepsStaysInsideTheScreen() {
        for size in Self.sizes {
            let app = launch(size: size, [])
            XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 15), app.debugDescription)
            app.buttons["add-routine"].tap()
            XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 10))
            let addStep = app.buttons["add-step"]
            for _ in 0..<3 {
                reach(addStep, in: app)
                addStep.tap()
            }
            app.collectionViews.firstMatch.swipeDown(velocity: .fast)
            app.collectionViews.firstMatch.swipeDown(velocity: .fast)
            checkEveryRow(of: "Add Alarm", at: size, in: app)
            app.terminate()
        }
    }
}
