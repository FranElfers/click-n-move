import AppKit
import ApplicationServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private let drag = DragController()
    private var monitor: TouchMonitor?
    private var eventTap: MouseEventTap?
    private var menu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        precondition(MemoryLayout<MTTouch>.stride == 96, "MTTouch layout does not match MultitouchSupport")

        drag.isEnabled = settings.isEnabled
        drag.resizeModifier = settings.resizeModifier.flag
        monitor = TouchMonitor(config: settings.touchConfig) { [weak self] in
            self?.drag.forceClickDetected()
        }
        monitor?.start()

        eventTap = MouseEventTap { [weak self] type, location in
            self?.drag.handle(type, location: location) ?? false
        }
        menu = StatusMenuController(settings: settings, monitor: monitor) { AXIsProcessTrusted() }

        settings.onChange = { [weak self] in self?.applySettings() }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )

        requestAccessibility()
        #if DEBUG
        simulation = Simulation(drag: drag)
        #endif
    }

    #if DEBUG
    private var simulation: Simulation?
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
    }

    private func applySettings() {
        drag.isEnabled = settings.isEnabled
        drag.resizeModifier = settings.resizeModifier.flag
        monitor?.update(settings.touchConfig)
    }

    /// Prompts once, then waits for the grant before installing the event tap.
    private func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options), eventTap?.start() == true {
            Log.app.info("Event tap running")
            return
        }
        Log.app.info("Waiting for Accessibility access")
        Task { [weak self] in
            while !AXIsProcessTrusted() {
                try? await Task.sleep(for: .seconds(1))
            }
            guard let self else { return }
            while self.eventTap?.start() == false {
                try? await Task.sleep(for: .seconds(1))
            }
            Log.app.info("Event tap running")
            self.menu?.refresh()
        }
    }

    @objc private func didWake(_ notification: Notification) {
        monitor?.restart()
    }
}
