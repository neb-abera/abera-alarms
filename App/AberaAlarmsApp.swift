import AlarmCore
import SwiftUI
import UIKit

@main
struct AberaAlarmsApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @State private var model = AppModel()
    @State private var timer = WorkoutModel.shared
    @State private var site = SiteModel()
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            // The UI tests run in -demo mode. With animations on, iOS 27 never
            // reports a menu over the tab bar as settled, and every step
            // after it waits 60 s for the app to idle.
            if arguments.contains("-demo") { UIView.setAnimationsEnabled(false) }
            // Each UI test starts on Agenda, whatever an earlier test chose
            // in Me > Open to. -keep-open-to keeps the choice for a relaunch.
            if arguments.contains("-demo"), !arguments.contains("-keep-open-to") {
                UserDefaults.standard.removeObject(forKey: OpenTo.key)
            }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model, timer: timer, site: site)
                .onOpenURL { url in
                    Task { await model.pair(link: url.absoluteString) }
                }
        }
        .onChange(of: phase) { _, now in
            guard now == .active, model.started else { return }
            Task {
                await model.readTimer()
                model.paired ? await model.sync() : await model.checkReadiness()
            }
        }
        .onChange(of: phase) { _, now in
            guard now == .active, site.started, site.session != nil else { return }
            Task { await site.refresh() }
        }
        .onChange(of: phase) { _, now in
            if now == .background { AppModel.scheduleRefresh() }
        }
        .backgroundTask(.appRefresh(AppModel.refreshTask)) {
            await AppModel.backgroundRefresh()
        }
    }
}

/// The alarm's title on the lock screen: the event and its start, in the
/// phone's own zone.
enum AlarmText {
    static func title(for alarm: DesiredAlarm) -> String {
        "\(alarm.title), \(alarm.startsAt.formatted(date: .omitted, time: .shortened))"
    }
}
