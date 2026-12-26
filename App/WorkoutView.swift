import AVFoundation
import ActivityKit
import AlarmCore
import SwiftUI
import UIKit

/// The Timer tab: the countdown timer, the workout clock, the set it is timing, Next set, the
/// rest countdown, and the sets done. Every interval the phone says the
/// time on the clock.
struct WorkoutView: View {
    @Bindable var model: AppModel
    @Bindable var timer: WorkoutModel
    var onScreen = true
    @AppStorage(IntentLog.key) private var lockScreenLog = ""
    @FocusState private var typingLength: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var workout: Workout { timer.workout }

    var body: some View {
        NavigationStack {
            Group {
                // At the accessibility sizes the panel fills the screen and
                // more, and the list below it was a sliver a few points tall
                // (build 335, 2026-12-15). There the panel is the list's first
                // row, so one scroll reaches everything.
                if textSize.isAccessibilitySize {
                    List {
                        Section { panel }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                        sections
                    }
                    .scrollContentBackground(.hidden)
                } else {
                    VStack(spacing: 0) {
                        panel
                        List { sections }
                            .scrollContentBackground(.hidden)
                    }
                }
            }
            // Pinned to the top. With the keyboard up the tab is shorter
            // than its content, and a centered stack put the timer's
            // length and Start timer under the navigation bar.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Timer")
            .barBackdrops()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .background { AudioProbe() }
        }
    }

    private var panel: some View {
        VStack(spacing: 12) {
            TimerPanel(model: model, ticking: onScreen, typing: $typingLength)
            Divider().padding(.horizontal)
            Text("Set \(workout.set)")
                .font(.title2.weight(.semibold))
                .accessibilityIdentifier("workout-set")
            // Four ticks a second while it runs on screen, so the
            // seconds turn over on time. Otherwise it waits a day.
            TimelineView(.periodic(from: .now, by: onScreen && workout.running ? 0.25 : 86_400)) { context in
                VStack(spacing: 4) {
                    Text(Workout.clock(workout.elapsed(at: context.date)))
                        .font(.system(size: 80, weight: .light).monospacedDigit())
                        .accessibilityIdentifier("workout-clock")
                    if !workout.sets.isEmpty {
                        Text("Total \(Workout.clock(workout.total(at: context.date)))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("workout-total")
                    }
                }
            }
            // Side by side when both words fit, else one above the
            // other. At Accessibility XXXL "Next set" read "Nex…"
            // (2026-12-15).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    startButton(whole: true)
                    nextSetButton(whole: true)
                }
                VStack(spacing: 12) {
                    startButton(whole: false)
                    nextSetButton(whole: false)
                }
            }
            .padding(.horizontal)
            Button(role: .destructive) {
                timer.stop()
            } label: {
                Text("Stop")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!workout.started)
            .padding(.horizontal)
            .accessibilityIdentifier("workout-stop")
            if let last = lockScreenLog.split(separator: "\n").first {
                Text("Last Lock Screen press: \(last)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lock-screen-last")
            }
            if let problem = timer.problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .accessibilityIdentifier("workout-problem")
            }
            Divider().padding(.horizontal)
            RestPanel(onScreen: onScreen)
        }
        .padding(.vertical)
    }

    private func startButton(whole: Bool) -> some View {
        Button {
            timer.startOrPause()
        } label: {
            Text(workout.running ? "Pause" : workout.started ? "Resume" : "Start")
                .font(.title3.weight(.semibold))
                .wholeWords(whole)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.bordered)
        .tint(workout.running ? .orange : .green)
        .accessibilityIdentifier("workout-start")
    }

    private func nextSetButton(whole: Bool) -> some View {
        Button {
            timer.nextSet()
        } label: {
            Text("Next set")
                .font(.title3.weight(.semibold))
                .wholeWords(whole)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!workout.started)
        .accessibilityIdentifier("workout-next-set")
    }

    @ViewBuilder private var sections: some View {
        // First, so the newest set shows without a scroll in
        // the room the panel above leaves the list.
        if !workout.sets.isEmpty {
            Section("Sets done") {
                ForEach(Array(workout.sets.enumerated()).reversed(), id: \.offset) { index, time in
                    LabeledContent("Set \(index + 1)", value: Workout.clock(time))
                        .monospacedDigit()
                        .accessibilityIdentifier("workout-done-\(index + 1)")
                }
            }
        }
        Section {
            Picker("Say the time every", selection: $timer.interval) {
                ForEach(Workout.intervals, id: \.self) { seconds in
                    Text(Workout.intervalText(seconds)).tag(seconds)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("workout-interval")
        } footer: {
            Text(
                workout.interval == 0
                    ? "The timer is silent."
                    : "A voice says the time on the clock, over music and with the phone locked. Next set says the set's number. Stop ends the set and the voice."
            )
        }
        Section {
            if lockScreenLog.isEmpty {
                Text("No Lock Screen button has reached the app yet.")
                    .foregroundStyle(.secondary)
            } else {
                Text(lockScreenLog)
                    .monospacedDigit()
                    .accessibilityIdentifier("lock-screen-log-entries")
            }
        } header: {
            Text("Lock Screen buttons")
        } footer: {
            Text("Each press of a Lock Screen button that reaches the app, newest first.")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // The two reset buttons leave the title 30 pt, and it read
        // "Ti...". The tab bar names the page. The title stays for
        // VoiceOver and the bar shows nothing in its place.
        ToolbarItem(placement: .principal) {
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
        }
        // Two buttons, one tap each, no confirmation (Neb, 2026-11-04).
        ToolbarItem(placement: .topBarLeading) {
            Button("Reset Everything") { Task { await timer.resetEverything() } }
                .accessibilityIdentifier("workout-reset-everything")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Reset Session") { timer.resetSession() }
                .disabled(!workout.started && workout.sets.isEmpty)
                .accessibilityIdentifier("workout-reset-session")
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { typingLength = false }
                .accessibilityIdentifier("countdown-keyboard-done")
        }
    }
}

/// The workout timer's state, kept on the phone so it survives the app
/// being closed, the voice that says the times, and its Live Activity. One
/// for the app, so the Lock Screen's buttons and the Timer tab change the
/// same workout.
@MainActor
@Observable
final class WorkoutModel {
    static let shared = WorkoutModel()
    static let key = "workout"

    private(set) var workout: Workout
    /// Why the workout is not on the Lock Screen, when it could not go
    /// there.
    private(set) var problem: String?
    @ObservationIgnored private let store: UserDefaults?
    /// Off in -demo mode, so the UI tests show nothing on the Lock Screen.
    /// -demo-lock-screen turns it back on, to look at the Live Activity in a
    /// simulator.
    @ObservationIgnored private let system: Bool
    @ObservationIgnored private let voice = WorkoutVoice()
    @ObservationIgnored private var marks: Task<Void, Never>?
    /// The Lock Screen's latest change. Each waits for the one before.
    @ObservationIgnored private var showing: Task<Void, Never>?

    /// No store in -demo mode, so every UI test starts at set 1.
    private init() {
        let demo = ProcessInfo.processInfo.arguments.contains("-demo")
        let lockScreen = ProcessInfo.processInfo.arguments.contains("-demo-lock-screen")
        // -demo-lock-screen keeps the workout in the app's own store, from
        // set 1, so the app iOS launches for a Lock Screen button (with no
        // arguments) finds the same workout.
        // -reset-lock-screen starts that store and the Lock Screen list
        // empty. A UI test passes it on its first launch only, because iOS
        // can end a backgrounded app and the test's next activate relaunches
        // it with the same arguments.
        if demo && ProcessInfo.processInfo.arguments.contains("-reset-lock-screen") {
            UserDefaults.standard.removeObject(forKey: Self.key)
            UserDefaults.standard.removeObject(forKey: IntentLog.key)
        }
        store = demo && !lockScreen ? nil : .standard
        system = !demo || lockScreen
        workout =
            store?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Workout.self, from: $0) } ?? Workout()
        // One instance per launch: a fresh launch says the time every 30 s.
        workout.launched()
        follow()
        show()
    }

    var interval: Int {
        get { workout.interval }
        set {
            workout.interval = newValue
            changed()
        }
    }

    /// Starts or resumes the clock. A running clock keeps running.
    func start() {
        workout.start(at: Date())
        changed()
    }

    func startOrPause() {
        if workout.running { workout.pause(at: Date()) } else { workout.start(at: Date()) }
        changed()
    }

    func nextSet() {
        workout.nextSet(at: Date())
        changed()
        voice.say("Set \(workout.set)")
    }

    /// Done: the set is recorded, the clock reads 0:00, and the voice and
    /// its audio are off.
    func stop() {
        workout.stop(at: Date())
        changed()
    }

    func resetSession() {
        workout.resetSession()
        changed()
    }

    /// A new timer, and the rest back to its 1:30 default.
    func resetEverything() async {
        workout.resetEverything()
        changed()
        await RestModel.shared.resetToDefault()
    }

    /// Returns once the Lock Screen shows the latest change.
    func settled() async {
        await showing?.value
    }

    private func changed() {
        if let data = try? JSONEncoder().encode(workout) { store?.set(data, forKey: Self.key) }
        follow()
        show()
    }

    /// Keeps the workout on the Lock Screen from Start until Stop or Reset
    /// Session.
    private func show() {
        guard system else { return }
        let workout = workout
        let previous = showing
        showing = Task {
            await previous?.value
            guard workout.started else {
                for activity in Activity<WorkoutAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                return
            }
            let content = ActivityContent(
                state: WorkoutAttributes.ContentState(
                    set: workout.set, startedAt: workout.startedAt, held: workout.held),
                staleDate: nil)
            if let activity = Activity<WorkoutAttributes>.activities.first {
                await activity.update(content)
                return
            }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                problem =
                    "Live Activities are off for aberaTech, so the timer is not on the Lock Screen. Settings > Apps > aberaTech > Live Activities."
                return
            }
            do {
                _ = try Activity.request(attributes: WorkoutAttributes(), content: content)
                problem = nil
            } catch {
                problem = "The timer could not go on the Lock Screen: \(error.localizedDescription)"
            }
        }
    }

    /// Says each mark while the clock runs and the interval is on. A mark
    /// more than 2 s late is skipped: the time it names has passed.
    private func follow() {
        marks?.cancel()
        marks = nil
        guard workout.running, workout.interval > 0 else {
            voice.end()
            return
        }
        voice.begin()
        let workout = workout
        let voice = voice
        marks = Task {
            var after = Date()
            while let mark = workout.nextAnnouncement(after: after) {
                try? await Task.sleep(for: .seconds(max(0, mark.at.timeIntervalSinceNow)))
                if Task.isCancelled { return }
                if Date().timeIntervalSince(mark.at) < 2 { voice.say(Workout.spoken(mark.seconds)) }
                after = max(mark.at, Date())
            }
        }
    }
}

/// Says the workout's times over music, in earbuds or on the speaker, with
/// the phone locked and the silent switch on. iOS keeps an app running in
/// the background only while it plays audio, so silence plays between the
/// times. Music is lowered while the voice speaks, and a podcast pauses.
///
/// Nothing here touches audio until the voice first starts. Built at launch,
/// the engine opened the audio hardware, and when the audio server answered
/// late AudioToolbox aborted the whole app (two crashes on 2026-12-15,
/// `_ReportRPCTimeout` under `AURemoteIO::Initialize`). An abort there
/// cannot be caught, so the only fix is not to start it at launch.
@MainActor
final class WorkoutVoice: NSObject, AVSpeechSynthesizerDelegate {
    private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    private lazy var engine: AVAudioEngine = makeEngine()
    private let silence = AVAudioPlayerNode()
    private let quiet: AVAudioPCMBuffer?
    private lazy var voice = WorkoutVoice.bestVoice()
    private var on = false
    /// Audio engines built in this run. A UI test reads it in demo mode: 0
    /// after launch.
    static private(set) var enginesBuilt = 0
    private var ducking = Ducking()
    /// The next attempt to bring music up, or the backstop.
    private var restoring: Task<Void, Never>?

    override init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        quiet = format.flatMap { AVAudioPCMBuffer(pcmFormat: $0, frameCapacity: 44_100) }
        if let quiet, let samples = quiet.floatChannelData {
            quiet.frameLength = quiet.frameCapacity
            samples[0].update(repeating: 0, count: Int(quiet.frameLength))
        }
        super.init()
        // Arrives on any thread. The main queue hands it to this actor.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.InterruptionType.init) == .ended else { return }
            MainActor.assumeIsolated { self?.resume() }
        }
    }

    /// The engine that plays the silence, built on the voice's first start.
    private func makeEngine() -> AVAudioEngine {
        Self.enginesBuilt += 1
        let engine = AVAudioEngine()
        engine.attach(silence)
        engine.connect(silence, to: engine.mainMixerNode, format: quiet?.format)
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
        return engine
    }

    /// Starts the silence that keeps the app running. Music keeps playing.
    func begin() {
        guard !on else { return }
        on = true
        mix()
    }

    func end() {
        guard on else { return }
        on = false
        restoring?.cancel()
        restoring = nil
        ducking = Ducking()
        synthesizer.stopSpeaking(at: .immediate)
        silence.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func say(_ text: String) {
        guard on else { return }
        ducking.willSpeak()
        // A finish iOS never reports would leave music down. The backstop
        // brings it up once the synthesizer is quiet.
        restoring?.cancel()
        restoring = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Ducking.backstop))
            guard !Task.isCancelled, let self, !self.synthesizer.isSpeaking, self.ducking.settle() else { return }
            self.unduck(attempt: 0)
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    /// Counts utterances rather than asking `isSpeaking`, which can still
    /// read true when the finish arrives.
    private func finished() {
        guard on, ducking.finished() else { return }
        restoring?.cancel()
        unduck(attempt: 0)
    }

    /// Music comes back up once the voice is done. Ducking ends only when
    /// the session is switched off, so the silence stops for a moment. iOS
    /// refuses that while the speech audio winds down: the silence plays
    /// again to keep the app running, and the attempt is made again.
    private func unduck(attempt: Int) {
        guard on, ducking.ducked else { return }
        silence.stop()
        engine.stop()
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            restart()
            guard let delay = Ducking.retryDelay(after: attempt) else { return }
            restoring = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.ducking.speaking == 0 else { return }
                self.unduck(attempt: attempt + 1)
            }
            return
        }
        ducking.restored()
        mix()
    }

    private func mix() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers])
        try? session.setActive(true)
        restart()
    }

    /// Plays the silence again after a route change or a pause.
    private func restart() {
        guard on, let quiet else { return }
        silence.stop()
        do { try engine.start() } catch { return }
        silence.scheduleBuffer(quiet, at: nil, options: .loops)
        silence.play()
    }

    /// After a call or another app's audio ends.
    private func resume() {
        guard on else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        restart()
    }

    /// The best voice installed for the phone's language: premium, then
    /// enhanced, then the default. Novelty voices are left out.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == language && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }
}

/// In a demo run, how many audio engines the app has built, for a UI test.
/// None should be built at launch.
private struct AudioProbe: View {
    var body: some View {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demo") {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("audio-engines-\(WorkoutVoice.enginesBuilt)")
            }
        #endif
    }
}
