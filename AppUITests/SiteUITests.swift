import XCTest

/// abera.tech's side of the app: Requests, Fitness, Wish list, and Me,
/// moved in from the aberaTech app (tech.abera.app) on 2026-12-25 with its
/// tests. Every screen and button, driven through the app with abera.tech
/// in memory (`-site-demo`, App/Site/SiteDemo.swift), and Apple Health
/// through the simulator's real HealthKit.
@MainActor
final class SiteUITests: AlarmsUITestCase {
    /// Starts the app signed in to abera.tech. A household member (the
    /// default) has an unpaired phone and sees Requests first. `-site-owner`
    /// signs in as Neb on a paired phone, on the Requests tab under More.
    func site(_ arguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let owner = arguments.contains("-site-owner")
        let app = aberaAlarms()
        app.launchArguments = ["-demo", "-site-demo"] + (owner ? [] : ["-demo-unpaired"]) + arguments
        start(app, in: self)
        if owner { open("Requests", in: app) }
        return app
    }

    // MARK: One app (2026-12-25)

    /// Heb sees the aberaTech app's tabs, Requests, Fitness, the Wish list,
    /// and Me, and no alarm. Nothing asks her for alarm or notification
    /// permission, with the real AlarmKit.
    func testAHouseholdMemberSeesNoAlarmAndIsAskedNothing() {
        let app = site("-demo-real-alarms")
        let requests = app.tabBars.buttons["Requests"]
        XCTAssertTrue(requests.waitForExistence(timeout: 15), app.debugDescription)
        for tab in ["Fitness", "Wish list", "Me"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "\(tab) is missing for a household member")
        }
        for tab in ["Agenda", "Alarms", "Timer", "Calendar", "Countdowns", "More"] {
            XCTAssertFalse(app.tabBars.buttons[tab].exists, "\(tab) shows to a household member")
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(springboard.alerts.count, 0, springboard.debugDescription)
        XCTAssertEqual(app.alerts.count, 0, app.debugDescription)
    }

    /// A new install shows Google sign-in first, above the pairing.
    func testANewInstallShowsGoogleSignInAbovePairing() {
        let app = site("-site-signed-out")
        let signIn = app.buttons["sign-in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 15), app.debugDescription)
        let link = app.descendants(matching: .any)["pairing-link"].firstMatch
        XCTAssertTrue(link.exists, app.debugDescription)
        XCTAssertLessThan(signIn.frame.minY, link.frame.minY)
    }

    /// The app opens on Agenda, and on the tab Neb picks in Me > Open to.
    func testOpenToPicksTheTabTheAppStartsOn() {
        let app = site("-site-owner")
        open("Me", in: app)
        let picker = app.buttons["open-to"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(picker.label.contains("Agenda"), picker.debugDescription)
        picker.tap()
        let choice = app.buttons.matching(NSPredicate(format: "label == 'Alarms'")).element(boundBy: 0)
        let inMenu = app.collectionViews.buttons["Alarms"].firstMatch
        XCTAssertTrue(poll(5) { inMenu.exists || choice.exists }, app.debugDescription)
        (inMenu.exists ? inMenu : choice).tap()
        XCTAssertTrue(poll(5) { picker.label.contains("Alarms") }, picker.debugDescription)
        app.terminate()
        app.launchArguments = ["-demo", "-site-demo", "-site-owner", "-keep-open-to"]
        start(app, in: self)
        let alarms = app.tabBars.buttons["Alarms"]
        XCTAssertTrue(alarms.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(poll(10) { alarms.isSelected }, app.debugDescription)
    }

    private func request(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons["request-\(title)"].firstMatch
    }

    // MARK: Sign-in

    func testSigningInOpensHerRequests() {
        let app = site("-site-signed-out")
        let signIn = app.buttons["sign-in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 15))
        signIn.tap()
        XCTAssertTrue(
            request(app, "Rake the leaves to the tree box").waitForExistence(timeout: 15), app.debugDescription)
    }

    func testSigningOutReturnsToSignIn() {
        let app = site()
        open("Me", in: app)
        let who = app.descendants(matching: .any)["signed-in-as"].firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(who.label.contains("Heb") || (who.value as? String) == "Heb", who.debugDescription)
        app.buttons["sign-out"].tap()
        XCTAssertTrue(app.buttons["sign-in"].waitForExistence(timeout: 10))
    }

    // MARK: Requests

    func testHerRequestsShowTheirStatus() {
        let app = site()
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        XCTAssertTrue(rake.label.contains("Received"), rake.label)
        XCTAssertTrue(request(app, "Fix the bathroom faucet").label.contains("In progress"))
        XCTAssertTrue(request(app, "Book the flight to Kansas City").label.contains("Done"))
        let fence = request(app, "Paint the fence")
        XCTAssertTrue(fence.label.contains("Not doing") && fence.label.contains("Hiring it out"), fence.label)
    }

    func testAddingARequestPutsItOnTheList() {
        let app = site()
        let add = app.buttons["add-request"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let title = app.textFields["request-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Buy leaf bags")
        app.buttons["save-request"].tap()
        let added = request(app, "Buy leaf bags")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Received"), added.label)
    }

    func testARequestWithNoTitleSaysWhy() {
        let app = site()
        XCTAssertTrue(app.buttons["add-request"].waitForExistence(timeout: 15))
        app.buttons["add-request"].tap()
        XCTAssertTrue(app.buttons["save-request"].waitForExistence(timeout: 5))
        app.buttons["save-request"].tap()
        XCTAssertTrue(app.staticTexts["Add a title."].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testEditingARequestChangesItsTitle() {
        let app = site()
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 15))
        faucet.tap()
        let title = app.textFields["request-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // A tap past the end of the text puts the cursor after it.
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        title.typeText(" and the shower")
        app.buttons["save-request"].tap()
        XCTAssertTrue(
            request(app, "Fix the bathroom faucet and the shower").waitForExistence(timeout: 10), app.debugDescription)
    }

    func testRemovingARequestTakesItOffTheListInOneTap() {
        let app = site()
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 15))
        faucet.tap()
        let remove = app.buttons["remove-request"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(poll(10) { !faucet.exists }, app.debugDescription)
    }

    func testAFinishedRequestCannotBeEdited() {
        let app = site()
        let flight = request(app, "Book the flight to Kansas City")
        XCTAssertTrue(flight.waitForExistence(timeout: 15))
        flight.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["save-request"].exists)
        XCTAssertFalse(app.buttons["remove-request"].exists)
    }

    // MARK: Status, for Neb

    func testNebMarksARequestDoneAndItMovesToFinished() {
        let app = site("-site-owner")
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        rake.tap()
        let done = app.buttons["status-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
        done.tap()
        XCTAssertTrue(poll(10) { rake.exists && rake.label.contains("Done") }, app.debugDescription)
    }

    func testNebSwipesARequestDoneInOneTap() {
        let app = site("-site-owner")
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 15))
        faucet.swipeRight()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
        done.tap()
        XCTAssertTrue(poll(10) { faucet.label.contains("Done") }, faucet.label)
    }

    func testNebDeclinesWithAReasonAndReopens() {
        let app = site("-site-owner")
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 15))
        faucet.tap()
        let notDoing = app.buttons["status-not-doing"]
        XCTAssertTrue(notDoing.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(notDoing.isEnabled, "Not doing needs a reason first")
        let reason = app.textFields["status-reason"]
        reason.tap()
        reason.typeText("Hiring a plumber")
        notDoing.tap()
        XCTAssertTrue(
            poll(10) { faucet.label.contains("Not doing") && faucet.label.contains("Hiring a plumber") }, faucet.label)

        faucet.tap()
        let reopen = app.buttons["status-received"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(reopen.label, "Reopen")
        reopen.tap()
        XCTAssertTrue(poll(10) { faucet.label.contains("Received") }, faucet.label)
    }

    func testHebHasNoStatusButtons() {
        let app = site()
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        rake.tap()
        XCTAssertTrue(app.buttons["save-request"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["status-done"].exists)
        XCTAssertFalse(app.buttons["status-not-doing"].exists)
    }

    // MARK: Fitness and wish list

    func testFitnessShowsEachGoalWithItsForecastAndTheWeight() {
        let app = site()
        open("Fitness", in: app)
        let bench = app.descendants(matching: .any)["goal-Bench Press"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(bench.label.contains("Now 207 lb, goal 248 lb"), bench.label)
        XCTAssertTrue(bench.label.contains("Forecast 227 lb"), bench.label)
        XCTAssertTrue(bench.label.contains("2% chance"), bench.label)
        let weight = app.descendants(matching: .any)["latest-weight"].firstMatch
        XCTAssertTrue(weight.exists)
        XCTAssertTrue(weight.label.contains("170.0 lb"), weight.label)
    }

    func testTheWishListShowsWhatIsWanted() {
        let app = site()
        open("Wish list", in: app)
        let shoes = app.descendants(matching: .any)["wish-Running shoes"].firstMatch
        XCTAssertTrue(shoes.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Nike Pegasus 42"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["wish-AI camera"].exists)
    }

    // MARK: Build 56 test pass (15 Dec 2026)

    /// A status write that fails shows a spinner while it is sent, says why
    /// in the sheet, in view, and leaves nothing behind for the next sheet.
    /// Build 56 greyed every button for 18 s with no spinner, put the error
    /// below the fold, and showed it again in a blank New request sheet.
    func testAFailedStatusChangeSaysWhyInItsSheetAndNowhereElse() {
        let app = site("-site-owner", "-site-slow", "-site-writes-time-out")
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 20))
        faucet.tap()
        let done = app.buttons["status-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10), app.debugDescription)
        done.tap()
        XCTAssertTrue(poll(3) { (done.value as? String) == "Sending" }, done.debugDescription)
        let error = app.staticTexts["status-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(error.label.contains("did not answer within 20 seconds"), error.label)
        XCTAssertTrue(error.isHittable, "the error is in view")
        app.buttons["Cancel"].tap()

        let add = app.buttons["add-request"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        add.tap()
        XCTAssertTrue(app.textFields["request-title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["request-error"].exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts["status-error"].exists, app.debugDescription)
        XCTAssertTrue(app.buttons["save-request"].isEnabled)
    }

    /// The swipe's Done moves at once, and goes back with the reason on the
    /// list when abera.tech does not take it.
    func testASwipedDoneShowsAtOnceAndGoesBackWhenItFails() {
        let app = site("-site-owner", "-site-slow", "-site-writes-time-out")
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 20))
        faucet.swipeRight()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5), app.debugDescription)
        done.tap()
        XCTAssertTrue(poll(2) { faucet.label.contains("Done") }, faucet.label)
        let error = app.staticTexts["requests-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(faucet.label.contains("In progress"), faucet.label)
    }

    func testDetailsAndADueDateAreSavedWithANewRequest() {
        let app = site()
        XCTAssertTrue(app.buttons["add-request"].waitForExistence(timeout: 15))
        app.buttons["add-request"].tap()
        let title = app.textFields["request-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Buy leaf bags")
        let details =
            app.textViews["request-details"].exists
            ? app.textViews["request-details"] : app.textFields["request-details"]
        details.tap()
        details.typeText("The 30 gallon ones")
        // On the switch itself: a tap on the row's label does not flip it.
        app.switches["request-has-due"].coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let picker = app.datePickers.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["save-request"].tap()
        let added = request(app, "Buy leaf bags")
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(added.label.contains("Due "), added.label)
        added.tap()
        XCTAssertTrue(app.buttons["save-request"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "value == 'The 30 gallon ones'")).firstMatch
                .exists, app.debugDescription)
    }

    func testNebMarksARequestInProgress() {
        let app = site("-site-owner")
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        rake.tap()
        let progress = app.buttons["status-in-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5), app.debugDescription)
        progress.tap()
        XCTAssertTrue(poll(10) { rake.label.contains("In progress") }, rake.label)
    }

    func testWhereToBuyOpensTheStorePage() {
        let app = site()
        open("Wish list", in: app)
        // A Button on iOS 26, a Link on iOS 27 (2026-12-16). Asked by type and
        // name: a label search over the whole tree took 20 s on the iOS 27 runner.
        let asLink = app.links["Where to buy"].firstMatch
        let asButton = app.buttons["Where to buy"].firstMatch
        XCTAssertTrue(poll(10) { asLink.exists || asButton.exists }, app.debugDescription)
        let link = asLink.exists ? asLink : asButton
        link.tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20))
    }

    func testAComplaintAboutTheTitleGoesOnceItIsTyped() {
        let app = site()
        XCTAssertTrue(app.buttons["add-request"].waitForExistence(timeout: 15))
        app.buttons["add-request"].tap()
        XCTAssertTrue(app.buttons["save-request"].waitForExistence(timeout: 5))
        app.buttons["save-request"].tap()
        XCTAssertTrue(app.staticTexts["Add a title."].waitForExistence(timeout: 5))
        let title = app.textFields["request-title"]
        title.tap()
        title.typeText("Buy leaf bags")
        XCTAssertTrue(poll(5) { !app.staticTexts["Add a title."].exists }, app.debugDescription)
    }

    /// The 5e6aae7 build refused "https://x.test bad" with "The link must
    /// start with https://." (17 Dec 2026).
    func testALinkWithASpaceIsRefusedForTheSpace() {
        let app = site()
        XCTAssertTrue(app.buttons["add-request"].waitForExistence(timeout: 15))
        app.buttons["add-request"].tap()
        let title = app.textFields["request-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), app.debugDescription)
        title.tap()
        title.typeText("Buy leaf bags")
        let link = app.textFields["request-link"]
        for _ in 0..<3 where !link.isHittable { app.swipeUp() }
        link.tap()
        link.typeText("https://x.test bad")
        app.buttons["save-request"].tap()
        let spaces = app.staticTexts["A link can't contain spaces."]
        XCTAssertTrue(spaces.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["The link must start with https://."].exists)
        XCTAssertTrue(app.buttons["save-request"].exists, "The sheet stays open")
    }

    func testFitnessThatFailsToLoadSaysSoAndTriesAgain() {
        let app = site("-site-reads-fail")
        open("Fitness", in: app)
        let error = app.descendants(matching: .any)["fitness-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["fitness-retry"].exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts["Loading"].exists)
        // Try again and a pull both ask again, and say so again while it still fails.
        app.buttons["fitness-retry"].tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        app.collectionViews.firstMatch.swipeDown()
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testAWishListThatFailsToLoadDoesNotCallItselfEmpty() {
        let app = site("-site-reads-fail")
        open("Wish list", in: app)
        let error = app.descendants(matching: .any)["wishlist-error"].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["wishlist-retry"].exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts["Nothing wanted right now"].exists)
        app.buttons["wishlist-retry"].tap()
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
        app.collectionViews.firstMatch.swipeDown()
        XCTAssertTrue(error.waitForExistence(timeout: 10), app.debugDescription)
    }

    /// Every date shows its year, each forecast its own date, and a date
    /// that has passed says so.
    func testEveryDateCarriesItsYearAndAPassedOneSaysSo() {
        let app = site()
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        XCTAssertTrue(rake.label.contains("Overdue, due Sun 29 Nov 2026"), rake.label)
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertFalse(faucet.label.contains("Overdue"), faucet.label)

        open("Fitness", in: app)
        let bench = app.descendants(matching: .any)["goal-Bench Press"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(bench.label.contains("by Sun 31 Dec 2028"), bench.label)
        let lifetime = app.descendants(matching: .any)["goal-3200 m"].firstMatch
        XCTAssertTrue(lifetime.exists, app.debugDescription)
        XCTAssertTrue(lifetime.label.contains("by Sun 14 Dec 2031"), lifetime.label)

        open("Wish list", in: app)
        // By its words: the row's own identifier covers the line's.
        let passed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Deadline passed Thu 12 Nov 2026'")).firstMatch
        XCTAssertTrue(passed.waitForExistence(timeout: 10), app.debugDescription)
    }

    /// Remove takes one swipe and one tap, and Undo brings it back. Left
    /// alone, the removal reaches abera.tech and stays after a refresh.
    func testARemovedRequestComesBackWithUndoAndOtherwiseStaysGone() {
        let app = site()
        let faucet = request(app, "Fix the bathroom faucet")
        XCTAssertTrue(faucet.waitForExistence(timeout: 15))
        faucet.swipeLeft()
        let remove = app.buttons["Remove"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        remove.tap()
        XCTAssertTrue(poll(5) { !faucet.exists }, app.debugDescription)
        let undo = app.buttons["undo-remove"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), app.debugDescription)
        undo.tap()
        XCTAssertTrue(faucet.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(undo.exists)

        faucet.swipeLeft()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        remove.tap()
        XCTAssertTrue(poll(12) { !undo.exists }, "Undo leaves after its time")
        // The 5e6aae7 build cancelled its own send here: the request came
        // back with "No connection to abera.tech." (17 Dec 2026).
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(faucet.exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts["No connection to abera.tech."].exists, app.debugDescription)
        app.collectionViews.firstMatch.swipeDown()
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(faucet.exists, "abera.tech still has it: " + app.debugDescription)
    }

    func testNebIsNotToldARemovedRequestIsMarkedRemovedByHim() {
        let app = site("-site-owner")
        let rake = request(app, "Rake the leaves to the tree box")
        XCTAssertTrue(rake.waitForExistence(timeout: 15))
        rake.tap()
        let remove = app.buttons["remove-request"]
        // At the largest text size the footer sits a screen below the button.
        let footer = app.staticTexts["It leaves the list, with Undo. Notion Tasks keeps it as Archived."]
        for _ in 0..<6 where !(remove.exists && footer.exists && footer.isHittable) { app.swipeUp() }
        XCTAssertTrue(remove.exists, app.debugDescription)
        XCTAssertTrue(footer.exists, app.debugDescription)
        XCTAssertFalse(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'removed by you'")).firstMatch.exists)
    }

    // MARK: Apple Health

    func testAHouseholdPhoneHasNoAppleHealthSection() {
        let app = site()
        open("Me", in: app)
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["send-health"].exists)
    }

    /// The Health sheet iOS shows the first time: turn every category on,
    /// then Allow. Its labels have moved between iOS releases: "Turn On
    /// All" on iOS 26, "Select All 2 Topics" on iOS 27 (2026-11-22). Its
    /// cell identifier, or either label, counts, in the app or in
    /// Springboard. False when no sheet came within the timeout.
    private func allowHealth(_ app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let label = NSPredicate(
            format: "identifier == 'UIA.Health.AuthSheet.AllCategoryButton' "
                + "OR label BEGINSWITH[c] 'Turn On All' OR label BEGINSWITH[c] 'Select All'")
        let inApp = app.descendants(matching: .any).matching(label).firstMatch
        let inSpringboard = springboard.descendants(matching: .any).matching(label).firstMatch
        guard poll(timeout, { inApp.exists || inSpringboard.exists }) else { return false }
        let host = inApp.exists ? app : springboard
        (inApp.exists ? inApp : inSpringboard).tap()
        // iOS 26 labels the confirm button Allow. iOS 27 (2026-11-22) labels
        // it Continue, gives it the identifier UIA.Health.Allow.Button, and
        // puts it below the fold, so the sheet is scrolled until it shows.
        // With food added, the sheet is six pages at the largest text, and
        // four swipes ended at 81% (CI, Xcode 27, 2026-12-31).
        func scroll(to element: XCUIElement) {
            for _ in 0..<12 where !(element.exists && element.isHittable) { host.swipeUp() }
        }
        let allow = host.buttons.matching(
            NSPredicate(format: "identifier == 'UIA.Health.Allow.Button' OR label == 'Allow'")
        ).firstMatch
        scroll(to: allow)
        XCTAssertTrue(allow.isHittable, host.debugDescription)
        allow.tap()
        // iOS 27 then asks how much history to share, and its Allow stays
        // off until one is picked. The app sends the last 30 days, so the
        // test picks that. iOS 26 has no such page.
        let history = host.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Past 30 Days'")).firstMatch
        let confirm = host.buttons["Allow"].firstMatch
        // At the largest text the page may not have built the row yet. Its
        // Allow, still there after 5 s, says the page is up.
        if history.waitForExistence(timeout: 5) || confirm.exists {
            scroll(to: history)
            history.tap()
            XCTAssertTrue(poll(5) { confirm.exists && confirm.isEnabled }, host.debugDescription)
            scroll(to: confirm)
            confirm.tap()
            XCTAssertTrue(poll(10) { !history.exists }, host.debugDescription)
        }
        let sheet = host.descendants(matching: .any).matching(label).firstMatch
        XCTAssertTrue(poll(10) { !sheet.exists }, host.debugDescription)
        return true
    }

    /// A weigh-in in Apple Health reaches abera.tech through the simulator's
    /// real HealthKit and the Health sheet a person sees. On 2026-11-21
    /// Neb's Lose It weigh-ins reached Apple Health and never abera.tech.
    /// Yesterday's food takes the same way (2026-12-30).
    func testAppleHealthWeighInsAndFoodAreSentToAberaTech() throws {
        continueAfterFailure = false
        let app = aberaAlarms()
        // A fresh permission state, so iOS shows the Health sheet on every
        // run. Without it the sheet came on some runs and not others.
        // On 2026-12-03 the Xcode 27 simulator timed out the reset after
        // 30 s on both tries, before launch. A hosted runner's simulator is
        // new for each job, so the state is already fresh on a first try:
        // a timed-out reset is let through, and a missing sheet still fails.
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { $0.compactDescription.contains("resetting authorization status") }
        XCTExpectFailure("The simulator can time out resetting Health authorization.", options: options) {
            app.resetAuthorizationStatus(for: .health)
        }
        app.launchArguments = ["-demo", "-site-demo", "-site-owner", "-site-health"]
        start(app, in: self)
        // The launch refresh asks first. When that sheet does not come,
        // Send weigh-ins and food now asks again from the open screen.
        var allowed = allowHealth(app, timeout: 30)

        open("Me", in: app)
        let send = app.buttons["send-health"]
        // On the iOS 27 simulator launch took 16 s on 2026-11-22, and the
        // launch sheet came after the 8 s wait and covered this screen.
        if !allowed && !send.waitForExistence(timeout: 5) { allowed = allowHealth(app, timeout: 20) }
        XCTAssertTrue(send.waitForExistence(timeout: 10), app.debugDescription)
        send.tap()
        if !allowed { allowed = allowHealth(app, timeout: 20) }
        if !allowed {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            XCTFail("no Health sheet:\n\(app.debugDescription)\nSpringboard:\n\(springboard.debugDescription)")
            return
        }

        for (id, name) in [("weights", "Weigh-ins"), ("food", "Food")] {
            let status = app.staticTexts["\(id)-status"]
            XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
            // The launch refresh may have sent it already: then this tap finds abera.tech up to date.
            XCTAssertTrue(
                poll(10) {
                    status.label.hasPrefix("\(name): Sent to abera.tech: 1 new")
                        || status.label == "\(name): Up to date with abera.tech."
                }, "\(status.label)\n\(app.debugDescription)")

            // When the last upload went, so "Up to date" says how old it is.
            let sentAt = app.staticTexts["\(id)-sent-at"]
            XCTAssertTrue(sentAt.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(sentAt.label.hasPrefix("Last upload "), sentAt.label)
        }

        XCTAssertTrue(poll(10) { send.isEnabled }, app.debugDescription)
        send.tap()
        for (id, name) in [("weights", "Weigh-ins"), ("food", "Food")] {
            let status = app.staticTexts["\(id)-status"]
            XCTAssertTrue(poll(10) { status.label == "\(name): Up to date with abera.tech." }, status.label)
        }
    }

    /// At the largest text the button and both answers sit inside the
    /// screen's width, and each one scrolls into view.
    func testTheAppleHealthSectionFitsAtTheLargestText() {
        continueAfterFailure = false
        let app = aberaAlarms()
        app.launchArguments = [
            "-demo", "-site-demo", "-site-owner", "-site-health",
            "-UIPreferredContentSizeCategoryName", LargeTextUITests.largest,
        ]
        start(app, in: self)
        _ = allowHealth(app, timeout: 15)
        open("Me", in: app)
        // Open to sits above it and fills the screen at this size.
        let send = app.buttons["send-health"]
        reach(send, in: app)
        XCTAssertTrue(send.exists && send.isHittable, app.debugDescription)
        XCTAssertTrue(poll(20) { send.isEnabled }, app.debugDescription)
        send.tap()

        let width = app.windows.firstMatch.frame.width
        for item in [
            send, app.staticTexts["weights-status"], app.staticTexts["weights-sent-at"],
            app.staticTexts["food-status"], app.staticTexts["food-sent-at"], app.buttons["sign-out"],
        ] {
            reach(item, in: app)
            XCTAssertTrue(item.exists && item.isHittable, "\(item)\n\(app.debugDescription)")
            XCTAssertGreaterThanOrEqual(item.frame.minX, 0, "\(item)")
            XCTAssertLessThanOrEqual(item.frame.maxX, width, "\(item)")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// The Agenda opens from what the phone holds, before abera.tech has
    /// answered for Requests, Fitness, and the Wish list. It waited for all
    /// three on a blank screen, for 4.9 to 6.9 s (iPhone, builds 602 and
    /// 608, 2026-12-31).
    func testTheAgendaOpensBeforeAberaTechAnswers() {
        continueAfterFailure = false
        let app = aberaAlarms()
        app.launchArguments = ["-demo", "-site-demo", "-site-owner", "-site-silent"]
        start(app, in: self)
        let day = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'agenda-day-'")
        ).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 30), app.debugDescription)
        open("Requests", in: app)
        XCTAssertFalse(request(app, "Fix the bathroom faucet").exists, "abera.tech answered, so this proves nothing")
    }
}
