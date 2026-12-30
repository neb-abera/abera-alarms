import Testing

@testable import AlarmCore

/// The one line above the tab bar when something was not saved.
struct ChangeErrorsTests {
    private let refused = APIError.refused("Only the organizer can change this event.")

    @Test func nothingWrongSaysNothing() {
        var errors = ChangeErrors()
        #expect(errors.shown(sync: nil) == nil)
        errors.dismiss(sync: nil)
        errors.clear(.alarm, sync: .offline)
        #expect(errors == ChangeErrors())
    }

    @Test(arguments: [ChangeErrors.Kind.event, .alarm, .countdown])
    func aRefusedChangeIsSaidOnceAndDismissedOnce(_ kind: ChangeErrors.Kind) {
        var errors = ChangeErrors()
        errors.fail(kind, "Lunch was not saved.", cause: refused)
        #expect(
            errors.shown(sync: refused)
                == .change(.init(kind: kind, text: "Lunch was not saved.", cause: refused)))
        errors.dismiss(sync: refused)
        #expect(errors[kind] == nil)
        #expect(errors.shown(sync: refused) == nil, "the same error came back as the sync's")
    }

    @Test func dismissingAChangeLeavesASyncErrorItHid() {
        var errors = ChangeErrors()
        errors.fail(.event, "Lunch was not saved.", cause: refused)
        // A check-off then fails with no connection.
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .offline) == .sync(.offline))
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .offline) == nil)
    }

    @Test func aChangeTheAppRefusedLeavesTheSyncError() {
        var errors = ChangeErrors()
        errors.fail(.alarm, "Wake has steps of its own.", cause: nil)
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .offline) == .sync(.offline))
    }

    @Test func theNewestFailureShowsAndTheOneBeforeItIsKept() {
        var errors = ChangeErrors()
        errors.fail(.event, "Lunch was not saved.", cause: .offline)
        errors.fail(.countdown, "Trip was not saved.", cause: .offline)
        errors.fail(.event, "Dinner was not saved.", cause: .offline)
        #expect(errors[.event]?.text == "Dinner was not saved.")
        #expect(errors.shown(sync: .offline) == .change(errors[.event]!))
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .offline) == .change(errors[.countdown]!))
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .offline) == nil)
    }

    @Test func theNextChangeTakesTheLastOnesErrorWithIt() {
        var errors = ChangeErrors()
        errors.fail(.event, "Lunch was not saved.", cause: refused)
        errors.fail(.alarm, "Wake was not saved.", cause: .offline)
        errors.clear(.event, sync: refused)
        #expect(errors[.event] == nil)
        #expect(errors[.alarm] != nil)
        errors.clear(.alarm, sync: refused)
        #expect(errors.shown(sync: refused) == nil)
    }

    @Test func aDismissedSyncErrorShowsAgainOnTheNextRefresh() {
        var errors = ChangeErrors()
        errors.dismiss(sync: .offline)
        #expect(errors.shown(sync: .unpaired) == .sync(.unpaired))
        #expect(errors.shown(sync: .offline) == nil)
        errors.showSyncErrorsAgain()
        #expect(errors.shown(sync: .offline) == .sync(.offline))
    }
}
