import CoreGraphics

/// Applies the red filter by rewriting each display's gamma (transfer) tables.
/// This runs in the display pipeline, so it affects everything on screen
/// (including the menu bar and full-screen apps) without needing any permissions.
/// macOS automatically restores the original tables if the app quits or crashes.
final class GammaController {
    private struct Table {
        var r: [CGGammaValue]
        var g: [CGGammaValue]
        var b: [CGGammaValue]
    }

    /// The display's own (ColorSync) tables, captured before we modify them,
    /// so calibration is preserved and only scaled.
    private var originals: [CGDirectDisplayID: Table] = [:]

    /// - Parameters:
    ///   - strength: 0 = no filter, 1 = pure red.
    ///   - brightness: per-display output level (0...1) for gamma dimming.
    func apply(strength: Double, brightness: (CGDirectDisplayID) -> Double) {
        for id in Displays.online() {
            let scales = FilterMath.channelScales(strength: strength, brightness: brightness(id))
            let rs = Float(scales.r), gs = Float(scales.g), bs = Float(scales.b)
            let o = original(for: id)
            let r = o.r.map { $0 * rs }
            let g = o.g.map { $0 * gs }
            let b = o.b.map { $0 * bs }
            CGSetDisplayTransferByTable(id, UInt32(r.count), r, g, b)
        }
    }

    /// Puts every display back to its normal colors.
    func restore() {
        CGDisplayRestoreColorSyncSettings()
    }

    /// Call when displays are added/removed/reconfigured.
    func forgetOriginals() {
        originals.removeAll()
    }

    private func original(for id: CGDirectDisplayID) -> Table {
        if let t = originals[id] { return t }

        var table = Self.linearRamp(size: 256)
        let capacity = CGDisplayGammaTableCapacity(id)
        if capacity > 0 {
            var r = [CGGammaValue](repeating: 0, count: Int(capacity))
            var g = r, b = r
            var sampleCount: UInt32 = 0
            if CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &sampleCount) == .success,
               sampleCount > 1 {
                let n = Int(sampleCount)
                table = Table(r: Array(r.prefix(n)), g: Array(g.prefix(n)), b: Array(b.prefix(n)))
            }
        }
        originals[id] = table
        return table
    }

    private static func linearRamp(size: Int) -> Table {
        let ramp = (0..<size).map { CGGammaValue($0) / CGGammaValue(size - 1) }
        return Table(r: ramp, g: ramp, b: ramp)
    }
}

enum Displays {
    static func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
}
