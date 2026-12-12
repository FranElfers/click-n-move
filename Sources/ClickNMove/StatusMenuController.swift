import AppKit

/// Menu bar item: live pressure readout, threshold, finger count, pause and quit.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let monitor: TouchMonitor?
    private let isTrusted: () -> Bool

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let readingItem = NSMenuItem()
    private let thresholdLabel = NSTextField(labelWithString: "")
    private let slider = NSSlider()
    private let calibrateItem = NSMenuItem(title: "Umbral = 80 % del pico", action: #selector(calibrate), keyEquivalent: "")
    private let oneFingerItem = NSMenuItem(title: "1 dedo", action: #selector(selectFingers), keyEquivalent: "1")
    private let twoFingersItem = NSMenuItem(title: "2 dedos", action: #selector(selectFingers), keyEquivalent: "2")
    private let resizeMenu = NSMenu()
    private let enabledItem = NSMenuItem(title: "Activado", action: #selector(toggleEnabled), keyEquivalent: "e")
    private let accessibilityItem = NSMenuItem(title: "", action: #selector(openAccessibilitySettings), keyEquivalent: "")
    private var refreshTimer: Timer?

    private static let readoutFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    init(settings: Settings, monitor: TouchMonitor?, isTrusted: @escaping () -> Bool) {
        self.settings = settings
        self.monitor = monitor
        self.isTrusted = isTrusted
        super.init()
        buildMenu()
        refresh()
    }

    private func buildMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        readingItem.isEnabled = monitor != nil
        menu.addItem(readingItem)
        menu.addItem(.separator())

        thresholdLabel.font = Self.readoutFont
        slider.minValue = 0
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderChanged)
        let sliderView = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 46))
        thresholdLabel.frame = NSRect(x: 20, y: 24, width: 210, height: 17)
        slider.frame = NSRect(x: 18, y: 2, width: 214, height: 22)
        sliderView.addSubview(thresholdLabel)
        sliderView.addSubview(slider)
        let sliderItem = NSMenuItem()
        sliderItem.view = sliderView
        menu.addItem(sliderItem)
        menu.addItem(calibrateItem)
        menu.addItem(.separator())

        oneFingerItem.tag = 1
        twoFingersItem.tag = 2
        menu.addItem(oneFingerItem)
        menu.addItem(twoFingersItem)
        menu.addItem(.separator())

        for modifier in ResizeModifier.allCases {
            let item = NSMenuItem(title: modifier.title, action: #selector(selectResizeModifier), keyEquivalent: "")
            item.representedObject = modifier.rawValue
            item.target = self
            resizeMenu.addItem(item)
        }
        let resizeItem = NSMenuItem(title: "Redimensionar con", action: nil, keyEquivalent: "")
        resizeItem.submenu = resizeMenu
        menu.addItem(resizeItem)
        menu.addItem(.separator())

        menu.addItem(enabledItem)
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Salir", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        for item in [calibrateItem, oneFingerItem, twoFingersItem, enabledItem, accessibilityItem] {
            item.target = self
        }
        statusItem.menu = menu
    }

    func refresh() {
        let trusted = isTrusted()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "macwindow.and.cursorarrow", accessibilityDescription: "ClickNMove")
            button.appearsDisabled = !settings.isEnabled || !trusted
        }
        enabledItem.state = settings.isEnabled ? .on : .off
        oneFingerItem.state = settings.fingerCount == 1 ? .on : .off
        twoFingersItem.state = settings.fingerCount == 2 ? .on : .off
        for item in resizeMenu.items {
            item.state = item.representedObject as? String == settings.resizeModifier.rawValue ? .on : .off
        }
        accessibilityItem.title = trusted ? "Accesibilidad: concedida" : "Conceder Accesibilidad…"
        accessibilityItem.isEnabled = !trusted
        updateThreshold()
        updateReading()
    }

    private func updateThreshold() {
        let peak = monitor?.reading.peak ?? 0
        slider.maxValue = Double(max(1000, settings.threshold * 1.5, peak * 1.25))
        slider.floatValue = settings.threshold
        thresholdLabel.stringValue = "Umbral: \(Int(settings.threshold))"
        calibrateItem.isEnabled = peak > 0
    }

    private func updateReading() {
        guard let reading = monitor?.reading else {
            readingItem.title = "MultitouchSupport no disponible"
            return
        }
        let marker = reading.pressure >= settings.threshold ? "●" : "○"
        let text = "\(marker) Presión \(Int(reading.pressure))   pico \(Int(reading.peak))   dedos \(reading.fingerCount)"
        readingItem.attributedTitle = NSAttributedString(string: text, attributes: [.font: Self.readoutFont])
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        monitor?.resetPeak()
        refresh()
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateReading()
                self?.calibrateItem.isEnabled = (self?.monitor?.reading.peak ?? 0) > 0
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: Actions

    @objc private func sliderChanged() {
        settings.threshold = slider.floatValue.rounded()
        thresholdLabel.stringValue = "Umbral: \(Int(settings.threshold))"
    }

    @objc private func calibrate() {
        guard let peak = monitor?.reading.peak, peak > 0 else { return }
        settings.threshold = (peak * 0.8).rounded()
        monitor?.resetPeak()
        updateThreshold()
    }

    @objc private func selectFingers(_ sender: NSMenuItem) {
        settings.fingerCount = sender.tag
        refresh()
    }

    @objc private func selectResizeModifier(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let modifier = ResizeModifier(rawValue: raw) else { return }
        settings.resizeModifier = modifier
        refresh()
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
        refresh()
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
