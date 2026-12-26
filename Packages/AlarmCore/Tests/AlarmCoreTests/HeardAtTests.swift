import Foundation
import Testing

@testable import AlarmCore

/// A stop or swipe on the lock screen is a fact on the ring line: "Heard
/// at 06:51, 6 steps to go". A ring nobody stopped says it rang unheard.
/// It is no status and no choice: Done, Skip, and Delay stay the only
/// decisions. Neb chose this on 2026-12-22 ("I accept your recommendation
/// for A"), after a swipe on the lock screen left him a Skip he never made.
/// Every test passes the clock in.
@Suite struct HeardAtTests {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    var calendar: Calendar { Self.calendar }

    let routineID = UUID(uuidString: "00000000-0000-4000-8000-0000000000E1")!
    var steps: [RoutineStep] {
        (1...6).map {
            RoutineStep(
                id: UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000001%02d", $0))!,
                label: "Step \($0)", offsetMinutes: 10)
        }
    }

    /// Wake up at 06:45 every day, with 6 steps 10 minutes apart.
    var wake: Routine {
        Routine(id: routineID, label: "Wake up", hour: 6, minute: 45, days: [1, 2, 3, 4, 5, 6, 7], steps: steps)
    }

    /// Saturday 26 December 2026.
    func at(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: hour, minute: minute))!
    }

    var ringKey: String { RoutineCycle.parentKey(routineID: routineID, stamp: "2026-12-26T06:45") }

    func state(stops: [RoutineStop] = [], window: Int = 30) -> AlertsState {
        AlertsState(configured: true, routines: [wake], stopAfterMinutes: window, routineStops: stops)
    }

    func cycle(now: Date) throws -> RoutineCycle {
        try #require(RoutineCycle.shown(wake, in: state(), now: now, window: 1800, calendar: calendar))
    }

    // MARK: The record

    @Test func routineStopsDecodeAndAnOlderServerSendsNone() throws {
        let old = #"{"configured":true,"routines":[]}"#
        #expect(try ServerDates.decoder().decode(AlertsState.self, from: Data(old.utf8)).routineStops.isEmpty)
        let new = #"""
            {"configured":true,"routines":[],"routineStops":[
              {"key":"routine:00000000-0000-4000-8000-0000000000e1:2026-12-26T06:45","at":"2026-12-26T11:51:00Z","via":"phone"}]}
            """#
        let state = try ServerDates.decoder().decode(AlertsState.self, from: Data(new.utf8))
        #expect(state.routineStops.map(\.via) == ["phone"])
        #expect(state.routineStops.first?.at == at(6, 51))
        let again = try ServerDates.decoder().decode(AlertsState.self, from: ServerDates.encoder().encode(state))
        #expect(again.routineStops == state.routineStops)
    }

    @Test func aRingStopSendsItsTimeAndAnEventStopDoesNot() throws {
        let ring = AlertsClient.acknowledgement(ringKey, at: at(6, 51))
        #expect(ring["key"] == ringKey && ring["via"] == "phone")
        let sent = try #require(ring["at"])
        #expect(ServerDates.parse(sent) == at(6, 51))
        #expect(AlertsClient.acknowledgement("standup@google.com|20261226T150000Z", at: at(6, 51))["at"] == nil)
        #expect(AlertsClient.acknowledgement(ringKey, at: nil)["at"] == nil)
    }

    // MARK: A stop made offline

    @Test func aStopTheAppCouldNotSendCountsAsHeardAndIsSentWithItsTime() async throws {
        let now = at(6, 51)
        let server = FakeAlertsServer(state: state(), token: Fixtures.token)
        let uploads = MemoryUploads()
        let sync = AlarmSync(
            credentials: MemoryCredentials(Fixtures.pairing), transport: server, alarms: MemoryAlarms(),
            documents: MemoryDocuments(), uploads: uploads, now: { now })
        _ = await sync.sync()
        await server.setOffline(true)

        let report = await sync.acknowledge(key: ringKey)

        #expect(report.error == .offline)
        // The phone shows it heard before abera.tech has it.
        #expect(report.state?.stop(of: ringKey)?.at == now)
        #expect(await sync.lastState()?.stop(of: ringKey)?.at == now)
        // The system's upload carries the time of the stop.
        let upload = try #require(await uploads.waiting.first)
        let body = try JSONDecoder().decode([String: String].self, from: try #require(upload.request.httpBody))
        #expect(body["at"].flatMap(ServerDates.parse) == now)
    }

    /// A stop that reaches the server is in routineStops at once, and the
    /// line says Heard at. The demo server answered 404 to a ring it did
    /// not list, and the phone dropped the stop (simulator, 2026-12-25).
    @Test func aStopTheServerTakesIsHeardOnTheLine() async throws {
        let now = at(6, 51)
        let server = FakeAlertsServer(state: state(), token: Fixtures.token, now: { now })
        let sync = AlarmSync(
            credentials: MemoryCredentials(Fixtures.pairing), transport: server, alarms: MemoryAlarms(),
            documents: MemoryDocuments(), now: { now })
        _ = await sync.sync()

        let report = await sync.acknowledge(key: ringKey)

        #expect(report.error == nil)
        #expect(await server.state.stop(of: ringKey)?.at == now)
        let shown = try #require(report.state)
        #expect(shown.stop(of: ringKey)?.at == now)
        #expect(
            RingClock.text(for: wake, in: shown, at: at(6, 52), calendar: calendar) == "Heard at 06:51, 6 steps to go")
        #expect(await sync.pending().isEmpty)
    }

    // MARK: The ring line on Alarms

    @Test func aStoppedRingSaysHeardAtWithItsStepsToGo() {
        let stop = RoutineStop(key: ringKey, at: at(6, 51), via: "phone")
        #expect(
            RingClock.text(for: wake, in: state(stops: [stop]), at: at(6, 52), calendar: calendar)
                == "Heard at 06:51, 6 steps to go")
        // Long past the stop window, still heard.
        #expect(
            RingClock.text(for: wake, in: state(stops: [stop]), at: at(7, 30), calendar: calendar)
                == "Heard at 06:51, 6 steps to go")
    }

    @Test func aRingStillRingingSaysItRang() {
        #expect(
            RingClock.text(for: wake, in: state(), at: at(6, 50), calendar: calendar)
                == "Rang today, Sat 26 Dec at 06:45, 6 steps to go")
    }

    @Test func aRingNobodyStoppedSaysItRangUnheardOnceItsWindowEnds() {
        #expect(
            RingClock.text(for: wake, in: state(window: 30), at: at(7, 16), calendar: calendar)
                == "Rang unheard at 06:45, 6 steps to go")
    }

    @Test func aStopFromPushoverOrTheBrowserIsHeardToo() {
        for via in ["pushover", "browser"] {
            let stop = RoutineStop(key: ringKey, at: at(6, 48), via: via)
            #expect(
                RingClock.text(for: wake, in: state(stops: [stop]), at: at(6, 52), calendar: calendar)
                    == "Heard at 06:48, 6 steps to go")
        }
    }

    // MARK: The ring line on the Agenda

    @Test func theAgendaSaysTheSameFactFromTheSameRecord() throws {
        let ring = try cycle(now: at(6, 50))
        let stop = RoutineStop(key: ringKey, at: at(6, 51), via: "phone")
        #expect(ring.heardText(in: state(stops: [stop]), now: at(6, 52), calendar: calendar) == "Heard at 06:51")
        #expect(ring.heardText(in: state(), now: at(6, 50), calendar: calendar) == nil)
        #expect(ring.heardText(in: state(window: 30), now: at(7, 16), calendar: calendar) == "Rang unheard at 06:45")
        // A ring still to come says nothing.
        #expect(ring.heardText(in: state(), now: at(6, 0), calendar: calendar) == nil)
    }

    /// A ring marked Done or Skipped did not ring unheard: a mark ahead keeps
    /// it from ringing, and one after it is his answer. Only a stop says
    /// Heard at (simulator, Agenda, 2026-12-25).
    @Test func aMarkedRingNeverSaysRangUnheard() throws {
        let ring = try cycle(now: at(6, 50))
        for status in [RoutineOutcome.Status.done, .skipped] {
            var marked = state(window: 30)
            marked.routineOutcomes = [
                RoutineOutcome(routineId: routineID, cycle: "2026-12-26T06:45", status: status, at: at(6, 40))
            ]
            #expect(ring.heardText(in: marked, now: at(7, 16), calendar: calendar) == nil, "\(status)")
            marked.routineStops = [RoutineStop(key: ringKey, at: at(6, 51), via: "phone")]
            #expect(ring.heardText(in: marked, now: at(7, 16), calendar: calendar) == "Heard at 06:51", "\(status)")
        }
    }

    /// Heard is a fact: it settles nothing and counts as no step done.
    @Test func heardIsNoOutcomeAndNoCheckOff() throws {
        let stop = RoutineStop(key: ringKey, at: at(6, 51), via: "phone")
        let heard = state(stops: [stop])
        #expect(heard.routineOutcomes.isEmpty)
        let ring = try cycle(now: at(6, 52))
        #expect(!ring.isSettled(in: heard, now: at(6, 52)))
        #expect(AlarmList.underWay(wake, in: heard, now: at(6, 52), calendar: calendar) != nil)
    }
}
