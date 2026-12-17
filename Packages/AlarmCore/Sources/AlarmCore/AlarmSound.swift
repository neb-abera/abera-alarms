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
}
