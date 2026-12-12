import CoreFoundation
import os

/// Reads trackpad pressure in real time and reports Force Clicks.
///
/// Like macOS (measured with scripts/forcecurve.swift), there are two triggers:
/// the fixed threshold, reached by slow presses, and a firm rise, which fires
/// earlier at a lower pressure when the finger presses steadily.
///
/// The frame callback runs on a private MultitouchSupport thread; shared state is
/// guarded by a lock and the force-click event is delivered on the main actor.
final class TouchMonitor: @unchecked Sendable {
    struct Config: Sendable, Equatable {
        var fingerCount: Int
        var threshold: Float
    }

    struct Reading: Sendable {
        var pressure: Float = 0
        var peak: Float = 0
        var fingerCount = 0
    }

    private struct State {
        var config: Config
        var reading = Reading()
        var armed = true
        /// Recent (timestamp, pressure) frames, covering at least `riseWindow`.
        var history: [(t: Double, pressure: Float)] = []
    }

    /// Pressure must fall below this fraction of the threshold to re-arm.
    private static let rearmRatio: Float = 0.6

    /// Rise trigger: pressure above `riseFloorRatio` × threshold that climbed at
    /// least `riseDeltaRatio` × threshold over the last `riseWindow` seconds.
    /// With macOS's ~575 that is 260 after +86 in 250 ms (≈ 345/s sustained).
    private static let riseWindow = 0.25
    private static let riseFloorRatio: Float = 0.45
    private static let riseDeltaRatio: Float = 0.15

    /// The C callback can't capture context, so it reaches the monitor through here.
    private static let active = OSAllocatedUnfairLock<TouchMonitor?>(initialState: nil)

    private let framework: MultitouchFramework
    private let onForceClick: @MainActor @Sendable () -> Void
    private let state: OSAllocatedUnfairLock<State>
    private var deviceList: CFArray?
    private var devices: [MTDeviceRef] = []

    private let callback: MTFrameCallback = { _, touches, count, timestamp, _ in
        TouchMonitor.active.withLock { $0 }?.process(touches, count: Int(count), at: timestamp)
    }

    init?(config: Config, onForceClick: @escaping @MainActor @Sendable () -> Void) {
        guard let framework = MultitouchFramework() else { return nil }
        self.framework = framework
        self.onForceClick = onForceClick
        self.state = OSAllocatedUnfairLock(initialState: State(config: config))
    }

    var reading: Reading { state.withLock { $0.reading } }

    func update(_ config: Config) {
        state.withLock { $0.config = config; $0.armed = true }
    }

    func resetPeak() {
        state.withLock { $0.reading.peak = 0 }
    }

    func start() {
        guard devices.isEmpty, let (list, refs) = framework.devices() else { return }
        Self.active.withLock { $0 = self }
        deviceList = list
        devices = refs
        for device in refs {
            framework.register(device, callback)
            _ = framework.start(device, 0)
        }
    }

    func stop() {
        for device in devices {
            framework.unregister(device, callback)
            _ = framework.stop(device)
        }
        devices = []
        deviceList = nil
        Self.active.withLock { $0 = nil }
    }

    /// Devices stop reporting after sleep or when a trackpad is (re)connected.
    func restart() {
        stop()
        start()
    }

    private func process(_ touches: UnsafeMutableRawPointer?, count: Int, at time: Double) {
        let active: [MTTouch] = touches.map {
            UnsafeBufferPointer(start: $0.assumingMemoryBound(to: MTTouch.self), count: count)
                .filter(\.isTouching)
        } ?? []
        let fingers = active.count
        let pressure = active.reduce(0) { $0 + $1.pressure }

        let fire = state.withLock { state -> Bool in
            state.reading.pressure = pressure
            state.reading.fingerCount = fingers
            state.reading.peak = max(state.reading.peak, pressure)

            if fingers == 0 {
                state.history.removeAll()
            } else {
                state.history.append((time, pressure))
                // Keep one frame older than the window to compare against.
                while state.history.count > 2, state.history[1].t <= time - Self.riseWindow {
                    state.history.removeFirst()
                }
            }

            let config = state.config
            if fingers == 0 || pressure < config.threshold * Self.rearmRatio {
                state.armed = true
                return false
            }
            guard state.armed, fingers == config.fingerCount else { return false }
            let rose: Bool = {
                guard let oldest = state.history.first, oldest.t <= time - Self.riseWindow else { return false }
                return pressure >= config.threshold * Self.riseFloorRatio
                    && pressure - oldest.pressure >= config.threshold * Self.riseDeltaRatio
            }()
            guard pressure >= config.threshold || rose else { return false }
            state.armed = false
            return true
        }

        if fire {
            let handler = onForceClick
            Task { @MainActor in handler() }
        }
    }
}
