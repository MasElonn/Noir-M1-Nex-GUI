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

    var body: some View {
        NoirPageShell(title: "Lighting") {
            Mouse3DPanel(
                store: store,
                height: 240,
                interactiveButtons: false
            )

            // DPI Button Light
            NoirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "DPI Button Light",
                        subtitle: "Color follows the active DPI stage"
                    )

                    NoirSegmentedBar(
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

                    NoirHairlineDivider()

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

            // Sleep & Power Saving
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Sleep & Power Saving")

                    NoirSettingRow(
                        title: "Turn Off Light While Moving",
                        subtitle: "Saves battery during active mouse movement"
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

                    NoirHairlineDivider()

                    NoirSettingRow(title: "Deep Sensor Sleep") {
                        Picker("Deep Sensor Sleep", selection: Binding(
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
