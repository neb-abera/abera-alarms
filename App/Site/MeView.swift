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
                            Task { await model.sendWeights() }
                        } label: {
                            Sending(title: "Send weigh-ins now", sending: model.sendingWeights)
                        }
                        .disabled(model.sendingWeights)
                        .accessibilityValue(model.sendingWeights ? "Sending" : "")
                        .accessibilityIdentifier("send-weights")
                        if let status = model.weightStatus {
                            Text(status).font(.footnote).accessibilityIdentifier("weight-status")
                        }
                        if let sent = model.weightsSentAt {
                            Text("Last upload \(AberaCore.DayText.stamp(sent))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("weights-sent-at")
                        }
                    } header: {
                        Text("Apple Health")
                    } footer: {
                        Text(
                            "Lose It writes your weigh-ins to Apple Health. This phone sends the last 30 days to abera.tech/fitness each time the app opens, when a new one is added, and about twice a day in the background. Background App Refresh must be on for aberaTech."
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
