import SwiftUI
import AppKit
import NoirCore

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case sensorDpi = "DPI & Sensor"
    case lighting = "Lighting"
    case buttonMapping = "Buttons"
    case shortcutsMacros = "Shortcuts & Macros"
    case maintenance = "Maintenance"
    case menuBar = "Menu Bar"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .overview: return "computermouse"
        case .sensorDpi: return "scope"
        case .lighting: return "lightbulb"
        case .buttonMapping: return "square.grid.2x2"
        case .shortcutsMacros: return "command"
        case .maintenance: return "wrench.and.screwdriver"
        case .menuBar: return "menubar.rectangle"
        }
    }
}

struct ContentView: View {
    let store: DeviceStore
    @Binding var showingPacketInspector: Bool
    @Binding var appearanceMode: AppAppearanceMode
    let onWindowAvailable: (NSWindow) -> Void
    @State private var selection: SidebarSection? = .overview
    @State private var hasCompletedInitialLaunch = false

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                sidebarHeader

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(SidebarSection.allCases) { section in
                            let isSelected = (selection ?? .overview) == section
                            Button {
                                selection = section
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: section.systemImage)
                                        .font(.system(size: 13))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .frame(width: 18)
                                    Text(section.rawValue)
                                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }

                sidebarFooter
            }
            .background(VisualEffectView(material: .sidebar, blendingMode: .behindWindow))
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 250)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    VisualEffectView(material: .underPageBackground, blendingMode: .behindWindow)
                        .ignoresSafeArea()
                )
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let banner = store.errorBanner {
                        errorBannerView(banner)
                    }
                }
                .navigationTitle("")
                .toolbar {
                    if store.connected {
                        ToolbarItem(placement: .primaryAction) {
                            statusSummary
                        }

                        ToolbarItem(placement: .primaryAction) {
                            Picker("Profile", selection: Binding(
                                get: { store.status.profile },
                                set: { p in
                                    if p != store.status.profile {
                                        Task { await store.setProfile(p) }
                                    }
                                }
                            )) {
                                ForEach(0..<4, id: \.self) { i in
                                    Text("P\(i + 1)").tag(UInt8(i))
                                }
                            }
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .labelsHidden()
                            .fixedSize()
                            .help("Active Profile")
                            .disabled(store.exclusiveOperation != nil)
                        }

                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                Task { await store.refreshAll() }
                            } label: {
                                if store.isSyncing {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Label("Sync", systemImage: "arrow.clockwise")
                                        .labelStyle(.iconOnly)
                                }
                            }
                            .help("Read configuration from mouse (Cmd+R)")
                            .disabled(store.isSyncing || store.exclusiveOperation != nil)
                        }
                    } else {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                Task { await store.connect() }
                            } label: {
                                Label("Connect", systemImage: "bolt.horizontal")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.isSyncing)
                        }
                    }

                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showingPacketInspector.toggle()
                        } label: {
                            Label("Packet Inspector", systemImage: "waveform.path.ecg")
                                .labelStyle(.iconOnly)
                        }
                        .help("Toggle HID Packet Inspector (Option+Cmd+I)")
                    }
                }
        }
        .background(MainWindowAccessor(onWindowAvailable: onWindowAvailable))
        .sheet(isPresented: $showingPacketInspector) {
            PacketInspectorSheet(store: store)
                .preferredColorScheme(appearanceMode.colorScheme)
        }
        .task {
            // Let the main window order front and finish appearing before triggering macOS TCC Input Monitoring prompt.
            NSApplication.shared.activate(ignoringOtherApps: true)
            if !hasCompletedInitialLaunch {
                try? await Task.sleep(for: .milliseconds(450))
                hasCompletedInitialLaunch = true
            }
            if !store.connected && !store.isSyncing {
                await store.connect()
            } else if store.connected && !store.isSyncing && store.exclusiveOperation == nil {
                await store.syncCurrentDpiOnActivate()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard hasCompletedInitialLaunch else { return }
            if !store.connected && !store.isSyncing {
                Task { await store.connect() }
            } else if store.connected && !store.isSyncing && store.exclusiveOperation == nil {
                Task { await store.syncCurrentDpiOnActivate() }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebarHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                NoirGearLogoView(size: 22)
                Text("Noir M1-Nex")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(store.connected ? NoirTheme.success : NoirTheme.danger.opacity(0.8))
                    .frame(width: 7, height: 7)

                Text(store.connected ? (store.status.isWired ? "Wired" : "2.4 GHz") : "Offline")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                Spacer()

                if store.connected && !store.status.isWired {
                    Text("\(store.status.battery.level)%")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(store.status.battery.isCharging ? NoirTheme.success : .secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        let isSelected = mode == appearanceMode
                        Button {
                            appearanceMode = mode
                        } label: {
                            Image(systemName: mode.icon)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(NoirTheme.border, lineWidth: 0.75)
                                            )
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(mode.rawValue)
                    }
                }
                .padding(3)
                .background(NoirTheme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(width: 96)

                Spacer()

                if store.isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(store.status.version)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Text(store.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }

    // MARK: - Detail Content

    @ViewBuilder
    private var detailContent: some View {
        if selection == .menuBar {
            MenuBarSettingsView()
        } else if !store.connected && store.needsInputMonitoringPermission {
            emptyStateView(
                icon: "hand.raised",
                title: "Input Monitoring Required",
                description: "Enable Noir Control in System Settings → Privacy & Security → Input Monitoring, then retry.",
                primaryTitle: "Open Settings",
                primaryAction: {
                    if let url = NoirTheme.inputMonitoringSettingsURL {
                        NSWorkspace.shared.open(url)
                    }
                },
                secondaryTitle: "Retry",
                secondaryAction: {
                    Task { await store.connect() }
                }
            )
        } else if !store.connected {
            emptyStateView(
                icon: "computermouse",
                title: "No Mouse Connected",
                description: "Connect your Noir M1-Nex via USB or the 2.4 GHz receiver.",
                primaryTitle: store.isSyncing ? "Connecting…" : "Connect",
                primaryAction: {
                    Task { await store.connect() }
                },
                secondaryTitle: nil,
                secondaryAction: nil
            )
        } else if let op = store.exclusiveOperation {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(op.rawValue)
                    .font(.system(size: 15, weight: .medium))
                Text("Keep the mouse powered on until finished.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch selection ?? .overview {
            case .overview:
                OverviewView(store: store)
            case .sensorDpi:
                SensorDPIView(store: store)
            case .lighting:
                LightingView(store: store)
            case .buttonMapping:
                ButtonMappingView(store: store)
            case .shortcutsMacros:
                ShortcutsMacrosView(store: store)
            case .maintenance:
                MaintenanceView(store: store, showingPacketInspector: $showingPacketInspector)
            case .menuBar:
                MenuBarSettingsView()
            }
        }
    }

    private func emptyStateView(
        icon: String,
        title: String,
        description: String,
        primaryTitle: String,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String?,
        secondaryAction: (() -> Void)?
    ) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)

            Text(title)
                .font(.system(size: 17, weight: .semibold))

            Text(description)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 10) {
                Button(primaryTitle, action: primaryAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isSyncing)

                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .buttonStyle(.bordered)
                        .disabled(store.isSyncing)
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - Toolbar Status

    private var statusSummary: some View {
        HStack(spacing: 5) {
            if store.status.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Wired")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: store.status.battery.isCharging ? "battery.100.bolt" : NoirTheme.batterySymbol(for: store.status.battery.level))
                    .font(.system(size: 11.5))
                    .foregroundStyle(store.status.battery.isCharging ? NoirTheme.success : (store.status.battery.level <= 15 ? NoirTheme.danger : .secondary))
                Text("\(store.status.battery.level)%")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .fixedSize()
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(NoirTheme.warning)
            Text(message)
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer()
            Button("Dismiss") {
                store.errorBanner = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }
}
