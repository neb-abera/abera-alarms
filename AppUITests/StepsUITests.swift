import XCTest

/// Sub-alarms under an alarm on the Alarms tab, checked off one cycle at a
/// time, with a note and a photo, and two weeks of history. Existing alarms
/// move under another as steps and separate back out. Neb asked on 2026-11-19.
/// A class of its own, so that CI runs it apart from AlarmsUITests
/// (scripts/ui-shards.sh).
@MainActor
final class StepsUITests: AlarmsUITestCase {
    private func first(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// The Alarms tab scrolled until `element` shows above the tab bar. A
    /// row behind the floating tab bar counts as hittable, and a long press
    /// there opened the Calendar tab (CI on Xcode 26.5, 2026-12-16).
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bar = app.tabBars.firstMatch
        for _ in 0..<6 {
            guard !element.isHittable || (bar.exists && element.frame.maxY > bar.frame.minY - 8) else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
    }

    private func clock(_ hour: Int, _ minute: Int) -> String {
        Calendar.current.date(from: DateComponents(hour: hour, minute: minute))!
            .formatted(date: .omitted, time: .shortened)
    }

    /// True when the simulator refused the alarms the app set without
    /// asking: the Alarms tab shows "could not be set". The iOS 27.0
    /// simulator does this (CI, 2026-11-15). Waiting out a ring that cannot
    /// come cost 3 to 4 minutes a test and ran the job past 65 minutes on
    /// 2026-11-21.
    /// Opens an alarm's steps when they are closed: they start closed on an
    /// alarm whose ring is not today. -demo-ring-soon sets Gym 2 minutes
    /// after launch, so a launch in the 2 minutes before midnight puts its
    /// ring tomorrow with its steps closed (CI, 23:59 UTC 2026-12-24).
    private func openSteps(_ app: XCUIApplication, _ label: String) {
        let toggle = app.descendants(matching: .any)["steps-toggle-\(label)"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(toggle, in: app)
        // Read once. Already open needs no second look.
        let state = toggle.value as? String
        if state == "Open" { return }
        if state == "Closed" { tapRow(toggle, in: app) }
        XCTAssertTrue(poll(5) { toggle.value as? String == "Open" }, "\(label) steps did not open")
    }

    /// Pixels in an element's screenshot that pass `color`, to see that a
    /// button draws its words. Build 234 drew Done and Skip as icons only.
    private func pixels(_ element: XCUIElement, _ color: (Int, Int, Int) -> Bool) -> Int {
        guard let image = element.screenshot().image.cgImage,
            let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data)
        else { return 0 }
        let step = image.bitsPerPixel / 8
        // Read the byte order from the image. A guessed BGRA read orange
        // (255, 159, 10) as (10, 159, 255) on CI, and green passed only
        // because green is the middle byte either way (2026-11-21).
        let little = image.bitmapInfo.contains(.byteOrder32Little)
        let alphaFirst = [.premultipliedFirst, .first, .noneSkipFirst].contains(image.alphaInfo)
        let (ri, gi, bi): (Int, Int, Int) =
            switch (little, alphaFirst) {
            case (true, true): (2, 1, 0)  // B G R A in memory
            case (true, false): (3, 2, 1)  // A B G R in memory
            case (false, true): (1, 2, 3)  // A R G B
            case (false, false): (0, 1, 2)  // R G B A
            }
        var count = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let i = y * image.bytesPerRow + x * step
                if color(Int(bytes[i + ri]), Int(bytes[i + gi]), Int(bytes[i + bi])) { count += 1 }
            }
        }
        return count
    }

    /// Scrolls a form until `element` sits above the keyboard. A step's
    /// Rings every row put the second step's time under it (2026-11-26).
    /// The form builds the row first when it is not there yet, then moves
    /// by the same short drag as `reveal` and `reach`.
    private func aboveKeyboard(_ element: XCUIElement, in app: XCUIApplication) {
        reveal(element, in: app)
        let keyboard = app.keyboards.firstMatch
        for _ in 0..<5 {
            // The predictive bar sits above the keyboard's frame, about 45 pt.
            // A field under it passed the old 8 pt check and took no tap
            // (simulator, 2026-12-19).
            guard keyboard.exists, element.exists, element.frame.maxY > keyboard.frame.minY - 60 else { return }
            nudge(app, up: true)
        }
    }

    private func alarmsRefusedUnasked(_ app: XCUIApplication, asked: Bool) -> Bool {
        !asked && app.descendants(matching: .any)["check-refused"].waitForExistence(timeout: 10)
    }

    func testAddingStepsToAnAlarmShowsThemUnderIt() {
        // 70 s on the xcode-27 runner on a normal run (CI, 2026-11-30), with
        // two fields typed and the list scrolled: 50 s short of the default.
        executionTimeAllowance = 240
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        // The label sits below the repeat rows.
        reach(app.textFields["routine-label"], in: app)
        app.textFields["routine-label"].tap()
        app.textFields["routine-label"].typeText("Get up")
        let addStep = app.buttons["add-step"]
        reach(addStep, in: app)
        addStep.tap()
        let firstLabel = app.textFields["step-label-0"]
        reach(firstLabel, in: app)
        XCTAssertTrue(firstLabel.waitForExistence(timeout: 5), app.debugDescription)
        firstLabel.tap()
        firstLabel.typeText("Take medication")
        reveal(app.textFields["step-after-0-amount"], in: app)
        XCTAssertEqual(app.textFields["step-after-0-amount"].value as? String, "5")
        reach(addStep, in: app)
        addStep.tap()
        let secondLabel = app.textFields["step-label-1"]
        reach(secondLabel, in: app)
        XCTAssertTrue(secondLabel.waitForExistence(timeout: 5), app.debugDescription)
        secondLabel.tap()
        secondLabel.typeText("Beauty care")
        let amount = app.textFields["step-after-1-amount"]
        aboveKeyboard(amount, in: app)
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        amount.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "10")
        XCTAssertEqual(amount.value as? String, "10")
        save.tap()
        openSteps(app, "Get up")

        // 06:00, then 5 minutes, then 10 more, under the alarm on the Alarms tab.
        let medication = first(app, "step-Take medication-")
        XCTAssertTrue(medication.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(medication, in: app)
        let beauty = first(app, "step-Beauty care-")
        XCTAssertTrue(beauty.exists)
        XCTAssertTrue(medication.label.contains(clock(6, 5)), medication.label)
        XCTAssertTrue(beauty.label.contains(clock(6, 15)), beauty.label)
        XCTAssertLessThan(routine(app, "Get up").frame.minY, medication.frame.minY)
        XCTAssertLessThan(medication.frame.minY, beauty.frame.minY)
        XCTAssertGreaterThan(medication.frame.minX, routine(app, "Get up").frame.minX, "indented under the alarm")
    }

    func testCheckingOffAStepInOneTapCoversThisTimeOnly() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let check = first(app, "check-Take medication-")
        XCTAssertTrue(check.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(check, in: app)
        XCTAssertEqual(check.label, "Check off Take medication")
        let checked = check.identifier
        tapRow(check, in: app)
        XCTAssertTrue(poll(5) { check.label == "Undo Take medication" }, check.label)
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(waitFor(line, labelContaining: "Done today, "), line.label)
        XCTAssertTrue(line.label.contains("Does not ring "), line.label)

        // The next time is still set.
        routine(app, "Morning").press(forDuration: 1.2)
        let open = app.buttons["open-checklist"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        // The list under the alarm shows the time under way until its steps
        // ring out, then the next. The checklist shows both: the one checked
        // off, and the other still to check.
        let checks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'check-Take medication-'"))
        XCTAssertTrue(poll(10) { checks.count == 2 }, app.debugDescription)
        XCTAssertEqual(app.buttons[checked].label, "Undo Take medication")
        let other = (0..<2).map { checks.element(boundBy: $0) }.first { $0.identifier != checked }
        XCTAssertEqual(other?.label, "Check off Take medication")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Undo puts it back.
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        tapRow(check, in: app)
        XCTAssertTrue(poll(5) { check.label == "Check off Take medication" }, check.label)
    }

    func testACheckOffKeepsItsNote() {
        // It takes about 30 s. As the second test after boot on the xcode-27
        // runner each query took 2 to 7 s and typing the note 27 s: it was
        // at 120 s with the note saved and one reopen left (CI, 2026-11-30).
        executionTimeAllowance = 240
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(line, in: app)
        tapRow(line, in: app)
        // A field that grows to several lines can read as a text view.
        let note = app.descendants(matching: .any).matching(identifier: "completion-note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
        note.tap()
        note.typeText("Lisinopril 10 mg")
        app.buttons["save-completion"].tap()
        XCTAssertTrue(waitFor(line, labelContaining: "Done today, "), line.label)

        tapRow(line, in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(poll(5) { (note.value as? String) == "Lisinopril 10 mg" }, String(describing: note.value))
    }

    func testHistoryListsEachStepWithItsNoteAndPhoto() {
        let app = launch("-demo-steps", tab: nil)
        let history = app.buttons["steps-history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10), app.debugDescription)
        history.tap()
        let tally = app.descendants(matching: .any)["tally-Take medication"].firstMatch
        XCTAssertTrue(tally.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(tally.label.contains("1 of"), tally.label)
        let earlier = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-step-Take medication-' AND label CONTAINS 'Vitamin D'")
        ).firstMatch
        for _ in 0..<4 {
            guard !earlier.exists else { break }
            app.swipeUp()
        }
        XCTAssertTrue(earlier.waitForExistence(timeout: 5), app.debugDescription)
        let missed = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-step-Beauty care-' AND label CONTAINS 'Missed'")
        ).firstMatch
        XCTAssertTrue(missed.exists, app.debugDescription)

        let photo = first(app, "history-photo-Take medication-")
        for _ in 0..<4 {
            guard !photo.isHittable else { break }
            app.swipeUp()
        }
        XCTAssertTrue(photo.waitForExistence(timeout: 5), app.debugDescription)
        tapRow(photo, in: app)
        XCTAssertTrue(app.images["history-photo-full"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// The photo comes from the Photos library through the system picker.
    func testACheckOffTakesAPhotoFromTheLibrary() {
        // The picker loads slowly on the iOS 27 simulator, after a launch
        // that took 67 s on the xcode-27 runner (CI, 2026-11-20).
        executionTimeAllowance = 240
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let line = first(app, "step-Beauty care-")
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(line, in: app)
        tapRow(line, in: app)
        let choose = app.buttons["choose-photo"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), app.debugDescription)
        choose.tap()
        // The picker runs in another process. iOS 26 lists its grid in the
        // app's tree and calls the first photo not hittable while the
        // privacy note animates. iOS 27 lists none of it and shows Loading
        // for several seconds (CI recording, 2026-11-19). Both draw the first
        // photo at the left, 72% down the screen, once loaded.
        // A library photo reads "Photo, March 30, 2018, 7:14 PM". The comma
        // keeps out the Choose Photo button's own symbol, photo.on.rectangle,
        // which a second pass found and tapped once the picker had closed.
        let picture = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'")).firstMatch
        let shown = app.images["completion-photo"]
        // The picker's first load can outlast the wait. One tap at 61 s
        // landed before the grid had drawn, nothing was picked, and the test
        // waited 30 s for a photo that never came (CI, 2026-11-30). A tap
        // at the first photo's place is tried again until a photo shows, and
        // the photo itself is tapped once the tree lists it.
        let center = CGVector(dx: 0.5, dy: 0.5)
        if picture.waitForExistence(timeout: 20) {
            picture.coordinate(withNormalizedOffset: center).tap()
            _ = shown.waitForExistence(timeout: 30)
        } else {
            for _ in 0..<4 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.72)).tap()
                if shown.waitForExistence(timeout: 15) { break }
                if picture.waitForExistence(timeout: 3) {
                    picture.coordinate(withNormalizedOffset: center).tap()
                    _ = shown.waitForExistence(timeout: 30)
                    break
                }
            }
        }
        XCTAssertTrue(shown.exists, app.debugDescription)
        app.buttons["save-completion"].tap()
        XCTAssertTrue(waitFor(line, labelContaining: "Done today, ", timeout: 10), line.label)
    }

    func testAnAlarmBecomesAStepOfAnotherAndSeparatesBack() {
        let app = launch(tab: nil)
        let weekend = routine(app, "Weekend")
        XCTAssertTrue(weekend.waitForExistence(timeout: 10))
        weekend.press(forDuration: 1.2)
        let makeStep = app.buttons["make-step-of"]
        XCTAssertTrue(makeStep.waitForExistence(timeout: 5), app.debugDescription)
        makeStep.tap()
        let wake = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake,'")).firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5), app.debugDescription)
        wake.tap()
        // iOS 27 shows the confirmation as a popover, and lists its button twice.
        let confirm = app.buttons["confirm-make-step"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
        openSteps(app, "Wake")

        let step = first(app, "step-Weekend-")
        XCTAssertTrue(step.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(step.label.contains(clock(8, 0)), step.label)
        XCTAssertTrue(waitForGone(weekend), "Weekend is no longer an alarm of its own")

        let more = first(app, "more-step-Weekend-")
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let separate = app.buttons["menu-separate-step"]
        XCTAssertTrue(separate.waitForExistence(timeout: 5), app.debugDescription)
        separate.tap()
        // The editor asks for the alarm's own time, and opens on the time it rang as a step.
        let note = app.staticTexts["separating-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(note.label.contains("Weekend is a step of Wake"), note.label)
        XCTAssertFalse(weekend.exists, "nothing changes until Save")
        app.buttons["save-routine"].tap()
        XCTAssertTrue(weekend.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(weekend.label.contains(clock(8, 0)), weekend.label)
        XCTAssertTrue(weekend.label.contains("Weekdays"), "it kept Wake's days: \(weekend.label)")
        XCTAssertTrue(waitForGone(step))
    }

    /// Neb asked on 2026-12-02 for an alarm made a step to ask for its
    /// offset from the alarm or one of its steps, and for a step to be
    /// deleted and separated from buttons in view.
    func testTheEditorMakesAnAlarmAStepASetTimeAfterAnotherAndTheStepMenuDeletesIt() {
        let app = launch(tab: nil)
        let weekend = routine(app, "Weekend")
        XCTAssertTrue(weekend.waitForExistence(timeout: 10))
        tapRow(weekend, in: app)
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        let makeStep = app.buttons["editor-make-step-of"]
        reach(makeStep, in: app)
        XCTAssertTrue(makeStep.waitForExistence(timeout: 5), app.debugDescription)
        makeStep.tap()
        let wake = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake,'")).firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5), app.debugDescription)
        wake.tap()

        // The sheet opens on the alarm's own time, 08:00.
        let after = app.buttons["make-step-after"]
        XCTAssertTrue(after.waitForExistence(timeout: 10), app.debugDescription)
        let summary = app.staticTexts["make-step-summary"]
        XCTAssertTrue(waitFor(summary, labelContaining: clock(8, 0)), summary.label)
        // A set time after Wake at 05:30: 5 minutes to start, then 12.
        after.tap()
        XCTAssertTrue(waitFor(summary, labelContaining: clock(5, 35)), summary.label)
        replace(app.textFields["make-step-by-amount"], with: "12", in: app)
        XCTAssertTrue(waitFor(summary, labelContaining: clock(5, 42)), summary.label)
        app.buttons["confirm-make-step"].firstMatch.tap()
        openSteps(app, "Wake")

        let step = first(app, "step-Weekend-")
        XCTAssertTrue(step.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(step.label.contains(clock(5, 42)), step.label)
        XCTAssertTrue(waitForGone(weekend), "Weekend is no longer an alarm of its own")

        // The button at the end of the step's row deletes it in two taps.
        let more = first(app, "more-step-Weekend-")
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let delete = app.buttons["menu-delete-step"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        delete.tap()
        XCTAssertTrue(waitForGone(step), app.debugDescription)
        XCTAssertFalse(weekend.exists, "a deleted step does not come back as an alarm")
        // Undo puts the step back in its place, at its time (#131).
        XCTAssertEqual(app.staticTexts["deleted-text"].label, "Deleted Weekend")
        app.buttons["undo-delete"].tap()
        let back = first(app, "step-Weekend-")
        XCTAssertTrue(back.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(back.label.contains(clock(5, 42)), back.label)
    }

    /// Making an alarm a step, from its editor, and separating it again
    /// each make two changes. Until 2026-12-14 the second waited on the
    /// first one's answer, and the step sheet waited on the save. Here
    /// abera.tech holds every change for 10 minutes (`-demo-held`).
    func testMakingAStepAndSeparatingItShowAtOnceWhileAberaTechHoldsThem() {
        let app = launch("-demo-held", tab: nil)
        let weekend = routine(app, "Weekend")
        XCTAssertTrue(weekend.waitForExistence(timeout: 10))
        tapRow(weekend, in: app)
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        let makeStep = app.buttons["editor-make-step-of"]
        reach(makeStep, in: app)
        XCTAssertTrue(makeStep.waitForExistence(timeout: 5), app.debugDescription)
        makeStep.tap()
        let wake = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake,'")).firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5), app.debugDescription)
        wake.tap()
        let confirm = app.buttons["confirm-make-step"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "the step sheet waited on abera.tech")
        confirm.tap()
        openSteps(app, "Wake")
        let step = first(app, "step-Weekend-")
        XCTAssertTrue(step.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(poll(10) { !weekend.exists }, "the alarm stayed until abera.tech answered")

        let more = first(app, "more-step-Weekend-")
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let separate = app.buttons["menu-separate-step"]
        XCTAssertTrue(separate.waitForExistence(timeout: 5), app.debugDescription)
        separate.tap()
        XCTAssertTrue(app.staticTexts["separating-note"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["save-routine"].tap()
        XCTAssertTrue(weekend.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(poll(10) { !step.exists }, "the step stayed until abera.tech answered")
    }

    func testTheStepMenuSeparatesAStepAfterAskingForItsTime() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let more = first(app, "more-step-Take medication-")
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let separate = app.buttons["menu-separate-step"]
        XCTAssertTrue(separate.waitForExistence(timeout: 5), app.debugDescription)
        separate.tap()
        let note = app.staticTexts["separating-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(note.label.contains("Take medication is a step of Morning"), note.label)
        XCTAssertEqual(app.textFields["routine-label"].value as? String, "Take medication")
        app.buttons["save-routine"].tap()
        let alarm = routine(app, "Take medication")
        XCTAssertTrue(alarm.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitForGone(first(app, "step-Take medication-")), "it left Morning's steps")
    }

    /// A step deleted in the editor with its button. An alarm picked as a
    /// step and then deleted there stays an alarm.
    func testTheEditorDeletesAStepWithItsButton() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        tapRow(wake, in: app)
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        let existing = app.buttons["add-existing-step"]
        reach(existing, in: app)
        XCTAssertTrue(existing.waitForExistence(timeout: 5), app.debugDescription)
        existing.tap()
        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weekend,'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 5), app.debugDescription)
        pick.tap()
        let label = app.textFields["step-label-0"]
        XCTAssertTrue(label.waitForExistence(timeout: 5), app.debugDescription)
        let delete = app.buttons["delete-step-0"]
        reach(delete, in: app)
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        delete.tap()
        XCTAssertTrue(waitForGone(label), app.debugDescription)
        app.buttons["save-routine"].tap()
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        XCTAssertTrue(routine(app, "Weekend").exists, "Weekend is still an alarm of its own")
        XCTAssertFalse(app.descendants(matching: .any)["steps-toggle-Wake"].exists, "Wake has no steps")
    }

    /// Two steps typed in one order, then Move Up puts the second first.
    /// Each keeps its own time after the item above it.
    func testMoveUpAndMoveDownChangeTheOrderOfSteps() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        reach(app.textFields["routine-label"], in: app)
        app.textFields["routine-label"].tap()
        app.textFields["routine-label"].typeText("Get up")
        let addStep = app.buttons["add-step"]
        for (at, name) in ["Take medication", "Beauty care"].enumerated() {
            reach(addStep, in: app)
            addStep.tap()
            let label = app.textFields["step-label-\(at)"]
            reach(label, in: app)
            XCTAssertTrue(label.waitForExistence(timeout: 5), app.debugDescription)
            label.tap()
            label.typeText(name)
        }
        let amount = app.textFields["step-after-1-amount"]
        aboveKeyboard(amount, in: app)
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        amount.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "10")

        // The first step cannot go up, and the last cannot go down.
        reveal(app.buttons["move-step-up-0"], in: app)
        XCTAssertFalse(app.buttons["move-step-up-0"].isEnabled)
        reveal(app.buttons["move-step-down-1"], in: app)
        XCTAssertFalse(app.buttons["move-step-down-1"].isEnabled)

        let up = app.buttons["move-step-up-1"]
        reach(up, in: app)
        XCTAssertTrue(up.isEnabled)
        up.tap()
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Beauty care")
        XCTAssertEqual(app.textFields["step-label-1"].value as? String, "Take medication")
        reveal(app.textFields["step-after-0-amount"], in: app)
        XCTAssertEqual(app.textFields["step-after-0-amount"].value as? String, "10")

        // Move Down puts it back, and Move Up again sets the order saved.
        let down = app.buttons["move-step-down-0"]
        reach(down, in: app)
        down.tap()
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Take medication")
        reach(app.buttons["move-step-up-1"], in: app)
        app.buttons["move-step-up-1"].tap()
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Beauty care")
        save.tap()
        openSteps(app, "Get up")

        // 06:00, Beauty care 10 minutes later, then Take medication 5 more.
        let beauty = first(app, "step-Beauty care-")
        XCTAssertTrue(beauty.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(beauty, in: app)
        let medication = first(app, "step-Take medication-")
        XCTAssertTrue(medication.exists)
        XCTAssertTrue(beauty.label.contains(clock(6, 10)), beauty.label)
        XCTAssertTrue(medication.label.contains(clock(6, 15)), medication.label)
        XCTAssertLessThan(beauty.frame.minY, medication.frame.minY)

        // The step's button on the Alarms tab moves it back up.
        let more = first(app, "more-step-Take medication-")
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let menuUp = app.buttons["menu-move-step-up"]
        XCTAssertTrue(menuUp.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["menu-move-step-down"].exists, "the last step offers no Move Down")
        menuUp.tap()
        let medicationFirst = first(app, "step-Take medication-")
        XCTAssertTrue(poll(10) { medicationFirst.label.contains(self.clock(6, 5)) }, medicationFirst.label)
        let beautyAfter = first(app, "step-Beauty care-")
        XCTAssertTrue(beautyAfter.label.contains(clock(6, 15)), beautyAfter.label)
        XCTAssertLessThan(medicationFirst.frame.minY, beautyAfter.frame.minY)
    }

    /// Neb asked on 2026-12-13 to drag a step by holding it. The step
    /// keeps its own time after the item above it.
    func testHoldingAStepDragsItToAnotherPlace() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let beauty = first(app, "step-Beauty care-")
        XCTAssertTrue(beauty.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(beauty, in: app)
        let medication = first(app, "step-Take medication-")
        XCTAssertTrue(medication.exists)
        XCTAssertLessThan(medication.frame.minY, beauty.frame.minY)

        // Held until the row lifts, dragged slowly into the step above it,
        // and held there before the drop, as a finger does. A quick drag
        // with no hold left the order alone on iOS 26.5 and 27. Dropped
        // above the first step, the row left the alarm's steps and iOS put
        // it back (CI probe, 2026-12-14).
        let from = beauty.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = medication.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 1.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.6)

        let beautyFirst = first(app, "step-Beauty care-")
        XCTAssertTrue(poll(10) { beautyFirst.label.contains(self.clock(6, 5)) }, beautyFirst.label)
        let medicationAfter = first(app, "step-Take medication-")
        XCTAssertTrue(medicationAfter.label.contains(clock(6, 10)), medicationAfter.label)
        XCTAssertLessThan(beautyFirst.frame.minY, medicationAfter.frame.minY)
    }

    /// A quick scroll that starts on a step leaves the order alone. Only a
    /// still hold lifts a step on this list (Neb, 2026-12-13).
    func testAQuickScrollFromAStepMovesNoStep() {
        let app = launch("-demo-steps", tab: nil)
        openSteps(app, "Morning")
        let beauty = first(app, "step-Beauty care-")
        XCTAssertTrue(beauty.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(beauty, in: app)
        let list = app.collectionViews.firstMatch
        beauty.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
        sleep(1)
        let beautyAfter = first(app, "step-Beauty care-")
        scrollTo(beautyAfter, in: app)
        let medication = first(app, "step-Take medication-")
        XCTAssertTrue(medication.exists, app.debugDescription)
        XCTAssertLessThan(medication.frame.minY, beautyAfter.frame.minY, "a scroll moved a step")
        XCTAssertTrue(beautyAfter.label.contains(clock(6, 10)), beautyAfter.label)
    }

    /// Neb saw a lag between a tap and the screen on 2026-12-13: each
    /// showed only after a sync with abera.tech. The demo server here
    /// answers after 8 s, and one tap's sync takes two answers or more,
    /// so the screen changing within 8 s did not wait on it.
    func testACheckOffAndDoneShowAtOnceOnASlowConnection() {
        let app = launch("-demo-slow", "-demo-ring-soon", tab: nil)
        let check = first(app, "check-Stretch-")
        XCTAssertTrue(check.waitForExistence(timeout: 30), app.debugDescription)
        scrollTo(check, in: app)
        XCTAssertTrue(poll(20) { check.label == "Check off Stretch" }, check.label)
        tapRow(check, in: app)
        XCTAssertTrue(poll(8) { check.label == "Undo Stretch" }, "the check-off waited on the server: \(check.label)")

        let done = app.buttons["ring-done-Gym"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        tapRow(done, in: app)
        let mark = app.descendants(matching: .any)["ring-mark-Gym"].firstMatch
        XCTAssertTrue(
            poll(8) { mark.exists && mark.label.contains("Done for") },
            "Done waited on the server: \(app.debugDescription)")
        // The answers arrive over the next 40 s or so and keep what the
        // screen showed: the mark never leaves.
        XCTAssertFalse(
            poll(45) { !(mark.exists && mark.label.contains("Done for")) },
            "a late answer took the mark off: \(app.debugDescription)")
    }

    /// A swipe deletes an alarm in one tap, and Undo brings it back with
    /// its steps. In build 335 the swipe took an alarm and its step with no
    /// way back (2026-12-15).
    func testUndoBringsBackADeletedAlarmWithItsSteps() {
        let app = launch("-demo-steps", tab: nil)
        let morning = routine(app, "Morning")
        XCTAssertTrue(morning.waitForExistence(timeout: 10), app.debugDescription)
        openSteps(app, "Morning")
        XCTAssertTrue(first(app, "step-Take medication-").waitForExistence(timeout: 10), app.debugDescription)
        let delete = app.buttons["Delete"].firstMatch
        for _ in 0..<2 {
            guard morning.exists, !delete.exists else { break }
            morning.swipeLeft()
            _ = poll(3) { delete.exists || !morning.exists }
        }
        if delete.exists { delete.tap() }
        XCTAssertTrue(waitForGone(morning), "Morning stayed")
        let undo = app.buttons["undo-delete"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["deleted-text"].label.contains("Deleted Morning"))
        undo.tap()
        XCTAssertTrue(morning.waitForExistence(timeout: 10), "Undo did not bring Morning back")
        openSteps(app, "Morning")
        XCTAssertTrue(first(app, "step-Take medication-").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waitForGone(undo))
    }

    /// Done leaves the alarm where it was, so Undo is where the tap was.
    /// In build 335 Done moved Gym below the alarms that ring before its
    /// next ring, out of view (2026-12-15).
    func testDoneLeavesTheAlarmWhereItWasWithUndo() {
        let app = launch("-demo-ring-soon", tab: nil)
        let done = app.buttons["ring-done-Gym"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(done, in: app)
        let before = done.frame
        tapRow(done, in: app)
        let undo = app.buttons["ring-undo-Gym"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(undo.isHittable, "Undo is out of view")
        XCTAssertLessThan(abs(undo.frame.midY - before.midY), 80, "the alarm moved: \(before) to \(undo.frame)")
    }

    /// Switching an alarm off leaves it where it was until the next sync,
    /// so a second tap lands on the same switch. In build 408 the row went
    /// to the bottom at once, the next alarm's switch slid under the
    /// finger, and a second tap turned off Neb's water grass (2026-12-19).
    func testSwitchingAnAlarmOffLeavesItWhereItWas() {
        let app = launch("-demo-ring-soon", tab: nil)
        let gym = app.switches["routine-switch-Gym"]
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)
        let before = gym.frame
        tapRow(gym.switches.firstMatch, in: app, at: CGVector(dx: 0.5, dy: 0.5))
        XCTAssertTrue(poll(15) { (gym.value as? String) == "0" }, "Gym did not switch off")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertLessThan(abs(gym.frame.midY - before.midY), 20, "Gym moved: \(before) to \(gym.frame)")
        // Saved to abera.tech goes away and Rings in does not come back, so
        // the row is a line shorter. The switch stays on the time. When it
        // was centered on the row, it rose and a slow CI runner's second tap
        // landed on its edge (2026-12-19).
        XCTAssertTrue(waitForGone(app.descendants(matching: .any)["routine-sync-Gym"]), "Saved to abera.tech stayed")
        XCTAssertLessThan(abs(gym.frame.midY - before.midY), 2, "the switch moved: \(before) to \(gym.frame)")
        // The second tap goes where the finger was, as Neb's did.
        let spot = gym.switches.firstMatch.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: spot.midX, dy: before.midY)).tap()
        XCTAssertTrue(poll(15) { (gym.value as? String) == "1" }, "the second tap missed Gym")
    }

    /// One line under the label at a time. Switching Gym off swapped Rings in
    /// for Set on this phone, and the going line drew over the coming one in
    /// the same place for a moment (simulator, 2026-12-21). A line on its way
    /// out has no accessibility element, so the test reads the screen: while
    /// the sync line shows, the gap between its icon and its words is blank,
    /// and Rings in had letters there.
    func testOneLineUnderAnAlarmAtATime() {
        // The slow demo answers after 8 s, so the sync line holds still to be measured.
        let app = launch("-demo-ring-soon", "-demo-slow", tab: nil)
        let gym = app.switches["routine-switch-Gym"]
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)
        let sync = app.descendants(matching: .any)["routine-sync-Gym"]
        for (step, on) in [("off", "0"), ("on", "1")] {
            tapRow(gym.switches.firstMatch, in: app, at: CGVector(dx: 0.5, dy: 0.5))
            // Every frame the screen gives in the first 1.5 s, before any query waits for the app.
            var shots: [XCUIScreenshot] = []
            let end = Date().addingTimeInterval(1.5)
            while Date() < end { shots.append(XCUIScreen.main.screenshot()) }
            XCTAssertTrue(poll(15) { (gym.value as? String) == on }, "Gym did not switch \(step)")
            if step == "off" {
                XCTAssertTrue(sync.waitForExistence(timeout: 5), "no sync line after switching \(step)")
                let line = sync.frame
                // On its first line the sync line draws an icon, a gap from
                // about 20 to 38 pt, then its words. Rings in has ink in that
                // gap. The line takes one line or two, as the name column allows.
                let first = min(line.height, 22)
                let gap = CGRect(x: line.minX + 24, y: line.minY + 2, width: 10, height: first - 4)
                let words = CGRect(x: line.minX + 40, y: line.minY + 2, width: 40, height: first - 4)
                let ink = shots.map { Self.darkness($0, gap) }
                let peak = ink.max() ?? 0
                let showing = shots.indices.filter { ink[$0] * 10 <= peak && Self.inked(shots[$0], words) }
                XCTAssertFalse(showing.isEmpty, "no frame in the first 1.5 s showed the sync line")
                if let shown = showing.first {
                    keep(shots[shown], "sync line, frame \(shown) of \(shots.count)")
                }
                // Rings in is all there or gone. A frame with part of it drew
                // both lines at once, as the crossfade fixed on 2026-12-21 did.
                for (index, value) in ink.enumerated() where value * 5 > peak && value * 5 < peak * 4 {
                    keep(shots[index], "two lines, frame \(index) of \(shots.count)")
                    XCTFail("Rings in drew under the sync line after switching \(step), frame \(index)")
                    break
                }
            }
            XCTAssertTrue(poll(20) { !sync.exists }, "the sync line stayed")
            keep(XCUIScreen.main.screenshot(), "switched \(step), saved")
        }
    }

    /// Whether any pixel in the rect, in points, is darker than the card.
    private static func inked(_ shot: XCUIScreenshot, _ rect: CGRect) -> Bool {
        darkness(shot, rect) > 0
    }

    /// How much ink the rect holds: for each pixel darker than the card,
    /// how far below white it is.
    private static func darkness(_ shot: XCUIScreenshot, _ rect: CGRect) -> Int {
        guard let image = shot.image.cgImage else { return 0 }
        let scale = shot.image.scale
        let box = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
        ).integral
        guard let crop = image.cropping(to: box) else { return 0 }
        let width = crop.width
        let height = crop.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return 0 }
        return stride(from: 0, to: pixels.count, by: 4).reduce(0) { (total: Int, i: Int) -> Int in
            let level: Int = (Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])) / 3
            return level < 200 ? total + 255 - level : total
        }
    }

    private func keep(_ shot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A delayed ring stays where it is when abera.tech answers. In build
    /// 335 the list moved about 20 pt at the answer (2026-12-15).
    func testTheListHoldsStillWhenADelayIsAnswered() {
        executionTimeAllowance = 300
        let app = launch("-demo-ring-soon", "-demo-slow", tab: nil)
        let delay = app.buttons["ring-delay-Gym"]
        XCTAssertTrue(delay.waitForExistence(timeout: 30), app.debugDescription)
        scrollTo(delay, in: app)
        tapRow(delay, in: app)
        let fifteen = app.buttons["delay-15"]
        XCTAssertTrue(fifteen.waitForExistence(timeout: 5), app.debugDescription)
        fifteen.tap()
        let time = routine(app, "Gym")
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed", timeout: 5), time.label)
        let gym = routine(app, "Gym")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let before = (gym.frame, time.frame)
        // The slow demo answers after 8 s.
        RunLoop.current.run(until: Date().addingTimeInterval(12))
        XCTAssertEqual(gym.frame.minY, before.0.minY, accuracy: 2, "Gym moved at the answer")
        XCTAssertEqual(time.frame.minY, before.1.minY, accuracy: 2, "the ring moved at the answer")
    }

    func testAStepsButtonsFitAtAccessibilityLargeText() {
        executionTimeAllowance = 300
        let app = launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL", tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        let addStep = app.buttons["add-step"]
        reach(addStep, in: app)
        addStep.tap()
        reach(addStep, in: app)
        addStep.tap()
        let width = app.windows.firstMatch.frame.width
        for id in ["move-step-up-1", "move-step-down-0", "delete-step-1"] {
            let button = app.buttons[id]
            reveal(button, in: app)
            XCTAssertTrue(button.exists, "\(id) is missing\n\(app.debugDescription)")
            XCTAssertGreaterThanOrEqual(button.frame.minX, 0, "\(id) is cut off")
            XCTAssertLessThanOrEqual(button.frame.maxX, width, "\(id) is cut off")
        }
    }

    func testTheEditorAddsAnExistingAlarmAsAStep() {
        let app = launch(tab: nil)
        let wake = routine(app, "Wake")
        XCTAssertTrue(wake.waitForExistence(timeout: 10))
        tapRow(wake, in: app)
        let existing = app.buttons["add-existing-step"]
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        // The form builds only the rows on screen. With the repeat rows
        // above it, Add Step is the last one built when the editor opens
        // (CI, 2026-11-25), so scroll before looking.
        reach(existing, in: app)
        XCTAssertTrue(existing.waitForExistence(timeout: 5), app.debugDescription)
        existing.tap()
        let weekend = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weekend,'")).firstMatch
        XCTAssertTrue(weekend.waitForExistence(timeout: 5), app.debugDescription)
        weekend.tap()
        XCTAssertEqual(app.textFields["step-label-0"].value as? String, "Weekend")
        app.buttons["save-routine"].tap()
        openSteps(app, "Wake")

        let step = first(app, "step-Weekend-")
        XCTAssertTrue(step.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(step.label.contains(clock(8, 0)), step.label)
        XCTAssertTrue(waitForGone(routine(app, "Weekend")))
    }

    /// Steps ring as alarms through iOS. Skip me, checked off in the app,
    /// stays silent. Take medication rings at the same minute and stops on
    /// Stop.
    func testAStepRingsThroughIOSAndACheckedOffStepDoesNot() throws {
        // The step rings up to 2 minutes after launch, past the default allowance of 2 minutes.
        executionTimeAllowance = 300
        // A step that rings keeps ringing until it is stopped, as it should.
        // A run that failed before Stop left one ringing, and the Lock Screen
        // tests after it found no workout card (CI, 2026-11-20). Pass or
        // fail, every real alarm goes when this test ends.
        addTeardownBlock { @MainActor in
            let cleaner = aberaAlarms()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-step-soon", "-demo-real-alarms", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let skip = first(app, "check-Skip me-")
        XCTAssertTrue(skip.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(skip, in: app)
        let medication = first(app, "step-Take medication-")
        XCTAssertTrue(medication.label.contains("Rings "), medication.label)
        tapRow(skip, in: app)
        XCTAssertTrue(poll(5) { skip.label == "Undo Skip me" }, skip.label)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }

        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 150) {
            // As the timer test found: the iOS 27.0 simulator denies alarms
            // with no prompt. The ring runs on the iOS 26.5 simulator.
            if !asked && ios >= 27 { throw XCTSkip("The iOS \(ios) simulator denied alarms without asking") }
            XCTFail("the step did not ring:\n\(springboard.debugDescription)")
            return
        }
        let alert = springboard.debugDescription
        XCTAssertTrue(alert.contains("Take medication"), alert)
        XCTAssertFalse(alert.contains("Skip me"), alert)
        // The alert can move between finding Stop and the tap. Tap it while it shows.
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the ring")
        // Nothing else rings for this minute.
        XCTAssertFalse(stop.waitForExistence(timeout: 10), springboard.debugDescription)
    }

    /// Opens a step's menu and taps Rename: the name becomes a field on
    /// the row with the keyboard up and the old name in it.
    private func startRename(_ app: XCUIApplication, _ step: String) -> XCUIElement {
        let more = first(app, "more-step-\(step)-")
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let rename = app.buttons["menu-rename-step"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5), app.debugDescription)
        rename.tap()
        let field = first(app, "rename-field-\(step)-")
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the field took no focus")
        XCTAssertEqual(field.value as? String, step)
        return field
    }

    /// Rename in a step's ⋯ menu makes its name a field on the row, and
    /// Return saves it. The name reaches abera.tech and holds across a
    /// relaunch. Neb chose the menu on 2026-12-19.
    func testRenameInTheStepsMenuRenamesItOnItsRow() {
        let app = launch("-demo-ring-soon", "-demo-keep-fresh", tab: nil)
        openSteps(app, "Gym")
        let field = startRename(app, "Stretch")
        erase(field, thenType: "Stretch calves\n")
        let renamed = first(app, "step-Stretch calves-")
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(waitForGone(app.keyboards.firstMatch))
        XCTAssertFalse(first(app, "step-Stretch-").exists, app.debugDescription)

        // abera.tech has the name: it comes back after a relaunch.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        app.terminate()
        app.launchArguments = ["-demo", "-demo-keep"]
        app.launch()
        open("Alarms", in: app)
        XCTAssertTrue(routine(app, "Gym").waitForExistence(timeout: 15), app.debugDescription)
        openSteps(app, "Gym")
        XCTAssertTrue(first(app, "step-Stretch calves-").waitForExistence(timeout: 10), app.debugDescription)
    }

    /// A blank name keeps the old one and sends nothing.
    func testABlankNameKeepsTheStepsName() {
        let app = launch("-demo-ring-soon", tab: nil)
        openSteps(app, "Gym")
        let field = startRename(app, "Stretch")
        erase(field, thenType: "\n")
        XCTAssertTrue(first(app, "step-Stretch-").waitForExistence(timeout: 5), app.debugDescription)
    }

    /// The page a tap on a step opens has the step's name as a field at
    /// its top. A changed name is kept whether the page closes on Check
    /// Off or on Cancel. Neb asked on 2026-12-19.
    func testTheStepsPageRenamesTheStep() {
        let app = launch("-demo-ring-soon", tab: nil)
        openSteps(app, "Gym")
        let step = first(app, "step-Stretch-")
        XCTAssertTrue(step.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(step, in: app)
        tapRow(step, in: app)
        let name = app.textFields["step-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "Stretch")
        XCTAssertTrue(app.buttons["save-completion"].exists, "Check Off is gone from the page")
        replace(name, with: "Stretch hips", in: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(first(app, "step-Stretch hips-").waitForExistence(timeout: 5), app.debugDescription)
    }

    /// Each step says Rang, Coming, or Done, in orange, blue, or green, and
    /// an alarm that has rung with steps left says Rang in orange. Neb
    /// asked on 2026-11-23 to tell rung from coming at a glance.
    func testStepsShowRangComingAndDoneInColor() {
        let app = launch("-demo-step-rang", tab: nil)
        let floss = routine(app, "Floss")
        XCTAssertTrue(floss.waitForExistence(timeout: 10), app.debugDescription)
        let flossClock = ringClock(app, "Floss")
        XCTAssertTrue(waitFor(flossClock, labelContaining: "Rang,"), app.debugDescription)
        openSteps(app, "Floss")
        let brush = first(app, "step-Brush-")
        let rinse = first(app, "step-Rinse-")
        XCTAssertTrue(brush.waitForExistence(timeout: 5), app.debugDescription)
        scrollTo(rinse, in: app)
        XCTAssertTrue(brush.label.contains("Brush, Rang, "), brush.label)
        XCTAssertTrue(rinse.label.contains("Rinse, Coming, "), rinse.label)
        let orange: (Int, Int, Int) -> Bool = { r, g, b in r > 180 && g > 90 && g < 190 && b < 90 }
        let blue: (Int, Int, Int) -> Bool = { r, g, b in b > 180 && b > r + 80 && b > g + 30 }
        let green: (Int, Int, Int) -> Bool = { r, g, b in g > 150 && g > r + 50 && g > b + 50 }
        XCTAssertGreaterThan(pixels(brush, orange), 40, "Rang draws no orange")
        XCTAssertGreaterThan(pixels(rinse, blue), 40, "Coming draws no blue")
        XCTAssertGreaterThan(pixels(flossClock, orange), 40, "the rung alarm draws no orange")

        tapRow(first(app, "check-Brush-"), in: app)
        XCTAssertTrue(waitFor(brush, labelContaining: "Brush, Done, "), brush.label)
        XCTAssertGreaterThan(pixels(brush, green), 40, "Done draws no green")
        XCTAssertEqual(pixels(brush, orange), 0, "a checked-off step still draws orange")
    }

    // MARK: Done and Skip for one ring

    private func gymClock(_ app: XCUIApplication) -> XCUIElement { ringClock(app, "Gym") }

    func testDoneTakesTheComingRingOffAndUndoPutsItBack() {
        let app = launch("-demo-ring-soon", tab: nil)
        let done = app.buttons["ring-done-Gym"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(done, in: app)
        XCTAssertTrue(gymClock(app).label.contains("Rings in 00:0"), gymClock(app).label)
        tapRow(done, in: app)

        let mark = app.descendants(matching: .any)["ring-mark-Gym"].firstMatch
        XCTAssertTrue(waitFor(mark, labelContaining: "Done for"), app.debugDescription)
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rings in 1 day"), gymClock(app).label)
        // Done is done as it stands, Stretch still open (Neb, 2026-12-23):
        // the list moves to tomorrow's ring, whose steps start closed, and
        // today's Stretch is neither listed nor Coming.
        let toggle = app.descendants(matching: .any)["steps-toggle-Gym"].firstMatch
        XCTAssertTrue(poll(10) { toggle.value as? String == "Closed" }, app.debugDescription)
        openSteps(app, "Gym")
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        let today = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        XCTAssertFalse(first(app, "check-Stretch-").identifier.contains(today), app.debugDescription)

        tapRow(app.buttons["ring-undo-Gym"], in: app)
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rings in 00:"), gymClock(app).label)
        // Today's ring is open again: its mark goes, and Done and Skip are for it.
        XCTAssertTrue(poll(5) { !mark.exists }, app.debugDescription)
        XCTAssertTrue(app.buttons["ring-done-Gym"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testSkipTakesTheRingAndItsStepsToTomorrow() {
        let app = launch("-demo-ring-soon", tab: nil)
        let skip = app.buttons["ring-skip-Gym"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(skip, in: app)
        let today = first(app, "check-Stretch-").identifier
        let time = routine(app, "Gym")
        let skippedTime = time.label
        tapRow(skip, in: app)
        let mark = app.descendants(matching: .any)["ring-mark-Gym"].firstMatch
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"), app.debugDescription)
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rings in 1 day"), gymClock(app).label)
        // Tomorrow's ring offers Done, Skip, and Delay under the mark, a
        // day off. Neb had only the mark and its Undo on 2026-12-14.
        XCTAssertTrue(poll(5) { time.exists && time.label != skippedTime }, "\(skippedTime) \(time.label)")
        // Option C (2026-12-21): its menu holds them, and the buttons stay
        // on the ring under way or next.
        XCTAssertTrue(app.buttons["ring-undo-Gym"].exists, app.debugDescription)
        let more = app.buttons["routine-Gym-more"]
        scrollTo(more, in: app)
        more.tap()
        for id in ["menu-done", "menu-skip", "menu-delay"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5), "\(id)\n\(app.debugDescription)")
        }
        // A tap above the list closes the menu. The status bar takes no tap.
        closeMenu(in: app)
        XCTAssertTrue(waitForGone(app.buttons["menu-done"]), app.debugDescription)
        // The list moves to tomorrow's ring, whose steps start closed.
        let toggle = app.descendants(matching: .any)["steps-toggle-Gym"].firstMatch
        XCTAssertTrue(poll(10) { toggle.value as? String == "Closed" }, app.debugDescription)
        openSteps(app, "Gym")
        XCTAssertNotEqual(first(app, "check-Stretch-").identifier, today)
    }

    // MARK: Delay one ring

    /// Opens Delay for an alarm: the button on the ring under way or next,
    /// or the alarm's ⋯ menu on any other (option C, 2026-12-21).
    private func openDelay(_ label: String, in app: XCUIApplication) {
        let button = app.buttons["ring-delay-\(label)"]
        if button.exists {
            scrollTo(button, in: app)
            tapRow(button, in: app)
            return
        }
        let more = app.buttons["routine-\(label)-more"]
        scrollTo(more, in: app)
        tapRow(more, in: app)
        let item = app.buttons["menu-delay"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
        item.tap()
    }

    /// Delay moves a coming ring and its step later, and Ring as planned
    /// puts them back. Neb asked on 2026-11-23, to do his morning routine
    /// after his workout.
    func testDelayMovesTheRingAndItsStepsAndCanBeUndone() throws {
        let app = launch("-demo-ring-soon", tab: nil)
        // Gym rings 2 minutes after launch. In the 2 minutes before midnight
        // that ring is tomorrow, its steps start closed, and Delay is no
        // button on the row: main failed here twice at 23:59 UTC (CI run
        // 51683225797, 2026-12-24). -demo-now will pin the clock once the
        // app reads AppClock everywhere. Until then the test skips there.
        let clock = ringClock(app, "Gym")
        XCTAssertTrue(clock.waitForExistence(timeout: 10), app.debugDescription)
        try XCTSkipIf(clock.label.contains("tomorrow"), "Gym's ring is tomorrow: \(clock.label)")
        let delay = app.buttons["ring-delay-Gym"]
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        openSteps(app, "Gym")
        scrollTo(delay, in: app)
        let stretch = first(app, "step-Stretch-")
        let stamp = stretch.identifier
        let before = stretch.label
        tapRow(delay, in: app)
        let thirty = app.buttons["delay-30"]
        XCTAssertTrue(thirty.waitForExistence(timeout: 5), app.debugDescription)
        thirty.tap()

        let time = routine(app, "Gym")
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 30 min"), time.label)
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rings in 00:3"), gymClock(app).label)
        // The step moves with it and is still this ring's.
        XCTAssertTrue(poll(5) { first(app, "step-Stretch-").label != before }, before)
        XCTAssertEqual(first(app, "step-Stretch-").identifier, stamp)
        XCTAssertTrue(app.buttons["ring-done-Gym"].exists, app.debugDescription)

        openDelay("Gym", in: app)
        let back = app.buttons["delay-clear"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription)
        back.tap()
        XCTAssertTrue(waitFor(gymClock(app), labelContaining: "Rings in 00:0"), gymClock(app).label)
        XCTAssertTrue(poll(5) { !time.label.contains("Delayed") }, time.label)
        XCTAssertTrue(poll(5) { first(app, "step-Stretch-").label == before }, first(app, "step-Stretch-").label)
    }

    /// Delay takes a typed number and a unit past 3 hours, and a second
    /// delay adds to the first. Neb asked on 2026-11-26, when the menu
    /// stopped at 3 hours.
    func testATypedDelayPassesThreeHoursAndAddsToTheFirst() {
        let app = launch("-demo-ring-soon", tab: nil)
        let delay = app.buttons["ring-delay-Gym"]
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(delay, in: app)
        tapRow(delay, in: app)
        let amount = app.textFields["delay-span-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(amount.value as? String, "30")
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        amount.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "300")
        let preview = app.staticTexts["delay-preview"]
        XCTAssertTrue(poll(5) { preview.label.hasPrefix("Rings ") }, preview.label)
        app.buttons["delay-save"].tap()

        let time = routine(app, "Gym")
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 5 h"), time.label)

        openDelay("Gym", in: app)
        let day = app.buttons["delay-1440"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), app.debugDescription)
        day.tap()
        // A ring delayed past 12 hours keeps its row, lower in the list.
        XCTAssertTrue(time.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(time, in: app)
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 1 day 5 h"), time.label)

        // Past 7 days in all, the sheet says how much is left and saves nothing.
        openDelay("Gym", in: app)
        let more = app.textFields["delay-span-amount"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        more.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "9000")
        let problem = app.staticTexts["delay-problem"]
        XCTAssertTrue(problem.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(problem.label.contains("5 days 19 h more"), problem.label)
        XCTAssertFalse(app.buttons["delay-save"].isEnabled)
        app.buttons["delay-cancel"].tap()
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 1 day 5 h"), time.label)
    }

    /// A step rings every other day once its editor says 2, and keeps it.
    /// Neb asked on 2026-11-26 for one night routine with tretinoin and
    /// night serum on alternate nights.
    func testAStepEveryOtherDayKeepsItsDaysAndFirstDay() {
        let app = launch(tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10))
        app.buttons["add-routine"].tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        // The label, the steps, and a step's rows sit below the repeat rows:
        // the form builds each only once it is scrolled to.
        reach(app.textFields["routine-label"], in: app)
        app.textFields["routine-label"].tap()
        app.textFields["routine-label"].typeText("Night")
        let addStep = app.buttons["add-step"]
        reach(addStep, in: app)
        addStep.tap()
        let label = app.textFields["step-label-0"]
        reach(label, in: app)
        XCTAssertTrue(label.waitForExistence(timeout: 5), app.debugDescription)
        label.tap()
        label.typeText("Tretinoin")
        let every = app.textFields["step-every-0-amount"]
        reveal(every, in: app)
        XCTAssertEqual(every.value as? String, "1", "an empty field shows a grey 1")
        XCTAssertFalse(app.datePickers["step-every-0-from"].exists)
        aboveKeyboard(every, in: app)
        every.tap()
        every.typeText("2")
        XCTAssertEqual(every.value as? String, "2")
        reveal(app.datePickers["step-every-0-from"], in: app)
        XCTAssertTrue(app.datePickers["step-every-0-from"].waitForExistence(timeout: 5), app.debugDescription)
        save.tap()

        let night = routine(app, "Night")
        XCTAssertTrue(night.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(night, in: app)
        edit("Night", in: app)
        let reopened = app.textFields["step-every-0-amount"]
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        reveal(reopened, in: app)
        XCTAssertTrue(reopened.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(reopened.value as? String, "2")
        reveal(app.datePickers["step-every-0-from"], in: app)
        XCTAssertTrue(app.datePickers["step-every-0-from"].exists, app.debugDescription)
    }

    /// One alarm holds both nights. The step of this ring has a circle, and
    /// the step of the other night is listed with the day it rings next.
    /// The count is of this ring only. Neb said on 2026-11-29 that he
    /// could not see his tretinoin and serum routines had become one.
    func testTheStepOfTheOtherNightIsListedUnderTheSameAlarm() {
        let app = launch("-demo-alternate", tab: nil)
        let night = routine(app, "Night")
        XCTAssertTrue(night.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(night, in: app)
        openSteps(app, "Night")
        scrollTo(night, in: app)
        XCTAssertTrue(night.label.contains("0 of 3 done"), night.label)
        // The list builds only the rows near the screen: each name is
        // looked for as the list scrolls, and kept once seen.
        var rings: Set<String> = []
        var rests: Set<String> = []
        for _ in 0..<8 {
            for name in ["Tretinoin", "Night serum"] {
                if first(app, "step-\(name)-").exists { rings.insert(name) }
                if first(app, "resting-step-\(name)-").exists { rests.insert(name) }
            }
            if !rests.isEmpty { break }
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertEqual(rings.count, 1, app.debugDescription)
        XCTAssertEqual(rests.count, 1, app.debugDescription)
        XCTAssertTrue(rings.isDisjoint(with: rests))
        let resting = first(app, "resting-step-\(rests.first ?? "")-")
        XCTAssertTrue(resting.label.contains("Not this time. Every 2 days. Its next day is "), resting.label)
        // It has no circle to check off.
        XCTAssertFalse(first(app, "check-\(rests.first ?? "")-").exists)
        // It sits inside the screen at his text size too.
        XCTAssertLessThanOrEqual(resting.frame.maxX, app.windows.firstMatch.frame.width)
        // Its button moves, separates, or deletes it like any step.
        let more = first(app, "more-resting-step-\(rests.first ?? "")-")
        XCTAssertTrue(more.exists, app.debugDescription)
        XCTAssertLessThanOrEqual(more.frame.maxX, app.windows.firstMatch.frame.width)
        tapRow(more, in: app)
        let up = app.buttons["menu-move-step-up"]
        let down = app.buttons["menu-move-step-down"]
        XCTAssertTrue(up.waitForExistence(timeout: 5) || down.exists, app.debugDescription)
    }

    /// A ring that has rung, delayed, rings again through iOS at its new
    /// time. Pills rang at launch's minute, with its steps 2 minutes on.
    func testADelayedRingRingsAgainThroughIOS() throws {
        executionTimeAllowance = 300
        addTeardownBlock { @MainActor in
            let cleaner = aberaAlarms()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-step-soon", "-demo-real-alarms", "-demo-delay-minute", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let delay = app.buttons["ring-delay-Pills"]
        XCTAssertTrue(delay.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(delay, in: app)
        tapRow(delay, in: app)
        let minute = app.buttons["delay-2"]
        XCTAssertTrue(minute.waitForExistence(timeout: 5), app.debugDescription)
        minute.tap()
        let time = routine(app, "Pills")
        XCTAssertTrue(waitFor(time, labelContaining: "Delayed 2 min"), time.label)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }

        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 150) {
            if !asked && ios >= 27 { throw XCTSkip("The iOS \(ios) simulator denied alarms without asking") }
            XCTFail("the delayed ring did not ring:\n\(springboard.debugDescription)")
            return
        }
        XCTAssertTrue(springboard.debugDescription.contains("Pills"), springboard.debugDescription)
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the ring")
    }

    /// An alarm every minute rings through iOS, stops on Stop, and rings
    /// again a minute later: each ring is its own alarm, and the next is set.
    func testAnIntervalAlarmRingsThroughIOSAndItsNextRingRingsToo() throws {
        // The first ring comes up to 2 minutes 20 s after launch, the second a minute after it.
        executionTimeAllowance = 360
        addTeardownBlock { @MainActor in
            let cleaner = aberaAlarms()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let app = launch("-demo-interval-soon", "-demo-real-alarms", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let water = routine(app, "Water")
        XCTAssertTrue(water.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(water.label.contains("Water, Every minute"), water.label)
        XCTAssertTrue(waitFor(ringClock(app, "Water"), labelContaining: "Rings in 00:0"), app.debugDescription)
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }

        let ios = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        if !stop.waitForExistence(timeout: 170) {
            if !asked && ios >= 27 { throw XCTSkip("The iOS \(ios) simulator denied alarms without asking") }
            XCTFail("the interval alarm did not ring:\n\(springboard.debugDescription)")
            return
        }
        XCTAssertTrue(springboard.debugDescription.contains("Water"), springboard.debugDescription)
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the first ring")

        // The ring a minute on is a separate alarm, set before the first rang.
        XCTAssertTrue(
            stop.waitForExistence(timeout: 90), "the next ring did not ring:\n\(springboard.debugDescription)")
        XCTAssertTrue(springboard.debugDescription.contains("Water"), springboard.debugDescription)
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertTrue(poll(15) { !stop.exists }, "Stop did not end the second ring")
    }

    func testDoneAndSkipAreInTheAlarmsMenu() {
        let app = launch("-demo-ring-soon", tab: nil)
        let gym = routine(app, "Gym")
        XCTAssertTrue(gym.waitForExistence(timeout: 10))
        scrollTo(gym, in: app)
        gym.press(forDuration: 1.2)
        let skip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Skip '")).firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Done for '")).firstMatch.exists)
        skip.tap()
        let mark = app.descendants(matching: .any)["ring-mark-Gym"].firstMatch
        XCTAssertTrue(waitFor(mark, labelContaining: "Skipped"), app.debugDescription)
    }

    /// Through iOS: Gym marked Done stays silent, and so does its open step
    /// Stretch, at the same minute. Neb on 2026-12-23: "If I mark a task
    /// overall as done then I am done with it as is (subtasks status as
    /// is)". Until then Stretch rang after a Done.
    func testADoneRingAndItsOpenStepStaySilent() throws {
        executionTimeAllowance = 300
        addTeardownBlock { @MainActor in
            let cleaner = aberaAlarms()
            cleaner.launchArguments = ["-demo", "-demo-clear-alarms"]
            cleaner.launch()
            RunLoop.current.run(until: Date().addingTimeInterval(5))
            cleaner.terminate()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Gym and Stretch ring at the minute at least 80 s after launch, so
        // by 200 s after it.
        let quietUntil = Date().addingTimeInterval(200)
        let app = launch("-demo-ring-soon", "-demo-real-alarms", tab: nil)
        let allow = springboard.buttons["Allow"].firstMatch
        let asked = allow.waitForExistence(timeout: 5)
        if asked { allow.tap() }
        let done = app.buttons["ring-done-Gym"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(done, in: app)
        // Silence proves nothing where iOS set no alarm at all.
        if alarmsRefusedUnasked(app, asked: asked) { throw XCTSkip("The simulator refused alarms without asking") }
        tapRow(done, in: app)
        let mark = app.descendants(matching: .any)["ring-mark-Gym"].firstMatch
        XCTAssertTrue(waitFor(mark, labelContaining: "Done for"), app.debugDescription)

        XCUIDevice.shared.press(.home)
        let stop = springboard.buttons["Stop"].firstMatch
        let rang = stop.waitForExistence(timeout: max(quietUntil.timeIntervalSinceNow, 1))
        let alert = springboard.debugDescription
        for _ in 0..<5 {
            guard stop.exists else { break }
            if stop.isHittable { stop.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        XCTAssertFalse(rang, "a Done ring or its open step rang:\n\(alert)")
    }

    /// Done and Skip keep their words on one line at large text sizes, and
    /// fit on the screen. On Neb's iPhone (2026-11-21) "Done" broke into
    /// "Don" and "e", and its button stood taller than Skip's. The simulator
    /// ran at the default size, so no test saw it.
    func testDoneAndSkipKeepTheirWordsOnOneLineAtLargeTextSizes() {
        for size in ["UICTContentSizeCategoryXXXL", "UICTContentSizeCategoryAccessibilityL"] {
            let app = launch("-demo-ring-soon", "-UIPreferredContentSizeCategoryName", size, tab: nil)
            let done = app.buttons["ring-done-Gym"]
            let skip = app.buttons["ring-skip-Gym"]
            XCTAssertTrue(done.waitForExistence(timeout: 10), "\(size)\n\(app.debugDescription)")
            scrollTo(done, in: app)
            let width = app.windows.firstMatch.frame.width
            XCTAssertEqual(done.frame.height, skip.frame.height, accuracy: 1, "\(size): Done wrapped")
            XCTAssertLessThanOrEqual(done.frame.maxX, width, size)
            XCTAssertLessThanOrEqual(skip.frame.maxX, width, size)
            // Delay stays on the screen too. At Neb's text size it ran past
            // the edge (2026-11-23).
            let delay = app.buttons["ring-delay-Gym"]
            XCTAssertTrue(delay.exists, "\(size)\n\(app.debugDescription)")
            scrollTo(delay, in: app)
            XCTAssertLessThanOrEqual(delay.frame.maxX, width, size)
            XCTAssertGreaterThanOrEqual(delay.frame.minX, 0, size)
            XCTAssertGreaterThan(
                pixels(delay) { r, g, b in b > 180 && b > r + 80 && b > g + 30 }, 40, "\(size): Delay shows no text")
            XCTAssertGreaterThan(done.frame.width, done.frame.height * 0.9, "\(size): Done is narrower than a line")
            // The words are drawn: bright green text on Done, orange on Skip.
            XCTAssertGreaterThan(
                pixels(done) { r, g, b in g > 150 && g > r + 50 && g > b + 50 }, 40, "\(size): Done shows no text")
            XCTAssertGreaterThan(
                pixels(skip) { r, g, b in r > 180 && g > 90 && g < 190 && b < 90 }, 40, "\(size): Skip shows no text")
            // Every button on the Alarms tab sits inside the screen's width.
            // Delay shipped in build 257 past the edge, and only Done and
            // Skip were checked here (2026-11-23).
            for button in app.collectionViews.firstMatch.buttons.allElementsBoundByIndex
            where button.exists && button.frame.width > 0 {
                XCTAssertGreaterThanOrEqual(button.frame.minX, 0, "\(size): \(button.identifier) is cut off")
                XCTAssertLessThanOrEqual(button.frame.maxX, width, "\(size): \(button.identifier) is cut off")
            }
            // Reaching Delay can scroll Done up and out of reach.
            for _ in 0..<4 {
                guard !done.isHittable else { break }
                app.collectionViews.firstMatch.swipeDown()
            }
            tapRow(done, in: app)
            // Done moves Gym below the alarms that now ring before it, and
            // at this size its row can sit below the screen (CI recording,
            // 2026-11-24). Scroll to it.
            let undo = app.buttons["ring-undo-Gym"]
            for _ in 0..<6 {
                guard !undo.exists else { break }
                app.collectionViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "\(size)\n\(app.debugDescription)")
            XCTAssertLessThanOrEqual(undo.frame.maxX, width, size)
            app.terminate()
        }
    }

    /// The repeat controls in the alarm's editor sit inside the screen at
    /// large text sizes: the menu, the days, the number, the unit, and the
    /// start date. One test for each size: both in one ran past 2 minutes
    /// (CI, 2026-11-25).
    func testTheRepeatControlsFitAtXXXLText() {
        repeatControlsFit(at: "UICTContentSizeCategoryXXXL")
    }

    func testTheRepeatControlsFitAtAccessibilityLargeText() {
        repeatControlsFit(at: "UICTContentSizeCategoryAccessibilityL")
    }

    /// The sheet that makes an alarm a step, and the button at the end of a
    /// step's row, sit inside the screen at Neb's larger text.
    func testMakingAStepFitsAtAccessibilityLargeText() {
        let size = "UICTContentSizeCategoryAccessibilityL"
        executionTimeAllowance = 300
        let app = launch("-UIPreferredContentSizeCategoryName", size, tab: nil)
        let weekend = routine(app, "Weekend")
        XCTAssertTrue(weekend.waitForExistence(timeout: 10), app.debugDescription)
        reach(weekend, in: app)
        tapRow(weekend, in: app)
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5))
        let width = app.windows.firstMatch.frame.width
        func fits(_ element: XCUIElement, _ name: String) {
            reveal(element, in: app)
            guard element.exists else { return XCTFail("\(name) is missing\n\(app.debugDescription)") }
            let frame = element.frame
            XCTAssertGreaterThan(frame.width, 0, "\(name) has no width")
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(name) is cut off")
            XCTAssertLessThanOrEqual(frame.maxX, width, "\(name) is cut off")
        }
        let makeStep = app.buttons["editor-make-step-of"]
        fits(makeStep, "Make This Alarm a Step of")
        reach(makeStep, in: app)
        makeStep.tap()
        let wake = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake,'")).firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5), app.debugDescription)
        wake.tap()
        let after = app.buttons["make-step-after"]
        XCTAssertTrue(after.waitForExistence(timeout: 10), app.debugDescription)
        fits(app.buttons["make-step-own-time"], "At its own time")
        fits(after, "A set time after another item")
        reach(after, in: app)
        after.tap()
        fits(app.textFields["make-step-by-amount"], "the number of minutes")
        fits(app.descendants(matching: .any)["make-step-by-unit"].firstMatch, "the unit")
        let confirm = app.buttons["confirm-make-step"].firstMatch
        fits(confirm, "Make It a Step")
        confirm.tap()
        openSteps(app, "Wake")
        let more = first(app, "more-step-Weekend-")
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        fits(more, "the step's button")
    }

    private func repeatControlsFit(at size: String) {
        // About 60 s on the Xcode 27 runner and 100 s on the Xcode 26.5 one. On
        // 2026-11-30 the launch alone took 70 s on Xcode 26.5 and 180 s ran out.
        executionTimeAllowance = 300
        let app = launch("-UIPreferredContentSizeCategoryName", size, tab: nil)
        XCTAssertTrue(routine(app, "Wake").waitForExistence(timeout: 10), "\(size)\n\(app.debugDescription)")
        app.buttons["add-routine"].tap()
        XCTAssertTrue(app.buttons["save-routine"].waitForExistence(timeout: 5), size)
        let width = app.windows.firstMatch.frame.width
        let form = app.collectionViews.firstMatch
        /// Scrolls until the form has built the control, then checks its
        /// edges. The frame is read once. Returns it for the checks after.
        @discardableResult
        func fits(_ element: XCUIElement, _ name: String) -> CGRect {
            reveal(element, in: app)
            guard element.exists else {
                XCTFail("\(size): \(name) is missing\n\(app.debugDescription)")
                return .zero
            }
            let frame = element.frame
            XCTAssertGreaterThan(frame.width, 0, "\(size): \(name) has no width")
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(size): \(name) is cut off")
            XCTAssertLessThanOrEqual(frame.maxX, width, "\(size): \(name) is cut off")
            return frame
        }
        let menu = app.buttons["routine-repeat"].firstMatch
        fits(menu, "the repeat menu")

        // Days of the week, every 2 weeks.
        let tuesday = app.buttons["day-2"]
        reach(tuesday, in: app)
        tuesday.tap()
        var days: [CGRect] = []
        for day in 1...7 { days.append(fits(app.buttons["day-\(day)"], "day \(day)")) }
        // The seven days sit in one row, each clear of the next.
        for (day, next) in zip(days, days.dropFirst()) {
            XCTAssertEqual(day.midY, next.midY, accuracy: 1, "\(size): the days wrapped")
            XCTAssertLessThanOrEqual(day.maxX, next.minX + 0.5, "\(size): two days overlap")
        }
        let weeks = app.textFields["routine-weeks-amount"]
        fits(weeks, "the weeks number")
        reach(weeks, in: app)
        replace(weeks, with: "2", in: app)
        let starts = app.descendants(matching: .any)["routine-starts"].firstMatch
        fits(starts, "the start date")
        let note = app.staticTexts["repeat-note"]
        fits(note, "the note")
        XCTAssertTrue(waitFor(note, labelContaining: "Every 2 weeks on Tue"), "\(size): \(note.label)")

        // Every 999 months: the widest number and a long unit.
        reach(menu, in: app, above: true)
        choose("Every…", from: "routine-repeat", in: app)
        let amount = app.textFields["routine-every-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "\(size)\n\(app.debugDescription)")
        reach(amount, in: app)
        replace(amount, with: "999", in: app)
        // Clearing the number keeps the field and its keyboard. At
        // Accessibility L the row changed layout as it emptied, the keyboard
        // went, and the digits typed next went nowhere (CI, 2026-11-30).
        // Typed here with no second try, which would hide that.
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "\(size): the keyboard left when the number was cleared")
        amount.typeText("999")
        XCTAssertEqual(amount.value as? String, "999", "\(size): the number typed after clearing did not land")
        choose("months", from: "routine-every-unit", in: app)
        let unit = app.buttons["routine-every-unit"].firstMatch
        let number = fits(amount, "the interval number")
        let unitFrame = fits(unit, "the unit menu")
        XCTAssertTrue(unit.label.contains("months"), "\(size): \(unit.label)")
        XCTAssertEqual(amount.value as? String, "999", size)
        // The number and its unit do not overlap, and the unit draws its
        // word, in the accent blue.
        XCTAssertFalse(number.intersects(unitFrame), "\(size): the number and the unit overlap")
        // The unit's word stays on one line. "hour" broke into "hou" and
        // "r", and its menu stood 1.8 times the number's height.
        XCTAssertLessThan(unitFrame.height, number.height * 1.5, "\(size): the unit's word wrapped")
        reach(unit, in: app)
        XCTAssertGreaterThan(
            pixels(unit) { r, g, b in b > 180 && b > r + 80 && b > g + 30 }, 40, "\(size): the unit shows no text")
        fits(starts, "the start date")
        fits(note, "the note")
        XCTAssertTrue(waitFor(note, labelContaining: "Every 999 months"), "\(size): \(note.label)")
        // Every button and field the form has built sits inside the screen's width.
        for element in form.buttons.allElementsBoundByIndex + form.textFields.allElementsBoundByIndex {
            guard element.exists else { continue }
            let frame = element.frame
            guard frame.width > 0 else { continue }
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(size): a control is cut off at \(frame)")
            XCTAssertLessThanOrEqual(frame.maxX, width, "\(size): a control is cut off at \(frame)")
        }
    }

    // MARK: Order and open steps

    /// The alarms in the order they next ring: Gym within minutes first,
    /// switched-off Weekend last.
    func testAlarmsAreInTheOrderTheyNextRing() {
        let app = launch("-demo-ring-soon", "-demo-weekly", tab: nil)
        let gym = routine(app, "Gym")
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)
        let wake = routine(app, "Wake")
        let weekly = routine(app, "Weekly review")
        let weekend = routine(app, "Weekend")
        XCTAssertLessThan(gym.frame.minY, wake.frame.minY)
        for _ in 0..<6 {
            guard !weekend.exists else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(weekend.exists, app.debugDescription)
        XCTAssertLessThan(weekly.frame.minY, weekend.frame.minY)
    }

    /// An alarm that has rung with steps still to ring stays first, says
    /// so, and keeps Done and Skip. On Neb's iPhone on 2026-11-22 the
    /// 21:30 night routine moved to Tuesday's ring once he stopped it, and
    /// he could not find it while its steps rang.
    func testARungAlarmStaysFirstUntilItsStepsAreCleared() {
        let app = launch("-demo-step-soon", "-demo-ring-soon", tab: nil)
        let pills = routine(app, "Pills")
        let gym = routine(app, "Gym")
        XCTAssertTrue(pills.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(gym.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertLessThan(pills.frame.minY, gym.frame.minY, app.debugDescription)
        let pillsClock = ringClock(app, "Pills")
        XCTAssertTrue(
            poll(5) { pillsClock.label.contains("Rang today, ") || pillsClock.label.contains("Rang yesterday, ") },
            app.debugDescription)
        XCTAssertTrue(pillsClock.label.contains("2 steps to go"), pillsClock.label)
        XCTAssertTrue(app.buttons["ring-skip-Pills"].exists, app.debugDescription)
        let medication = first(app, "check-Take medication-")
        let skip = first(app, "check-Skip me-")
        XCTAssertTrue(medication.exists, app.debugDescription)
        tapRow(medication, in: app)
        XCTAssertTrue(poll(5) { pillsClock.label.contains("1 step to go") }, pillsClock.label)
        tapRow(skip, in: app)
        // Every step cleared: Pills counts down to tomorrow, below Gym.
        XCTAssertTrue(poll(5) { pillsClock.label.contains("Rings in") }, pillsClock.label)
        XCTAssertTrue(poll(5) { gym.frame.minY < pills.frame.minY }, app.debugDescription)
    }

    /// Steps of a ring today start open, steps of a ring on another day
    /// start closed, and his choice holds across a relaunch.
    func testStepsOpenWhenTheyRingTodayAndKeepHisChoice() throws {
        let app = launch("-demo-ring-soon", "-demo-weekly", tab: nil)
        let gymToggle = app.descendants(matching: .any)["steps-toggle-Gym"].firstMatch
        let weeklyToggle = app.descendants(matching: .any)["steps-toggle-Weekly review"].firstMatch
        XCTAssertTrue(gymToggle.waitForExistence(timeout: 10), app.debugDescription)
        // Gym rings 2 minutes after launch. In the 2 minutes before midnight
        // that ring is tomorrow and its steps rightly start closed, so this
        // test has nothing to show. AlarmListTests covers the rule at any hour.
        let clock = ringClock(app, "Gym")
        try XCTSkipIf(clock.label.contains("tomorrow"), "Gym's ring is tomorrow: \(clock.label)")
        XCTAssertEqual(gymToggle.value as? String, "Open")
        XCTAssertTrue(first(app, "step-Stretch-").exists)
        scrollTo(weeklyToggle, in: app)
        XCTAssertEqual(weeklyToggle.value as? String, "Closed")
        XCTAssertFalse(first(app, "step-Review-").exists)

        tapRow(weeklyToggle, in: app)
        XCTAssertTrue(first(app, "step-Review-").waitForExistence(timeout: 5), app.debugDescription)
        scrollTo(gymToggle, in: app)
        tapRow(gymToggle, in: app)
        XCTAssertTrue(waitForGone(first(app, "step-Stretch-")))

        // His choice holds across a relaunch. Weekly review keeps its ring.
        // Gym is set 2 minutes after each launch, so it is a new ring.
        app.terminate()
        app.launchArguments = ["-demo", "-demo-ring-soon", "-demo-weekly"]
        app.launch()
        // The app opens on Day since 2026-12-15.
        open("Alarms", in: app)
        // Gym's new ring opens its steps again, which can push Weekly review
        // below the screen, where the list has not built its row (Xcode 27,
        // CI, 2026-11-23). Scroll until the row exists.
        XCTAssertTrue(gymToggle.waitForExistence(timeout: 15), app.debugDescription)
        for _ in 0..<6 {
            guard !weeklyToggle.exists else { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(weeklyToggle.waitForExistence(timeout: 5), app.debugDescription)
        scrollTo(weeklyToggle, in: app)
        XCTAssertEqual(weeklyToggle.value as? String, "Open")
    }

    /// A swipe right on an alarm shows or hides its steps, and the button
    /// under it says which it does.
    func testASwipeOrTheButtonShowsAndHidesAnAlarmsSteps() {
        let app = launch("-demo-weekly", tab: nil)
        let weekly = routine(app, "Weekly review")
        XCTAssertTrue(weekly.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(weekly, in: app)
        let toggle = app.descendants(matching: .any)["steps-toggle-Weekly review"].firstMatch
        XCTAssertEqual(toggle.value as? String, "Closed")
        XCTAssertTrue(toggle.label.contains("Show steps"), toggle.label)
        weekly.swipeRight()
        let show = app.buttons["Show Steps"]
        XCTAssertTrue(show.waitForExistence(timeout: 5), app.debugDescription)
        show.tap()
        XCTAssertTrue(first(app, "step-Review-").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggle.label.contains("Hide steps"), toggle.label)
        tapRow(toggle, in: app)
        XCTAssertTrue(waitForGone(first(app, "step-Review-")))
    }

    /// Scrolled down, the bar shows no cut-off title between its buttons.
    /// On Neb's iPhone it read "Al..." in the row of the toolbar buttons.
    func testTheAlarmsTabShowsNoCutOffTitle() {
        let app = launch("-demo-steps", "-demo-weekly", "-demo-ring-soon", tab: nil)
        // Gym rings within minutes, so it is first whatever the day. Wake
        // rings on weekdays only, and on a Saturday night the list sorted by
        // next ring had not drawn it (CI, 2026-11-22).
        XCTAssertTrue(routine(app, "Gym").waitForExistence(timeout: 10), app.debugDescription)
        app.collectionViews.firstMatch.swipeUp()
        app.collectionViews.firstMatch.swipeUp()
        let row = app.buttons["add-routine"].frame
        let titles = app.navigationBars.staticTexts.matching(NSPredicate(format: "label == 'Alarms'"))
        for i in 0..<titles.count {
            let title = titles.element(boundBy: i)
            guard title.exists, title.frame.height > 0 else { continue }
            XCTAssertFalse(
                abs(title.frame.midY - row.midY) < row.height / 2 && title.isHittable,
                "a title sits in the toolbar's row: \(title.frame) against \(row)")
        }
    }

    // MARK: States the fake server reaches (pass of 2026-12-18)

    /// No events, alarms, or countdowns: each tab says so.
    func testAnEmptyAccountSaysSoOnEachTab() {
        let app = launch("-demo-empty", tab: "Calendar")
        XCTAssertTrue(app.staticTexts["no-alarms"].waitForExistence(timeout: 10), app.debugDescription)
        open("Countdowns", in: app)
        XCTAssertTrue(app.staticTexts["no-countdowns"].waitForExistence(timeout: 10), app.debugDescription)
        open("Agenda", in: app)
        let empty = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'day-empty-'")).firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 10), app.debugDescription)
    }

    /// An alarm made now, with a step, has no history yet.
    func testANewAlarmsHistorySaysNothingRangYet() {
        let app = launch("-demo-empty", tab: nil)
        let add = app.buttons["add-routine"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        add.tap()
        let save = app.buttons["save-routine"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let addStep = app.buttons["add-step"]
        reach(addStep, in: app)
        addStep.tap()
        let label = app.textFields["step-label-0"]
        reach(label, in: app)
        XCTAssertTrue(label.waitForExistence(timeout: 5), app.debugDescription)
        label.tap()
        label.typeText("Stretch")
        save.tap()
        let history = app.buttons["steps-history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10), app.debugDescription)
        history.tap()
        XCTAssertTrue(app.staticTexts["history-empty"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// abera.tech refuses: the alarm, the check-off and the history each say so.
    func testARefusalShowsOnTheAlarmTheCheckOffAndTheHistory() {
        executionTimeAllowance = 240
        let app = launch("-demo-steps", "-demo-refused", tab: nil)
        let toggle = app.switches["routine-switch-Wake"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        tapRow(toggle.switches.firstMatch, in: app)
        let routineError = app.descendants(matching: .any)["routine-error"].firstMatch
        XCTAssertTrue(routineError.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(routineError.label.contains("refused"), routineError.label)

        openSteps(app, "Morning")
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(line, in: app)
        tapRow(line, in: app)
        XCTAssertTrue(app.buttons["save-completion"].waitForExistence(timeout: 5))
        app.buttons["save-completion"].tap()
        // The checklist holds the step's error.
        routine(app, "Morning").press(forDuration: 1.2)
        let open = app.buttons["open-checklist"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        let stepError = app.descendants(matching: .any)["step-error"].firstMatch
        XCTAssertTrue(stepError.waitForExistence(timeout: 10), app.debugDescription)
        // Icon and words read as one line. The icon alone read "Warning".
        XCTAssertTrue(stepError.label.contains("refused"), stepError.label)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let history = app.buttons["steps-history"]
        reach(history, in: app, above: true)
        history.tap()
        let historyError = app.descendants(matching: .any)["history-error"].firstMatch
        XCTAssertTrue(historyError.waitForExistence(timeout: 10), app.debugDescription)
        // Icon and words read as one line, as the alarm's error does.
        XCTAssertNotEqual(historyError.label, "Warning")
    }

    /// A check-off abera.tech has not taken yet is counted as waiting.
    func testACheckOffNotYetTakenIsCountedAsWaiting() {
        executionTimeAllowance = 240
        let app = launch("-demo-steps", "-demo-changes-offline", tab: nil)
        openSteps(app, "Morning")
        let line = first(app, "step-Take medication-")
        XCTAssertTrue(line.waitForExistence(timeout: 10), app.debugDescription)
        scrollTo(line, in: app)
        tapRow(line, in: app)
        XCTAssertTrue(app.buttons["save-completion"].waitForExistence(timeout: 5))
        app.buttons["save-completion"].tap()
        XCTAssertTrue(waitFor(line, labelContaining: "Done today, "), line.label)
        routine(app, "Morning").press(forDuration: 1.2)
        let open = app.buttons["open-checklist"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        let waiting = app.descendants(matching: .any)["completions-waiting"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(waiting.label.hasPrefix("1 check-off"), waiting.label)
    }

    /// Google refused a write: the Calendar tab says the event is on abera.tech only.
    func testAGoogleRefusalShowsOnTheCalendarTab() {
        let app = launch("-demo-calendar-refused", tab: "Calendar")
        let write = app.descendants(matching: .any)["calendar-write"].firstMatch
        XCTAssertTrue(write.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(write.label.contains("Google refused the write."), write.label)
    }

    /// Permission not asked: Allow alarms asks, and the check clears.
    func testAllowAlarmsAsksAndTheCheckClears() {
        let app = launch("-demo-unasked", tab: "Calendar")
        let allow = app.buttons["allow-alarms"]
        reach(allow, in: app)
        XCTAssertTrue(allow.waitForExistence(timeout: 10), app.debugDescription)
        allow.tap()
        XCTAssertTrue(waitForGone(allow), "Allow alarms stayed")
    }

    /// iOS refused an alarm: Sync now is offered and runs.
    func testAnAlarmIOSRefusedOffersSyncNow() {
        let app = launch("-demo-alarm-refused", tab: "Calendar")
        let sync = app.buttons["sync-now"]
        reach(sync, in: app)
        XCTAssertTrue(sync.waitForExistence(timeout: 10), app.debugDescription)
        sync.tap()
        XCTAssertTrue(sync.waitForExistence(timeout: 10), "iOS still refuses it, so the check stays")
    }

    /// The countdown editor spells out the date in the countdown's zone.
    func testTheCountdownEditorSpellsOutItsDate() {
        let app = launch(tab: "Countdowns")
        let home = app.descendants(matching: .any)["countdown-Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), app.debugDescription)
        home.tap()
        let text = app.staticTexts["countdown-target-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(text.label.contains("Asia/Amman"), text.label)
    }

    /// An interval alarm cannot take an existing alarm by its time, and an
    /// alarm made a step of one has no time of its own.
    func testAnIntervalAlarmSaysWhatItCannotChain() {
        let app = launch("-demo-interval-soon", tab: nil)
        let water = routine(app, "Water")
        XCTAssertTrue(water.waitForExistence(timeout: 10), app.debugDescription)
        tapRow(water, in: app)
        let blocked = app.descendants(matching: .any)["add-existing-blocked"].firstMatch
        reach(blocked, in: app)
        XCTAssertTrue(blocked.exists, app.debugDescription)
        app.buttons["Cancel"].firstMatch.tap()

        let weekend = routine(app, "Weekend")
        XCTAssertTrue(weekend.waitForExistence(timeout: 10))
        tapRow(weekend, in: app)
        let makeStep = app.buttons["editor-make-step-of"]
        reach(makeStep, in: app)
        makeStep.tap()
        let parent = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Water,'")).firstMatch
        XCTAssertTrue(parent.waitForExistence(timeout: 5), app.debugDescription)
        parent.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["make-step-no-own-time"].firstMatch.waitForExistence(timeout: 10),
            app.debugDescription)
    }

    /// A finished set shows the session total. The Lock Screen log lists
    /// what its buttons sent.
    func testTheTimerShowsItsTotalAndTheLockScreenLog() {
        let app = launch("-lockScreenLog", "20:00 Next set", tab: "Timer")
        app.buttons["workout-start"].firstMatch.tap()
        let next = app.buttons["workout-next-set"]
        XCTAssertTrue(poll(10) { next.isEnabled }, app.debugDescription)
        next.tap()
        let total = app.descendants(matching: .any)["workout-total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(total.label.hasPrefix("Total "), total.label)
        let log = app.staticTexts["lock-screen-log-entries"]
        reach(log, in: app)
        XCTAssertTrue(log.exists, app.debugDescription)
        XCTAssertTrue(log.label.contains("Next set"), log.label)
    }
}
