// Measures the Force Click threshold against press speed.
//
// Opens a window; Force Click inside it with one finger, pressing at different speeds.
// For each press it records the raw MultitouchSupport pressure at the moment macOS
// reports stage 1 (click) and stage 2 (Force Click), the press rate at that moment,
// and appends a row to a CSV. The window plots threshold vs rate with a linear fit.
//
// Usage: swift scripts/forcecurve.swift [out.csv]     (quit ClickNMove first)
// Keys:  c clears the points, u removes the last one.
import AppKit
import os

// MARK: - MultitouchSupport (mirror of Sources/ClickNMove/Multitouch.swift)

struct MTPoint { var x: Float; var y: Float }
struct MTVector { var position: MTPoint; var velocity: MTPoint }
struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var pathIndex: Int32
    var state: Int32
    var fingerID: Int32
    var handID: Int32
    var normalized: MTVector
    var total: Float
    var pressure: Float
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var field14: Int32
    var field15: Int32
    var density: Float
}

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTFrameCallback = @convention(c) (
    MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32
) -> Void

struct Sample: Sendable {
    var t: Double         // MultitouchSupport frame timestamp (s)
    var received: Double  // systemUptime when the callback ran
    var pressure: Float   // sum over touching fingers
    var total: Float      // contact size, to spot confounds
    var fingers: Int
}

enum Store {
    static let samples = OSAllocatedUnfairLock<[Sample]>(initialState: [])

    static let callback: MTFrameCallback = { _, touches, count, timestamp, _ in
        var pressure: Float = 0, total: Float = 0, fingers = 0
        if let touches {
            let buffer = UnsafeBufferPointer(
                start: touches.assumingMemoryBound(to: MTTouch.self), count: Int(count))
            for touch in buffer where touch.state == 3 || touch.state == 4 {
                pressure += touch.pressure
                total += touch.total
                fingers += 1
            }
        }
        let sample = Sample(
            t: timestamp, received: ProcessInfo.processInfo.systemUptime,
            pressure: pressure, total: total, fingers: fingers)
        samples.withLock {
            $0.append(sample)
            if $0.count > 6000 { $0.removeFirst(2000) }
        }
    }

    static func snapshot() -> [Sample] { samples.withLock { $0 } }

    @discardableResult
    static func start() -> Bool {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_NOW),
              let createList = dlsym(handle, "MTDeviceCreateList"),
              let register = dlsym(handle, "MTRegisterContactFrameCallback"),
              let start = dlsym(handle, "MTDeviceStart")
        else { return false }
        typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
        typealias Register = @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
        typealias Start = @convention(c) (MTDeviceRef, Int32) -> Int32
        guard let list = unsafeBitCast(createList, to: CreateList.self)()?.takeRetainedValue()
        else { return false }
        for index in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            unsafeBitCast(register, to: Register.self)(device, callback)
            _ = unsafeBitCast(start, to: Start.self)(device, 0)
        }
        _ = Unmanaged.passRetained(list)  // keep devices alive for the whole run
        return true
    }
}

// MARK: - Analysis

struct Press {
    var t1: Double, t2: Double   // stage 1 and stage 2 times (MT clock)
    var p1: Float, p2: Float     // MT pressure at each transition
    var rate: Float              // least-squares dP/dt over the 120 ms before stage 2
    var onsetPressure: Float     // pressure where the final rise started
    var riseTime: Double         // s from that onset to stage 2
    var riseRate: Float          // (p2 - onsetPressure) / riseTime: the press speed
    var contactToStage2: Double  // s from finger down to stage 2
    var peak: Float              // max pressure in the 300 ms after stage 2
    var total2: Float            // contact size at stage 2
    var stage1Pressure: Float    // last NSEvent.pressure in stage 1 (system units)
}

/// Converts NSEvent timestamps to the MT clock. Both should be uptime seconds;
/// if they aren't, fall back to the delivery offset measured in the callback.
func clockOffset(_ samples: [Sample]) -> Double {
    let offsets = samples.suffix(500).map { $0.received - $0.t }.sorted()
    guard !offsets.isEmpty else { return 0 }
    let median = offsets[offsets.count / 2]
    return abs(median) < 1 ? 0 : median
}

func pressure(at t: Double, in samples: [Sample]) -> Sample? {
    guard let after = samples.firstIndex(where: { $0.t >= t }) else { return samples.last }
    guard after > 0 else { return samples[after] }
    let a = samples[after - 1], b = samples[after]
    let f = Float((t - a.t) / max(b.t - a.t, 1e-6))
    var s = b
    s.pressure = a.pressure + (b.pressure - a.pressure) * f
    s.total = a.total + (b.total - a.total) * f
    return s
}

/// Start of the rise that ended in stage 2: walking back from t2, the lowest point
/// before pressure climbs again by more than `tolerance` (an earlier hump) or the
/// finger lifts. Resting the finger before pressing no longer dilutes the speed.
func riseOnset(before t: Double, in samples: [Sample], tolerance: Float = 15) -> Sample? {
    guard var index = samples.lastIndex(where: { $0.t <= t }) else { return nil }
    var lowest = samples[index]
    while index > 0 {
        index -= 1
        let s = samples[index]
        if s.fingers == 0 || s.pressure > lowest.pressure + tolerance { break }
        if s.pressure <= lowest.pressure { lowest = s }
    }
    return lowest
}

/// Least-squares slope of pressure over [t - window, t].
func slope(before t: Double, window: Double, in samples: [Sample]) -> Float {
    let points = samples.filter { $0.t >= t - window && $0.t <= t }
    guard points.count >= 2 else { return 0 }
    let n = Double(points.count)
    let mt = points.map(\.t).reduce(0, +) / n
    let mp = points.map { Double($0.pressure) }.reduce(0, +) / n
    var num = 0.0, den = 0.0
    for p in points {
        num += (p.t - mt) * (Double(p.pressure) - mp)
        den += (p.t - mt) * (p.t - mt)
    }
    return den > 0 ? Float(num / den) : 0
}

func fit(_ xs: [Double], _ ys: [Double]) -> (a: Double, b: Double, r2: Double)? {
    guard xs.count >= 3 else { return nil }
    let n = Double(xs.count)
    let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
    var sxy = 0.0, sxx = 0.0, syy = 0.0
    for (x, y) in zip(xs, ys) {
        sxy += (x - mx) * (y - my); sxx += (x - mx) * (x - mx); syy += (y - my) * (y - my)
    }
    guard sxx > 0, syy > 0 else { return nil }
    let b = sxy / sxx
    return (my - b * mx, b, sxy * sxy / (sxx * syy))
}

// MARK: - Output

let outputURL = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "forcecurve.csv")

func appendCSV(_ press: Press) {
    let header = "t2,p1,p2,rise_rate,onset_pressure,rise_ms,slope_120ms,contact_to_stage2_ms,peak,total2,stage1_ns_pressure\n"
    let row = [
        String(format: "%.4f", press.t2), String(format: "%.1f", press.p1),
        String(format: "%.1f", press.p2), String(format: "%.1f", press.riseRate),
        String(format: "%.1f", press.onsetPressure), String(format: "%.0f", press.riseTime * 1000),
        String(format: "%.1f", press.rate), String(format: "%.0f", press.contactToStage2 * 1000),
        String(format: "%.1f", press.peak), String(format: "%.2f", press.total2),
        String(format: "%.3f", press.stage1Pressure),
    ].joined(separator: ",") + "\n"
    if !FileManager.default.fileExists(atPath: outputURL.path) {
        try? header.write(to: outputURL, atomically: true, encoding: .utf8)
    }
    if let handle = try? FileHandle(forWritingTo: outputURL) {
        handle.seekToEndOfFile()
        handle.write(Data(row.utf8))
        try? handle.close()
    }
}

func clickSetting(_ key: String) -> String {
    let value = CFPreferencesCopyAppValue(key as CFString, "com.apple.AppleMultitouchTrackpad" as CFString)
    switch (value as? NSNumber)?.intValue {
    case 0: return "ligero"
    case 1: return "medio"
    case 2: return "firme"
    default: return "?"
    }
}

// MARK: - View

final class CurveView: NSView {
    private var presses: [Press] = []
    private var trace: [Sample] = []
    private var traceMarks: (t1: Double, t2: Double)?
    private var stage = 0
    private var stage1Time: Double?
    private var lastStage1Pressure: Float = 0
    private var live: Float = 0
    private var offset = 0.0

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepClick)
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.live = Store.snapshot().last?.pressure ?? 0
                self.needsDisplay = true
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if stage == 0 { stage1Time = event.timestamp; stage = 1 }
    }

    override func mouseUp(with event: NSEvent) { stage = 0; stage1Time = nil }

    override func pressureChange(with event: NSEvent) {
        if event.stage == 1 { lastStage1Pressure = event.pressure }
        if event.stage == 1, stage1Time == nil { stage1Time = event.timestamp }
        if event.stage == 2, stage < 2, let t1 = stage1Time {
            let t2 = event.timestamp
            let s1 = lastStage1Pressure
            // Let a few more frames arrive before analyzing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.analyze(t1: t1, t2: t2, stage1Pressure: s1)
            }
        }
        stage = event.stage
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "c": presses.removeAll()
        case "u": _ = presses.popLast()
        default: super.keyDown(with: event)
        }
        needsDisplay = true
    }

    private func analyze(t1 rawT1: Double, t2 rawT2: Double, stage1Pressure: Float) {
        let samples = Store.snapshot()
        offset = clockOffset(samples)
        let t1 = rawT1 - offset, t2 = rawT2 - offset
        guard let s1 = pressure(at: t1, in: samples), let s2 = pressure(at: t2, in: samples) else { return }
        guard s2.fingers == 1 else {
            print("ignorado: \(s2.fingers) dedos (usá uno)")
            return
        }
        let contact = samples.last(where: { $0.t < t2 && $0.fingers == 0 })?.t ?? samples.first?.t ?? t2
        let onset = riseOnset(before: t2, in: samples) ?? s1
        let riseTime = max(t2 - onset.t, 0.001)
        let after = samples.filter { $0.t >= t2 && $0.t <= t2 + 0.3 }
        let press = Press(
            t1: t1, t2: t2, p1: s1.pressure, p2: s2.pressure,
            rate: slope(before: t2, window: 0.12, in: samples),
            onsetPressure: onset.pressure, riseTime: riseTime,
            riseRate: (s2.pressure - onset.pressure) / Float(riseTime),
            contactToStage2: t2 - contact,
            peak: after.map(\.pressure).max() ?? s2.pressure,
            total2: s2.total, stage1Pressure: stage1Pressure)
        if press.riseRate <= 0 || press.contactToStage2 < 0.2 {
            print("ignorado: toque o golpe, no una presión")
            return
        }
        presses.append(press)
        trace = samples.filter { $0.t >= max(contact, t2 - 1.5) && $0.t <= t2 + 0.3 }
        traceMarks = (t1, t2)
        appendCSV(press)
        print(String(
            format: "p2=%6.1f  velocidad=%7.1f/s  (desde %5.1f en %4.0fms)  pendiente=%7.1f/s  ns1=%.2f",
            press.p2, press.riseRate, press.onsetPressure, press.riseTime * 1000, press.rate, press.stage1Pressure))
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        let margin: CGFloat = 50
        let header = NSRect(x: margin, y: bounds.height - 60, width: bounds.width - 2 * margin, height: 50)
        let traceRect = NSRect(x: margin, y: bounds.height * 0.62, width: bounds.width - 2 * margin, height: bounds.height * 0.38 - 80)
        let plotRect = NSRect(x: margin, y: 50, width: bounds.width - 2 * margin, height: bounds.height * 0.62 - 100)

        var info = String(
            format: "Presión MT: %.0f   Puntos: %d   Click: %@ / Force Click: %@   Reloj: %@",
            live, presses.count, clickSetting("FirstClickThreshold"), clickSetting("SecondClickThreshold"),
            offset == 0 ? "compartido" : String(format: "offset %.3fs", offset))
        let xs = presses.map { Double($0.riseRate) }, ys = presses.map { Double($0.p2) }
        if let f = fit(xs, ys) {
            info += String(format: "\nUmbral ≈ %.1f + %.4f × velocidad   R² = %.2f", f.a, f.b, f.r2)
        } else {
            info += "\nHacé Force Click acá con un dedo, a distintas velocidades.  c: borrar  u: deshacer"
        }
        text(info, in: header, size: 13)

        drawTrace(in: traceRect)
        drawScatter(in: plotRect)
    }

    private func drawTrace(in rect: NSRect) {
        frame(rect)
        text("Última presión (MT) en el tiempo; naranja = stage 1, rojo = stage 2", at: NSPoint(x: rect.minX, y: rect.maxY + 4), size: 11)
        guard let first = trace.first, let last = trace.last, last.t > first.t else { return }
        let maxP = CGFloat(max(trace.map(\.pressure).max() ?? 1, 1)) * 1.1
        func point(_ t: Double, _ p: Float) -> NSPoint {
            NSPoint(x: rect.minX + CGFloat((t - first.t) / (last.t - first.t)) * rect.width,
                    y: rect.minY + CGFloat(p) / maxP * rect.height)
        }
        let path = NSBezierPath()
        for (i, s) in trace.enumerated() {
            i == 0 ? path.move(to: point(s.t, s.pressure)) : path.line(to: point(s.t, s.pressure))
        }
        NSColor.labelColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
        if let marks = traceMarks {
            for (t, color) in [(marks.t1, NSColor.systemOrange), (marks.t2, NSColor.systemRed)] {
                color.setStroke()
                let line = NSBezierPath()
                line.move(to: NSPoint(x: point(t, 0).x, y: rect.minY))
                line.line(to: NSPoint(x: point(t, 0).x, y: rect.maxY))
                line.stroke()
            }
        }
        text(String(format: "%.0f", maxP), at: NSPoint(x: rect.minX - 40, y: rect.maxY - 12), size: 10)
        text(String(format: "%.0f ms", (last.t - first.t) * 1000), at: NSPoint(x: rect.maxX - 50, y: rect.minY - 16), size: 10)
    }

    private func drawScatter(in rect: NSRect) {
        frame(rect)
        text("Umbral de stage 2 (presión MT) vs velocidad de la subida final (unidades/s)", at: NSPoint(x: rect.minX, y: rect.maxY + 4), size: 11)
        guard !presses.isEmpty else { return }
        let maxX = CGFloat(max(presses.map(\.riseRate).max() ?? 1, 1)) * 1.1
        let maxY = CGFloat(max(presses.map(\.p2).max() ?? 1, 1)) * 1.15
        func point(_ x: Double, _ y: Double) -> NSPoint {
            NSPoint(x: rect.minX + CGFloat(x) / maxX * rect.width, y: rect.minY + CGFloat(y) / maxY * rect.height)
        }
        for (i, p) in presses.enumerated() {
            let c = point(Double(p.riseRate), Double(p.p2))
            (i == presses.count - 1 ? NSColor.systemRed : NSColor.systemBlue).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)).fill()
            // Stage 1 threshold for the same press, as a faint marker.
            let c1 = point(Double(p.riseRate), Double(p.p1))
            NSColor.systemOrange.withAlphaComponent(0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: c1.x - 3, y: c1.y - 3, width: 6, height: 6)).fill()
        }
        if let f = fit(presses.map { Double($0.riseRate) }, presses.map { Double($0.p2) }) {
            let line = NSBezierPath()
            line.move(to: point(0, f.a))
            line.line(to: point(Double(maxX), f.a + f.b * Double(maxX)))
            NSColor.systemGreen.setStroke()
            line.lineWidth = 1.5
            line.stroke()
        }
        text(String(format: "%.0f", maxY), at: NSPoint(x: rect.minX - 40, y: rect.maxY - 12), size: 10)
        text(String(format: "%.0f/s", maxX), at: NSPoint(x: rect.maxX - 50, y: rect.minY - 16), size: 10)
        text("0", at: NSPoint(x: rect.minX - 12, y: rect.minY - 12), size: 10)
    }

    private func frame(_ rect: NSRect) {
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: rect).stroke()
    }

    private func text(_ string: String, at point: NSPoint, size: CGFloat) {
        (string as NSString).draw(at: point, withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
    }

    private func text(_ string: String, in rect: NSRect, size: CGFloat) {
        (string as NSString).draw(in: rect, withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ])
    }
}

// MARK: - App

setvbuf(stdout, nil, _IOLBF, 0)
if !NSRunningApplication.runningApplications(withBundleIdentifier: "dev.franelfers.ClickNMove").isEmpty {
    print("Aviso: ClickNMove está abierto y puede interceptar el Force Click. Cerralo para medir.")
}
guard Store.start() else {
    print("No se pudo abrir MultitouchSupport.")
    exit(1)
}
print("Guardando en \(outputURL.path)")

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
    styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
window.title = "Curva del umbral de Force Click"
window.contentView = CurveView(frame: window.contentLayoutRect)
window.center()
window.makeKeyAndOrderFront(nil)
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let delegate = Delegate()
app.delegate = delegate
app.activate()
app.run()
