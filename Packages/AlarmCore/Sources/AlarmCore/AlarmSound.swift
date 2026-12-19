import Foundation

/// The file each alarm plays. No alarm plays AlarmKit's `.default`. On
/// 2026-12-16 two alarms set to "default" made no sound Neb heard in his
/// car, with music on the car audio. A Clock alarm rang there the same day.
/// "default", and any name this build does not bundle, plays Siren: the
/// loudest of the five, at -2.9 dBFS RMS with sound in all 28 s.
public enum AlarmSound {
    /// What "default" plays.
    public static let loudest = "siren"

    /// The bundled file for a sound name from the settings: "siren.caf".
    public static func file(_ name: String) -> String {
        let bundled = PhoneSettings.sounds.map(\.value).filter { $0 != PhoneSettings.defaultSound }
        return (bundled.contains(name) ? name : loudest) + ".caf"
    }

    /// Whether AlarmKit gets the bundled file, or its default on the one
    /// system that cannot play a file. SpringBoard on the iOS 26 simulator
    /// aborts in ToneLibrary (`-[TLAlertQueuePlayerController
    /// _prepareAudioEnvironmentForStateDescriptor:isForMusicPlayback:]`,
    /// an unrecognized selector) when an alarm plays a named sound. CI run
    /// 50208787627 crashed it three times on 2026-12-18. The iOS 27
    /// simulator plays Siren, and a phone always gets the file.
    public static func playsFile(simulator: Bool, iosMajor: Int) -> Bool {
        !simulator || iosMajor >= 27
    }
}
