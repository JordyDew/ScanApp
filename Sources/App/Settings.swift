import Foundation

/// Sleutels en standaardwaarden voor de instellingen.
enum SettingsKey {
    static let autoAdvance = "autoAdvance"
    static let tones = "tones"
    static let splitBooks = "splitBooks"
    static let useLiDAR = "useLiDAR"
    static let enhance = "enhance"
    static let straighten = "straighten"
    static let autoTorch = "autoTorch"

    static let defaults: [String: Any] = [
        autoAdvance: true,
        tones: true,
        splitBooks: false,
        useLiDAR: true,
        enhance: true,
        straighten: true,
        autoTorch: true
    ]

    static func register() {
        UserDefaults.standard.register(defaults: defaults)
    }
}
