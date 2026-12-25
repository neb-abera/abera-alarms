import AlarmCore
import UIKit
import UserNotifications

/// Push notifications from abera.tech. A push carries no content: it wakes
/// the app, which syncs as it would on launch. iOS rations these pushes and
/// drops them for an app force-quit from the app switcher, so launch and
/// background refresh still sync too.
final class PushDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        application.registerForRemoteNotifications()
        Task { if await Dependencies.shared.sync.pairing() != nil { Self.askForNotifications() } }
        // Apple Health weigh-ins for abera.tech/fitness. Here and not in a
        // view: iOS launches the app in the background for a new weigh-in,
        // and HealthKit delivers it only to a query set up before launch
        // finishes. Both do nothing until Neb signs in as the owner.
        SiteModel.observeWeights()
        WeightRefresh.register()
        return true
    }

    /// Without notification permission iOS puts "Allow Live Activities" on
    /// every Lock Screen card and its buttons do nothing. On 2026-11-03 the
    /// workout card stayed grey that way on Neb's iPhone, and Settings >
    /// Apps > Alarms had no Notifications row. iOS asks once. Asked on
    /// launch once paired and right after pairing, never before: a household
    /// member who signs in with Google is asked nothing (2026-12-25). The UI
    /// tests in -demo mode skip the alert.
    static func askForNotifications() {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = PushToken.hex(deviceToken)
        Task {
            await PushRegistration.shared.received(token)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        // The simulator on an Intel Mac, or no connection at launch. The
        // next launch asks again.
    }

    /// iOS woke the app with the result of a Stop sent in the background.
    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == AcknowledgementUploads.identifier else { return completionHandler() }
        AcknowledgementUploads.finishEvents = completionHandler
        // Opening the session again is what delivers its events.
        _ = AcknowledgementUploads.shared.session
    }

    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        let report = await Dependencies.shared.sync.sync()
        await WidgetFeed.publish()
        if report.error != nil { return .failed }
        return report.scheduled + report.cancelled > 0 ? .newData : .noData
    }
}

/// The latest device token, sent to abera.tech now if the phone is paired,
/// or again right after pairing.
actor PushRegistration {
    static let shared = PushRegistration()

    private var token: String?

    func received(_ token: String) async {
        self.token = token
        await send()
    }

    /// After a pairing, the token that arrived before it.
    func send() async {
        guard let token else { return }
        _ = await Dependencies.shared.sync.registerPush(token: token, environment: Self.environment)
    }

    /// Which APNs host this build's token belongs to. A build Xcode installs
    /// embeds a provisioning profile whose aps-environment is "development".
    /// TestFlight and App Store builds embed none and use production.
    static let environment: PushEnvironment = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
            let data = try? Data(contentsOf: url)
        else { return .production }
        let text = String(decoding: data, as: UTF8.self)
        guard let key = text.range(of: "<key>aps-environment</key>") else { return .production }
        let rest = text[key.upperBound...].prefix(80)
        return rest.contains("<string>development</string>") ? .sandbox : .production
    }()
}
