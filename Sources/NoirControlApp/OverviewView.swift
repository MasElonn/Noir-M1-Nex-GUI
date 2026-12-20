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

    var body: some View {
        NoirPageShell(title: "Overview") {
            // Frameless 3D mouse preview
            Mouse3DPanel(
                store: store,
                height: 280,
                selectedButtonIndex: editingButtonIndex ?? selectedButtonIndex,
                interactiveButtons: true
            ) { btnIdx in
                selectedButtonIndex = btnIdx
            }

            if let btnIdx = selectedButtonIndex, btnIdx < store.config.keys.count {
                let binding = store.config.keys[btnIdx]
                HStack(spacing: 10) {
                    NoirKeycapBadge(label: "B\(btnIdx + 1)", highlighted: true, compact: true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(buttonDisplayName(for: btnIdx + 1))
                            .font(.system(size: 13, weight: .medium))
                        Text(binding.action.summary(buttonNumber: btnIdx + 1))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Close") {
                        selectedButtonIndex = nil
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)

                    Button("Remap…") {
                        editingButtonIndex = btnIdx
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .noirLiquidGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
            }

            // Compact live summary
            NoirGroup {
                HStack {
                    summaryItem(
                        label: "DPI",
                        value: "\(activeStage?.dpi ?? 800)"
                    )
                    Spacer()
                    Divider().frame(height: 24)
                    Spacer()
                    summaryItem(
                        label: "Polling Rate",
                        value: "\(store.config.pollingRate) Hz"
                    )
                    Spacer()
                    Divider().frame(height: 24)
                    Spacer()
                    summaryItem(
                        label: store.status.isWired ? "Connection" : "Battery",
                        value: store.status.isWired ? "Wired" : "\(store.status.battery.level)%"
                    )
                    Spacer()
                    Divider().frame(height: 24)
                    Spacer()
                    summaryItem(
                        label: "Firmware",
                        value: store.status.version
                    )
                }
            }

            // Profiles (stored on host)
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Profile")

                    NoirSegmentedBar(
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
                }
            }

            // Wireless
            NoirGroup {
                VStack(alignment: .leading, spacing: 8) {
                    NoirSectionHeader(
                        "Wireless",
                        subtitle: store.status.isWired ? "Available in 2.4 GHz mode" : nil
                    )

                    NoirSettingRow(
                        title: "High-Power RF Boost",
                        subtitle: "Stronger 2.4 GHz signal in congested areas"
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
                }
                .opacity(store.status.isWired ? 0.5 : 1.0)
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

    private func summaryItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
        }
    }

    private func buttonDisplayName(for num: Int) -> String {
        switch num {
        case 1: return "Left Click"
        case 2: return "Right Click"
        case 3: return "Middle Click"
        case 4: return "Back"
        case 5: return "Forward"
        case 6: return "DPI Cycle"
        default: return "Button \(num)"
        }
    }
}
