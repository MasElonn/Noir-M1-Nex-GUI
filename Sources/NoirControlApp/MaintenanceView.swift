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
        NoirPageShell(
            title: "Maintenance",
            subtitle: "Manage 2.4 GHz receiver pairing, onboard flash backups, diagnostics, and factory calibration."
        ) {
            // Top 2-Column Bento: Pairing + Diagnostics
            HStack(alignment: .top, spacing: 14) {
                NoirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        NoirSectionHeader(
                            "2.4 GHz Receiver Pairing",
                            subtitle: store.status.isWired
                                ? "Unavailable while connected via USB cable"
                                : "Bind mouse to standard or 4K wireless dongle"
                        ) {
                            pairStatusPill
                        }

                        Text("Put the mouse close to the USB receiver and click Enter Pairing to initiate RF handshaking.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            Button("Enter Pairing") {
                                Task { await store.enterDonglePairing() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.status.isWired || store.exclusiveOperation != nil)

                            Button("Check Status") {
                                Task { await store.queryPairStatus() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(store.status.isWired || store.exclusiveOperation != nil)
                        }
                    }
                    .opacity(store.status.isWired ? 0.58 : 1.0)
                }

                NoirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        NoirSectionHeader(
                            "HID Packet Diagnostics",
                            subtitle: "Live 17-byte Report 0x08 USB traffic capture"
                        ) {
                            Text("\(store.packetLog.count) frames")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(NoirTheme.controlFill, in: Capsule())
                        }

                        Text("Inspect outgoing commands, flash writes, and asynchronous status notifications in real time.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            Button {
                                showingPacketInspector = true
                            } label: {
                                Label("Open Packet Inspector", systemImage: "waveform.path.ecg")
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Text("FW \(store.status.version)")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // Flash Memory Backup & Restore
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Onboard Flash Memory Backup",
                        subtitle: "Full 6,912-byte flash image with verified 64-byte Compx header (.bin)"
                    )

                    NoirSettingRow(
                        title: "Back Up Onboard Flash",
                        subtitle: "Downloads all profiles, DPI tables, shortcuts, and macros to a portable .bin archive"
                    ) {
                        Button {
                            presentBackupPanel()
                        } label: {
                            Label("Back Up…", systemImage: "arrow.down.doc")
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.exclusiveOperation != nil)
                    }

                    NoirHairlineDivider()

                    NoirSettingRow(
                        title: "Restore From Backup",
                        subtitle: "Verifies and writes a 6,912-byte or 6,976-byte .bin image back to mouse flash memory"
                    ) {
                        Button {
                            presentRestorePanel()
                        } label: {
                            Label("Restore…", systemImage: "arrow.up.doc")
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.exclusiveOperation != nil)
                    }
                }
            }

            // Danger Zone: Factory Reset
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(NoirTheme.danger.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(NoirTheme.danger)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Restore Factory Defaults")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Clears all custom DPI stages, key bindings, lighting presets, and onboard profiles.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Factory Reset…", role: .destructive) {
                        confirmFactoryReset = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.exclusiveOperation != nil)
                }
                .padding(16)
                .background(NoirTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(NoirTheme.danger.opacity(0.35), lineWidth: 1)
                )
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
            Text("This resets all onboard profiles, DPI settings, RGB lighting, and key mappings back to factory defaults.")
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

    private var pairStatusPill: some View {
        let (label, color): (String, Color) = switch store.status.pairStatus {
        case 0: ("Paired / Idle", NoirTheme.success)
        case 1: ("Pairing…", NoirTheme.warning)
        case 2: ("Failed", NoirTheme.danger)
        case 3: ("Succeeded", NoirTheme.success)
        default: ("Unknown (\(store.status.pairStatus))", .secondary)
        }

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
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
