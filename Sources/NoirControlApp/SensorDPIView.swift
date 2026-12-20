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
            let ms = 1000.0 / Double(entry.hz)
            let lat = ms >= 1.0 ? String(format: "%.0f ms", ms) : String(format: "%.2f ms", ms)
            return NoirPillOption(value: entry.hz, label: "\(entry.hz) Hz", sublabel: lat)
        }
    }

    var body: some View {
        NoirPageShell(
            title: "DPI & Sensor",
            subtitle: "Tune PAW3311 optical sensitivity stages, report rate, and surface calibration."
        ) {
            // Polling Rate Card
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "USB / 2.4 GHz Polling Rate",
                        subtitle: "Higher rates minimize motion latency; 1000 Hz balances speed and battery endurance"
                    ) {
                        Text("\(store.config.pollingRate) Hz Active")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(NoirTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(NoirTheme.accentGlow, in: Capsule())
                    }

                    NoirSegmentedPillBar(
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

            // DPI Presets & Visual Spectrum Card
            NoirCard {
                VStack(alignment: .leading, spacing: 14) {
                    NoirSectionHeader(
                        "DPI Sensitivity Stages",
                        subtitle: "Select the active preset or customize each stage's resolution and indicator LED"
                    ) {
                        HStack(spacing: 10) {
                            Text("\(enabledCount) of 8 active")
                                .font(.system(size: 11.5, weight: .semibold))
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

                    // Visual PAW3311 200..10000 DPI Spectrum Bar
                    dpiSpectrumBar

                    // 2-Column Stage Matrix
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(0..<enabledCount, id: \.self) { index in
                            DpiStageCard(store: store, index: index)
                        }
                    }
                }
            }

            // Sensor Calibration 2-Column Bento
            HStack(alignment: .top, spacing: 14) {
                NoirCard {
                    VStack(alignment: .leading, spacing: 14) {
                        NoirSectionHeader(
                            "Tracking & Timing",
                            subtitle: "Surface lift height, power budget, and switch debounce"
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Lift-Off Distance (LOD)")
                                .font(.system(size: 12.5, weight: .medium))
                            NoirSegmentedPillBar(
                                options: [
                                    NoirPillOption(value: UInt8(1), label: "1 mm", sublabel: "Low / Hard Pad"),
                                    NoirPillOption(value: UInt8(2), label: "2 mm", sublabel: "High / Soft Pad"),
                                ],
                                selection: Binding(
                                    get: { store.config.lodMm },
                                    set: { mm in
                                        Task { await store.setLod(mm) }
                                    }
                                ),
                                compact: true
                            )
                        }

                        NoirHairlineDivider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Sensor Power Mode")
                                .font(.system(size: 12.5, weight: .medium))
                            NoirSegmentedPillBar(
                                options: [
                                    NoirPillOption(value: false, label: "Low Power", sublabel: "Extended Battery"),
                                    NoirPillOption(value: true, label: "High Performance", sublabel: "Max Consistency"),
                                ],
                                selection: Binding(
                                    get: { store.config.powerModeHP },
                                    set: { hp in
                                        Task { await store.setPowerMode(highPerformance: hp) }
                                    }
                                ),
                                compact: true
                            )
                        }

                        NoirHairlineDivider()

                        NoirPrecisionSlider(
                            title: "Click Debounce Delay",
                            subtitle: "Filter mechanical switch bounce to prevent double-clicks",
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
                    }
                }

                NoirCard {
                    VStack(alignment: .leading, spacing: 10) {
                        NoirSectionHeader(
                            "Sensor Signal Filters",
                            subtitle: "Hardware DSP tracking modifiers"
                        )

                        NoirSettingRow(
                            title: "Motion Sync",
                            subtitle: "Aligns SPI sensor reads with USB/2.4 GHz polling frames for steady tracking"
                        ) {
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

                        NoirSettingRow(
                            title: "Angle Snapping",
                            subtitle: "Applies linear straight-line prediction (recommended off for competitive play)"
                        ) {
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

                        NoirSettingRow(
                            title: "Ripple Control",
                            subtitle: "Smooths high-DPI micro-jitter above 3200 DPI"
                        ) {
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

    private var dpiSpectrumBar: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(NoirTheme.controlFill)
                        .frame(height: 6)
                        .overlay(Capsule().strokeBorder(NoirTheme.border, lineWidth: 1))

                    ForEach(0..<enabledCount, id: \.self) { idx in
                        let stage = store.config.dpiStages[idx]
                        let isActive = Int(store.config.activeDpiStage) == idx
                        let norm = max(0, min(1, Double(stage.dpi - 200) / 9800.0))
                        let xPos = CGFloat(norm) * max(1, width - 16) + 8

                        Circle()
                            .fill(stage.color.swiftUIColor)
                            .frame(width: isActive ? 14 : 9, height: isActive ? 14 : 9)
                            .overlay(
                                Circle().strokeBorder(Color.white, lineWidth: isActive ? 2 : 1)
                            )
                            .shadow(
                                color: isActive ? stage.color.swiftUIColor.opacity(0.65) : .clear,
                                radius: 5
                            )
                            .position(x: xPos, y: 10)
                            .onTapGesture {
                                Task { await store.setActiveDpiStage(idx) }
                            }
                    }
                }
            }
            .frame(height: 20)

            HStack {
                Text("200 DPI")
                Spacer()
                Text("2,400")
                Spacer()
                Text("5,000")
                Spacer()
                Text("10,000 DPI")
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(NoirTheme.cardElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoirTheme.border, lineWidth: 1)
        )
    }
}

private struct DpiStageCard: View {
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
                ZStack {
                    Circle()
                        .fill(isActive ? stageColor.opacity(0.22) : NoirTheme.controlFill)
                        .frame(width: 28, height: 28)
                    Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isActive ? stageColor : Color.secondary)
                }
            }
            .buttonStyle(.plain)
            .help(isActive ? "Active DPI Stage" : "Activate Stage \(index + 1)")
            .accessibilityLabel("Activate Stage \(index + 1)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Stage \(index + 1)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isActive ? .primary : .secondary)

                    if isActive {
                        Text("ACTIVE")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(NoirTheme.accent, in: Capsule())
                    }
                }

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
                .frame(width: 118, alignment: .leading)
            }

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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isActive ? NoirTheme.cardElevated : NoirTheme.controlFill.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isActive ? stageColor.opacity(0.65) : NoirTheme.border,
                    lineWidth: isActive ? 1.5 : 1
                )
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
