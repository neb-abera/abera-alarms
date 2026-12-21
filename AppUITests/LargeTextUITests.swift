import UIKit
import XCTest

/// Every screen and sheet at the largest text iOS offers, Accessibility
/// XXXL. The test pass of build 335 (2026-12-15) found the Timer tab's
/// "minutes" one letter to a line and Start timer as "S…", the Dates
/// labels and fields gone, Move Up broken as "M / ove / Up", the weekday
/// letters clipped by their circles, "min-utes" hyphenated in the Delay
/// sheet, the ring's date cut short, and Skip past the edge. The tests
/// before it ran at Accessibility L and below.
///
/// Each check measures the words with the font iOS uses at that size. A
/// control must be as wide as its widest word, so no word breaks, and must
/// hold all of its words on its lines, so none is cut to "…".
@MainActor
final class LargeTextUITests: AlarmsUITestCase {
    static let largest = "UICTContentSizeCategoryAccessibilityXXXL"

    private func launchLargest(_ arguments: String..., tab: String?) -> XCUIApplication {
        // A launch at this size took 70 s on the Xcode 26.5 runner (CI, 2026-11-30).
        executionTimeAllowance = 400
        var all = ["-UIPreferredContentSizeCategoryName", Self.largest]
        all.append(contentsOf: arguments)
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset-steps-open"] + all
        app.launch()
        if let tab { open(tab, in: app) }
        return app
    }

    private func font(
        _ style: UIFont.TextStyle, _ size: UIContentSizeCategory, weight: UIFont.Weight? = nil
    ) -> UIFont {
        let base = UIFont.preferredFont(
            forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
        guard let weight else { return base }
        return UIFont.systemFont(ofSize: base.pointSize, weight: weight)
    }

    private func width(_ text: String, _ font: UIFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The element shows `text` whole in `style`: it is as wide as the
    /// widest word, it holds every word on its lines, and it sits inside
    /// the screen.
    private func showsWhole(
        _ element: XCUIElement, _ text: String, _ style: UIFont.TextStyle, weight: UIFont.Weight? = nil,
        size: UIContentSizeCategory = .accessibilityExtraExtraExtraLarge, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard element.waitForExistence(timeout: 10) else {
            return XCTFail("\(text) is missing\n\(app.debugDescription)", file: file, line: line)
        }
        let frame = element.frame
        let font = font(style, size, weight: weight)
        let screen = app.windows.firstMatch.frame.width
        let widest = text.split(separator: " ").map { width(String($0), font) }.max() ?? 0
        // Two points of rounding.
        XCTAssertGreaterThanOrEqual(
            frame.width + 2, widest, "\(text): a word breaks, \(frame.width) pt for \(widest)", file: file, line: line)
        let lines = max(1, ((frame.height + 2) / font.lineHeight).rounded(.down))
        XCTAssertGreaterThanOrEqual(
            (frame.width + 2) * lines, width(text, font) * 0.97,
            "\(text): cut short, \(lines) lines of \(frame.width) pt", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minX, -1, "\(text) starts off the screen", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, screen + 1, "\(text) runs off the screen", file: file, line: line)
    }

    /// Swipes the screen's scrolling view until the element can be tapped.
    private func scroll(to element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<10 {
            if element.exists && element.isHittable { return }
            let view =
                app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
            if up { view.swipeUp(velocity: .slow) } else { view.swipeDown(velocity: .slow) }
        }
    }

    func testTheTimerTabFitsAtTheLargestText() {
        let app = launchLargest(tab: "Timer")
        let unit = app.buttons["countdown-unit"].firstMatch
        showsWhole(unit, "minutes", .body, in: app)
        let start = app.buttons["countdown-start"]
        scroll(to: start, in: app)
        showsWhole(start, "Start timer", .headline, in: app)
        let workoutStart = app.buttons["workout-start"]
        scroll(to: workoutStart, in: app)
        showsWhole(workoutStart, "Start", .title3, weight: .semibold, in: app)
        let next = app.buttons["workout-next-set"]
        scroll(to: next, in: app)
        showsWhole(next, "Next set", .title3, weight: .semibold, in: app)
        // The settings below the clock scroll into reach. At this size the
        // list under the panel was a sliver a few points tall.
        let interval = app.buttons["workout-interval"].firstMatch
        scroll(to: interval, in: app)
        XCTAssertTrue(
            interval.exists && interval.isHittable, "Say the time every is out of reach\n\(app.debugDescription)")
    }

    func testTheDatesTabFitsAtTheLargestText() {
        let app = launchLargest(tab: "Dates")
        let date = width("2026-12-15", font(.body, .accessibilityExtraExtraExtraLarge))
        for (title, id) in [("Start", "calc-start"), ("End", "calc-end")] {
            let label = app.staticTexts[title].firstMatch
            scroll(to: label, in: app)
            showsWhole(label, title, .body, in: app)
            let field = app.textFields[id]
            scroll(to: field, in: app)
            XCTAssertTrue(field.exists, "\(id) is missing\n\(app.debugDescription)")
            XCTAssertGreaterThanOrEqual(field.frame.width + 2, date, "\(id) cannot show a date")
        }
        let add = app.buttons["Add or subtract"]
        scroll(to: add, in: app, up: false)
        add.tap()
        for (title, id) in [("Date", "calc-base"), ("Years", "calc-years"), ("Days", "calc-days")] {
            let field = app.textFields[id]
            scroll(to: field, in: app)
            XCTAssertTrue(field.exists, "\(id) is missing\n\(app.debugDescription)")
            XCTAssertGreaterThanOrEqual(
                field.frame.width + 2, width("-100", font(.body, .accessibilityExtraExtraExtraLarge)),
                "\(id) cannot show a number")
            let label = app.staticTexts[title].firstMatch
            scroll(to: label, in: app)
            showsWhole(label, title, .body, in: app)
        }
    }

    /// Move Up, Move Down, and Delete Step keep their words whole at the
    /// largest text, and on one line each at the default size, where they
    /// wrapped to two in build 335.
    func testAStepsButtonsKeepTheirWordsWhole() {
        for size in [Self.largest, "UICTContentSizeCategoryL"] {
            let app = XCUIApplication()
            executionTimeAllowance = 400
            app.launchArguments = ["-demo", "-reset-steps-open", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            open("Alarms", in: app)
            XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 15), app.debugDescription)
            app.buttons["add-routine"].tap()
            XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 10))
            let addStep = app.buttons["add-step"]
            for _ in 0..<2 {
                reach(addStep, in: app)
                addStep.tap()
            }
            let category: UIContentSizeCategory = size == Self.largest ? .accessibilityExtraExtraExtraLarge : .large
            for (id, text) in [
                ("move-step-up-1", "Move Up"), ("move-step-down-0", "Move Down"), ("delete-step-1", "Delete Step"),
            ] {
                let button = app.buttons[id]
                reach(button, in: app)
                showsWhole(button, text, .body, size: category, in: app)
                if category == .large {
                    XCTAssertLessThan(
                        button.frame.height, font(.body, .large).lineHeight * 1.6, "\(text) wrapped at the default size"
                    )
                }
            }
            app.terminate()
        }
    }

    /// The seven days sit in one row and each letter fits its circle. The
    /// letters stop growing at Accessibility M, where seven circles still
    /// fit the row.
    func testTheWeekdaysFitTheirCirclesAtTheLargestText() {
        let app = launchLargest(tab: "Alarms")
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["add-routine"].tap()
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 10))
        let letter = width("W", font(.headline, .accessibilityMedium))
        var frames: [CGRect] = []
        for day in 1...7 {
            let button = app.buttons["day-\(day)"]
            reach(button, in: app)
            XCTAssertTrue(button.exists, "day \(day) is missing\n\(app.debugDescription)")
            frames.append(button.frame)
            XCTAssertGreaterThanOrEqual(button.frame.width + 1, letter + 4, "day \(day): the letter is clipped")
        }
        let screen = app.windows.firstMatch.frame.width
        for (day, next) in zip(frames, frames.dropFirst()) {
            XCTAssertEqual(day.midY, next.midY, accuracy: 1, "the days wrapped")
            XCTAssertLessThanOrEqual(day.maxX, next.minX + 0.5, "two days overlap")
        }
        XCTAssertLessThanOrEqual(frames.last?.maxX ?? 0, screen, "Sunday runs off the screen")
        // No letter is cut by its circle: no letter ink in the outer point of
        // each side. In build 335 the letters were cut at 36 pt circles.
        // Drawn into 8-bit RGBA first: the simulator's screenshot can be 16
        // bits a channel, which a byte read takes for noise.
        guard let shot = XCUIScreen.main.screenshot().image.cgImage else { return XCTFail("no screenshot") }
        let (width, height) = (shot.width, shot.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard
            let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return XCTFail("no context") }
        context.draw(shot, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = pixels
        let scale = CGFloat(width) / screen
        let perRow = width * 4
        let perPixel = 4
        for (index, day) in frames.enumerated() {
            var ink = 0
            let edges = [
                Int(day.minX * scale)..<Int((day.minX + 1.5) * scale),
                Int((day.maxX - 1.5) * scale)..<Int(day.maxX * scale),
            ]
            for y in Int(day.minY * scale)..<Int(day.maxY * scale) {
                for columns in edges {
                    for x in columns where x >= 0 && x < width && y >= 0 && y < height {
                        let at = y * perRow + x * perPixel
                        if Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]) < 240 { ink += 1 }
                    }
                }
            }
            XCTAssertLessThan(ink, 4, "day \(index + 1)'s letter is cut by its circle (\(ink) dark pixels at its edge)")
        }
    }

    /// The ring's date shows whole, Done, Skip, and Delay sit inside the
    /// screen, and the Delay sheet shows "Delay by" and its unit whole.
    func testTheRingRowAndTheDelaySheetFitAtTheLargestText() {
        let app = launchLargest("-demo-ring-soon", tab: "Alarms")
        let time = app.descendants(matching: .any)["ring-time-Gym"].firstMatch
        XCTAssertTrue(time.waitForExistence(timeout: 15), app.debugDescription)
        scroll(to: time, in: app)
        showsWhole(time, time.label, .subheadline, in: app)
        let screen = app.windows.firstMatch.frame.width
        for id in ["ring-done-Gym", "ring-skip-Gym", "ring-delay-Gym"] {
            let button = app.buttons[id]
            scroll(to: button, in: app)
            XCTAssertTrue(button.exists, "\(id) is missing")
            XCTAssertGreaterThanOrEqual(button.frame.minX, 0, "\(id) is cut off")
            XCTAssertLessThanOrEqual(button.frame.maxX, screen, "\(id) is cut off")
        }
        let delay = app.buttons["ring-delay-Gym"]
        scroll(to: delay, in: app)
        tapRow(delay, in: app)
        let label = app.staticTexts["Delay by"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 10), app.debugDescription)
        showsWhole(label, "Delay by", .body, in: app)
        let firstCell = app.collectionViews.firstMatch.cells.firstMatch
        XCTAssertGreaterThanOrEqual(label.frame.minY + 1, firstCell.frame.minY, "Delay by is clipped at the top")
        showsWhole(app.buttons["delay-span-unit"].firstMatch, "minutes", .body, in: app)
    }
}
