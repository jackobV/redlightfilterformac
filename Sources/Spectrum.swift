import Foundation

/// A modeled emission spectrum for a typical wide-gamut (P3) Mac display:
/// a blue LED backlight, a green phosphor and a narrow-band red phosphor.
/// Real panels differ in detail; this is for illustration, not measurement.
enum Spectrum {
    static let minWavelength = 400.0
    static let maxWavelength = 700.0

    static let wavelengths: [Double] = Array(stride(from: minWavelength, through: maxWavelength, by: 1.0))

    static let blue: [Double] = wavelengths.map { 1.00 * gauss($0, 449, 9) + 0.12 * gauss($0, 468, 14) }
    static let green: [Double] = wavelengths.map { 0.58 * gauss($0, 533, 15) + 0.08 * gauss($0, 560, 20) }
    static let red: [Double] = wavelengths.map {
        0.22 * gauss($0, 613, 5) + 0.78 * gauss($0, 631, 6) + 0.30 * gauss($0, 648, 6)
    }

    /// Approximate melanopic (ipRGC / melanopsin) sensitivity: the eye's
    /// "body clock" sensor, peaking around 490 nm at the cornea
    /// (approximation of the CIE S 026 melanopic action spectrum).
    static let melanopic: [Double] = wavelengths.map { gauss($0, 490, 38) }

    static let unfiltered: [Double] = (0..<wavelengths.count).map { red[$0] + green[$0] + blue[$0] }
    static let peak: Double = unfiltered.max() ?? 1

    struct Result {
        let filtered: [Double]
        /// Fraction (0...1) of short-wavelength light (400–500 nm) removed.
        let blueCut: Double
        /// Fraction (0...1) of melanopic, body-clock-relevant light removed.
        let melanopicCut: Double
    }

    static func compute(strength: Double, brightness: Double) -> Result {
        let s = FilterMath.lightScales(strength: strength, brightness: brightness)
        let filtered = (0..<wavelengths.count).map { s.r * red[$0] + s.g * green[$0] + s.b * blue[$0] }

        var blueBefore = 0.0, blueAfter = 0.0, melBefore = 0.0, melAfter = 0.0
        for i in wavelengths.indices {
            if wavelengths[i] <= 500 {
                blueBefore += unfiltered[i]
                blueAfter += filtered[i]
            }
            melBefore += unfiltered[i] * melanopic[i]
            melAfter += filtered[i] * melanopic[i]
        }
        return Result(filtered: filtered,
                      blueCut: 1 - blueAfter / blueBefore,
                      melanopicCut: 1 - melAfter / melBefore)
    }

    /// Approximate on-screen color for a wavelength (after Dan Bruton).
    static func rgb(for l: Double) -> (r: Double, g: Double, b: Double) {
        var r = 0.0, g = 0.0, b = 0.0
        switch l {
        case ..<440: r = (440 - l) / 60; b = 1
        case 440..<490: g = (l - 440) / 50; b = 1
        case 490..<510: g = 1; b = (510 - l) / 20
        case 510..<580: r = (l - 510) / 70; g = 1
        case 580..<645: r = 1; g = (645 - l) / 65
        default: r = 1
        }
        let falloff = l < 420 ? 0.35 + 0.65 * (l - 380) / 40
                    : l > 680 ? 0.35 + 0.65 * (780 - l) / 100
                    : 1
        return (r * falloff, g * falloff, b * falloff)
    }

    private static func gauss(_ x: Double, _ mu: Double, _ sigma: Double) -> Double {
        exp(-0.5 * pow((x - mu) / sigma, 2))
    }
}
