import AlarmCore
import AlarmKit
import SwiftUI
import UIKit
import os

/// The app's tabs. The clocks on a tab tick only while it is the one selected.
/// Requests, Fitness, Wish list, and Me are abera.tech's, moved in from the
/// aberaTech app on 2026-12-25. With nine tabs iOS shows the first four and
/// lists the rest under More.
enum AppTab: Hashable {
    case day, alarms, timer, calendar, countdowns, requests, fitness, wishList, me
}

struct RootView: View {
    @Bindable var model: AppModel
    @Bindable var timer: WorkoutModel
    @Bindable var site: SiteModel
    // The Day tab opens first: rings, steps, and events on one timeline.
    // Neb asked for it as the default on 2026-12-15. Me > Open to picks
    // another.
    @State private var tab = OpenTo.saved.tab

    var body: some View {
        Group {
            if !model.started || !site.started {
                ProgressView()
            } else if !model.paired && site.isHousehold {
                // A household member sees no alarm and is asked for no
                // alarm or notification permission.
                HouseholdTabs(site: site)
            } else if model.paired {
                TabView(selection: $tab) {
                    Tab("Agenda", systemImage: "list.bullet.rectangle", value: AppTab.day) {
                        DayView(model: model, onScreen: tab == .day)
                            .keepsItsPlaceUnderMore()
                    }
                    Tab("Alarms", systemImage: "alarm", value: AppTab.alarms) {
                        RoutinesView(model: model, onScreen: tab == .alarms)
                            .keepsItsPlaceUnderMore()
                    }
                    Tab("Timer", systemImage: "stopwatch", value: AppTab.timer) {
                        WorkoutView(model: model, timer: timer, onScreen: tab == .timer)
                            .keepsItsPlaceUnderMore()
                    }
                    Tab("Calendar", systemImage: "calendar", value: AppTab.calendar) {
                        AlarmsView(model: model, onScreen: tab == .calendar)
                            .keepsItsPlaceUnderMore()
                    }
                    Tab("Countdowns", systemImage: "hourglass", value: AppTab.countdowns) {
                        CountdownsView(model: model, onScreen: tab == .countdowns)
                    }
                    Tab("Requests", systemImage: "tray.full", value: AppTab.requests) {
                        SiteGate(model: site, title: "Requests") { RequestsView(model: site) }.barBackdrops()
                    }
                    Tab("Fitness", systemImage: "figure.run", value: AppTab.fitness) {
                        SiteGate(model: site, title: "Fitness") { FitnessView(model: site) }.barBackdrops()
                    }
                    Tab("Wish list", systemImage: "gift", value: AppTab.wishList) {
                        SiteGate(model: site, title: "Wish list") { WishListView(model: site) }.barBackdrops()
                    }
                    Tab("Me", systemImage: "person.crop.circle", value: AppTab.me) {
                        MeView(model: site).barBackdrops()
                    }
                }
                // A hard edge under the navigation bar and over the floating
                // tab bar on every tab, so no line shows faded through
                // either. On 2026-12-19 the Day tab's heading showed behind
                // the navigation bar and its rows under the tab bar. Alarms
                // and Calendar had the top edge alone.
                .scrollEdgeEffectStyle(.hard, for: .all)
                #if DEBUG
                    .overlay(alignment: .topLeading) { if DemoSystemAlarms.on { DemoSystemAlarms() } }
                #endif
            } else {
                PairView(model: model, site: site)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { model.blocked }, set: { _ in })) {
            ReadyView(model: model)
        }
        // Side by side. The alarms are on the phone, and abera.tech's pages
        // come over the network. In one task the alarms waited for every page
        // (iPhone, 2026-12-31).
        .task { await site.start() }
        .task { await model.start() }
    }
}

extension View {
    /// Leaves this tab's list where it was after a visit to More.
    ///
    /// It adds no view. A background on a tab's root stopped a second tap
    /// from scrolling to the top (simulator, 2026-12-30).
    func keepsItsPlaceUnderMore() -> some View {
        onDisappear { UITabBarController.forgetTabLeftForMore() }
    }
}

extension UITabBarController {
    /// iOS keeps the tab he left as `selectedTab` while More is up. iOS 27
    /// then takes his way back for a second tap on that tab, and scrolls its
    /// list to the top. With no selected tab, the way back is a first tap.
    ///
    /// The tab bar's item is the test. With a page of More's open, iOS 27
    /// reports the tab he left as `selectedViewController` too.
    fileprivate static func forgetTabLeftForMore() {
        func tabs(in controller: UIViewController) -> UITabBarController? {
            controller as? UITabBarController ?? controller.children.lazy.compactMap(tabs).first
        }
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .compactMap(tabs)
            .filter { $0.tabBar.selectedItem === $0.moreNavigationController.tabBarItem }
            .forEach { $0.selectedTab = nil }
    }
}

/// The page's own color, opaque, in the safe area the floating tab bar sits
/// over, so no row shows under it. On 2026-12-20 at 20:20 Neb's iPhone
/// showed a Day ring's "Skipped ... Undo" and an Alarms row under the tab
/// bar, where the hard scroll edge left them faded. The top keeps the hard
/// edge and the large titles: a fill there hid the titles, which iOS 26
/// draws under the navigation bar (669dd43). Neb chose this over inline
/// titles with a fill at the top too, on 2026-12-21.
/// Every tab's root view wears it, outside any inset of its own.
struct BarBackdrops: ViewModifier {
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) { backdrop }
    }

    /// No height of its own. Its background fills the safe area beyond it,
    /// as a background does unless told not to.
    private var backdrop: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: 0)
            .background(Color(uiColor: .systemGroupedBackground))
            .accessibilityHidden(true)
    }
}

extension View {
    /// No row shows under the tab bar.
    func barBackdrops() -> some View { modifier(BarBackdrops()) }
}

// MARK: Pairing

struct PairView: View {
    @Bindable var model: AppModel
    @Bindable var site: SiteModel
    @State private var link = ""

    var body: some View {
        NavigationStack {
            Form {
                // First on a new install: a household member signs in here
                // and never sees the pairing below again.
                Section {
                    if let name = site.session?.name {
                        LabeledContent("Signed in as", value: name)
                            .accessibilityIdentifier("signed-in-as")
                    } else {
                        SiteSignIn(model: site)
                    }
                } header: {
                    Text("abera.tech")
                } footer: {
                    Text("Requests, Fitness, and the Wish list. Sign in with the Google account Neb added for you.")
                }
                Section {
                    Text(
                        "On abera.tech/alerts, press Pair a phone. Open the link it shows on this phone, or paste it here."
                    )
                    Link("Open abera.tech/alerts", destination: URL(string: "https://abera.tech/alerts")!)
                }
                Section("Pairing link") {
                    TextField("aberaalarms://pair#token=…", text: $link, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .accessibilityIdentifier("pairing-link")
                    Button("Pair") { Task { await model.pair(link: link) } }
                        // waits: pairing is the one step abera.tech must answer first.
                        .disabled(link.isEmpty || model.busy)
                        .accessibilityIdentifier("pair")
                }
                if let error = model.pairingError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("pairing-error")
                    }
                }
            }
            .navigationTitle("aberaTech")
            .overlay { if model.busy { ProgressView() } }
        }
    }
}

// MARK: Alarms

struct AlarmsView: View {
    @Bindable var model: AppModel
    @State private var confirmingUnpair = false
    @State private var addingEvent = false
    @State private var editingRules = false
    /// One editor for the list, outside its rows. Held by the row, it closed
    /// the Rings picker and the unit menus as they opened on an alarm whose
    /// row redraws its countdown every second (build 335, 2026-12-15), and
    /// lost the number typed when abera.tech's answer redrew the list.
    @State private var editing: EditRequest?
    var onScreen = true

    var body: some View {
        NavigationStack {
            List {
                ReadinessSection(model: model)
                StatusSection(model: model)
                Section {
                    Picker("Show", selection: $model.showAll) {
                        Text("All events").tag(true)
                        Text("Alarms").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("show")
                }
                if model.days.isEmpty {
                    Section {
                        Text(model.emptyMessage)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("no-alarms")
                    }
                }
                ForEach(model.days, id: \.day) { group in
                    Section(DayHeading.text(for: group.day)) {
                        ForEach(group.alerts) { alert in
                            EventRow(model: model, alert: alert, ticking: onScreen) { editing = $0 }
                        }
                    }
                }
                Section {
                } footer: {
                    Footer(model: model)
                }
            }
            .navigationTitle("Calendar")
            // A hard edge under the bar, so a row scrolled up does not show
            // through the buttons (2026-12-15).
            .scrollEdgeEffectStyle(.hard, for: .top)
            .messageBar(model)
            // Outside the message bar's inset, so the backdrop fills only the tab bar's.
            .barBackdrops()
            .refreshable { await model.sync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        addingEvent = true
                    } label: {
                        Label("New calendar event", systemImage: "calendar.badge.plus")
                    }
                    .accessibilityIdentifier("new-event")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if model.state?.mutedUntil != nil {
                            Button("Unmute") { Task { await model.unmute() } }
                        }
                        Button("Mute for an hour") { Task { await model.mute(.hour) } }
                        Button("Mute until morning") { Task { await model.mute(.morning) } }
                        Button("Rules") { editingRules = true }
                        Link("Settings on abera.tech", destination: URL(string: "https://abera.tech/alerts")!)
                        Button("Unpair this phone", role: .destructive) { confirmingUnpair = true }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("menu")
                }
            }
            .sheet(isPresented: $addingEvent) {
                NewEventView(model: model)
            }
            .sheet(isPresented: $editingRules) {
                RulesView(model: model)
            }
            .sheet(item: $editing) { request in
                EventEditor(model: model, alert: request.alert, asksLead: request.asksLead)
            }
            .confirmationDialog("Unpair this phone?", isPresented: $confirmingUnpair, titleVisibility: .visible) {
                Button("Unpair and remove its alarms", role: .destructive) { Task { await model.unpair() } }
            } message: {
                Text("The phone stops ringing. Revoke its token on abera.tech/alerts too.")
            }
        }
    }
}

/// "Today", "Tomorrow", then the weekday and date.
enum DayHeading {
    static func text(for day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return RingDay.date(day, calendar: calendar)
    }
}

/// The event an editor opens on, and whether it asks for the lead first.
struct EditRequest: Identifiable {
    let alert: PlannedAlert
    let asksLead: Bool
    var id: String { alert.key }
}

struct EventRow: View {
    @Bindable var model: AppModel
    let alert: PlannedAlert
    var ticking = true
    /// "alarm" on the Calendar tab, "day-event" on the Day tab.
    var idPrefix = "alarm"
    /// Opens the list's editor on this event.
    var edit: (EditRequest) -> Void = { _ in }
    @State private var confirmingDelete = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(alert.title).font(.headline)
                // An event with its alert off says so. Build 335 listed
                // "alert 05:50" for one (2026-12-15).
                Text(
                    alert.type == AlertType.none
                        ? "Starts \(alert.startsAt.formatted(date: .omitted, time: .shortened)), no alert"
                        : "Starts \(alert.startsAt.formatted(date: .omitted, time: .shortened)), alert \(alert.alertAt.formatted(date: .omitted, time: .shortened))"
                )
                .font(.subheadline)
                if let location = alert.location, !location.isEmpty {
                    Text(location).font(.subheadline).foregroundStyle(.secondary)
                }
                if alert.isAlarm {
                    Text(status).font(.caption).foregroundStyle(statusColor)
                    let held = model.isHeld(alert)
                    if held {
                        TimelineView(Ticking.schedule(ticking)) { context in
                            if let clock = RingClock.text(for: alert, held: held, at: context.date) {
                                Text(clock).font(.caption.monospacedDigit())
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("\(idPrefix)-\(alert.key)")
            .accessibilityHint(alert.isPending ? "" : "Opens the event to edit or delete it")
            // VoiceOver's double tap opens the editor through this action,
            // not through a touch on the row's center. A UI test's tap on the
            // row's element opened nothing on the Day tab in 6 runs of 6
            // (simulator pass of 2026-12-19).
            .accessibilityAddTraits(alert.isPending ? [] : .isButton)
            .accessibilityAction { openEditor() }
            .contentShape(Rectangle())
            // A new event can be changed once abera.tech has given it its key.
            .onTapGesture { openEditor() }
            Spacer()
            if !alert.isPending {
                // Ring until stopped opens the editor with the cursor in
                // "Before the start": one tap, then the number.
                TypeMenu(model: model, alert: alert, idPrefix: idPrefix == "alarm" ? "type" : "\(idPrefix)-type") {
                    // A sheet asked for while the menu is still closing is
                    // dropped, so it opens once the menu has gone.
                    let request = EditRequest(alert: alert, asksLead: true)
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        edit(request)
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete which \(alert.title)?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            DeleteChoices(model: model, alert: alert)
        }
        .swipeActions {
            if !alert.isPending {
                swipeButtons
            }
        }
    }

    @ViewBuilder private var swipeButtons: some View {
        // Red, without the destructive role: that role makes the list
        // start removing the row, and a repeating event's dialog goes with it.
        Button("Delete") {
            if alert.recurring {
                confirmingDelete = true
            } else {
                Task { await model.delete(.event(alert, scope: .occurrence)) }
            }
        }
        .tint(.red)
        if alert.skipped {
            Button("Unskip") { Task { await model.unskip(alert) } }
                .tint(.blue)
        } else {
            Button("Skip") { Task { await model.skip(alert) } }
                .tint(.orange)
        }
    }

    private func openEditor() {
        if !alert.isPending { edit(EditRequest(alert: alert, asksLead: false)) }
    }

    private var status: String {
        if alert.isPending { return "Adding to Google Calendar" }
        if alert.acknowledged {
            return Acknowledgement.text(via: alert.acknowledgedVia)
        }
        if alert.skipped { return "Skipped" }
        if alert.muted { return "Muted" }
        if alert.hasStarted(at: Date()) { return "Started" }
        return model.isHeld(alert) ? "Set on this phone" : "Not set on this phone"
    }

    private var statusColor: Color {
        if alert.isPending || alert.acknowledged || alert.skipped || alert.muted || alert.hasStarted(at: Date()) {
            return .secondary
        }
        return model.isHeld(alert) ? .green : .red
    }
}

/// Alarm, Notification or None for every occurrence of the event, as the
/// buttons on abera.tech/alerts. An alarm is written to Google Calendar as
/// #critical.
struct TypeMenu: View {
    @Bindable var model: AppModel
    let alert: PlannedAlert
    var idPrefix = "type"
    /// After Ring until stopped is set: asks how long before the start.
    var onAlarm: () -> Void = {}

    var body: some View {
        // Each choice is a toggle, so the menu checks the one in use. In
        // build 408 it showed no check, and the icon alone told which it
        // was (2026-12-19).
        Menu {
            Toggle(
                isOn: chosen(AlertType.alarm) {
                    Task { await model.setType(alert, AlertType.alarm) }
                    onAlarm()
                }
            ) {
                Label(TypeMenu.name(AlertType.alarm), systemImage: "alarm")
            }
            Toggle(
                isOn: chosen(AlertType.notification) {
                    Task { await model.setType(alert, AlertType.notification) }
                }
            ) {
                Label(TypeMenu.name(AlertType.notification), systemImage: "bell")
            }
            Toggle(
                isOn: chosen(AlertType.none) {
                    Task { await model.setType(alert, AlertType.none) }
                }
            ) {
                Label(TypeMenu.name(AlertType.none), systemImage: "bell.slash")
            }
            if alert.typeFrom == "set" {
                Button("Follow the calendar and the default") {
                    Task { await model.setType(alert, AlertType.default) }
                }
            }
        } label: {
            Label(TypeMenu.name(alert.type), systemImage: TypeMenu.symbol(alert.type))
                .labelStyle(.iconOnly)
                .font(.title3)
                .foregroundStyle(alert.isAlarm ? Color.accentColor : Color.secondary)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Type of \(alert.title): \(TypeMenu.name(alert.type))")
        .accessibilityIdentifier("\(idPrefix)-\(alert.key)")
    }

    /// On when the event already rings this way. Any tap picks it.
    private func chosen(_ type: String, pick: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { TypeMenu.name(alert.type) == TypeMenu.name(type) }, set: { _ in pick() })
    }

    static func name(_ type: String) -> String {
        switch type {
        case AlertType.alarm: "Ring until stopped"
        case AlertType.notification: "Ring once"
        default: "Off"
        }
    }

    static func symbol(_ type: String) -> String {
        switch type {
        case AlertType.alarm: "alarm.fill"
        case AlertType.notification: "bell"
        default: "bell.slash"
        }
    }
}

/// Delete this event, or every event in its series when it repeats. The
/// question is only which: one tap deletes, and Undo follows on the tab
/// (Neb, 2026-12-21). An event that does not repeat skips it.
struct DeleteChoices: View {
    @Bindable var model: AppModel
    let alert: PlannedAlert
    var done: () -> Void = {}

    var body: some View {
        if alert.recurring {
            Button("Delete This Event", role: .destructive) { delete(.occurrence) }
            Button("Delete All Events", role: .destructive) { delete(.series) }
        } else {
            Button("Delete Event", role: .destructive) { delete(.occurrence) }
        }
    }

    /// The event goes from the list on the tap, and abera.tech deletes it after.
    private func delete(_ scope: EditScope) {
        Task { await model.delete(.event(alert, scope: scope)) }
        done()
    }
}

/// A length typed as a number with its unit beside it: "30" and "minutes",
/// or "1.5" and "hours". The keyboard has the region's decimal mark.
struct SpanField: View {
    let title: String
    @Binding var span: TimeSpan
    let id: String
    /// Set by the form to put the cursor here.
    var focus: FocusState<Bool>.Binding?
    /// What the field shows. Zero shows as an empty field with a grey 0, so
    /// a typed number replaces it rather than landing beside it.
    @State private var text: String
    @State private var selection: TextSelection?
    @Environment(\.dynamicTypeSize) private var textSize

    init(title: String, span: Binding<TimeSpan>, id: String, focus: FocusState<Bool>.Binding? = nil) {
        self.title = title
        _span = span
        self.id = id
        self.focus = focus
        _text = State(initialValue: DecimalAmount.text(span.wrappedValue.amount))
    }

    /// The title, the number, and the unit on one line, then the title
    /// above the number and unit, then each on its own line. The unit's
    /// word never breaks: build 335 showed "min-utes" at Accessibility XXXL
    /// and clipped "Delay by" at the top of its row (2026-12-15).
    ///
    /// The layout follows the text size alone, as EveryRow's does. It was a
    /// ViewThatFits. At Accessibility L, typing 1 turned "minutes" into
    /// "minute", the row changed layout, the new field had no keyboard, and
    /// the next key went nowhere (CI on Xcode 27, 2026-12-19).
    var body: some View {
        if textSize >= .accessibility3 {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                amount
                unit
            }
        } else if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                HStack {
                    amount
                    unit
                    Spacer(minLength: 0)
                }
            }
        } else {
            // The title wraps and the number and unit keep their width, so
            // the row is never wider than the screen. Held to one line at its
            // full width, "After Tretinoin cream, on dry skin" ran 360 pt in
            // a 323 pt row on Neb's iPhone, and iOS centered the step's whole
            // row and cut both of its edges (2026-12-21, 19:58).
            HStack {
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                amount
                unit
            }
        }
    }

    private var amount: some View {
        TextField(title, text: $text, selection: $selection, prompt: Text("0"))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .frame(minWidth: 44, maxWidth: 80)
            .fixedSize(horizontal: true, vertical: false)
            .focused(optional: focus)
            .accessibilityIdentifier("\(id)-amount")
            .onChange(of: text) { _, typed in
                let cleaned = DecimalAmount.clean(typed)
                if cleaned != typed { text = cleaned }
                span.amount = DecimalAmount.value(cleaned)
            }
            // Put there by the form, the cursor holds the whole number, so
            // the digits typed next replace it.
            .onChange(of: focus?.wrappedValue ?? false) { _, now in
                if now, !text.isEmpty { selection = TextSelection(range: text.startIndex..<text.endIndex) }
            }
    }

    private var unit: some View {
        Picker(title, selection: $span.unit) {
            ForEach(TimeSpan.Unit.allCases, id: \.self) { unit in
                Text(unit.name(span.amount)).tag(unit)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        .accessibilityIdentifier("\(id)-unit")
    }
}

/// A number field for a length in a unit, with the region's decimal mark:
/// 1.5 hours. Empty is 0.
struct DecimalField: View {
    let title: String
    @Binding var amount: Double
    var focus: FocusState<Bool>.Binding?
    @State private var text: String

    init(_ title: String, amount: Binding<Double>, focus: FocusState<Bool>.Binding? = nil) {
        self.title = title
        _amount = amount
        self.focus = focus
        _text = State(initialValue: DecimalAmount.text(amount.wrappedValue))
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text("0"))
            .keyboardType(.decimalPad)
            .focused(optional: focus)
            .onChange(of: text) { _, typed in
                let cleaned = DecimalAmount.clean(typed)
                if cleaned != typed { text = cleaned }
                amount = DecimalAmount.value(cleaned)
            }
    }
}

extension View {
    /// `focused` when the form passes a focus, else nothing.
    @ViewBuilder func focused(optional focus: FocusState<Bool>.Binding?) -> some View {
        if let focus { focused(focus) } else { self }
    }
}

/// The alert on an event: on by default, ringing until stopped, at the
/// start unless a time before it is typed.
struct AlertFields: View {
    @Binding var on: Bool
    @Binding var type: String
    @Binding var lead: TimeSpan
    var series = false
    /// The cursor in "Before the start". Neb asked on 2026-12-15 for it to
    /// go there the moment the alert becomes an alarm.
    var leadFocus: FocusState<Bool>.Binding?

    var body: some View {
        Section {
            Toggle("Alert", isOn: $on)
                .accessibilityIdentifier("event-alert")
            if on {
                Picker("Rings", selection: $type) {
                    Text("Until stopped").tag(AlertType.alarm)
                    Text("Once").tag(AlertType.notification)
                }
                .accessibilityIdentifier("event-type")
                SpanField(title: "Before the start", span: $lead, id: "event-lead", focus: leadFocus)
            }
        } footer: {
            Text(footer)
        }
        .onChange(of: on) { was, now in
            if LeadPrompt.opens(wasOn: was, wasType: type, isOn: now, isType: type) { askLead() }
        }
        .onChange(of: type) { was, now in
            if LeadPrompt.opens(wasOn: on, wasType: was, isOn: on, isType: now) { askLead() }
        }
    }

    /// The field appears with the switch, so the cursor goes in once it is there.
    private func askLead() {
        guard let leadFocus else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            leadFocus.wrappedValue = true
        }
    }

    private var footer: String {
        let when = lead.minutes == 0 ? "at the start" : "\(lead.words()) before the start"
        let what =
            !on
            ? "No alert. The event is on Google Calendar."
            : type == AlertType.alarm
                ? "Rings \(when) until you stop it, on the phone and through Pushover."
                : "Rings once, \(when)."
        return series ? what + " The alert covers every event in the series." : what
    }
}

/// Change an event's title, start, length, location and alert, or delete
/// it. abera.tech makes the change in Google Calendar.
struct EventEditor: View {
    @Bindable var model: AppModel
    let alert: PlannedAlert
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var startsAt: Date
    @State private var length: TimeSpan
    @State private var location: String
    @State private var alerts: Bool
    @State private var type: String
    @State private var lead: TimeSpan
    @State private var leads: [EditableLead]
    @State private var leaveBy: Bool
    /// Nil follows the event.
    @State private var mode: EventMode?
    @State private var scope = EditScope.occurrence
    @State private var confirmingDelete = false
    @FocusState private var leadFocused: Bool
    /// Opened from the type menu's Ring until stopped: the alert is an
    /// alarm, and the cursor waits in "Before the start".
    let asksLead: Bool

    init(model: AppModel, alert: PlannedAlert, asksLead: Bool = false) {
        self.model = model
        self.alert = alert
        self.asksLead = asksLead
        _title = State(initialValue: alert.title)
        _startsAt = State(initialValue: alert.startsAt)
        _length = State(initialValue: TimeSpan(minutes: alert.durationMinutes ?? NewEvent.defaultLength.minutes))
        _location = State(initialValue: alert.location ?? "")
        _alerts = State(initialValue: alert.type != AlertType.none)
        _type = State(initialValue: alert.type == AlertType.notification ? AlertType.notification : AlertType.alarm)
        _lead = State(initialValue: TimeSpan(minutes: alert.leadMinutes))
        // Until he sets his own, the defaults for its mode: 10 and 2 minutes
        // before a virtual event, none before one in person.
        _leads = State(
            initialValue: alert.allNotifications.filter { $0.kind == .before }.compactMap(\.leadMinutes)
                .sorted(by: >).map { EditableLead(span: TimeSpan(minutes: $0)) })
        _leaveBy = State(initialValue: alert.leaveBy)
        _mode = State(initialValue: alert.mode)
        if asksLead {
            _alerts = State(initialValue: true)
            _type = State(initialValue: AlertType.alarm)
            // An event that was Off has no reminder for the cursor to wait
            // in, so it gets one, seeded with its old lead.
            if _leads.wrappedValue.isEmpty {
                _leads = State(initialValue: [EditableLead(span: TimeSpan(minutes: alert.leadMinutes))])
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        TextField("Title", text: $title)
                            .accessibilityIdentifier("edit-title")
                        // A started event keeps its own start in range.
                        DatePicker("Starts", selection: $startsAt, in: min(alert.startsAt, Date())...)
                        if alert.durationMinutes != nil {
                            SpanField(title: "Length", span: $length, id: "edit-length")
                        }
                        TextField("Location", text: $location)
                    }
                    Section {
                        Picker("Where", selection: $mode) {
                            Text("Found from the event: \(alert.detectedMode.name)").tag(EventMode?.none)
                            Text("In person").tag(EventMode?.some(.inPerson))
                            Text("Virtual").tag(EventMode?.some(.virtual))
                        }
                        .accessibilityIdentifier("event-mode")
                    } footer: {
                        Text(
                            (mode ?? alert.detectedMode) == .inPerson
                                ? "In person: get ready \(model.phone.getReadyMinutes) min before leaving, and leave to arrive \(model.phone.arrivalBufferMinutes) min early."
                                : "Virtual: reminders 10 and 2 min before, until you set your own.")
                    }
                    NotificationsSection(
                        on: $alerts, type: $type, leads: $leads, leaveBy: $leaveBy,
                        hasPlace: !location.trimmingCharacters(in: .whitespaces).isEmpty, series: alert.recurring,
                        leadFocus: $leadFocused)
                    if alert.recurring {
                        Section {
                            Picker("Change", selection: $scope) {
                                Text("This event").tag(EditScope.occurrence)
                                Text("All events").tag(EditScope.series)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("edit-scope")
                        } footer: {
                            Text("This event repeats.")
                        }
                    }
                    ForEach(problems, id: \.self) { problem in
                        Text(problem).foregroundStyle(.red)
                    }
                    Section {
                        // A repeating event asks which, in a dialog that hangs on
                        // the button, so iOS shows it there. On the form it
                        // opened 470 pt above (pass of 2026-12-18).
                        Button("Delete Event", role: .destructive) {
                            if alert.recurring {
                                confirmingDelete = true
                            } else {
                                Task { await model.delete(.event(alert, scope: .occurrence)) }
                                dismiss()
                            }
                        }
                        .accessibilityIdentifier("delete-event")
                        .confirmationDialog(
                            "Delete which \(alert.title)?", isPresented: $confirmingDelete, titleVisibility: .visible
                        ) {
                            DeleteChoices(model: model, alert: alert) { dismiss() }
                        }
                    }
                }
                .task {
                    // After the sheet rises, or the keyboard does not come up.
                    // The form builds only the rows on screen, and Where and
                    // its footer push the first reminder below them, so it is
                    // scrolled into view first (simulator, 2026-12-19).
                    guard asksLead else { return }
                    try? await Task.sleep(for: .milliseconds(350))
                    proxy.scrollTo(NotificationsSection.firstLead, anchor: .center)
                    try? await Task.sleep(for: .milliseconds(150))
                    leadFocused = true
                }
            }
            .navigationTitle("Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // The list shows the change on the tap. abera.tech
                    // makes it in Google Calendar after.
                    Button("Save") {
                        let (edit, alert, type) = (edit, alert, newType)
                        Task { await model.updateEvent(edit, of: alert, type: type) }
                        dismiss()
                    }
                    .disabled(!problems.isEmpty)
                    .accessibilityIdentifier("save-event")
                }
            }
        }
    }

    /// The alert type to set, or nil when it has not changed.
    private var newType: String? {
        let chosen = alerts ? type : AlertType.none
        return chosen == alert.type ? nil : chosen
    }

    private var edit: EventEdit {
        EventEdit(
            key: alert.key, scope: alert.recurring ? scope : .occurrence,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines), startsAt: startsAt,
            durationMinutes: alert.durationMinutes == nil ? nil : length.minutes,
            location: location.isEmpty ? nil : location,
            leadMinutes: alerts && leadsChanged ? (leads.map(\.span.minutes).max() ?? lead.minutes) : nil,
            // Sent only when changed: until then the reminders follow the mode.
            leads: alerts && leadsChanged ? leads.map(\.span.minutes) : nil,
            leaveBy: alerts && leaveBy != alert.leaveBy ? leaveBy : nil,
            mode: mode == alert.mode ? nil : mode?.rawValue ?? "auto")
    }

    private var leadsChanged: Bool {
        leads.map(\.span.minutes).sorted(by: >)
            != alert.allNotifications.filter { $0.kind == .before }.compactMap(\.leadMinutes).sorted(by: >)
    }

    private var problems: [String] {
        edit.problems(now: Date(), listedStart: alert.startsAt)
    }
}

/// One reminder in the editor, before it is saved.
struct EditableLead: Identifiable, Equatable {
    var id = UUID()
    var span: TimeSpan
}

/// An event's reminders: how they ring, each time before the start, and the
/// time to leave. Laid out as an alarm's steps are: one row each, a visible
/// delete, and Add. Neb asked on 2026-12-17 for several reminders on one
/// event and for alarms and events to work the same way.
struct NotificationsSection: View {
    @Binding var on: Bool
    @Binding var type: String
    @Binding var leads: [EditableLead]
    @Binding var leaveBy: Bool
    var hasPlace = false
    var series = false
    /// The cursor in the first "Before the start". Neb asked on 2026-12-15
    /// for it to go there the moment the alert becomes an alarm.
    var leadFocus: FocusState<Bool>.Binding?
    /// The first reminder's row, for the editor to scroll to.
    static let firstLead = "event-first-lead"

    var body: some View {
        Section {
            Toggle("Remind me", isOn: $on)
                .accessibilityIdentifier("event-alert")
            if on {
                Picker("Rings", selection: $type) {
                    Text("Until stopped").tag(AlertType.alarm)
                    Text("Once").tag(AlertType.notification)
                }
                .accessibilityIdentifier("event-type")
                ForEach(Array($leads.enumerated()), id: \.element.id) { index, $lead in
                    HStack {
                        SpanField(
                            title: "Before", span: $lead.span, id: "event-lead-\(index)",
                            focus: index == 0 ? leadFocus : nil)
                        Button(role: .destructive) {
                            let id = lead.id
                            leads.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle.fill").font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete the reminder \(EventNotification.leadText(lead.span.minutes))")
                        .accessibilityIdentifier("delete-lead-\(index)")
                    }
                    .id(index == 0 ? AnyHashable(Self.firstLead) : AnyHashable(lead.id))
                }
                Button {
                    let next = (leads.map(\.span.minutes).min() ?? 30)
                    leads.append(EditableLead(span: TimeSpan(minutes: next >= 10 ? next / 2 : 0)))
                } label: {
                    Label("Add Reminder", systemImage: "plus.circle")
                }
                .disabled(leads.count >= EventNotification.maxBefore)
                .accessibilityIdentifier("add-lead")
                Toggle("Get ready and time to leave", isOn: $leaveBy)
                    .disabled(!hasPlace)
                    .accessibilityIdentifier("event-leave-by")
                ForEach(EventEdit.leadProblems(leads.map(\.span.minutes)), id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text(footer)
        }
        .onChange(of: on) { was, now in
            if LeadPrompt.opens(wasOn: was, wasType: type, isOn: now, isType: type) { askLead() }
        }
        .onChange(of: type) { was, now in
            if LeadPrompt.opens(wasOn: on, wasType: was, isOn: on, isType: now) { askLead() }
        }
    }

    /// The field appears with the switch, so the cursor goes in once it is there.
    private func askLead() {
        guard let leadFocus else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            leadFocus.wrappedValue = true
        }
    }

    private var footer: String {
        guard on else { return "No reminder. The event is on Google Calendar." }
        let times = leads.map(\.span.minutes).sorted(by: >).map { EventNotification.leadText($0).lowercased() }
        let how = type == AlertType.alarm ? "rings until you stop it" : "rings once"
        var text =
            times.isEmpty
            ? "No reminder before the start."
            : "Each reminder \(how): \(times.joined(separator: ", ")). Each has Done, Delay, and Skip on the Agenda."
        text +=
            hasPlace
            ? " Get ready and time to leave ring as alarms, from the trip Maps works out."
            : " Time to leave needs a location."
        return series ? text + " The reminders cover every event in the series." : text
    }
}

// MARK: New event

/// A new calendar event: when it starts, how long it lasts, and its alert,
/// which is on and rings until stopped unless switched.
struct NewEventView: View {
    /// The title when the field is left empty.
    static let defaultTitle = "Event"

    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var startsAt = NewEvent.defaultStart()
    @State private var length = NewEvent.defaultLength
    @State private var location = ""
    @State private var alerts = true
    @State private var type = AlertType.alarm
    @State private var lead = TimeSpan(0, .minutes)
    @FocusState private var leadFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (optional)", text: $title, prompt: Text(Self.defaultTitle))
                        .accessibilityIdentifier("event-title")
                    DatePicker("Starts", selection: $startsAt, in: Date()...)
                        .accessibilityIdentifier("event-start")
                    SpanField(title: "Length", span: $length, id: "event-length")
                    TextField("Location", text: $location)
                } footer: {
                    Text("abera.tech adds it to your Google Calendar.")
                }
                AlertFields(on: $alerts, type: $type, lead: $lead, leadFocus: $leadFocused)
                ForEach(problems, id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
            }
            .navigationTitle("New Calendar Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // Listed on the tap. abera.tech adds it to Google Calendar after.
                    Button("Add") {
                        let event = event
                        Task { await model.createEvent(event) }
                        dismiss()
                    }
                    .disabled(!problems.isEmpty)
                    .accessibilityIdentifier("add-event")
                }
            }
        }
    }

    private var event: NewEvent {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return NewEvent(
            title: trimmed.isEmpty ? Self.defaultTitle : trimmed, startsAt: startsAt,
            durationMinutes: length.minutes,
            location: location.isEmpty ? nil : location, type: alerts ? type : AlertType.none,
            leadMinutes: alerts ? lead.minutes : nil)
    }

    private var problems: [String] {
        event.problems(now: Date())
    }
}

struct StatusSection: View {
    @Bindable var model: AppModel

    var body: some View {
        if let until = model.state?.mutedUntil, until > Date() {
            Section {
                HStack {
                    // Mute silences calendar alerts. The Alarms tab's alarms
                    // still ring, and the banner says so (2026-12-15).
                    Label(
                        "Calendar alerts muted until \(until, format: .dateTime.weekday().hour().minute()). Alarms on the Alarms tab still ring.",
                        systemImage: "bell.slash"
                    )
                    .accessibilityIdentifier("muted")
                    Spacer()
                    Button("Unmute") { Task { await model.unmute() } }
                        .accessibilityIdentifier("unmute")
                }
            }
        }
        if let refused = model.report?.refused, !refused.isEmpty {
            Section {
                Label(
                    "\(refused.count) alarm(s) could not be set on this phone.", systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.red)
            }
        }
        if let write = model.state?.calendarWrite {
            Section {
                Label(
                    "Saved on abera.tech, not in Google Calendar: \(write)",
                    systemImage: "calendar.badge.exclamationmark"
                )
                .foregroundStyle(.orange)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("calendar-write")
            }
        }
        if let fetchError = model.state?.lastFetchError {
            Section {
                Label(
                    "abera.tech could not read the calendar: \(fetchError)",
                    systemImage: "calendar.badge.exclamationmark"
                )
                .foregroundStyle(.red)
            }
        }
    }
}

struct Footer: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let at = model.report?.at, model.report?.error == nil {
                Text("Synced \(at, format: .dateTime.hour().minute()).")
                    .accessibilityIdentifier("synced")
            }
            if model.notificationCount > 0 {
                Text("\(model.notificationCount) notification(s) go through Pushover only.")
            }
            Text(
                "Tap the icon beside an event to choose Ring until stopped, Ring once or Off. Swipe to skip one day. Pull down to sync."
            )
        }
    }
}

// MARK: Ready to ring

/// What iOS tells the app about this phone, for the readiness checks.
struct DeviceReading: Equatable, Sendable {
    var backgroundRefresh: Bool
    var pushRegistered: Bool
    var lowPower: Bool
    /// Nil when iOS does not say.
    var pushover: Bool?
}

/// The phone settings an alarm depends on, and the test alarm.
protocol DeviceChecks: Sendable {
    @MainActor func read() -> DeviceReading
    /// When the owner said the test alarm rang loud enough.
    var testHeardAt: Date? { get }
    func markTestHeard(_ at: Date)
    /// Sets an alarm 10 seconds from now with the chosen sound. False when iOS refused it.
    func ringTest(sound: String) async -> Bool
    /// Starts the timer: a countdown on the Lock Screen that rings until
    /// stopped. Nil when iOS refused it, else when it rings.
    func startTimer(seconds: Int, label: String, sound: String) async -> Date?
    func cancelTimer() async
    /// When the running timer rings. Nil when none runs.
    func timerEndsAt() async -> Date?
    /// The running timer's label, for the widgets.
    func timerLabel() async -> String
}

/// The real phone.
struct SystemDevice: DeviceChecks {
    static let heardKey = "test-alarm-heard-at"
    nonisolated static let testAlarmID = UUID(uuidString: "5E57A1A2-7E57-4000-8000-000000000002")!
    nonisolated static let timerID = UUID(uuidString: "5E57A1A2-7E57-4000-8000-000000000003")!
    static let timerKey = "timer-ends-at"
    static let timerLabelKey = "timer-label"
    static let log = Logger(subsystem: "tech.abera.alarms", category: "timer")

    func startTimer(seconds: Int, label: String, sound: String) async -> Date? {
        try? AlarmManager.shared.cancel(id: Self.timerID)
        do {
            try await Ringer.schedule(.timer(id: Self.timerID, seconds: seconds, label: label, sound: sound))
            let endsAt = Date().addingTimeInterval(TimeInterval(seconds))
            UserDefaults.standard.set(endsAt, forKey: Self.timerKey)
            UserDefaults.standard.set(label, forKey: Self.timerLabelKey)
            return endsAt
        } catch {
            // The reason is in the log: the page can only say iOS refused.
            Self.log.error(
                "timer refused: \(String(describing: error), privacy: .public), authorization \(String(describing: AlarmManager.shared.authorizationState), privacy: .public)"
            )
            return nil
        }
    }

    func cancelTimer() async {
        try? AlarmManager.shared.cancel(id: Self.timerID)
        UserDefaults.standard.removeObject(forKey: Self.timerKey)
    }

    func timerEndsAt() async -> Date? {
        let running = (try? AlarmManager.shared.alarms.contains { $0.id == Self.timerID }) ?? false
        guard running else {
            UserDefaults.standard.removeObject(forKey: Self.timerKey)
            return nil
        }
        return UserDefaults.standard.object(forKey: Self.timerKey) as? Date
    }

    func timerLabel() async -> String { UserDefaults.standard.string(forKey: Self.timerLabelKey) ?? "Timer" }

    @MainActor func read() -> DeviceReading {
        let app = UIApplication.shared
        return DeviceReading(
            backgroundRefresh: app.backgroundRefreshStatus == .available,
            pushRegistered: app.isRegisteredForRemoteNotifications,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            // Info.plist lists the pushover scheme, so iOS answers.
            pushover: URL(string: "pushover://").map(app.canOpenURL))
    }

    var testHeardAt: Date? { UserDefaults.standard.object(forKey: Self.heardKey) as? Date }

    func markTestHeard(_ at: Date) { UserDefaults.standard.set(at, forKey: Self.heardKey) }

    func ringTest(sound: String) async -> Bool {
        try? AlarmManager.shared.cancel(id: Self.testAlarmID)
        do {
            try await Ringer.schedule(.test(id: Self.testAlarmID, now: Date(), sound: sound))
            return true
        } catch {
            return false
        }
    }
}

/// The checks that fail. The tabs show the warnings at the top. The
/// blocking ones hold the app on the setup screen.
struct ReadinessSection: View {
    @Bindable var model: AppModel
    /// The tabs show the warnings. The setup screen, over them, shows every check.
    var warningsOnly = true

    var body: some View {
        ForEach(model.checks.filter { !warningsOnly || $0.severity == .warning }) { check in
            Section {
                CheckRow(model: model, check: check)
            }
        }
    }
}

/// Every check that fails, until the blocking ones pass. The app opens on
/// it after pairing and on every launch while one fails.
struct ReadyView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(
                        "Alarms ring only when each item marked red is fixed. The app checks again every time it opens."
                    )
                }
                ReadinessSection(model: model, warningsOnly: false)
            }
            .navigationTitle("Ready to Ring")
            .refreshable { await model.checkReadiness() }
        }
        .interactiveDismissDisabled()
    }
}

struct CheckRow: View {
    @Bindable var model: AppModel
    let check: ReadinessCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                check.title,
                systemImage: check.severity == .blocking ? "xmark.octagon.fill" : "exclamationmark.triangle"
            )
            .font(.headline)
            .foregroundStyle(check.severity == .blocking ? Color.red : Color.orange)
            Text(check.detail).font(.subheadline)
            fix
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("check-\(check.kind.rawValue)")
    }

    @ViewBuilder private var fix: some View {
        switch check.fix {
        case .allowAlarms where model.permission == .notAsked:
            Button("Allow alarms") { Task { await model.requestPermission() } }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("allow-alarms")
        case .allowAlarms, .openSettings:
            Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                .accessibilityIdentifier("open-settings-\(check.kind.rawValue)")
        case .testAlarm:
            TestAlarmControls(model: model)
        case .sync:
            Button("Sync now") { Task { await model.sync() } }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("sync-now")
        case .none:
            EmptyView()
        }
    }
}

/// The test alarm: ring it, then say whether it was heard. A silent test
/// shows the settings that set an alarm's volume, and rings again.
struct TestAlarmControls: View {
    @Bindable var model: AppModel

    var body: some View {
        if let at = model.testRingsAt {
            Text(
                "It rings at \(at, format: .dateTime.hour().minute().second()). Lock the phone to hear it as you would at night."
            )
            .font(.subheadline)
            .accessibilityIdentifier("test-rings-at")
            HStack {
                Button("I heard it") { Task { await model.heardTest() } }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("heard-test")
                Button("I didn't hear it") { model.missedTest() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("missed-test")
            }
        } else if model.testMissed {
            Text(
                "Settings > Sounds & Haptics > Alarms and Timers: turn Match Ringtone Volume off and drag the slider all the way right. Then ring it again. If it is still silent, restart the phone and try once more."
            )
            .font(.subheadline)
            .accessibilityIdentifier("test-missed-help")
            HStack {
                Button("Ring it again") { Task { await model.ringTestAlarm() } }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("ring-test-again")
                Button("Dismiss") { model.dismissTestHelp() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("dismiss-test-help")
            }
        } else {
            Button("Ring a test alarm") { Task { await model.ringTestAlarm() } }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("ring-test")
        }
        if let error = model.testError {
            Text(error).foregroundStyle(.red).font(.subheadline)
                .accessibilityIdentifier("test-error")
        }
    }
}

// MARK: Timer

/// A timer: a length typed with its unit and an optional label. It counts
/// down on the Lock Screen and in the Dynamic Island, then rings until stopped.
struct TimerSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var length = TimerLength.standard
    @State private var label = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Length") {
                        HStack {
                            DecimalField("Length", amount: $length.amount)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 80)
                                .accessibilityIdentifier("timer-amount")
                            Picker("Unit", selection: $length.unit) {
                                ForEach(TimerLength.Unit.allCases, id: \.self) { unit in
                                    Text(unit.name(length.amount)).tag(unit)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .accessibilityIdentifier("timer-unit")
                        }
                    }
                    TextField("Label (optional)", text: $label, prompt: Text("Timer"))
                        .accessibilityIdentifier("timer-label")
                } footer: {
                    Text("Counts down on the Lock Screen and rings until you stop it, through silent mode and Focus.")
                }
                ForEach(length.problems, id: \.self) { problem in
                    Text(problem).foregroundStyle(.red)
                }
                if let error = model.timerError {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle("Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        Task {
                            // waits: AlarmKit answers on the phone, in milliseconds.
                            if await model.startTimer(length, label: label) { dismiss() }
                        }
                    }
                    .disabled(!length.problems.isEmpty)
                    .accessibilityIdentifier("start-timer")
                }
            }
        }
    }
}

/// The running timer at the top of the Alarms tab: its label, the time
/// left, and Cancel.
struct TimerSection: View {
    @Bindable var model: AppModel
    var ticking = true

    var body: some View {
        if model.timerEndsAt != nil {
            Section {
                RunningTimer(model: model, ticking: ticking)
            }
        }
    }
}

/// The running timer's row: its label, the time left, and Cancel. At zero
/// it reads Ringing and the button reads Stop. The row goes once the ring
/// is stopped, here or on the Lock Screen.
struct RunningTimer: View {
    @Bindable var model: AppModel
    var ticking = true
    var row = "timer-row"
    var cancel = "cancel-timer"

    var body: some View {
        if let endsAt = model.timerEndsAt {
            TimelineView(Ticking.schedule(ticking)) { context in
                let left = Int(endsAt.timeIntervalSince(context.date).rounded(.up))
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.timerLabel).font(.headline)
                        Text(left > 0 ? TimerLength.clock(left) : "Ringing")
                            .font(.title2.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(row)
                    Spacer()
                    Button(left > 0 ? "Cancel" : "Stop", role: .destructive) { Task { await model.cancelTimer() } }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier(cancel)
                }
            }
            .task(id: endsAt) { await model.followTimer() }
        }
    }
}

/// The countdown at the top of the Timer tab: a length typed with its
/// unit, and Start timer in one tap. While it runs, the time left and
/// Cancel take its place.
struct TimerPanel: View {
    @Bindable var model: AppModel
    var ticking = true
    /// The length field's focus, held by the tab so its keyboard's Done can
    /// end it.
    var typing: FocusState<Bool>.Binding
    @State private var length = TimerLength.standard
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 6) {
            if model.timerEndsAt != nil {
                RunningTimer(model: model, ticking: ticking, row: "countdown-row", cancel: "countdown-cancel")
            } else {
                // One line, then Start timer below the length, then each on
                // its own line. At Accessibility XXXL build 335 set
                // "minutes" one letter to a line and read "S…" for Start
                // timer (2026-12-15). The layout follows the text size
                // alone: a ViewThatFits changed layout when a typed digit
                // changed the unit's word, and the new field had no
                // keyboard (SpanField, CI on Xcode 27, 2026-12-19).
                if textSize >= .accessibility3 {
                    VStack(alignment: .leading, spacing: 8) {
                        amountField
                        unitPicker
                        startButton
                    }
                } else if textSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            amountField
                            unitPicker
                            Spacer(minLength: 0)
                        }
                        startButton
                    }
                } else {
                    HStack(spacing: 12) {
                        amountField
                        unitPicker
                        Spacer()
                        startButton
                    }
                }
            }
            ForEach(length.problems, id: \.self) { problem in
                Text(problem).font(.footnote).foregroundStyle(.red)
            }
            if let error = model.timerError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("countdown-error")
            }
        }
        .padding(.horizontal)
    }

    private var amountField: some View {
        DecimalField("Length", amount: $length.amount, focus: typing)
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .frame(width: 72)
            .accessibilityIdentifier("countdown-amount")
    }

    private var unitPicker: some View {
        Picker("Unit", selection: $length.unit) {
            ForEach(TimerLength.Unit.allCases, id: \.self) { unit in
                Text(unit.name(length.amount)).tag(unit)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        .accessibilityIdentifier("countdown-unit")
    }

    private var startButton: some View {
        Button {
            typing.wrappedValue = false
            Task { _ = await model.startTimer(length, label: "") }
        } label: {
            Text("Start timer")
                .font(.headline)
                .lineLimit(1)
                .fixedSize()
                .frame(minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!length.problems.isEmpty)
        .accessibilityIdentifier("countdown-start")
    }
}
