import XCTest

/// A delayed ring, heard through iOS. On 2026-12-19 Neb's 07:30 wake up
/// rang, he delayed it 30 minutes 8 seconds into the ring, and it rang
/// again at 08:00. He took it for one alarm ringing twice. Each test waits
/// out two rings, 4 to 7 minutes, so the class runs in the system shard
/// (scripts/ui-shards.sh), beside the other tests that ring through iOS.
@MainActor
final class DelayRingUITests: AlarmsUITestCase {
    private func gymClock(_ app: XCUIApplication) -> XCUIElement { routine(app, "Gym") }

    private func alarmsRefusedUnasked(_ app: XCUIApplication, asked: Bool) -> Bool {
        !asked && app.descendants(matching: .any)["check-refused"].waitForExistence(timeout: 10)
    }

    /// The Alarms tab scrolled until `element` shows above the tab bar.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bar = app.tabBars.firstMatch
        for _ in 0..<6 {
            guard !element.isHittable || (bar.exists && element.frame.maxY > bar.frame.minY - 8) else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
    }

    /// Stops every ring on screen, tapping Stop while it shows.
    private func stopRings(_ springboard: XCUIApplication) {
        let stop = springboard.buttons["Stop"].firstMatch
        for _ in 0..<10 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
    }

    /// The two clock times in `text`, as minutes of the day, in order.
    private func clockMinutes(_ text: String) -> [Int] {
        let regex = try! NSRegularExpression(pattern: "([0-9]{2}):([0-9]{2})")
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let hour = Range(match.range(at: 1), in: text), let minute = Range(match.range(at: 2), in: text)
            else { return nil }
            return Int(text[hour])! * 60 + Int(text[minute])!
        }
    }

    /// Neb's morning, 2026-12-19: the 07:30 wake up rang, he delayed it 30
    /// minutes 8 seconds into the ring, and it rang again at 08:00. The
    /// screen read "Delayed 30 min" and "Rang today at 08:00", and he took
    /// it for one alarm ringing twice. Here Gym rings, Delay 2 min goes in
    /// while it rings, the ring stops, the screen says the planned time
    /// rang, and the moved ring rings 2 minutes on.
    func testADelayWhileTheAlarmRingsSaysItRangAndRingsAgain() throws {
        executionTimeAllowance = 420
        addTeardownBlock { @MainActor in
            let cleaner = XCUIApplication()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-ring-soon", "-demo-real-alarms", "-demo-delay-minute", "-demo-alarm-list", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let delay = app.buttons["ring-delay-Gym"]
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }

        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 190) {
            if !asked && ios >= 27 { throw XCTSkip("The iOS \(ios) simulator denied alarms without asking") }
            XCTFail("Gym did not ring:\n\(springboard.debugDescription)")
            return
        }
        // While it rings, Delay 2 min in the app.
        app.activate()
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(delay, in: app)
        tapRow(delay, in: app)
        let minutes = app.buttons["delay-2"]
        XCTAssertTrue(minutes.waitForExistence(timeout: 5), app.debugDescription)
        minutes.tap()
        XCTAssertTrue(poll(20) { !stop.exists }, "the delay did not stop the ring:\n\(springboard.debugDescription)")

        let time = app.descendants(matching: .any)["ring-time-Gym"].firstMatch
        XCTAssertTrue(waitFor(time, labelContaining: "Rang at "), time.label)
        XCTAssertTrue(time.label.contains("Delayed 2 min to "), time.label)
        let times = clockMinutes(time.label.components(separatedBy: "Rang at ").last ?? "")
        XCTAssertEqual(times.count, 2, time.label)
        if times.count == 2 { XCTAssertEqual((times[1] - times[0] + 1440) % 1440, 2, time.label) }
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rang at "), gymClock(app).label)
        XCTAssertTrue(gymClock(app).label.contains("rings again in 00:0"), gymClock(app).label)
        // Home at once, as Neb locks the phone after Delay. The app finishes
        // setting the moved ring in the background.
        XCUIDevice.shared.press(.home)
        if !stop.waitForExistence(timeout: 150) {
            app.activate()
            let list = app.descendants(matching: .any)["demo-system-alarms"].firstMatch
            let held = list.waitForExistence(timeout: 5) ? list.label : "no list"
            XCTFail("the delayed ring did not ring. AlarmKit holds: \(held)")
            return
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "the delayed ring"
        shot.lifetime = .keepAlways
        add(shot)
        // Gym and its step Stretch, at offset 0, ring together. iOS shows
        // one banner on top, either one (Stretch on 2 of 2 runs at 01:11 on
        // 20 December 2026).
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Gym", "Stretch")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 5), springboard.debugDescription)
        // Both of the delayed ring's alarms ring, at the same moved time.
        app.activate()
        let list = app.descendants(matching: .any)["demo-system-alarms"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), app.debugDescription)
        let alerting = list.label.components(separatedBy: "; ").filter { $0.contains(" alerting ") }
        XCTAssertEqual(alerting.count, 2, list.label)
        let rang = Set(alerting.compactMap { $0.split(separator: " ").last.map(String.init) })
        XCTAssertEqual(rang.count, 1, list.label)
        if times.count == 2, let at = rang.first { XCTAssertEqual(clockMinutes(at), [times[1]], list.label) }
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(stop.waitForExistence(timeout: 10), springboard.debugDescription)
        stopRings(springboard)
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the delayed ring")
        // Stop settles Gym, whose one step rang with it, so the alarm moves
        // to tomorrow's ring. DelayWordsTests checks "and again at" while a
        // step is still to go.
    }

    /// A delay saved before the ring cancels the planned ring: Gym does not
    /// ring at its time, rings 2 minutes later, and the screen says the
    /// planned time did not ring.
    func testADelayBeforeTheRingCancelsThePlannedRing() throws {
        executionTimeAllowance = 420
        addTeardownBlock { @MainActor in
            let cleaner = XCUIApplication()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-ring-soon", "-demo-real-alarms", "-demo-delay-minute", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let delay = app.buttons["ring-delay-Gym"]
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(delay, in: app)
        let time = app.descendants(matching: .any)["ring-time-Gym"].firstMatch
        let planned = clockMinutes(gymClock(app).label).last
        tapRow(delay, in: app)
        let minutes = app.buttons["delay-2"]
        XCTAssertTrue(minutes.waitForExistence(timeout: 5), app.debugDescription)
        minutes.tap()
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 2 min from "), time.label)
        XCTAssertTrue(time.label.contains("will not ring."), time.label)
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: ", delayed from "), gymClock(app).label)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }

        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 300) {
            if !asked && ios >= 27 { throw XCTSkip("The iOS \(ios) simulator denied alarms without asking") }
            XCTFail("the delayed ring did not ring:\n\(springboard.debugDescription)")
            return
        }
        // The first ring is the moved one: the planned minute has passed.
        let rangAt = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = (rangAt.hour ?? 0) * 60 + (rangAt.minute ?? 0)
        if let planned { XCTAssertGreaterThanOrEqual((now - planned + 1440) % 1440, 2, "Gym rang at its planned time") }
        stopRings(springboard)
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the ring")
        app.activate()
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: ", delayed from "), gymClock(app).label)
    }
}
