import SwiftUI

struct MenuView: View {
    @ObservedObject var model: FilterModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Red Filter").font(.headline)
                    Text(model.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Red Filter", isOn: Binding(
                    get: { model.isOn },
                    set: { model.setOn($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            SpectrumView(strength: model.effectiveStrength,
                         brightness: model.effectiveBrightness)

            Divider()

            PercentSlider(title: "Red strength", value: $model.strength, range: 0.3...1)
            PercentSlider(title: "Brightness", value: $model.brightness, range: 0.1...1)
            if model.backlightAvailable {
                Toggle(isOn: $model.dimBacklight) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Dim the backlight")
                        Text("Also reduces the glow on black backgrounds")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            Toggle("Schedule", isOn: $model.scheduleEnabled)
            if model.scheduleEnabled {
                HStack(spacing: 6) {
                    Text("From")
                    DatePicker("Start", selection: model.timeBinding(\.startMinutes),
                               displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Text("to")
                    DatePicker("End", selection: model.timeBinding(\.endMinutes),
                               displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .font(.callout)
            }

            Divider()

            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))

            HStack {
                Text("Toggle shortcut")
                Spacer()
                Text(FilterModel.shortcutLabel)
                    .foregroundStyle(.secondary)
                    .monospaced()
            }
            .font(.callout)

            Divider()

            HStack {
                Spacer()
                Button("Quit RedNight") { model.quit() }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}

private struct PercentSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.callout)
            Slider(value: $value, in: range)
        }
    }
}
