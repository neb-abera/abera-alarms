import AberaCore
import AuthenticationServices
import SwiftUI

/// The abera.tech side of the app: Requests, Fitness, Wish list, and Me,
/// moved in from the aberaTech app (tech.abera.app) on 2026-12-25. Neb
/// chose one app on this bundle on 2026-12-15 (Option C).

/// Google sign-in, as the aberaTech app had it.
struct SiteSignIn: View {
    @Bindable var model: SiteModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task {
                    await model.signIn { url in
                        try await webAuthenticationSession.authenticate(
                            using: url, callback: .customScheme(SignIn.scheme), additionalHeaderFields: [:])
                    }
                }
            } label: {
                Label("Sign in with Google", systemImage: "person.badge.key")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.signingIn)
            .accessibilityIdentifier("sign-in")
            if let error = model.signInError {
                Text(error)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("sign-in-error")
            }
        }
    }
}

/// A site tab: its screen once signed in, the sign-in button before.
struct SiteGate<Content: View>: View {
    @Bindable var model: SiteModel
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if model.session != nil {
            content()
        } else {
            NavigationStack {
                Form {
                    Section {
                        SiteSignIn(model: model)
                    } footer: {
                        Text("\(title) comes from abera.tech. Sign in with the Google account Neb added for you.")
                    }
                }
                .navigationTitle(title)
            }
        }
    }
}

/// What a household member sees: the aberaTech app's four tabs, as before
/// the apps merged, and never an alarm. The app asks a household member for
/// no alarm, notification, or Health permission. Neb decided on 2026-12-15
/// that Heb's account sees no alarms.
struct HouseholdTabs: View {
    @Bindable var site: SiteModel

    var body: some View {
        TabView {
            Tab("Requests", systemImage: "tray.full") { RequestsView(model: site).barBackdrops() }
            Tab("Fitness", systemImage: "figure.run") { FitnessView(model: site).barBackdrops() }
            Tab("Wish list", systemImage: "gift") { WishListView(model: site).barBackdrops() }
            Tab("Me", systemImage: "person.crop.circle") { MeView(model: site).barBackdrops() }
        }
        .scrollEdgeEffectStyle(.hard, for: .all)
    }
}

/// The tab the app opens on, chosen in Me.
enum OpenTo: String, CaseIterable, Identifiable {
    case agenda, alarms, timer, calendar, countdowns, requests, fitness, wishList, me

    static let key = "open-to"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .agenda: "Agenda"
        case .alarms: "Alarms"
        case .timer: "Timer"
        case .calendar: "Calendar"
        case .countdowns: "Countdowns"
        case .requests: "Requests"
        case .fitness: "Fitness"
        case .wishList: "Wish list"
        case .me: "Me"
        }
    }

    var tab: AppTab {
        switch self {
        case .agenda: .day
        case .alarms: .alarms
        case .timer: .timer
        case .calendar: .calendar
        case .countdowns: .countdowns
        case .requests: .requests
        case .fitness: .fitness
        case .wishList: .wishList
        case .me: .me
        }
    }

    /// The saved choice. Agenda until Neb picks another: he made it the
    /// first tab on 2026-12-15.
    static var saved: OpenTo {
        UserDefaults.standard.string(forKey: key).flatMap(OpenTo.init(rawValue:)) ?? .agenda
    }
}
