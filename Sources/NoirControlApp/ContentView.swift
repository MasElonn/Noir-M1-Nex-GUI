import SwiftUI
import AppKit
import NoirCore

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case sensorDpi = "DPI & Sensor"
    case lighting = "Lighting"
    case buttonMapping = "Button Mapping"
    case shortcutsMacros = "Shortcuts & Macros"
    case maintenance = "Maintenance"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .overview: return "Telemetry & 3D stage"
        case .sensorDpi: return "PAW3311 & polling"
        case .lighting: return "Logo LED & underglow"
        case .buttonMapping: return "16 programmable inputs"
        case .shortcutsMacros: return "Combos & sequences"
        case .maintenance: return "Pairing, flash & reset"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "computermouse.fill"
        case .sensorDpi: return "scope"
        case .lighting: return "sparkles"
        case .buttonMapping: return "square.grid.2x2.fill"
        case .shortcutsMacros: return "command.square.fill"
        case .maintenance: return "wrench.and.screwdriver.fill"
        }
    }
}

struct ContentView: View {
    let store: DeviceStore
    @Binding var showingPacketInspector: Bool
    @Binding var appearanceMode: AppAppearanceMode
    @State private var selection: SidebarSection? = .overview
    @Namespace private var navNS

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                sidebarHeader

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(SidebarSection.allCases) { section in
                            sidebarNavItem(section)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }

                sidebarFooter
            }
            .background(NoirTheme.sidebar)
            .navigationSplitViewColumnWidth(min: 215, ideal: 235, max: 265)
        } detail: {
            detailContent
                .background(NoirTheme.canvas)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let banner = store.errorBanner {
                        errorBannerView(banner)
                    }
                }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if store.connected {
                    statusPill

                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { i in
                            let active = store.status.profile == UInt8(i)
                            Button {
                                if !active {
                                    Task { await store.setProfile(UInt8(i)) }
                                }
                            } label: {
                                Text("P\(i + 1)")
                                    .font(.system(size: 11, weight: active ? .bold : .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(active ? NoirTheme.accent : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(NoirTheme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(NoirTheme.border, lineWidth: 1)
                    )
                    .help("Active Onboard Profile")
                    .disabled(store.exclusiveOperation != nil)

                    Button {
                        Task { await store.refreshAll() }
                    } label: {
                        if store.isSyncing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Sync", systemImage: "arrow.clockwise")
                        }
                    }
                    .help("Read configuration from mouse (Cmd+R)")
                    .disabled(store.isSyncing || store.exclusiveOperation != nil)
                } else {
                    Button {
                        Task { await store.connect() }
                    } label: {
                        Label("Connect", systemImage: "bolt.horizontal.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isSyncing)
                }

                Button {
                    showingPacketInspector.toggle()
                } label: {
                    Label("Packet Inspector", systemImage: "waveform.path.ecg")
                }
                .help("Toggle HID Packet Inspector (Option+Cmd+I)")
            }
        }
        .sheet(isPresented: $showingPacketInspector) {
            PacketInspectorSheet(store: store)
                .preferredColorScheme(appearanceMode.colorScheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !store.connected && !store.isSyncing {
                Task { await store.connect() }
            } else if store.connected && !store.isSyncing && store.exclusiveOperation == nil {
                Task { await store.syncCurrentDpiOnActivate() }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebarHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(NoirTheme.cardElevated)
                        .frame(width: 36, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(NoirTheme.borderStrong, lineWidth: 1)
                        )
                    NoirLogoMark(size: 18, color: .primary, accentCorner: NoirTheme.accent)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("NOIR CONTROL")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(1.1)
                    Text("M1-Nex · PAW3311")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            // Connection chip
            HStack(spacing: 8) {
                Circle()
                    .fill(store.connected ? NoirTheme.success : NoirTheme.danger.opacity(0.85))
                    .frame(width: 7, height: 7)
                    .shadow(
                        color: (store.connected ? NoirTheme.success : NoirTheme.danger).opacity(0.6),
                        radius: 4
                    )

                Text(store.connected ? (store.status.isWired ? "USB Wired" : "2.4 GHz Link") : "Disconnected")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                if store.connected && !store.status.isWired {
                    Text("\(store.status.battery.level)%")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(store.status.battery.isCharging ? NoirTheme.success : .secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(NoirTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(NoirTheme.border, lineWidth: 1)
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func sidebarNavItem(_ section: SidebarSection) -> some View {
        let isSelected = (selection ?? .overview) == section
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                selection = section
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? NoirTheme.accent : NoirTheme.controlFill)
                        .frame(width: 28, height: 28)

                    Image(systemName: section.systemImage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(section.rawValue)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                    Text(section.subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(NoirTheme.cardElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(NoirTheme.borderStrong, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "sidebar-selection", in: navNS)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 10) {
            NoirHairlineDivider()

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        let selected = appearanceMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                appearanceMode = mode
                            }
                        } label: {
                            Image(systemName: mode.icon)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(selected ? Color.white : Color.secondary)
                                .frame(width: 24, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(selected ? NoirTheme.accent : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Appearance: \(mode.rawValue)")
                    }
                }
                .padding(2)
                .background(NoirTheme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Spacer()

                if store.isSyncing {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Syncing")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(store.status.version)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                Text(store.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 2)
    }

    // MARK: - Detail Content & States

    @ViewBuilder
    private var detailContent: some View {
        if !store.connected && store.needsInputMonitoringPermission {
            onboardingStateView(
                icon: "hand.raised.circle.fill",
                iconColor: NoirTheme.warning,
                title: "Input Monitoring Permission Required",
                description: "Noir M1-Nex was detected on USB/2.4 GHz, but macOS blocked HID access. Enable Noir Control in System Settings → Privacy & Security → Input Monitoring, then click Retry.",
                primaryTitle: "Open Input Monitoring Settings",
                primaryAction: {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                        NSWorkspace.shared.open(url)
                    }
                },
                secondaryTitle: "Retry Connection",
                secondaryAction: {
                    Task { await store.connect() }
                }
            )
        } else if !store.connected {
            onboardingStateView(
                icon: "computermouse.fill",
                iconColor: NoirTheme.accent,
                title: "Connect Noir M1-Nex",
                description: "Plug in the 2.4 GHz wireless receiver or USB-C braided cable to configure PAW3311 DPI stages, lighting, macros, and onboard profiles.",
                primaryTitle: store.isSyncing ? "Scanning USB HID…" : "Connect Mouse",
                primaryAction: {
                    Task { await store.connect() }
                },
                secondaryTitle: nil,
                secondaryAction: nil
            )
        } else if let op = store.exclusiveOperation {
            VStack(spacing: 16) {
                NoirCard(padding: 28) {
                    VStack(spacing: 14) {
                        ProgressView()
                            .controlSize(.large)
                        Text(op.rawValue)
                            .font(.system(size: 16, weight: .semibold))
                        Text("Keep the mouse powered on and within range until the flash transfer finishes.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 360)
                }
                .fixedSize()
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
            }
        }
    }

    private func onboardingStateView(
        icon: String,
        iconColor: Color,
        title: String,
        description: String,
        primaryTitle: String,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String?,
        secondaryAction: (() -> Void)?
    ) -> some View {
        VStack(spacing: 24) {
            NoirCard(padding: 32, cornerRadius: 20) {
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(iconColor.opacity(0.14))
                            .frame(width: 68, height: 68)
                        Circle()
                            .strokeBorder(iconColor.opacity(0.28), lineWidth: 1)
                            .frame(width: 68, height: 68)
                        Image(systemName: icon)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(iconColor)
                    }

                    VStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.3)
                        Text(description)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button(primaryTitle, action: primaryAction)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(store.isSyncing)

                        if let secondaryTitle, let secondaryAction {
                            Button(secondaryTitle, action: secondaryAction)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .disabled(store.isSyncing)
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: 420)
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - Toolbar & Banners

    private var statusPill: some View {
        HStack(spacing: 6) {
            if store.status.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NoirTheme.info)
                Text("Wired")
                    .font(.system(size: 11.5, weight: .semibold))
            } else {
                Image(systemName: store.status.battery.isCharging ? "battery.100.bolt" : batterySymbol(level: store.status.battery.level))
                    .font(.system(size: 12))
                    .foregroundStyle(store.status.battery.isCharging ? NoirTheme.success : (store.status.battery.level <= 15 ? NoirTheme.danger : .primary))
                Text("\(store.status.battery.level)%")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(NoirTheme.controlFill, in: Capsule())
        .overlay(
            Capsule().strokeBorder(NoirTheme.border, lineWidth: 1)
        )
    }

    private func batterySymbol(level: UInt8) -> String {
        switch level {
        case 0...15: return "battery.0"
        case 16...35: return "battery.25"
        case 36...65: return "battery.50"
        case 66...89: return "battery.75"
        default: return "battery.100"
        }
    }

    private func errorBannerView(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(NoirTheme.warning)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            Spacer()
            Button("Dismiss") {
                store.errorBanner = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(NoirTheme.cardElevated)
        .overlay(alignment: .bottom) { NoirHairlineDivider() }
    }
}
