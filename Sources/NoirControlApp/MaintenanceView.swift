import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NoirCore

struct MaintenanceView: View {
    let store: DeviceStore
    @Binding var showingPacketInspector: Bool

    @State private var confirmFactoryReset = false
    @State private var pendingRestoreURL: URL?

    var body: some View {
        NoirPageShell(title: "Maintenance") {
            // 2.4 GHz Receiver Pairing
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader(
                        "2.4 GHz Receiver Pairing",
                        subtitle: store.status.isWired ? "Available in 2.4 GHz mode" : nil
                    ) {
                        Text(pairStatusText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(pairStatusColor)
                    }

                    NoirSettingRow(title: "Pair Mouse With Receiver") {
                        HStack(spacing: 8) {
                            Button("Check Status") {
                                Task { await store.queryPairStatus() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.status.isWired || store.exclusiveOperation != nil)

                            Button("Enter Pairing") {
                                Task { await store.enterDonglePairing() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.status.isWired || store.exclusiveOperation != nil)
                        }
                    }
                }
                .opacity(store.status.isWired ? 0.5 : 1.0)
            }

            // Flash Backup & Restore
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Flash Memory")

                    NoirSettingRow(
                        title: "Back Up Onboard Flash",
                        subtitle: "Save full 6,912-byte configuration to .bin"
                    ) {
                        Button("Back Up…") {
                            presentBackupPanel()
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.exclusiveOperation != nil)
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(
                        title: "Restore From Backup",
                        subtitle: "Write a saved .bin image to the mouse"
                    ) {
                        Button("Restore…") {
                            presentRestorePanel()
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.exclusiveOperation != nil)
                    }
                }
            }

            // Diagnostics
            NoirGroup {
                NoirSettingRow(
                    title: "HID Packet Inspector",
                    subtitle: "\(store.packetLog.count) captured frames"
                ) {
                    Button("Open Inspector") {
                        showingPacketInspector = true
                    }
                    .buttonStyle(.bordered)
                }
            }

            // Factory Reset
            NoirGroup {
                NoirSettingRow(
                    title: "Factory Reset",
                    subtitle: "Restore all profiles, DPI stages, and bindings to defaults"
                ) {
                    Button("Reset…", role: .destructive) {
                        confirmFactoryReset = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.exclusiveOperation != nil)
                }
            }
        }
        .confirmationDialog(
            "Restore Factory Defaults?",
            isPresented: $confirmFactoryReset,
            titleVisibility: .visible
        ) {
            Button("Restore Factory Defaults", role: .destructive) {
                Task { await store.factoryReset() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This resets all onboard profiles, DPI settings, lighting, and key mappings back to factory defaults.")
        }
        .confirmationDialog(
            "Restore Flash Backup?",
            isPresented: Binding(
                get: { pendingRestoreURL != nil },
                set: { if !$0 { pendingRestoreURL = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Write Backup to Mouse", role: .destructive) {
                if let url = pendingRestoreURL {
                    pendingRestoreURL = nil
                    Task { await store.restoreFlash(from: url) }
                }
            }
            Button("Cancel", role: .cancel) {
                pendingRestoreURL = nil
            }
        } message: {
            Text("This overwrites all 6,912 bytes of mouse onboard flash memory from \(pendingRestoreURL?.lastPathComponent ?? "the selected file").")
        }
    }

    private var pairStatusText: String {
        switch store.status.pairStatus {
        case 0: return "Paired"
        case 1: return "Pairing…"
        case 2: return "Failed"
        case 3: return "Succeeded"
        default: return "Unknown (\(store.status.pairStatus))"
        }
    }

    private var pairStatusColor: Color {
        switch store.status.pairStatus {
        case 0, 3: return NoirTheme.success
        case 1: return NoirTheme.warning
        case 2: return NoirTheme.danger
        default: return .secondary
        }
    }

    private func presentBackupPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.nameFieldStringValue = "noir_m1_nex_backup.bin"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.backupFlash(to: url) }
        }
    }

    private func presentRestorePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            pendingRestoreURL = url
        }
    }
}
