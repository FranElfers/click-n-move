import CoreFoundation
import Darwin

// Mirror of the private MultitouchSupport ABI. Field order and sizes must match
// the C layout exactly (96 bytes per touch); AppDelegate asserts the stride.

struct MTPoint {
    var x: Float
    var y: Float
}

struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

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

    /// `MakeTouch` (3) or `Touching` (4).
    var isTouching: Bool { state == 3 || state == 4 }
}

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTFrameCallback = @convention(c) (
    _ device: MTDeviceRef?, _ touches: UnsafeMutableRawPointer?, _ count: Int32,
    _ timestamp: Double, _ frame: Int32
) -> Void

/// Functions resolved at runtime from MultitouchSupport.framework.
struct MultitouchFramework: @unchecked Sendable {
    let createList: @convention(c) () -> Unmanaged<CFArray>?
    let register: @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
    let unregister: @convention(c) (MTDeviceRef, MTFrameCallback) -> Void
    let start: @convention(c) (MTDeviceRef, Int32) -> Int32
    let stop: @convention(c) (MTDeviceRef) -> Int32

    private static let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    init?() {
        guard let handle = dlopen(Self.path, RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard
            let createList: @convention(c) () -> Unmanaged<CFArray>? = symbol("MTDeviceCreateList"),
            let register: @convention(c) (MTDeviceRef, MTFrameCallback) -> Void = symbol("MTRegisterContactFrameCallback"),
            let unregister: @convention(c) (MTDeviceRef, MTFrameCallback) -> Void = symbol("MTUnregisterContactFrameCallback"),
            let start: @convention(c) (MTDeviceRef, Int32) -> Int32 = symbol("MTDeviceStart"),
            let stop: @convention(c) (MTDeviceRef) -> Int32 = symbol("MTDeviceStop")
        else { return nil }
        self.createList = createList
        self.register = register
        self.unregister = unregister
        self.start = start
        self.stop = stop
    }

    /// All multitouch devices currently attached (built-in and external trackpads).
    func devices() -> (list: CFArray, refs: [MTDeviceRef])? {
        guard let list = createList()?.takeRetainedValue() else { return nil }
        let refs = (0..<CFArrayGetCount(list)).compactMap { index in
            CFArrayGetValueAtIndex(list, index).map { UnsafeMutableRawPointer(mutating: $0) }
        }
        return (list, refs)
    }
}
