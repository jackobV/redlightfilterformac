import SwiftUI

/// Shows the screen's (modeled) light spectrum with and without the filter,
/// plus the eye's body-clock sensitivity curve.
struct SpectrumView: View {
    let strength: Double
    let brightness: Double

    private static let melanopicColor = Color(red: 0.45, green: 0.82, blue: 1.0)

    private static let spectralGradient = Gradient(stops: stride(from: 400.0, through: 700.0, by: 10.0).map { l in
        let c = Spectrum.rgb(for: l)
        return .init(color: Color(red: c.r, green: c.g, blue: c.b),
                     location: (l - Spectrum.minWavelength) / (Spectrum.maxWavelength - Spectrum.minWavelength))
    })

    var body: some View {
        let result = Spectrum.compute(strength: strength, brightness: brightness)

        VStack(alignment: .leading, spacing: 8) {
            chart(result.filtered)
                .frame(height: 112)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.06)))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                legendSwatch(Color.white.opacity(0.25), "No filter")
                legendSwatch(Color(red: 1, green: 0.3, blue: 0.2), "With filter")
                HStack(spacing: 4) {
                    DashedLine().stroke(Self.melanopicColor, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                        .frame(width: 12, height: 1)
                    Text("Body clock")
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)

            HStack {
                stat("Blue light", result.blueCut)
                Spacer()
                stat("Body-clock light", result.melanopicCut)
            }
        }
    }

    private func chart(_ filtered: [Double]) -> some View {
        Canvas { ctx, size in
            let inset = EdgeInsets(top: 10, leading: 8, bottom: 18, trailing: 8)
            let plot = CGRect(x: inset.leading, y: inset.top,
                              width: size.width - inset.leading - inset.trailing,
                              height: size.height - inset.top - inset.bottom)

            func x(_ l: Double) -> CGFloat {
                plot.minX + CGFloat((l - Spectrum.minWavelength) / (Spectrum.maxWavelength - Spectrum.minWavelength)) * plot.width
            }
            func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat(v / Spectrum.peak) * plot.height }

            func area(_ values: [Double]) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: x(Spectrum.minWavelength), y: plot.maxY))
                for (i, l) in Spectrum.wavelengths.enumerated() { p.addLine(to: CGPoint(x: x(l), y: y(values[i]))) }
                p.addLine(to: CGPoint(x: x(Spectrum.maxWavelength), y: plot.maxY))
                p.closeSubpath()
                return p
            }

            // Grid
            for f in [0.25, 0.5, 0.75] {
                var g = Path()
                g.move(to: CGPoint(x: plot.minX, y: plot.maxY - plot.height * f))
                g.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY - plot.height * f))
                ctx.stroke(g, with: .color(.white.opacity(0.06)), lineWidth: 0.5)
            }

            // Unfiltered spectrum (ghost)
            let ghost = area(Spectrum.unfiltered)
            ctx.fill(ghost, with: .color(.white.opacity(0.10)))
            ctx.stroke(ghost, with: .color(.white.opacity(0.22)), lineWidth: 0.8)

            // What's left after the filter
            ctx.fill(area(filtered), with: .linearGradient(Self.spectralGradient,
                                                           startPoint: CGPoint(x: plot.minX, y: 0),
                                                           endPoint: CGPoint(x: plot.maxX, y: 0)))

            // Melanopic sensitivity
            var mel = Path()
            for (i, l) in Spectrum.wavelengths.enumerated() {
                let pt = CGPoint(x: x(l), y: plot.maxY - CGFloat(Spectrum.melanopic[i]) * plot.height * 0.92)
                i == 0 ? mel.move(to: pt) : mel.addLine(to: pt)
            }
            ctx.stroke(mel, with: .color(Self.melanopicColor.opacity(0.8)),
                       style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))

            // Baseline + axis labels
            var base = Path()
            base.move(to: CGPoint(x: plot.minX, y: plot.maxY))
            base.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
            ctx.stroke(base, with: .color(.white.opacity(0.35)), lineWidth: 0.8)

            for l in stride(from: 400.0, through: 700.0, by: 100.0) {
                let label = l == 700 ? "700 nm" : "\(Int(l))"
                let anchor: UnitPoint = l == 400 ? .topLeading : (l == 700 ? .topTrailing : .top)
                ctx.draw(Text(label).font(.system(size: 9)).foregroundColor(.white.opacity(0.45)),
                         at: CGPoint(x: x(l), y: plot.maxY + 3), anchor: anchor)
            }
        }
    }

    private func legendSwatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 8)
            Text(label)
        }
    }

    private func stat(_ title: String, _ cut: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("−\(Int((max(0, cut) * 100).rounded(.down)))%")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}
