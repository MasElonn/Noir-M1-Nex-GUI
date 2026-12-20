import SwiftUI
import NoirCore

struct LightingView: View {
    let store: DeviceStore

    private static let idleLightsPresets: [(units: UInt8, label: String)] = [
        (1, "10 sec"),
        (3, "30 sec"),
        (6, "1 min"),
        (30, "5 min"),
        (60, "10 min"),
        (90, "15 min"),
        (120, "20 min"),
        (150, "25 min"),
        (180, "30 min"),
        (210, "35 min"),
        (240, "40 min"),
    ]

    private static let sensorSleepPresets: [(units: UInt8, label: String)] = [
        (3, "30 sec"),
        (6, "1 min"),
        (30, "5 min"),
        (60, "10 min"),
        (90, "15 min"),
        (120, "20 min"),
        (150, "25 min"),
        (180, "30 min"),
        (210, "35 min"),
        (240, "40 min"),
    ]

    private static let ledBarModes: [(mode: UInt8, label: String, icon: String)] = [
        (0, "Off", "power"),
        (1, "Rainbow Flow", "rainbow"),
        (2, "Static Color", "circle.fill"),
        (3, "Rainbow Fixed", "circle.hexagongrid.fill"),
        (4, "Neon Pulse", "waveform"),
        (5, "Spectrum Flicker", "bolt.fill"),
        (6, "Prism Fixed", "sparkles"),
    ]

    private static let curatedSwatches: [(name: String, rgb: NoirCore.RGBColor)] = [
        ("Noir Orange", NoirCore.RGBColor(r: 255, g: 107, b: 43)),
        ("Ice White", NoirCore.RGBColor(r: 245, g: 248, b: 255)),
        ("Cyan", NoirCore.RGBColor(r: 6, g: 182, b: 212)),
        ("Emerald", NoirCore.RGBColor(r: 34, g: 197, b: 94)),
        ("Violet", NoirCore.RGBColor(r: 168, g: 85, b: 247)),
        ("Crimson", NoirCore.RGBColor(r: 239, g: 68, b: 68)),
    ]

    var body: some View {
        NoirPageShell(
            title: "Lighting",
            subtitle: "Customize DPI logo LEDs, chassis underglow animations, and power-saving sleep timers."
        ) {
            // Dark Studio Live Preview so LED emissions glow clearly in any appearance
            Mouse3DPanel(
                store: store,
                height: 245,
                interactiveButtons: false,
                darkStudio: true
            )

            // Two-Column Lighting Zone Controls
            HStack(alignment: .top, spacing: 14) {
                // Zone 1: DPI Logo LED
                NoirCard {
                    VStack(alignment: .leading, spacing: 14) {
                        NoirSectionHeader(
                            "DPI Logo Indicator",
                            subtitle: "Mirrors active DPI stage color"
                        )

                        NoirSegmentedPillBar(
                            options: [
                                NoirPillOption(value: UInt8(0), label: "Off"),
                                NoirPillOption(value: UInt8(1), label: "Static"),
                                NoirPillOption(value: UInt8(2), label: "Breathing"),
                            ],
                            selection: Binding(
                                get: { store.config.dpiLed.enabled ? store.config.dpiLed.mode : 0 },
                                set: { newMode in
                                    var updated = store.config.dpiLed
                                    updated.mode = newMode
                                    updated.enabled = newMode > 0
                                    Task { await store.setDpiLed(updated, debounced: false) }
                                }
                            )
                        )

                        NoirHairlineDivider()

                        NoirPrecisionSlider(
                            title: "Brightness",
                            valueLabel: "\(store.config.dpiLed.brightness) / 10",
                            value: Binding(
                                get: { Double(store.config.dpiLed.brightness) },
                                set: { store.config.dpiLed.brightness = UInt8($0.rounded()) }
                            ),
                            range: 1...10,
                            step: 1,
                            disabled: store.config.dpiLed.mode == 0 || !store.config.dpiLed.enabled
                        ) {
                            let cfg = store.config.dpiLed
                            Task { await store.setDpiLed(cfg, debounced: false) }
                        }

                        NoirPrecisionSlider(
                            title: "Breathing Speed",
                            valueLabel: "\(store.config.dpiLed.speed) / 5",
                            value: Binding(
                                get: { Double(store.config.dpiLed.speed) },
                                set: { store.config.dpiLed.speed = UInt8($0.rounded()) }
                            ),
                            range: 1...5,
                            step: 1,
                            disabled: store.config.dpiLed.mode != 2 || !store.config.dpiLed.enabled
                        ) {
                            let cfg = store.config.dpiLed
                            Task { await store.setDpiLed(cfg, debounced: false) }
                        }
                    }
                }

                // Zone 2: Chassis LED Strip
                NoirCard {
                    VStack(alignment: .leading, spacing: 14) {
                        NoirSectionHeader(
                            "Chassis Underglow Strip",
                            subtitle: "Rear ambient diffuser animation"
                        )

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                            spacing: 6
                        ) {
                            ForEach(Self.ledBarModes, id: \.mode) { item in
                                let selected = store.config.ledBar.effectiveMode == item.mode
                                Button {
                                    var updated = store.config.ledBar
                                    updated.mode = item.mode
                                    updated.enabled = item.mode > 0
                                    Task { await store.setLedBar(updated, debounced: false) }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(selected ? Color.white : NoirTheme.accent)
                                        Text(item.label)
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 7)
                                    .background(selected ? NoirTheme.accent : NoirTheme.controlFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(selected ? NoirTheme.accent : NoirTheme.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        NoirHairlineDivider()

                        // Strip Color & Swatches
                        HStack(spacing: 10) {
                            Text("Strip Color")
                                .font(.system(size: 12.5, weight: .medium))

                            Spacer()

                            HStack(spacing: 6) {
                                ForEach(Self.curatedSwatches, id: \.name) { swatch in
                                    let isMatch = store.config.ledBar.color == swatch.rgb
                                    Button {
                                        var updated = store.config.ledBar
                                        updated.color = swatch.rgb
                                        if updated.mode == 0 {
                                            updated.mode = 2
                                        }
                                        updated.enabled = updated.mode > 0
                                        Task { await store.setLedBar(updated, debounced: false) }
                                    } label: {
                                        Circle()
                                            .fill(swatch.rgb.swiftUIColor)
                                            .frame(width: 16, height: 16)
                                            .overlay(
                                                Circle().strokeBorder(
                                                    isMatch ? Color.white : Color.black.opacity(0.25),
                                                    lineWidth: isMatch ? 2 : 1
                                                )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help(swatch.name)
                                }

                                ColorPicker(
                                    "Custom Strip Color",
                                    selection: Binding(
                                        get: { store.config.ledBar.color.swiftUIColor },
                                        set: { color in
                                            var updated = store.config.ledBar
                                            updated.color = NoirCore.RGBColor(swiftUIColor: color)
                                            if updated.mode == 0 {
                                                updated.mode = 2
                                            }
                                            updated.enabled = updated.mode > 0
                                            Task { await store.setLedBar(updated, debounced: true) }
                                        }
                                    ),
                                    supportsOpacity: false
                                )
                                .labelsHidden()
                            }
                        }
                        .opacity(store.config.ledBar.effectiveMode == 0 ? 0.45 : 1.0)
                        .disabled(store.config.ledBar.effectiveMode == 0)

                        NoirPrecisionSlider(
                            title: "Brightness",
                            valueLabel: "\(store.config.ledBar.brightness) / 10",
                            value: Binding(
                                get: { Double(store.config.ledBar.brightness) },
                                set: { store.config.ledBar.brightness = UInt8($0.rounded()) }
                            ),
                            range: 0...10,
                            step: 1,
                            disabled: store.config.ledBar.effectiveMode == 0
                        ) {
                            let cfg = store.config.ledBar
                            Task { await store.setLedBar(cfg, debounced: false) }
                        }

                        NoirPrecisionSlider(
                            title: "Animation Speed",
                            valueLabel: "\(store.config.ledBar.speed) / 10",
                            value: Binding(
                                get: { Double(store.config.ledBar.speed) },
                                set: { store.config.ledBar.speed = UInt8($0.rounded()) }
                            ),
                            range: 1...10,
                            step: 1,
                            disabled: store.config.ledBar.effectiveMode == 0
                        ) {
                            let cfg = store.config.ledBar
                            Task { await store.setLedBar(cfg, debounced: false) }
                        }
                    }
                }
            }

            // Power Saving & Sleep Card
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Power Saving & Sleep",
                        subtitle: "Automatically dim LEDs and enter deep sensor sleep when idle"
                    )

                    NoirSettingRow(
                        title: "Turn Off Lights While Moving",
                        subtitle: "Extinguishes RGB illumination during active mouse movement to extend wireless runtime"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { store.config.moveOffLed },
                            set: { enabled in
                                Task { await store.setMoveOffLed(enabled) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    NoirHairlineDivider()

                    HStack(spacing: 16) {
                        NoirSettingRow(title: "Idle Lights-Off Delay") {
                            Picker("Idle Lights-Off Delay", selection: Binding(
                                get: { store.config.idleLightsOffUnits },
                                set: { units in
                                    Task { await store.setIdleLightsOff(units: units) }
                                }
                            )) {
                                if !Self.idleLightsPresets.contains(where: { $0.units == store.config.idleLightsOffUnits }) {
                                    Text(formatUnits(store.config.idleLightsOffUnits)).tag(store.config.idleLightsOffUnits)
                                }
                                ForEach(Self.idleLightsPresets, id: \.units) { preset in
                                    Text(preset.label).tag(preset.units)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 110)
                        }

                        NoirSettingRow(title: "Deep Sensor Sleep Delay") {
                            Picker("Deep Sensor Sleep Delay", selection: Binding(
                                get: { store.config.sensorSleepUnits },
                                set: { units in
                                    Task { await store.setSensorSleep(units: units) }
                                }
                            )) {
                                if !Self.sensorSleepPresets.contains(where: { $0.units == store.config.sensorSleepUnits }) {
                                    Text(formatUnits(store.config.sensorSleepUnits)).tag(store.config.sensorSleepUnits)
                                }
                                ForEach(Self.sensorSleepPresets, id: \.units) { preset in
                                    Text(preset.label).tag(preset.units)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 110)
                        }
                    }
                }
            }
        }
    }

    private func formatUnits(_ units: UInt8) -> String {
        let totalSeconds = Int(units) * 10
        if totalSeconds < 60 {
            return "\(totalSeconds) sec"
        }
        let mins = totalSeconds / 60
        let rem = totalSeconds % 60
        return rem == 0 ? "\(mins) min" : "\(mins)m \(rem)s"
    }
}
