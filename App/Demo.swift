#if DEBUG
    import AlarmCore
    import AlarmKit
    import Foundation
    import Synchronization
    import SwiftUI
    import UIKit

    /// The app with abera.tech and AlarmKit in memory, for the UI tests and
    /// for trying the screens in the simulator. Debug builds only.
    ///
    /// `-demo` starts paired with six events, two routines and two
    /// countdowns, one passed. `-demo-unpaired` starts on
    /// the pairing screen. `-demo-offline` starts with the server unreachable.
    /// `-demo-slow` answers every request after 8 s, as a weak signal does.
    /// `-demo-held` answers every read at once and every change after
    /// 10 minutes, so a test sees what the screen shows before abera.tech
    /// answers.
    /// `-demo-real-timer` gives the timer and the test alarm to AlarmKit, so
    /// a UI test hears them ring through iOS and stops them there.
    /// `-demo-started` adds an event that started 10 minutes ago and ends in 20.
    /// `-demo-invited` refuses every event edit as Google refuses one of an
    /// event someone else organized.
    /// `-demo-steps` adds Morning at 06:00 every day with two steps, and a
    /// check-off yesterday with a note and a photo.
    /// `-demo-step-soon` adds Pills at the current minute with two steps that
    /// ring 2 minutes later. `-demo-real-alarms` gives every alarm to
    /// AlarmKit, so a UI test hears a step ring through iOS.
    /// `-demo-ring-soon` adds Gym, every day, ringing 2 to 3 minutes after
    /// launch, with its step Stretch at the same minute.
    /// `-demo-step-rang` adds Floss, rung 3 minutes before launch, with
    /// Brush rung and Rinse still to ring.
    /// `-demo-heard` gives abera.tech a stop of Floss's ring from the phone,
    /// a minute after it rang, so its line says "Heard at".
    /// `-demo-short-window` ends each ring's stop window 5 minutes after it
    /// rang, so Floss's line says "Rang unheard" about 2 minutes after launch.
    /// `-demo-weekly` adds Weekly review, at 09:00 on the weekday two days
    /// from now only, with its step Review. Its steps start closed.
    /// `-demo-interval-soon` adds Water, every minute from a first ring 2 to 3
    /// minutes after launch, held as one-time alarms.
    /// `-demo-every-alarm` has Neb's four alarms as they stood on 1 January
    /// 2027 at 20:00 (`everyAlarm`): two skipped ones with steps, and two
    /// with none, 24 and 73 hours off. `-demo-grass-rings` leaves Water
    /// grass, which rang 3 minutes before launch, with no Stop.
    /// `-demo-clear-alarms` stops and cancels every alarm the app holds in
    /// AlarmKit, so a test that rang real alarms leaves none ringing for the
    /// tests after it.
    /// `-demo-day` makes Get ready, 20 minutes after the day's start (`dayStart`), the only routine, with Shower 10
    /// minutes after it and Dress 15 after that, Team sync from 30 to 40
    /// minutes after launch, so Shower rings in it, Office visit at 1 Main St
    /// from 90 to 150 minutes, 40 minutes away, so Dress ends 5 minutes too
    /// late to leave with 10 to spare, and an all-day Holiday.
    /// `-demo-exception` adds Run every day at 05:30 with Stretch 10 minutes
    /// after, at 04:45 for the next 3 days from tomorrow, off the day after,
    /// and a change that ended yesterday, which no longer applies.
    /// `-demo-keep` keeps abera.tech's state in a file across launches, so a
    /// test sees what the phone sent after a relaunch. `-demo-keep-fresh`
    /// starts that file over.
    /// `-demo-empty` starts with no events, alarms, or countdowns.
    /// `-demo-refused` refuses every change to an alarm, a check-off, or a
    /// countdown, and the history read fails. `-demo-calendar-refused`
    /// saves events on abera.tech while Google refuses the write.
    /// `-demo-changes-offline` leaves every change on the phone, waiting
    /// for a connection, while reads still answer.
    /// `-demo-unasked` has not asked for permission to set alarms.
    /// `-demo-alarm-refused` has iOS refuse the Standup alarm.
    /// `-demo-location-denied` makes Maps refuse the phone's location, so the
    /// Day tab asks for a home address. `-demo-home` sets one too.
    /// `-demo-maps-waiting` opens before Maps answers, with Office visit's
    /// trip kept from an earlier launch.
    enum Demo {
        static let token = "aat_" + String(repeating: "D", count: 43)
        static let link = "aberaalarms://pair#token=\(token)"

        /// abera.tech's state for `-demo-keep`.
        static var keptState: URL {
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("demo-server.json")
        }

        static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> Dependencies? {
            guard arguments.contains("-demo") else { return nil }
            // `-demo-now 2026-12-23T10:00` moves the app's clock (AppClock).
            AppClock.set(fromArguments: arguments)
            var initial = state(now: Date(), started: arguments.contains("-demo-started"))
            if arguments.contains("-demo-steps") { initial.routines.append(morning) }
            if arguments.contains("-demo-step-soon") { initial.routines.append(pills(now: Date())) }
            if arguments.contains("-demo-ring-soon") { initial.routines.append(gym(now: Date())) }
            if arguments.contains("-demo-alternate") { initial.routines.append(night(now: Date())) }
            if arguments.contains("-demo-skincare") { initial.routines.append(skincare(now: Date())) }
            if arguments.contains("-demo-night-routine") { initial.routines.append(nightRoutine(now: AppClock.now)) }
            if arguments.contains("-demo-weekly") { initial.routines.append(weekly(now: Date())) }
            if arguments.contains("-demo-step-rang") { initial.routines.append(floss(now: Date())) }
            if arguments.contains("-demo-heard"), let floss = initial.routines.first(where: { $0.label == "Floss" }) {
                initial.routineStops.append(contentsOf: heardStop(of: floss, now: AppClock.now))
            }
            if arguments.contains("-demo-short-window") { initial.stopAfterMinutes = 5 }
            if arguments.contains("-demo-interval-soon") { initial.routines.append(water(now: Date())) }
            if arguments.contains("-demo-every-alarm") {
                everyAlarm(in: &initial, now: AppClock.now, stopped: !arguments.contains("-demo-grass-rings"))
            }
            if arguments.contains("-demo-day") {
                // Get ready is the day's only routine, so its rows sit at the
                // top of the list whatever the hour. Wake at 05:30 came first
                // after 05:30 and pushed them below the fold.
                initial.routines = [getReady(now: dayStart(now: Date()))]
                // Office visit is the day's first event with a place.
                initial.alerts = initial.alerts.map { alert in
                    var alert = alert
                    alert.location = nil
                    return alert
                }
                initial.alerts += dayEvents(now: dayStart(now: Date()))
                initial.alerts.sort { $0.startsAt < $1.startsAt }
            }
            if arguments.contains("-demo-long-day") {
                // Twelve events tomorrow, hourly from 09:00, so tomorrow's
                // list overflows the screen at any hour and any text size.
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                let nine = Calendar.current.startOfDay(for: tomorrow).addingTimeInterval(9 * 3600)
                initial.alerts += (0..<12).map { hour in
                    let start = nine.addingTimeInterval(Double(hour) * 3600)
                    return PlannedAlert(
                        key: "long-\(hour)", title: "Meeting \(hour + 1)", startsAt: start,
                        alertAt: start.addingTimeInterval(-300), type: AlertType.none,
                        endsAt: start.addingTimeInterval(1800))
                }
                initial.alerts.sort { $0.startsAt < $1.startsAt }
            }
            if arguments.contains("-demo-exception") {
                initial.routines.append(run(now: Date()))
                initial.routines.append(commute(now: Date()))
            }
            if arguments.contains("-demo-home") { initial.phone.homeAddress = "10 Home Rd" }
            if arguments.contains("-demo-empty") {
                initial.alerts = []
                initial.routines = []
                initial.countdowns = []
            }
            if arguments.contains("-demo-calendar-refused") { initial.calendarWrite = "Google refused the write." }
            initial.horizon = Date().addingTimeInterval(48 * 3600)
            let keep = arguments.contains("-demo-keep") || arguments.contains("-demo-keep-fresh")
            if arguments.contains("-demo-keep-fresh") { try? FileManager.default.removeItem(at: keptState) }
            if keep, let data = try? Data(contentsOf: keptState),
                let saved = try? ServerDates.decoder().decode(AlertsState.self, from: data)
            {
                initial = saved
            }
            let server = FakeAlertsServer(
                state: initial, token: token,
                offline: arguments.contains("-demo-offline"),
                latency: arguments.contains("-demo-slow") ? .seconds(8) : .zero)
            if keep {
                let file = keptState
                Task {
                    await server.keep { state in
                        if let data = try? ServerDates.encoder().encode(state) { try? data.write(to: file) }
                    }
                }
            }
            if arguments.contains("-demo-held") {
                Task { await server.holdChanges(for: .seconds(600)) }
            }
            if arguments.contains("-demo-changes-offline") {
                Task { await server.takeChangesOffline() }
            }
            if arguments.contains("-demo-refused") {
                Task {
                    await server.refuseChanges("abera.tech refused the change.")
                    await server.failHistory()
                }
            }
            if arguments.contains("-demo-invited") {
                Task { await server.refuseNewEvents("Only the organizer can change this event.") }
            }
            if arguments.contains("-demo-steps") {
                Task { @MainActor in
                    let seed = yesterdaysPills()
                    await server.setCompletions([seed])
                }
            }
            let pairing = Pairing(server: Pairing.production, token: token)
            if arguments.contains("-demo-clear-alarms") {
                Task {
                    for alarm in (try? AlarmManager.shared.alarms) ?? [] {
                        try? AlarmManager.shared.stop(id: alarm.id)
                        try? AlarmManager.shared.cancel(id: alarm.id)
                    }
                }
            }
            let memory = MemoryAlarms(refusing: arguments.contains("-demo-alarm-refused") ? ["standup"] : [])
            let alarms: any AlarmScheduling =
                arguments.contains("-demo-real-alarms") ? AuthorizingScheduler() : memory
            let waiting = arguments.contains("-demo-maps-waiting")
            return Dependencies(
                sync: AlarmSync(
                    credentials: MemoryCredentials(arguments.contains("-demo-unpaired") ? nil : pairing),
                    transport: server,
                    alarms: alarms,
                    documents: MemoryDocuments(waiting ? ["trips.json": Data(#"{"dentist":2400}"#.utf8)] : [:])),
                permissions: DemoPermissions(asked: !arguments.contains("-demo-unasked")),
                allowedServers: [Pairing.production],
                device: DemoDevice(arguments),
                travel: DemoTravel(locationDenied: arguments.contains("-demo-location-denied"), waiting: waiting))
        }

        static let getReadyID = UUID(uuidString: "00000000-0000-4000-8000-000000000071")!

        /// When the demo day starts: now, or 08:00 tomorrow when its rows, which
        /// run to 150 minutes after the start, and a test's 15 minutes would
        /// pass midnight. From 21:30 UTC on 2026-12-16 the rows fell on two
        /// dates and eight Day tests failed in CI. DayUITests.demoStart is the
        /// same rule.
        static func dayStart(now: Date) -> Date {
            let calendar = Calendar.current
            if calendar.isDate(now.addingTimeInterval(170 * 60), inSameDayAs: now) { return now }
            let today = calendar.startOfDay(for: now)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
            return tomorrow.addingTimeInterval(8 * 3600)
        }

        /// Get ready 20 minutes after `now`, Shower 10 minutes after, Dress 15 after that.
        static func getReady(now: Date) -> Routine {
            let ring = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(20 * 60))
            return Routine(
                id: getReadyID, label: "Get ready", hour: ring.hour ?? 7, minute: ring.minute ?? 0,
                days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000072")!, label: "Shower",
                        offsetMinutes: 10),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000073")!, label: "Dress", offsetMinutes: 15
                    ),
                ], updatedAt: now.addingTimeInterval(-86_400))
        }

        /// Team sync over Shower, Office visit 40 minutes away, and an all-day Holiday.
        static func dayEvents(now: Date) -> [PlannedAlert] {
            // To the minute, as the routine's ring is: a ring at 20 minutes and a
            // step 10 after land inside a meeting from 30 to 40.
            let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
            func at(_ minutes: Double) -> Date { minute.addingTimeInterval(minutes * 60) }
            let midnight = Calendar.current.startOfDay(for: now)
            return [
                PlannedAlert(
                    key: "sync", title: "Team sync", startsAt: at(30), alertAt: at(25), type: AlertType.none,
                    endsAt: at(40)),
                PlannedAlert(
                    key: "office", title: "Office visit", location: "1 Main St", startsAt: at(90), alertAt: at(80),
                    type: AlertType.none, endsAt: at(150)),
                PlannedAlert(
                    key: "holiday", title: "Holiday", startsAt: midnight, alertAt: midnight, type: AlertType.none,
                    endsAt: midnight.addingTimeInterval(86_400), allDay: true),
                // Two reminders, 1 h and 15 min before, as Neb asked on 2026-12-17.
                PlannedAlert(
                    key: "dentist", title: "Dentist", location: "2 Oak Ave", startsAt: at(240), alertAt: at(180),
                    type: AlertType.notification, endsAt: at(300),
                    notifications: [
                        EventNotification(key: "dentist#60", leadMinutes: 60, alertAt: at(180)),
                        EventNotification(key: "dentist#15", leadMinutes: 15, alertAt: at(225)),
                    ], leaveBy: true),
                // Virtual, by its Teams link: 10 and 2 minutes before, Neb's defaults of 2026-12-17.
                PlannedAlert(
                    key: "video", title: "Video call", location: "Microsoft Teams Meeting", startsAt: at(330),
                    alertAt: at(320), type: AlertType.notification, endsAt: at(360), remindersSet: false),
            ]
        }

        /// Commute at 07:00 Monday to Friday, with the next Saturday added at 08:00.
        static func commute(now: Date) -> Routine {
            let saturday =
                Calendar.current.nextDate(after: now, matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)
                ?? now
            let day = CivilDate(saturday, in: .current).iso
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000091")!, label: "Commute", hour: 7, minute: 0,
                days: [1, 2, 3, 4, 5], updatedAt: now.addingTimeInterval(-86_400),
                exceptions: [
                    RoutineException(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000092")!, from: day, to: day, hour: 8,
                        minute: 0, days: [6])
                ])
        }

        static let runID = UUID(uuidString: "00000000-0000-4000-8000-000000000081")!

        /// Run at 05:30 every day, at 04:45 from tomorrow for 3 days, off the day after, and a change that ended.
        static func run(now: Date) -> Routine {
            let today = CivilDate(now, in: .current)
            func day(_ offset: Int) -> String { today.adding(days: offset)?.iso ?? today.iso }
            return Routine(
                id: runID, label: "Run", hour: 5, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000082")!, label: "Stretch",
                        offsetMinutes: 10)
                ],
                updatedAt: now.addingTimeInterval(-86_400),
                exceptions: [
                    RoutineException(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000083")!, from: day(-3), to: day(-1),
                        hour: 4,
                        minute: 0),
                    RoutineException(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000084")!, from: day(1), to: day(3),
                        hour: 4,
                        minute: 45),
                    .off(id: UUID(uuidString: "00000000-0000-4000-8000-000000000085")!, from: day(4), to: day(4)),
                    // Stretch is off for the next 2 rings from the day after the off day.
                    .step(
                        UUID(uuidString: "00000000-0000-4000-8000-000000000082")!,
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000086")!, from: day(5), to: day(6),
                        offsetMinutes: nil, span: .init(count: 2, unit: .rings)),
                ])
        }

        static let morningID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
        static let medicationID = UUID(uuidString: "00000000-0000-4000-8000-000000000031")!

        static let morning = Routine(
            id: morningID, label: "Morning", hour: 6, minute: 0, days: [1, 2, 3, 4, 5, 6, 7],
            steps: [
                RoutineStep(id: medicationID, label: "Take medication", offsetMinutes: 5),
                RoutineStep(
                    id: UUID(uuidString: "00000000-0000-4000-8000-000000000032")!, label: "Beauty care",
                    offsetMinutes: 5),
            ], updatedAt: Date(timeIntervalSinceNow: -30 * 86_400))

        /// The medication of the cycle before the one under way, checked off
        /// with a note and a photo.
        @MainActor static func yesterdaysPills() -> FakeAlertsServer.StoredCompletion {
            let now = Date()
            let current = RoutineCycle.around(morning, now: now, calendar: .current).current?.at ?? now
            let before = RoutineCycle.around(morning, now: current.addingTimeInterval(-60), calendar: .current).current
            return FakeAlertsServer.StoredCompletion(
                id: UUID(), routineId: morningID, stepId: medicationID, cycle: before?.stamp ?? "",
                completedAt: (before?.at ?? now).addingTimeInterval(360), note: "Vitamin D, 2000 IU",
                photo: samplePhoto)
        }

        /// A 64 by 64 green square as a JPEG.
        @MainActor static var samplePhoto: Data? {
            let size = CGSize(width: 64, height: 64)
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor.systemGreen.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            return image.jpegData(compressionQuality: 0.8)
        }

        /// Night at 21:30 every day. Tretinoin rings every 2 days from
        /// today and Night serum every 2 days from tomorrow, so each ring
        /// has one of them and lists the other as sitting out.
        static func night(now: Date) -> Routine {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000009")!, label: "Night",
                hour: 21, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000091")!, label: "Wash face",
                        offsetMinutes: 1),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000092")!, label: "Tretinoin",
                        offsetMinutes: 24, everyDays: 2, startsOn: StepDays.text(now)),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000093")!, label: "Night serum",
                        offsetMinutes: 3, everyDays: 2, startsOn: StepDays.text(tomorrow)),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000094")!, label: "Moisturizer",
                        offsetMinutes: 3),
                ])
        }

        /// Neb's night skincare steps as his iPhone showed them on
        /// 2026-12-21 at 19:58. The step editor drew a step after a long name
        /// wider than the screen and cut both of its edges: "After Tretinoin
        /// cream, on dry skin" held its title on one line.
        static func skincare(now: Date) -> Routine {
            let steps: [(String, Int, Int)] = [
                ("Hyaluronic cream", 1, 1), ("Tretinoin cream, on dry skin", 24, 2), ("Under eye cream", 5, 1),
                ("Murad moisturizer (purple jar)", 3, 1),
                // Its first word was cut off in his screenshot.
                ("Night cream", 1, 1),
            ]
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a0")!, label: "Skincare",
                hour: 21, minute: 45, days: [1, 2, 3, 4, 5, 6, 7],
                steps: steps.enumerated().map { index, step in
                    RoutineStep(
                        id: UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000000a%d", index + 1))!,
                        label: step.0, offsetMinutes: step.1, everyDays: step.2,
                        startsOn: step.2 > 1 ? StepDays.text(now) : nil)
                })
        }

        /// Neb's night routine as abera.tech held it at 21:45 on 2026-12-21,
        /// 9 steps, for the editor's long drags (option A, 2026-12-25).
        static func nightRoutine(now: Date) -> Routine {
            let steps: [(String, Int, Int)] = [
                ("Wash face", 1, 1), ("Hyaluronic cream", 3, 1), ("Tretinoin cream, on dry skin", 24, 2),
                ("Under eye cream", 5, 1), ("Murad moisturizer (purple jar)", 3, 1), ("Lip night cream", 1, 1),
                ("rogaine & conditioner", 5, 1), ("body lotion", 5, 1), ("Feet care", 5, 1),
            ]
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000b0")!, label: "night routine",
                hour: 21, minute: 30, days: [1, 2, 3, 4, 5, 6, 7],
                steps: steps.enumerated().map { index, step in
                    RoutineStep(
                        id: UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000000b%d", index + 1))!,
                        label: step.0, offsetMinutes: step.1, everyDays: step.2,
                        startsOn: step.2 > 1 ? StepDays.text(now) : nil)
                })
        }

        /// Pills at the current minute, every day. Skip me and Take
        /// medication both ring 2 minutes after it.
        static func pills(now: Date) -> Routine {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000004")!, label: "Pills",
                hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000041")!, label: "Skip me",
                        offsetMinutes: 2),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000042")!, label: "Take medication",
                        offsetMinutes: 0),
                ], updatedAt: now.addingTimeInterval(-86_400))
        }

        /// Gym at the minute at least 80 s ahead, every day. Stretch rings
        /// with it.
        static func gym(now: Date) -> Routine {
            let ring = Calendar.current.dateInterval(of: .minute, for: now.addingTimeInterval(140))?.start ?? now
            let parts = Calendar.current.dateComponents([.hour, .minute], from: ring)
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000005")!, label: "Gym",
                hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000051")!, label: "Stretch",
                        offsetMinutes: 0)
                ], updatedAt: now.addingTimeInterval(-86_400))
        }

        /// Floss, every day, rung 3 minutes before launch. Brush rang 2
        /// minutes ago. Rinse rings 8 minutes on.
        static func floss(now: Date) -> Routine {
            let ring = Calendar.current.dateInterval(of: .minute, for: now.addingTimeInterval(-180))?.start ?? now
            let parts = Calendar.current.dateComponents([.hour, .minute], from: ring)
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000007")!, label: "Floss",
                hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: [1, 2, 3, 4, 5, 6, 7],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000071")!, label: "Brush",
                        offsetMinutes: 1),
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000072")!, label: "Rinse",
                        offsetMinutes: 10),
                ], updatedAt: now.addingTimeInterval(-86_400))
        }

        /// A stop of Floss's ring from the phone, a minute after it rang: the
        /// record a Stop on the Lock Screen leaves on abera.tech.
        static func heardStop(of floss: Routine, now: Date) -> [RoutineStop] {
            let ring = Calendar.current.dateInterval(of: .minute, for: now.addingTimeInterval(-180))?.start ?? now
            let at = ring.addingTimeInterval(60)
            guard
                let key = RoutineRing.key(
                    routineID: floss.id, schedule: floss.schedule, stoppedAt: at, window: 1800, calendar: .current)
            else { return [] }
            return [RoutineStop(key: key, at: at, via: "phone")]
        }

        /// Night routine rings in 90 minutes and Wake up rang 11 hours ago,
        /// each with steps and each skipped. Water grass rang 3 minutes ago
        /// and Trash bins rings once a week, in 73 hours, neither with steps.
        static func everyAlarm(in state: inout AlertsState, now: Date, stopped: Bool) {
            func alarm(_ n: Int, _ label: String, minutes: Double, weekly: Bool = false, steps: Int = 0) -> Routine {
                let ring = now.addingTimeInterval(minutes * 60)
                let parts = Calendar.current.dateComponents([.weekday, .hour, .minute], from: ring)
                let day = ((parts.weekday ?? 1) + 5) % 7 + 1
                return Routine(
                    id: UUID(uuidString: "00000000-0000-4000-8000-0000000001\(n)0")!, label: label,
                    hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: weekly ? [day] : [1, 2, 3, 4, 5, 6, 7],
                    steps: (0..<steps).map { RoutineStep(label: "\(label) \($0 + 1)", offsetMinutes: 5) },
                    updatedAt: now.addingTimeInterval(-7 * 86_400))
            }
            let night = alarm(1, "Night routine", minutes: 90, steps: 2)
            let wake = alarm(2, "Wake up", minutes: -11 * 60, steps: 2)
            let grass = alarm(3, "Water grass", minutes: -3)
            let trash = alarm(4, "Trash bins", minutes: 73 * 60, weekly: true)
            state.routines = [night, wake, grass, trash]
            let skipped = [
                RoutineCycle.around(night, now: now, calendar: .current).next,
                RoutineCycle.around(wake, now: now, calendar: .current).current,
            ]
            state.routineOutcomes = skipped.compactMap { $0 }.map {
                RoutineOutcome(routineId: $0.routineID, cycle: $0.stamp, status: .skipped, at: now)
            }
            if stopped { state.routineStops = heardStop(of: grass, now: now) }
        }

        /// Water, every minute, first at the minute at least 80 s ahead.
        static func water(now: Date) -> Routine {
            let ring = Calendar.current.dateInterval(of: .minute, for: now.addingTimeInterval(140))?.start ?? now
            let parts = Calendar.current.dateComponents([.hour, .minute], from: ring)
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000008")!, label: "Water",
                hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: [],
                updatedAt: now.addingTimeInterval(-86_400), repeatMode: .interval, every: 1, unit: .minutes,
                startsOn: CivilDate(ring, in: .current).iso)
        }

        /// Weekly review at 09:00 on the weekday two days from now.
        static func weekly(now: Date) -> Routine {
            let day = Calendar.current.component(.weekday, from: now.addingTimeInterval(2 * 86_400))
            return Routine(
                id: UUID(uuidString: "00000000-0000-4000-8000-000000000006")!, label: "Weekly review", hour: 9,
                minute: 0, days: [(day + 5) % 7 + 1],
                steps: [
                    RoutineStep(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000061")!, label: "Review",
                        offsetMinutes: 5)
                ], updatedAt: now.addingTimeInterval(-86_400))
        }

        static func state(now: Date, started: Bool = false) -> AlertsState {
            func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
            // A started event, only when asked: one more row pushes the last
            // row off a small screen, and the list drops it.
            let drill =
                started
                ? [
                    PlannedAlert(
                        key: "drill", title: "Fire drill", startsAt: at(-10), alertAt: at(-20), endsAt: at(20))
                ] : []
            return AlertsState(
                configured: true,
                timeZone: TimeZone.current.identifier,
                lastFetchAt: now,
                lastSuccessAt: now,
                alerts: drill + [
                    PlannedAlert(
                        key: "standup", title: "Standup", location: "Room 4", startsAt: at(70), alertAt: at(60),
                        endsAt: at(85)),
                    PlannedAlert(
                        key: "lunch", title: "Lunch", startsAt: at(130), alertAt: at(120),
                        type: AlertType.notification),
                    PlannedAlert(
                        key: "brief", title: "Commander's brief", startsAt: at(190), alertAt: at(180),
                        acknowledged: true, acknowledgedAt: now, acknowledgedVia: "browser"),
                    PlannedAlert(
                        key: "formation", title: "Formation", startsAt: at(250), alertAt: at(240),
                        acknowledged: true, acknowledgedAt: now, acknowledgedVia: "pushover"),
                    PlannedAlert(
                        key: "pt|1", title: "PT test", location: "Track", startsAt: at(300), alertAt: at(290),
                        recurring: true, endsAt: at(360)),
                    PlannedAlert(
                        key: "dinner", title: "Dinner", startsAt: at(400), alertAt: at(390), type: AlertType.none,
                        typeFrom: "default"),
                ],
                routines: [
                    Routine(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, label: "Wake", hour: 5,
                        minute: 30, days: [1, 2, 3, 4, 5]),
                    Routine(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!, label: "Weekend", hour: 8,
                        minute: 0, days: [6, 7], enabled: false),
                ],
                countdowns: [
                    Countdown(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000011")!, label: "Arrived",
                        targetAt: now.addingTimeInterval(-3 * 86_400), timeZone: "America/New_York"),
                    Countdown(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000012")!, label: "Home",
                        targetAt: now.addingTimeInterval(41 * 86_400 + 5 * 3600), timeZone: "Asia/Amman",
                        alarm: true, onCalendar: true),
                    Countdown(
                        id: UUID(uuidString: "00000000-0000-4000-8000-000000000013")!, label: "Anniversary",
                        targetAt: now.addingTimeInterval(100 * 86_400), timeZone: "America/New_York",
                        onCalendar: true, repeats: .yearly),
                ])
        }
    }

    /// A phone that passes every check, unless `-demo-unready` (no test
    /// alarm heard yet) or `-demo-refresh-off` (Background App Refresh off).
    final class DemoDevice: DeviceChecks {
        private let heard: Mutex<Date?>
        private let refresh: Bool
        private let realTimer: Bool

        init(_ arguments: [String]) {
            heard = Mutex(arguments.contains("-demo-unready") ? nil : Date(timeIntervalSinceNow: -86_400))
            refresh = !arguments.contains("-demo-refresh-off")
            realTimer = arguments.contains("-demo-real-timer")
        }

        @MainActor func read() -> DeviceReading {
            DeviceReading(backgroundRefresh: refresh, pushRegistered: true, lowPower: false, pushover: true)
        }

        var testHeardAt: Date? { heard.withLock { $0 } }
        func markTestHeard(_ at: Date) { heard.withLock { $0 = at } }
        func ringTest(sound: String) async -> Bool {
            guard realTimer else { return true }
            if AlarmManager.shared.authorizationState == .notDetermined {
                _ = try? await AlarmManager.shared.requestAuthorization()
            }
            return await SystemDevice().ringTest(sound: sound)
        }

        private let timer = Mutex<Date?>(nil)
        private let label = Mutex("Timer")
        func startTimer(seconds: Int, label: String, sound: String) async -> Date? {
            self.label.withLock { $0 = label }
            if realTimer {
                do {
                    _ = try await AlarmManager.shared.requestAuthorization()
                } catch {
                    SystemDevice.log.error("alarm permission: \(String(describing: error), privacy: .public)")
                }
                return await SystemDevice().startTimer(seconds: seconds, label: label, sound: sound)
            }
            let endsAt = Date().addingTimeInterval(TimeInterval(seconds))
            timer.withLock { $0 = endsAt }
            return endsAt
        }
        func cancelTimer() async {
            if realTimer { await SystemDevice().cancelTimer() }
            timer.withLock { $0 = nil }
        }
        func timerEndsAt() async -> Date? {
            realTimer ? await SystemDevice().timerEndsAt() : timer.withLock { $0 }
        }
        func timerLabel() async -> String { label.withLock { $0 } }
    }

    /// AlarmKit, after asking once for permission to set alarms.
    struct AuthorizingScheduler: AlarmScheduling {
        let real = AlarmKitScheduler()

        func scheduledIDs() async throws -> Set<UUID> { try await real.scheduledIDs() }
        func schedule(_ alarm: DesiredAlarm) async throws {
            if AlarmManager.shared.authorizationState == .notDetermined {
                _ = try? await AlarmManager.shared.requestAuthorization()
            }
            try await real.schedule(alarm)
        }
        func cancel(_ id: UUID) async throws { try await real.cancel(id) }
        func ringingIDs() async throws -> Set<UUID> { try await real.ringingIDs() }
        func stop(_ id: UUID) async throws { try await real.stop(id) }
    }

    /// Maps in the demo: 40 minutes from here, or from home when location is off.
    struct DemoTravel: TravelEstimating {
        let locationDenied: Bool
        let waiting: Bool

        var origin: TravelEstimate.Origin { locationDenied ? .home : .here }

        func estimate(to address: String, departing: Date, mode: String, home: String?) async -> TravelResult {
            if waiting { try? await Task.sleep(for: .seconds(600)) }
            if !locationDenied { return .estimate(TravelEstimate(seconds: 40 * 60, origin: .here)) }
            guard let home, !home.isEmpty else { return .problem(.noOrigin) }
            return .estimate(TravelEstimate(seconds: 40 * 60, origin: .home))
        }
    }

    /// Allowed, unless `-demo-unasked`: then not asked until the first
    /// request, which allows.
    final class DemoPermissions: AlarmPermissions {
        private let asked: Mutex<Bool>
        init(asked: Bool) { self.asked = Mutex(asked) }
        func current() async -> AlarmPermission { asked.withLock { $0 } ? .allowed : .notAsked }
        func request() async -> AlarmPermission {
            asked.withLock { $0 = true }
            return .allowed
        }
    }

    /// `-demo-alarm-list`: AlarmKit's own list of this app's alarms, each
    /// as its key, state, and time, read every second, for a UI test to
    /// read what AlarmKit holds.
    struct DemoSystemAlarms: View {
        static var on: Bool { ProcessInfo.processInfo.arguments.contains("-demo-alarm-list") }
        @State private var text = ""

        var body: some View {
            Text(text)
                .font(.system(size: 1))
                .opacity(0.02)
                .accessibilityIdentifier("demo-system-alarms")
                .accessibilityLabel(text.isEmpty ? "none" : text)
                .allowsHitTesting(false)
                .task {
                    while !Task.isCancelled {
                        text = Self.read()
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
        }

        static func read() -> String {
            let alarms = (try? AlarmManager.shared.alarms) ?? []
            let clock = DateFormatter()
            clock.locale = Locale(identifier: "en_US_POSIX")
            clock.dateFormat = "HH:mm:ss"
            return alarms.map { alarm in
                let when: String
                switch alarm.schedule {
                case .fixed(let date): when = clock.string(from: date)
                case .relative(let relative): when = "\(relative.time.hour):\(relative.time.minute) repeating"
                default: when = "?"
                }
                return "\(alarm.id.uuidString.prefix(8)) \(alarm.state) \(when)"
            }
            .sorted().joined(separator: "; ")
        }
    }
#endif
