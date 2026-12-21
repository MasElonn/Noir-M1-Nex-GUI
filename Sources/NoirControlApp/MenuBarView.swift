import SwiftUI
import AppKit
import NoirCore

struct MenuBarView: View {
    let store: DeviceStore
    let onOpenMainWindow: () -> Void

    @AppStorage("noir.appearanceMode") private var appearanceMode: AppAppearanceMode = .dark
    @AppStorage("noir.menuBarLayout") private var layoutMode: MenuBarLayoutMode = .spacious
    @AppStorage("noir.menuBarShowStatus") private var showMenuBarStatus: Bool = false
    @AppStorage("noir.menuBarDefaultTab") private var defaultTab: MenuBarTab = .general

    @State private var activeTab: MenuBarTab = .general
    @State private var hasInitializedTab = false

    private var isSpacious: Bool {
        layoutMode == .spacious
    }

    private var popoverWidth: CGFloat {
        isSpacious ? 396 : 312
    }

    private var outerPadding: CGFloat {
        isSpacious ? 18 : 14
    }

    private var sectionSpacing: CGFloat {
        isSpacious ? 14 : 11
    }

    private var enabledStageCount: Int {
        max(1, min(8, Int(store.config.maxDpiStages) + 1))
    }

    private var activeStageIndex: Int {
        max(0, min(enabledStageCount - 1, Int(store.config.activeDpiStage)))
    }

    private var activeDpi: UInt32 {
        store.config.dpiStages[activeStageIndex].dpi
    }

    private var pollingOptions: [NoirPillOption<UInt16>] {
        NoirProtocol.pollingRates.map { entry in
            let label = isSpacious
                ? "\(entry.hz)"
                : (entry.hz >= 1000 ? "\(entry.hz / 1000)K" : "\(entry.hz)")
            return NoirPillOption(value: entry.hz, label: label)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            headerBar

            if let banner = store.errorBanner {
                compactErrorBanner(banner)
            }

            Divider()

            if !store.connected {
                disconnectedSection
            } else if let op = store.exclusiveOperation {
                exclusiveOperationSection(op)
            } else {
                coreControlsSection
            }

            Divider()

            footerBar
        }
        .padding(outerPadding)
        .frame(width: popoverWidth)
        .fixedSize(horizontal: false, vertical: true)
        .tint(NoirTheme.monoTint)
        .preferredColorScheme(appearanceMode.colorScheme)
        .animation(.snappy(duration: 0.22), value: layoutMode)
        .animation(.snappy(duration: 0.2), value: activeTab)
        .onAppear {
            LaunchAtLoginManager.shared.refresh()
            if !hasInitializedTab {
                activeTab = defaultTab
                hasInitializedTab = true
            }
            if store.connected && !store.isSyncing && store.exclusiveOperation == nil {
                Task { await store.syncCurrentDpiOnActivate() }
            }
        }
        .onChange(of: defaultTab) { _, newValue in
            activeTab = newValue
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: isSpacious ? 12 : 10) {
            NoirGearLogoView(size: isSpacious ? 26 : 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("Noir M1-Nex")
                    .font(.system(size: isSpacious ? 14 : 13, weight: .semibold))

                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 6, height: 6)

                    Text(connectionText)
                        .font(.system(size: isSpacious ? 11.5 : 11))
                        .foregroundStyle(.secondary)

                    if store.connected && !store.status.isWired {
                        Text("·")
                            .font(.system(size: isSpacious ? 11.5 : 11))
                            .foregroundStyle(.tertiary)
                        Image(
                            systemName: store.status.battery.isCharging
                                ? "battery.100.bolt"
                                : NoirTheme.batterySymbol(for: store.status.battery.level)
                        )
                        .font(.system(size: isSpacious ? 11 : 10.5))
                        .foregroundStyle(batteryColor)
                        Text("\(store.status.battery.level)%")
                            .font(.system(size: isSpacious ? 11.5 : 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(batteryColor)
                    }
                }
            }

            Spacer()

            if store.connected {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    if store.isSyncing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: isSpacious ? 13 : 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderless)
                .help("Sync configuration from mouse")
                .disabled(store.isSyncing || store.exclusiveOperation != nil)
            }
        }
    }

    private var statusDotColor: Color {
        if store.connected { return NoirTheme.success }
        return store.needsInputMonitoringPermission ? NoirTheme.warning : NoirTheme.danger.opacity(0.8)
    }

    private var connectionText: String {
        if store.connected {
            return store.status.isWired ? "Wired" : "2.4 GHz"
        }
        return store.needsInputMonitoringPermission ? "Permission Needed" : "Offline"
    }

    private var batteryColor: Color {
        if store.status.battery.isCharging { return NoirTheme.success }
        if store.status.battery.level <= 15 { return NoirTheme.danger }
        return .secondary
    }

    // MARK: - States

    private func compactErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(NoirTheme.warning)
            Text(message)
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(NoirTheme.warning.opacity(0.4), lineWidth: 0.75)
        )
    }

    private var disconnectedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.needsInputMonitoringPermission {
                Text("Input Monitoring Required")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("Allow Noir Control in System Settings → Privacy & Security → Input Monitoring.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Open Settings") {
                        if let url = NoirTheme.inputMonitoringSettingsURL {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(isSpacious ? .regular : .small)

                    Button("Retry") {
                        Task { await store.connect() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(isSpacious ? .regular : .small)
                    .disabled(store.isSyncing)
                }
            } else {
                Text("No Mouse Connected")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("Connect your Noir M1-Nex via USB or the 2.4 GHz receiver.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await store.connect() }
                } label: {
                    Text(store.isSyncing ? "Connecting…" : "Connect Mouse")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(isSpacious ? .regular : .small)
                .disabled(store.isSyncing)
            }
        }
        .padding(.vertical, isSpacious ? 8 : 4)
    }

    private func exclusiveOperationSection(_ op: ExclusiveOperation) -> some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(op.rawValue)
                    .font(.system(size: 12.5, weight: .medium))
                Text("Keep the mouse powered on until finished.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    // MARK: - Core Mouse Controls

    private var coreControlsSection: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            NoirSegmentedBar(
                options: MenuBarTab.allCases.map { NoirPillOption(value: $0, label: $0.rawValue) },
                selection: $activeTab,
                compact: !isSpacious
            )

            Group {
                switch activeTab {
                case .general:
                    generalTabSection
                        .transition(.opacity)
                case .sensor:
                    sensorTabSection
                        .transition(.opacity)
                }
            }
            .frame(minHeight: isSpacious ? 405 : 276, alignment: .top)
        }
    }

    private var generalTabSection: some View {
        VStack(alignment: .leading, spacing: isSpacious ? 12 : 11) {
            sectionContainer {
                VStack(alignment: .leading, spacing: isSpacious ? 9 : 6) {
                    sectionHeader("Profile", detail: "Profile \(store.status.profile + 1)")
                    NoirSegmentedBar(
                        options: (0..<4).map { idx in
                            NoirPillOption(
                                value: UInt8(idx),
                                label: isSpacious ? "Profile \(idx + 1)" : "P\(idx + 1)"
                            )
                        },
                        selection: Binding(
                            get: { store.status.profile },
                            set: { profile in
                                Task { await store.setProfile(profile) }
                            }
                        ),
                        compact: !isSpacious
                    )
                }
            }

            sectionContainer {
                VStack(alignment: .leading, spacing: isSpacious ? 10 : 7) {
                    HStack(alignment: .center) {
                        Text("DPI")
                            .font(.system(size: isSpacious ? 12.5 : 12, weight: .semibold))

                        Spacer()

                        Menu {
                            ForEach(NoirProtocol.dpiTable, id: \.dpi) { entry in
                                Button {
                                    let stage = activeStageIndex
                                    Task { await store.setDpiStageValue(stage: stage, dpi: entry.dpi, debounced: false) }
                                } label: {
                                    if entry.dpi == activeDpi {
                                        Label("\(entry.dpi) DPI", systemImage: "checkmark")
                                    } else {
                                        Text("\(entry.dpi) DPI")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(activeDpi) DPI")
                                    .font(.system(size: isSpacious ? 12 : 11.5, weight: .medium))
                                    .monospacedDigit()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Change Stage \(activeStageIndex + 1) DPI")
                    }

                    let columnCount = min(enabledStageCount, 4)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: isSpacious ? 8 : 6), count: columnCount),
                        spacing: isSpacious ? 8 : 6
                    ) {
                        ForEach(0..<enabledStageCount, id: \.self) { index in
                            stagePill(index: index)
                        }
                    }
                }
            }

            sectionContainer {
                VStack(alignment: .leading, spacing: isSpacious ? 9 : 6) {
                    sectionHeader("Polling Rate", detail: "\(store.config.pollingRate) Hz")
                    NoirSegmentedBar(
                        options: pollingOptions,
                        selection: Binding(
                            get: { store.config.pollingRate },
                            set: { rate in
                                Task { await store.setPollingRate(rate) }
                            }
                        ),
                        compact: !isSpacious
                    )
                }
            }

            if !isSpacious {
                Divider()
            }

            sectionContainer {
                VStack(spacing: isSpacious ? 10 : 9) {
                    settingRow("Power") {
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
                            ),
                            compact: !isSpacious
                        )
                        .frame(width: isSpacious ? 186 : 156)
                    }

                    if isSpacious {
                        NoirHairlineDivider()
                    }

                    settingRow("DPI Light") {
                        NoirSegmentedBar(
                            options: [
                                NoirPillOption(value: UInt8(0), label: "Off"),
                                NoirPillOption(value: UInt8(1), label: "Static"),
                                NoirPillOption(value: UInt8(2), label: isSpacious ? "Breathing" : "Breath"),
                            ],
                            selection: Binding(
                                get: { store.config.dpiLed.enabled ? store.config.dpiLed.mode : 0 },
                                set: { newMode in
                                    var updated = store.config.dpiLed
                                    updated.mode = newMode
                                    updated.enabled = newMode > 0
                                    Task { await store.setDpiLed(updated, debounced: false) }
                                }
                            ),
                            compact: !isSpacious
                        )
                        .frame(width: isSpacious ? 186 : 156)
                    }
                }
            }
        }
    }

    private var sensorTabSection: some View {
        VStack(alignment: .leading, spacing: isSpacious ? 12 : 10) {
            sectionContainer {
                VStack(spacing: isSpacious ? 10 : 10) {
                    settingRow("Lift-Off Distance") {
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
                            ),
                            compact: !isSpacious
                        )
                        .frame(width: isSpacious ? 140 : 120)
                    }

                    if isSpacious {
                        NoirHairlineDivider()
                    }

                    settingRow("Click Debounce") {
                        HStack(spacing: 8) {
                            Text("\(store.config.debounceMs) ms")
                                .font(.system(size: isSpacious ? 12 : 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Stepper(
                                "",
                                value: Binding(
                                    get: { Int(store.config.debounceMs) },
                                    set: { ms in
                                        Task { await store.setDebounce(UInt8(ms), debounced: false) }
                                    }
                                ),
                                in: 0...12
                            )
                            .labelsHidden()
                            .controlSize(isSpacious ? .regular : .small)
                        }
                    }
                }
            }

            if !isSpacious {
                Divider()
            }

            sectionContainer {
                VStack(spacing: isSpacious ? 10 : 10) {
                    toggleRow("Motion Sync", isOn: Binding(
                        get: { store.config.motionSync },
                        set: { enabled in Task { await store.setMotionSync(enabled) } }
                    ))

                    if isSpacious { NoirHairlineDivider() }

                    toggleRow("Angle Snapping", isOn: Binding(
                        get: { store.config.angleSnapping },
                        set: { enabled in Task { await store.setAngleSnapping(enabled) } }
                    ))

                    if isSpacious { NoirHairlineDivider() }

                    toggleRow("Ripple Control", isOn: Binding(
                        get: { store.config.rippleControl },
                        set: { enabled in Task { await store.setRippleControl(enabled) } }
                    ))
                }
            }

            if !isSpacious {
                Divider()
            }

            sectionContainer {
                VStack(spacing: isSpacious ? 10 : 10) {
                    toggleRow("High-Power RF Boost", isOn: Binding(
                        get: { store.status.longRange },
                        set: { enabled in Task { await store.setLongRange(enabled) } }
                    ))
                    .disabled(store.status.isWired)
                    .opacity(store.status.isWired ? 0.45 : 1.0)

                    if isSpacious { NoirHairlineDivider() }

                    toggleRow("Off Light When Moving", isOn: Binding(
                        get: { store.config.moveOffLed },
                        set: { enabled in Task { await store.setMoveOffLed(enabled) } }
                    ))
                }
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                onOpenMainWindow()
            } label: {
                Label("Open App", systemImage: "macwindow")
                    .font(.system(size: isSpacious ? 12.5 : 12))
            }
            .buttonStyle(.bordered)
            .controlSize(isSpacious ? .regular : .small)

            Spacer()

            Menu {
                Picker("Layout", selection: $layoutMode) {
                    ForEach(MenuBarLayoutMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Toggle("Show DPI & Battery in Menu Bar", isOn: $showMenuBarStatus)

                Toggle("Launch at Login", isOn: Binding(
                    get: { LaunchAtLoginManager.shared.isEnabled },
                    set: { LaunchAtLoginManager.shared.setEnabled($0) }
                ))

                Picker("Appearance", selection: $appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                if store.connected {
                    Divider()
                    Button("Sync From Mouse") {
                        Task { await store.refreshAll() }
                    }
                    .disabled(store.isSyncing || store.exclusiveOperation != nil)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: isSpacious ? 14 : 13))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Menu Bar Options")

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.bordered)
            .controlSize(isSpacious ? .regular : .small)
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func sectionContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if isSpacious {
            NoirGroup(padding: 13) {
                content()
            }
        } else {
            content()
        }
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: isSpacious ? 12.5 : 12, weight: .semibold))
            Spacer()
            Text(detail)
                .font(.system(size: isSpacious ? 11.5 : 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func stagePill(index: Int) -> some View {
        let stage = store.config.dpiStages[index]
        let isActive = index == activeStageIndex

        return Button {
            Task { await store.setActiveDpiStage(index) }
        } label: {
            HStack(spacing: isSpacious ? 5 : 4) {
                Circle()
                    .fill(stage.color.swiftUIColor)
                    .frame(width: isSpacious ? 7 : 6, height: isSpacious ? 7 : 6)
                Text("\(stage.dpi)")
                    .font(.system(size: isSpacious ? 12 : 11.5, weight: isActive ? .semibold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, isSpacious ? 8 : 6)
            .padding(.horizontal, isSpacious ? 8 : 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isActive ? Color(nsColor: .controlBackgroundColor).opacity(0.9) : NoirTheme.controlFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isActive ? NoirTheme.accent.opacity(0.75) : NoirTheme.border, lineWidth: isActive ? 1 : 0.75)
            )
            .foregroundStyle(isActive ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .help("Stage \(index + 1): \(stage.dpi) DPI")
    }

    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: isSpacious ? 12.5 : 12))
            Spacer(minLength: 8)
            control()
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        settingRow(title) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(isSpacious ? .small : .mini)
        }
    }
}
