import CoreGraphics
import Foundation

/// Reads and sets the hardware backlight of built-in and Apple displays through
/// the private DisplayServices framework (the same API apps like Lunar and
/// MonitorControl use). It's loaded at runtime, so if it's missing or changes,
/// RedNight falls back to dimming with gamma only.
///
/// Dimming the backlight (rather than only darkening pixels) also reduces the
/// light that leaks through black pixels, i.e. the glow/blooming on LCD and
/// mini-LED screens that no color filter can touch.
final class BacklightController {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanFn = @convention(c) (CGDirectDisplayID) -> Bool

    private let getFn: GetFn?
    private let setFn: SetFn?
    private let canFn: CanFn?

    init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        func load<T>(_ name: String, as _: T.Type) -> T? {
            guard let handle, let p = dlsym(handle, name) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        getFn = load("DisplayServicesGetBrightness", as: GetFn.self)
        setFn = load("DisplayServicesSetBrightness", as: SetFn.self)
        canFn = load("DisplayServicesCanChangeBrightness", as: CanFn.self)
    }

    func supports(_ id: CGDirectDisplayID) -> Bool {
        guard getFn != nil, setFn != nil else { return false }
        if let canFn, !canFn(id) { return false }
        return brightness(of: id) != nil
    }

    /// Current backlight level, 0...1.
    func brightness(of id: CGDirectDisplayID) -> Double? {
        guard let getFn else { return nil }
        var value: Float = -1
        guard getFn(id, &value) == 0, value >= 0, value <= 1 else { return nil }
        return Double(value)
    }

    @discardableResult
    func setBrightness(_ value: Double, for id: CGDirectDisplayID) -> Bool {
        guard let setFn else { return false }
        return setFn(id, Float(min(max(value, 0), 1))) == 0
    }
}
