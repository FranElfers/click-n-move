import Foundation

/// User preferences, persisted in `UserDefaults`.
@MainActor
final class Settings {
    static let defaultThreshold: Float = 350

    private enum Key {
        static let enabled = "enabled"
        static let fingerCount = "fingerCount"
        static let threshold = "threshold"
    }

    private let defaults: UserDefaults
    var onChange: (() -> Void)?

    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Key.enabled); onChange?() }
    }

    /// 1 or 2 fingers.
    var fingerCount: Int {
        didSet { defaults.set(fingerCount, forKey: Key.fingerCount); onChange?() }
    }

    var threshold: Float {
        didSet { defaults.set(threshold, forKey: Key.threshold); onChange?() }
    }

    init(defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            Key.enabled: true,
            Key.fingerCount: 1,
            Key.threshold: Self.defaultThreshold,
        ])
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        fingerCount = defaults.integer(forKey: Key.fingerCount) == 2 ? 2 : 1
        threshold = defaults.float(forKey: Key.threshold)
    }

    var touchConfig: TouchMonitor.Config {
        TouchMonitor.Config(fingerCount: fingerCount, threshold: threshold)
    }
}
