import Foundation

/// Single source of truth for how the filter settings map onto the display.
enum FilterMath {
    /// Multipliers applied to each channel's gamma table.
    ///
    /// - strength: 0 = no filter, 1 = pure red (green and blue fully removed).
    /// - brightness: overall output level.
    ///
    /// Blue is cut faster than green, so partial strength looks warm orange
    /// rather than pink. At full strength both are zero.
    static func channelScales(strength: Double, brightness: Double) -> (r: Double, g: Double, b: Double) {
        let s = clamp(strength)
        let level = clamp(brightness)
        return (level, (1 - s) * level, (1 - s) * (1 - s) * level)
    }

    /// Approximate change in emitted *light* per channel. Gamma tables act on
    /// gamma-encoded values, so light output scales roughly with value^2.2.
    static func lightScales(strength: Double, brightness: Double) -> (r: Double, g: Double, b: Double) {
        let c = channelScales(strength: strength, brightness: brightness)
        return (pow(c.r, 2.2), pow(c.g, 2.2), pow(c.b, 2.2))
    }

    private static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
}
