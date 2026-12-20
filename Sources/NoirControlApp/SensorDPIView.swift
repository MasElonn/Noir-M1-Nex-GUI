import SwiftUI
import AppKit
import NoirCore

struct SensorDPIView: View {
    let store: DeviceStore

    private var enabledCount: Int {
        Int(store.config.maxDpiStages) + 1
    }

    private var pollingOptions: [NoirPillOption<UInt16>] {
        NoirProtocol.pollingRates.map { entry in
            NoirPillOption(value: entry.hz, label: "\(entry.hz) Hz")
        }
    }

    var body: some View {
        NoirPageShell(title: "DPI & Sensor") {
            // Polling Rate
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Polling Rate")

                    NoirSegmentedBar(
                        options: pollingOptions,
                        selection: Binding(
                            get: { store.config.pollingRate },
                            set: { rate in
                                Task { await store.setPollingRate(rate) }
                            }
                        )
                    )
                }
            }

            // DPI Stages
            NoirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader("DPI Stages") {
                        HStack(spacing: 8) {
                            Text("\(enabledCount) stages")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            Stepper(
                                "",
                                value: Binding(
                                    get: { enabledCount },
                                    set: { count in
                                        Task { await store.setMaxDpiStages(count) }
                                    }
                                ),
                                in: 1...8
                            )
                            .labelsHidden()
                        }
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        ForEach(0..<enabledCount, id: \.self) { index in
                            DpiStageRow(store: store, index: index)
                        }
                    }
                }
            }

            // Sensor Calibration
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Sensor")

                    NoirSettingRow(title: "Lift-Off Distance") {
                        NoirSegmentedBar(
                            options: [
                                NoirPillOption(value: UInt8(1), label: "1 mm"),
                                NoirPillOption(value: UInt8(2), label: "2 mm"),
                            ],
                            selection: Binding(
                                get: { store.config.lodMm },
                                set: { mm in
                                    Task { await store.setLod(mm) }
                                }
                            )
                        )
                        .frame(width: 150)
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(title: "Power Mode") {
                        NoirSegmentedBar(
                            options: [
                                NoirPillOption(value: false, label: "Low Power"),
                                NoirPillOption(value: true, label: "High Perf"),
                            ],
                            selection: Binding(
                                get: { store.config.powerModeHP },
                                set: { hp in
                                    Task { await store.setPowerMode(highPerformance: hp) }
                                }
                            )
                        )
                        .frame(width: 190)
                    }

                    NoirHairlineDivider()

                    NoirPrecisionSlider(
                        title: "Click Debounce",
                        valueLabel: "\(store.config.debounceMs) ms",
                        value: Binding(
                            get: { Double(store.config.debounceMs) },
                            set: { store.config.debounceMs = UInt8($0.rounded()) }
                        ),
                        range: 0...12,
                        step: 1
                    ) {
                        let val = store.config.debounceMs
                        Task { await store.setDebounce(val, debounced: false) }
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(title: "Motion Sync") {
                        Toggle("", isOn: Binding(
                            get: { store.config.motionSync },
                            set: { enabled in
                                Task { await store.setMotionSync(enabled) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(title: "Angle Snapping") {
                        Toggle("", isOn: Binding(
                            get: { store.config.angleSnapping },
                            set: { enabled in
                                Task { await store.setAngleSnapping(enabled) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(title: "Ripple Control") {
                        Toggle("", isOn: Binding(
                            get: { store.config.rippleControl },
                            set: { enabled in
                                Task { await store.setRippleControl(enabled) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }
        }
    }
}

private struct DpiStageRow: View {
    let store: DeviceStore
    let index: Int

    private var stage: DpiStage {
        store.config.dpiStages[index]
    }

    private var isActive: Bool {
        Int(store.config.activeDpiStage) == index
    }

    private var stageColor: Color {
        stage.color.swiftUIColor
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task { await store.setActiveDpiStage(index) }
            } label: {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isActive ? NoirTheme.accent : .secondary)
            }
            .buttonStyle(.plain)
            .help(isActive ? "Active Stage" : "Activate Stage \(index + 1)")
            .accessibilityLabel("Activate Stage \(index + 1)")

            Text("\(index + 1)")
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(width: 14, alignment: .leading)

            Picker("DPI", selection: Binding(
                get: { stage.dpi },
                set: { newDpi in
                    Task { await store.setDpiStageValue(stage: index, dpi: newDpi, debounced: false) }
                }
            )) {
                if !NoirProtocol.dpiTable.contains(where: { $0.dpi == stage.dpi }) {
                    Text("\(stage.dpi) DPI").tag(stage.dpi)
                }
                ForEach(NoirProtocol.dpiTable, id: \.dpi) { entry in
                    Text("\(entry.dpi) DPI").tag(entry.dpi)
                }
            }
            .labelsHidden()
            .monospacedDigit()

            Spacer(minLength: 4)

            ColorPicker(
                "Stage \(index + 1) Color",
                selection: Binding(
                    get: { stageColor },
                    set: { color in
                        let rgb = NoirCore.RGBColor(swiftUIColor: color)
                        Task { await store.setDpiStageColor(stage: index, color: rgb, debounced: true) }
                    }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? NoirTheme.controlFill : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? NoirTheme.accent.opacity(0.6) : NoirTheme.border, lineWidth: 1)
        )
    }
}

extension NoirCore.RGBColor {
    var swiftUIColor: Color {
        Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }

    init(swiftUIColor: Color) {
        let nsColor = NSColor(swiftUIColor).usingColorSpace(.sRGB) ?? NSColor(swiftUIColor)
        let r = UInt8(max(0, min(255, Int((nsColor.redComponent * 255.0).rounded()))))
        let g = UInt8(max(0, min(255, Int((nsColor.greenComponent * 255.0).rounded()))))
        let b = UInt8(max(0, min(255, Int((nsColor.blueComponent * 255.0).rounded()))))
        self.init(r: r, g: g, b: b)
    }
}
