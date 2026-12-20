import SwiftUI
import NoirCore

struct OverviewView: View {
    let store: DeviceStore
    @State private var selectedButtonIndex: Int?
    @State private var editingButtonIndex: Int?

    private var activeStageIndex: Int {
        Int(store.config.activeDpiStage)
    }

    private var activeStage: DpiStage? {
        guard activeStageIndex >= 0 && activeStageIndex < store.config.dpiStages.count else { return nil }
        return store.config.dpiStages[activeStageIndex]
    }

    private var pollingLatencyText: String {
        let hz = Double(max(1, store.config.pollingRate))
        let ms = 1000.0 / hz
        return ms >= 1.0 ? String(format: "%.1f ms", ms) : String(format: "%.2f ms", ms)
    }

    var body: some View {
        NoirPageShell(
            title: "Overview",
            subtitle: "Live hardware telemetry, onboard profiles, and interactive 3D shell."
        ) {
            // Hero 3D Mouse Stage
            Mouse3DPanel(
                store: store,
                height: 290,
                selectedButtonIndex: editingButtonIndex ?? selectedButtonIndex,
                interactiveButtons: true
            ) { btnIdx in
                withAnimation(.easeInOut(duration: 0.18)) {
                    selectedButtonIndex = btnIdx
                }
            }

            // Contextual Quick-Remap Bar when a 3D button is selected
            if let btnIdx = selectedButtonIndex, btnIdx < store.config.keys.count {
                let binding = store.config.keys[btnIdx]
                NoirCard(padding: 12, cornerRadius: 12) {
                    HStack(spacing: 12) {
                        NoirKeycapBadge(label: "B\(btnIdx + 1)", highlighted: true, compact: true)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(buttonDisplayName(for: btnIdx + 1))
                                .font(.system(size: 13, weight: .semibold))
                            Text(binding.action.summary(buttonNumber: btnIdx + 1))
                                .font(.system(size: 11.5))
                                .foregroundStyle(binding.action.categoryColor)
                        }

                        Spacer()

                        Button("Dismiss") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selectedButtonIndex = nil
                            }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)

                        Button("Remap Button…") {
                            editingButtonIndex = btnIdx
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Live Hardware Telemetry Grid
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 185), spacing: 12)],
                spacing: 12
            ) {
                NoirMetricTile(
                    icon: "scope",
                    label: "Active Sensitivity",
                    value: "\(activeStage?.dpi ?? 800) DPI",
                    accentColor: activeStage?.color.swiftUIColor ?? NoirTheme.accent,
                    detail: "Stage \(activeStageIndex + 1)/\(Int(store.config.maxDpiStages) + 1)"
                )

                NoirMetricTile(
                    icon: "gauge.with.needle",
                    label: "Polling Rate",
                    value: "\(store.config.pollingRate) Hz",
                    accentColor: NoirTheme.info,
                    detail: pollingLatencyText
                )

                NoirMetricTile(
                    icon: store.status.isWired
                        ? "cable.connector"
                        : (store.status.battery.isCharging ? "battery.100.bolt" : "battery.75"),
                    label: store.status.isWired ? "Connection" : "Battery",
                    value: store.status.isWired ? "Wired USB" : "\(store.status.battery.level)%",
                    accentColor: store.status.isWired
                        ? NoirTheme.info
                        : (store.status.battery.isCharging ? NoirTheme.success : NoirTheme.warning),
                    detail: store.status.isWired ? "Direct" : "\(store.status.battery.voltageMv) mV"
                )

                NoirMetricTile(
                    icon: "cpu",
                    label: "Firmware · PAW3311",
                    value: store.status.version,
                    accentColor: NoirTheme.accent,
                    detail: "CID \(store.status.cid)/\(store.status.mid)"
                )
            }

            // Two-Column Bento: Profiles & Wireless
            HStack(alignment: .top, spacing: 14) {
                NoirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        NoirSectionHeader(
                            "Onboard Profiles",
                            subtitle: "Stored directly in M1-Nex flash memory"
                        )

                        NoirSegmentedPillBar(
                            options: (0..<4).map { idx in
                                NoirPillOption(value: UInt8(idx), label: "Profile \(idx + 1)")
                            },
                            selection: Binding(
                                get: { store.status.profile },
                                set: { newValue in
                                    Task { await store.setProfile(newValue) }
                                }
                            )
                        )

                        Text("Each onboard slot retains independent DPI stages, LED lighting effects, and 16-button mappings across macOS and Windows without software running.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                NoirCard {
                    VStack(alignment: .leading, spacing: 10) {
                        NoirSectionHeader(
                            "Wireless & Receiver",
                            subtitle: store.status.isWired
                                ? "Unavailable while connected via USB-C"
                                : "2.4 GHz radio & dongle indicator"
                        ) {
                            if store.status.isWired {
                                Text("USB Mode")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(NoirTheme.controlFill, in: Capsule())
                            }
                        }

                        NoirSettingRow(
                            title: "High-Power RF Boost",
                            subtitle: "Increases 2.4 GHz transmit strength in congested environments"
                        ) {
                            Toggle("", isOn: Binding(
                                get: { store.status.longRange },
                                set: { enabled in
                                    Task { await store.setLongRange(enabled) }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                        .disabled(store.status.isWired)

                        NoirHairlineDivider()

                        NoirSettingRow(
                            title: "Receiver LED Mode",
                            subtitle: "Status indicator on the USB dongle"
                        ) {
                            Picker("Receiver LED Mode", selection: Binding(
                                get: { store.status.dongleRgb.mode },
                                set: { mode in
                                    Task { await store.setDongleRgb(mode) }
                                }
                            )) {
                                Text("Off").tag(UInt8(0))
                                Text("Connection & Rate").tag(UInt8(1))
                                Text("Battery Level").tag(UInt8(2))
                                Text("Low Battery Only").tag(UInt8(3))
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }
                        .disabled(store.status.isWired)
                    }
                    .opacity(store.status.isWired ? 0.55 : 1.0)
                }
            }
        }
        .sheet(item: Binding(
            get: { editingButtonIndex.map { ButtonSheetSelection(index: $0) } },
            set: { editingButtonIndex = $0?.index }
        )) { selection in
            KeyActionEditorSheet(
                store: store,
                buttonIndex: selection.index,
                currentAction: store.config.keys[selection.index].action
            )
        }
    }

    private func buttonDisplayName(for num: Int) -> String {
        switch num {
        case 1: return "Left Click"
        case 2: return "Right Click"
        case 3: return "Middle Click"
        case 4: return "Back (Side 1)"
        case 5: return "Forward (Side 2)"
        case 6: return "DPI Cycle"
        default: return "Button \(num)"
        }
    }
}
