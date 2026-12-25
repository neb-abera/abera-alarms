import AberaCore
import SwiftUI

/// The requests that name the person signed in: open ones first, with
/// their status, then ones finished in the last 30 days.
struct RequestsView: View {
    @Bindable var model: SiteModel
    @State private var editing: RequestItem?
    @State private var adding = false
    @Environment(\.scenePhase) private var phase

    private var open: [RequestItem] { model.requests.filter(\.status.isOpen) }
    private var finished: [RequestItem] { model.requests.filter { !$0.status.isOpen } }

    var body: some View {
        NavigationStack {
            List {
                if let error = model.requestsError {
                    Text(error).foregroundStyle(.red).accessibilityIdentifier("requests-error")
                }
                if model.requests.isEmpty {
                    ContentUnavailableView(
                        "No requests", systemImage: "tray",
                        description: Text(
                            "Tap + to ask for something, or email it. Emails show up here within the hour."))
                }
                if !open.isEmpty {
                    Section("Open") {
                        ForEach(open) { item in
                            row(item)
                                .swipeActions {
                                    if item.editable {
                                        Button("Remove", role: .destructive) { model.remove(item) }
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if model.isOwner {
                                        Button("Done", systemImage: "checkmark") {
                                            Task { await model.markDone(item.id) }
                                        }
                                        .tint(.green)
                                    }
                                }
                        }
                    }
                }
                if !finished.isEmpty {
                    Section("Finished") {
                        ForEach(finished) { item in row(item) }
                    }
                }
            }
            .navigationTitle("Requests")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add request", systemImage: "plus") { adding = true }
                        .accessibilityIdentifier("add-request")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let pending = model.pendingRemoval { UndoBar(title: pending.item.title) { model.undoRemoval() } }
            }
            .refreshable { await model.loadRequests() }
            .sheet(isPresented: $adding) { RequestEditor(model: model, item: nil) }
            .sheet(item: $editing) { item in RequestEditor(model: model, item: item) }
            .onChange(of: phase) { _, now in
                if now != .active { Task { await model.commitRemoval() } }
            }
        }
    }

    private func row(_ item: RequestItem) -> some View {
        Button {
            editing = item
        } label: {
            RequestRow(item: item).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        // The default style tinted the whole row blue, titles and dates
        // too, and the dates were hard to read in dark mode (build 56).
        .buttonStyle(.plain)
        .accessibilityIdentifier("request-\(item.title)")
    }
}

/// One request on the list: its title, status, due date, and how it came in.
struct RequestRow: View {
    let item: RequestItem
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.body).foregroundStyle(.primary)
            // At accessibility sizes the line stacks, so the badge never
            // breaks inside a word ("Re-/ceive/d" at XXXL in build 56).
            let layout =
                size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                StatusBadge(status: item.status)
                if let due = item.due {
                    if item.overdue() {
                        Label(
                            "Overdue, due \(AberaCore.DayText.display(due))",
                            systemImage: "exclamationmark.circle.fill"
                        )
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("overdue")
                    } else {
                        Text("Due \(AberaCore.DayText.display(due))").foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if item.fromEmail {
                    Label("Email", systemImage: "envelope").labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            if item.status == .notDoing, let reason = item.reason {
                Text(reason).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// "Removed: title. Undo", along the bottom while the removal waits.
struct UndoBar: View {
    let title: String
    let undo: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        // Stacked at accessibility sizes, so "Removed" never breaks mid-word.
        let layout =
            size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text("Removed \u{201C}\(title)\u{201D}")
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo", action: undo).bold().accessibilityIdentifier("undo-remove")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

struct StatusBadge: View {
    let status: RequestItem.Status

    var body: some View {
        // Primary text on a tinted capsule reads in light and dark mode. The
        // tint's own color as text was low contrast in dark mode (build 56).
        Text(status.label)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(.primary)
            .background(color.opacity(0.28), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.7)))
    }

    private var color: Color {
        switch status {
        case .received: .blue
        case .inProgress: .orange
        case .done: .green
        case .notDoing: .gray
        }
    }
}

enum RequestDates {
    static var wire: DateFormatter { AberaCore.DayText.wire }
}

/// Adds a request, or shows one: its status, and for an open one its
/// fields to change and Remove.
struct RequestEditor: View {
    @Bindable var model: SiteModel
    let item: RequestItem?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var details: String
    @State private var hasDue: Bool
    @State private var due: Date
    @State private var link: String
    @State private var reason: String = ""
    /// This sheet's own state. Nothing else on screen waits on it.
    @State private var saving = false
    @State private var sendingStatus: RequestItem.Status?
    @State private var error: String?
    @State private var statusError: String?

    init(model: SiteModel, item: RequestItem?) {
        self.model = model
        self.item = item
        _title = State(initialValue: item?.title ?? "")
        _details = State(initialValue: item?.details ?? "")
        let parsed = item?.due.flatMap(AberaCore.DayText.wire.date(from:))
        _hasDue = State(initialValue: parsed != nil)
        _due = State(initialValue: parsed ?? Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now)
        _link = State(initialValue: item?.link ?? "")
    }

    private var editable: Bool { item?.editable ?? true }
    private var working: Bool { saving || sendingStatus != nil }

    private var input: RequestInput {
        RequestInput(
            title: title, details: details, due: hasDue ? AberaCore.DayText.wire.string(from: due) : nil, link: link)
    }

    /// Neb's controls: one button for each status the request is not in.
    /// Not doing takes the reason the requester is sent.
    @ViewBuilder
    private func statusButtons(_ item: RequestItem) -> some View {
        Section {
            // First in the section, above the buttons, so it is in view at every text size.
            if let statusError {
                Text(statusError).foregroundStyle(.red).accessibilityIdentifier("status-error")
            }
            ForEach([RequestItem.Status.received, .inProgress, .done].filter { $0 != item.status }, id: \.self) {
                status in
                Button {
                    change(item, StatusChange(status: status))
                } label: {
                    Sending(
                        title: status == .received && !item.status.isOpen ? "Reopen" : "Mark \(status.label)",
                        sending: sendingStatus == status)
                }
                .disabled(working)
                .accessibilityValue(sendingStatus == status ? "Sending" : "")
                .accessibilityIdentifier("status-\(status.rawValue)")
            }
            if item.status != .notDoing {
                TextField("Reason", text: $reason, axis: .vertical)
                    .accessibilityIdentifier("status-reason")
                Button(role: .destructive) {
                    change(item, StatusChange(status: .notDoing, reason: reason))
                } label: {
                    Sending(title: "Mark Not doing", sending: sendingStatus == .notDoing)
                }
                .disabled(working || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityValue(sendingStatus == .notDoing ? "Sending" : "")
                .accessibilityIdentifier("status-not-doing")
            }
        } header: {
            Text("Status")
        } footer: {
            Text("Saved to Notion Tasks. The requester is emailed within the hour when it is Done or Not doing.")
        }
    }

    private func change(_ item: RequestItem, _ change: StatusChange) {
        statusError = nil
        sendingStatus = change.status
        Task {
            let failure = await model.setStatus(item.id, change)
            sendingStatus = nil
            // The request lives in Notion through abera.tech. The sheet keeps the
            // refusal in view, beside its spinner (build 56 test pass, 2026-12-15).
            // waits: abera.tech's answer, shown in this sheet.
            if let failure { statusError = failure } else { dismiss() }
        }
    }

    private func save() {
        error = nil
        saving = true
        Task {
            let failure = if let item { await model.edit(item.id, input) } else { await model.add(input) }
            saving = false
            // A new request has no id until abera.tech makes one.
            // waits: abera.tech's answer, shown in this sheet.
            if let failure { error = failure } else { dismiss() }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // At the top, where the Save that caused it is.
                if let error {
                    Text(error).foregroundStyle(.red).accessibilityIdentifier("request-error")
                }
                if let item {
                    Section {
                        StatusBadge(status: item.status).accessibilityIdentifier("request-status")
                        if let reason = item.reason { Text(reason) }
                        if item.fromEmail { Label("Sent by email", systemImage: "envelope") }
                    }
                    if model.isOwner { statusButtons(item) }
                }
                Section {
                    TextField("What needs doing", text: $title, axis: .vertical)
                        .accessibilityIdentifier("request-title")
                    TextField("Details", text: $details, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("request-details")
                }
                .disabled(!editable)
                Section {
                    Toggle("Due date", isOn: $hasDue.animation()).accessibilityIdentifier("request-has-due")
                    if hasDue {
                        DatePicker("Due", selection: $due, displayedComponents: .date)
                    }
                    TextField("Link (https://)", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("request-link")
                }
                .disabled(!editable)
                if let item, editable {
                    Section {
                        Button("Remove request", role: .destructive) {
                            model.remove(item)
                            dismiss()
                        }
                        .disabled(working)
                        .accessibilityIdentifier("remove-request")
                    } footer: {
                        Text(
                            model.isOwner
                                ? "It leaves the list, with Undo. Notion Tasks keeps it as Archived."
                                : "It leaves your list, with Undo. Neb's task list keeps it, marked removed by you.")
                    }
                }
            }
            // A changed field makes an old complaint about it stale.
            .onChange(of: input) { error = nil }
            .navigationTitle(item == nil ? "New request" : "Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editable ? "Cancel" : "Close") { dismiss() }
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        if saving {
                            ProgressView().accessibilityIdentifier("saving-request")
                        } else {
                            Button(item == nil ? "Add" : "Save") { save() }
                                .disabled(working)
                                .accessibilityIdentifier("save-request")
                        }
                    }
                }
            }
        }
    }
}

/// A button's title with a spinner beside it while its change is sent.
struct Sending: View {
    let title: String
    let sending: Bool

    var body: some View {
        HStack {
            Text(title)
            if sending {
                Spacer()
                ProgressView()
            }
        }
    }
}
