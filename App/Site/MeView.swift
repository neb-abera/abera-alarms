import AberaCore
import SwiftUI

/// Who is signed in, Apple Health for Neb, Sign out, and the tab the app
/// opens on.
struct MeView: View {
    @Bindable var model: SiteModel
    @AppStorage(OpenTo.key) private var openTo = OpenTo.agenda

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let name = model.session?.name {
                        LabeledContent("Signed in as", value: name)
                            .accessibilityIdentifier("signed-in-as")
                    } else {
                        SiteSignIn(model: model)
                    }
                } header: {
                    Text("abera.tech")
                }
                if !model.isHousehold {
                    Section {
                        Picker("Open to", selection: $openTo) {
                            ForEach(OpenTo.allCases) { Text($0.title).tag($0) }
                        }
                        .accessibilityIdentifier("open-to")
                    } footer: {
                        Text("The tab the app shows when it starts.")
                    }
                }
                if model.isOwner {
                    Section {
                        Button {
                            Task { await model.sendHealth() }
                        } label: {
                            Sending(title: "Send weigh-ins and food now", sending: model.sendingHealth)
                        }
                        .disabled(model.sendingHealth)
                        .accessibilityValue(model.sendingHealth ? "Sending" : "")
                        .accessibilityIdentifier("send-health")
                        HealthStatus(
                            name: "Weigh-ins", status: model.weightStatus, sentAt: model.weightsSentAt, id: "weights")
                        HealthStatus(name: "Food", status: model.foodStatus, sentAt: model.foodSentAt, id: "food")
                    } header: {
                        Text("Apple Health")
                    } footer: {
                        Text(
                            "Lose It writes your weigh-ins and food to Apple Health. This phone sends the last 30 days to abera.tech/fitness each time the app opens, when something is added, and about twice a day in the background. A day's food goes once the day has ended. Background App Refresh must be on for aberaTech."
                        )
                    }
                }
                if model.session != nil {
                    Section {
                        Button("Sign out", role: .destructive) { Task { await model.signOut() } }
                            .accessibilityIdentifier("sign-out")
                    }
                }
            }
            .navigationTitle("Me")
        }
    }
}

/// What the last send of one kind of reading did, and when one last went up.
private struct HealthStatus: View {
    let name: String
    let status: String?
    let sentAt: Date?
    let id: String

    var body: some View {
        if let status {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(name): \(status)").accessibilityIdentifier("\(id)-status")
                if let sentAt {
                    Text("Last upload \(AberaCore.DayText.stamp(sentAt))")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("\(id)-sent-at")
                }
            }
            .font(.footnote)
        }
    }
}
