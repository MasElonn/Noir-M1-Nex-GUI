import Foundation
import Observation

@MainActor
@Observable
public final class DeviceStore {
    public private(set) var connected: Bool = false
    public private(set) var needsInputMonitoringPermission: Bool = false
    public var config: MouseConfig = .defaultConfig
    public private(set) var confirmedConfig: MouseConfig = .defaultConfig
    public var status: DeviceStatus = DeviceStatus()
    public private(set) var confirmedStatus: DeviceStatus = DeviceStatus()
    public private(set) var shortcuts: [ShortcutSlot] = (1...16).map { ShortcutSlot.emptySlot($0) }
    public private(set) var macros: [MacroSlot] = (1...16).map { MacroSlot.emptySlot($0) }
    public private(set) var inspectedMacro: MacroDetail?
    public private(set) var packetLog: [PacketLogEntry] = []
    public private(set) var isSyncing: Bool = false
    public private(set) var exclusiveOperation: ExclusiveOperation?
    public private(set) var statusMessage: String = "Disconnected"
    public var errorBanner: String?

    private let device: NoirDeviceActor
    private let profileStoreURL: URL
    private var hostProfiles: HostProfilesData
    private var fieldGenerations: [ConfigFieldKey: UInt64] = [:]
    private var debounceTasks: [ConfigFieldKey: Task<Void, Never>] = [:]
    private var tailTask: Task<Void, Never>?
    private var packetListenerTask: Task<Void, Never>?
    private var disconnectListenerTask: Task<Void, Never>?
    private var attachmentListenerTask: Task<Void, Never>?
    private var statusChangeListenerTask: Task<Void, Never>?

    public init(device: NoirDeviceActor = NoirDeviceActor(), profileStoreURL: URL? = nil) {
        self.device = device
        let resolvedURL = profileStoreURL ?? Self.defaultProfileStoreURL()
        self.profileStoreURL = resolvedURL
        let loaded = Self.loadHostProfiles(from: resolvedURL)
        self.hostProfiles = loaded

        let activeCfg = loaded.customizedProfiles[Int(loaded.activeProfile)] ?? MouseConfig.defaultConfig
        self.config = activeCfg
        self.confirmedConfig = activeCfg
        self.status.profile = loaded.activeProfile
        self.confirmedStatus.profile = loaded.activeProfile

        startListeners()
    }

    private static func defaultProfileStoreURL() -> URL {
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        if isRunningTests {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("noir-test-profiles-\(UUID().uuidString).json")
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("NoirControl", isDirectory: true)
            .appendingPathComponent("profiles.json")
    }

    private static func loadHostProfiles(from url: URL) -> HostProfilesData {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(HostProfilesData.self, from: data)
        else {
            return HostProfilesData()
        }
        return HostProfilesData(
            activeProfile: min(3, decoded.activeProfile),
            customizedProfiles: decoded.customizedProfiles
        )
    }

    private func saveHostProfiles() {
        let dir = profileStoreURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(hostProfiles) {
            try? data.write(to: profileStoreURL, options: .atomic)
        }
    }

    private func persistActiveProfileConfig() {
        hostProfiles.customizedProfiles[Int(status.profile)] = confirmedConfig
        saveHostProfiles()
    }

    private func startListeners() {
        packetListenerTask = Task { [weak self] in
            guard let self else { return }
            for await entry in self.device.packetStream {
                self.appendPacketLog(entry)
            }
        }
        disconnectListenerTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.device.disconnectEvents {
                self.handleDisconnect()
            }
        }
        statusChangeListenerTask = Task { [weak self] in
            guard let self else { return }
            for await event in self.device.statusChangeEvents {
                await self.handleDeviceStatusChanged(event)
            }
        }
    }

    private func ensureAttachmentMonitorStarted() {
        guard attachmentListenerTask == nil else { return }
        attachmentListenerTask = Task { [weak self] in
            guard let self else { return }
            await self.device.startAttachmentMonitor()
            for await _ in self.device.attachmentEvents {
                if !self.connected && !self.isSyncing {
                    try? await Task.sleep(for: .milliseconds(250))
                    if !self.connected && !self.isSyncing {
                        await self.connect()
                    }
                }
            }
        }
    }

    private func handleDeviceStatusChanged(_ event: DeviceStatusChangedEvent) async {
        guard connected, exclusiveOperation == nil else { return }
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                if event.configChanged {
                    await self.performRefreshInternal()
                    return
                }
                if event.dpiChanged {
                    let stage = try await self.device.readCurrentDpiStage()
                    let clamped = min(Int(self.config.maxDpiStages), Int(stage))
                    self.config.activeDpiStage = UInt8(clamped)
                    self.confirmedConfig.activeDpiStage = UInt8(clamped)
                    self.persistActiveProfileConfig()
                    let dpiVal = self.config.dpiStages[clamped].dpi
                    self.statusMessage = "Stage \(clamped + 1) (\(dpiVal) DPI)"
                }
                if event.reportRateChanged {
                    let rate = try await self.device.readPollingRate()
                    self.config.pollingRate = rate
                    self.confirmedConfig.pollingRate = rate
                    self.persistActiveProfileConfig()
                    self.statusMessage = "Polling rate \(rate) Hz"
                }
                if event.dpiLedChanged {
                    let led = try await self.device.readDpiLed()
                    self.config.dpiLed = led
                    self.confirmedConfig.dpiLed = led
                    self.persistActiveProfileConfig()
                }
                if event.ledBarChanged {
                    let bar = try await self.device.readLedBar()
                    self.config.ledBar = bar
                    self.confirmedConfig.ledBar = bar
                }
                if event.batteryChanged && !self.status.isWired {
                    self.status.battery = try await self.device.getBattery()
                    self.confirmedStatus.battery = self.status.battery
                }
            } catch {
                if let noirErr = error as? NoirError, noirErr == .disconnected {
                    self.handleDisconnect()
                }
            }
        }
    }

    private func appendPacketLog(_ entry: PacketLogEntry) {
        packetLog.append(entry)
        if packetLog.count > 200 {
            packetLog.removeFirst(packetLog.count - 200)
        }
    }

    private func handleDisconnect() {
        for task in debounceTasks.values {
            task.cancel()
        }
        debounceTasks.removeAll()
        tailTask?.cancel()
        tailTask = nil
        connected = false
        isSyncing = false
        exclusiveOperation = nil
        statusMessage = "Mouse disconnected"
        errorBanner = "Mouse disconnected. Reconnect USB cable or 2.4G receiver and click Connect."
    }

    private func nextGeneration(for key: ConfigFieldKey) -> UInt64 {
        let next = (fieldGenerations[key] ?? 0) &+ 1
        fieldGenerations[key] = next
        return next
    }

    private func generation(for key: ConfigFieldKey) -> UInt64 {
        fieldGenerations[key] ?? 0
    }

    private func enqueueOperation(_ work: @escaping @MainActor () async -> Void) async {
        let previous = tailTask
        let newTask = Task { @MainActor in
            _ = await previous?.result
            if Task.isCancelled { return }
            await work()
        }
        tailTask = newTask
        await newTask.value
    }

    private func performRefreshInternal(syncHostToMouse: Bool = false) async {
        guard connected else { return }
        let startGens = fieldGenerations
        isSyncing = true
        defer { isSyncing = false }

        do {
            var snap = try await device.refreshAll()
            confirmedStatus = snap.status
            shortcuts = snap.shortcuts
            macros = snap.macros

            // Active profile is host-managed (M1-Nex hardware has a single flash slot)
            status.profile = hostProfiles.activeProfile
            confirmedStatus.profile = hostProfiles.activeProfile

            if generation(for: .longRange) == (startGens[.longRange] ?? 0) {
                status.longRange = snap.status.longRange
            }
            if generation(for: .dongleRgb) == (startGens[.dongleRgb] ?? 0) {
                status.dongleRgb = snap.status.dongleRgb
            }
            status.battery = snap.status.battery
            status.version = snap.status.version
            status.cid = snap.status.cid
            status.mid = snap.status.mid
            status.pairStatus = snap.status.pairStatus
            status.isWired = snap.status.isWired

            let activeIdx = Int(hostProfiles.activeProfile)
            let effectiveConfig: MouseConfig
            if let savedHostConfig = hostProfiles.customizedProfiles[activeIdx] {
                if syncHostToMouse && !savedHostConfig.matchesCoreHardwareSettings(snap.config) {
                    try await device.applyConfig(savedHostConfig)
                    snap.config = savedHostConfig
                }
                effectiveConfig = savedHostConfig
            } else {
                // Untouched profiles hold default settings until the user changes a setting,
                // while reflecting the mouse's current active DPI stage if valid.
                var def = MouseConfig.defaultConfig
                if snap.config.activeDpiStage <= def.maxDpiStages {
                    def.activeDpiStage = snap.config.activeDpiStage
                }
                effectiveConfig = def
            }

            confirmedConfig = effectiveConfig
            applyRefreshedConfig(effectiveConfig, startGens: startGens)
            statusMessage = "Synchronized (\(snap.status.version))"
        } catch {
            handleError(error)
        }
    }

    private func applyRefreshedConfig(_ fresh: MouseConfig, startGens: [ConfigFieldKey: UInt64]) {
        if generation(for: .pollingRate) == (startGens[.pollingRate] ?? 0) { config.pollingRate = fresh.pollingRate }
        if generation(for: .maxDpiStages) == (startGens[.maxDpiStages] ?? 0) { config.maxDpiStages = fresh.maxDpiStages }
        if generation(for: .activeDpiStage) == (startGens[.activeDpiStage] ?? 0) { config.activeDpiStage = fresh.activeDpiStage }
        if generation(for: .lod) == (startGens[.lod] ?? 0) { config.lodMm = fresh.lodMm }
        if generation(for: .debounce) == (startGens[.debounce] ?? 0) { config.debounceMs = fresh.debounceMs }
        if generation(for: .motionSync) == (startGens[.motionSync] ?? 0) { config.motionSync = fresh.motionSync }
        if generation(for: .angleSnapping) == (startGens[.angleSnapping] ?? 0) { config.angleSnapping = fresh.angleSnapping }
        if generation(for: .rippleControl) == (startGens[.rippleControl] ?? 0) { config.rippleControl = fresh.rippleControl }
        if generation(for: .powerMode) == (startGens[.powerMode] ?? 0) { config.powerModeHP = fresh.powerModeHP }
        if generation(for: .dpiLed) == (startGens[.dpiLed] ?? 0) { config.dpiLed = fresh.dpiLed }
        if generation(for: .ledBar) == (startGens[.ledBar] ?? 0) { config.ledBar = fresh.ledBar }
        if generation(for: .idleLightsOff) == (startGens[.idleLightsOff] ?? 0) { config.idleLightsOffUnits = fresh.idleLightsOffUnits }
        if generation(for: .moveOffLed) == (startGens[.moveOffLed] ?? 0) { config.moveOffLed = fresh.moveOffLed }
        if generation(for: .sensorSleep) == (startGens[.sensorSleep] ?? 0) { config.sensorSleepUnits = fresh.sensorSleepUnits }

        for i in 0..<8 {
            if generation(for: .dpiStageValue(i)) == (startGens[.dpiStageValue(i)] ?? 0) {
                config.dpiStages[i].dpi = fresh.dpiStages[i].dpi
            }
            if generation(for: .dpiStageColor(i)) == (startGens[.dpiStageColor(i)] ?? 0) {
                config.dpiStages[i].color = fresh.dpiStages[i].color
            }
            config.dpiStages[i].enabled = UInt8(i) <= config.maxDpiStages
        }
        for k in 0..<16 {
            if generation(for: .keyBinding(k)) == (startGens[.keyBinding(k)] ?? 0) {
                config.keys[k] = fresh.keys[k]
            }
        }
    }

    private func handleError(_ error: Error) {
        if let noirErr = error as? NoirError, noirErr == .disconnected {
            handleDisconnect()
            return
        }
        errorBanner = error.localizedDescription
        statusMessage = "Operation failed"
    }

    private func revertField(_ key: ConfigFieldKey) {
        switch key {
        case .pollingRate: config.pollingRate = confirmedConfig.pollingRate
        case .maxDpiStages:
            config.maxDpiStages = confirmedConfig.maxDpiStages
            for i in 0..<8 { config.dpiStages[i].enabled = UInt8(i) <= config.maxDpiStages }
        case .activeDpiStage: config.activeDpiStage = confirmedConfig.activeDpiStage
        case .dpiStageValue(let i): config.dpiStages[i].dpi = confirmedConfig.dpiStages[i].dpi
        case .dpiStageColor(let i): config.dpiStages[i].color = confirmedConfig.dpiStages[i].color
        case .lod: config.lodMm = confirmedConfig.lodMm
        case .debounce: config.debounceMs = confirmedConfig.debounceMs
        case .motionSync: config.motionSync = confirmedConfig.motionSync
        case .angleSnapping: config.angleSnapping = confirmedConfig.angleSnapping
        case .rippleControl: config.rippleControl = confirmedConfig.rippleControl
        case .powerMode: config.powerModeHP = confirmedConfig.powerModeHP
        case .dpiLed: config.dpiLed = confirmedConfig.dpiLed
        case .ledBar: config.ledBar = confirmedConfig.ledBar
        case .idleLightsOff: config.idleLightsOffUnits = confirmedConfig.idleLightsOffUnits
        case .moveOffLed: config.moveOffLed = confirmedConfig.moveOffLed
        case .sensorSleep: config.sensorSleepUnits = confirmedConfig.sensorSleepUnits
        case .keyBinding(let k): config.keys[k] = confirmedConfig.keys[k]
        case .profile: status.profile = confirmedStatus.profile
        case .longRange: status.longRange = confirmedStatus.longRange
        case .dongleRgb: status.dongleRgb = confirmedStatus.dongleRgb
        }
    }

    private func commitConfirmedField(_ key: ConfigFieldKey) {
        switch key {
        case .pollingRate: confirmedConfig.pollingRate = config.pollingRate
        case .maxDpiStages:
            confirmedConfig.maxDpiStages = config.maxDpiStages
            for i in 0..<8 { confirmedConfig.dpiStages[i].enabled = UInt8(i) <= confirmedConfig.maxDpiStages }
        case .activeDpiStage: confirmedConfig.activeDpiStage = config.activeDpiStage
        case .dpiStageValue(let i): confirmedConfig.dpiStages[i].dpi = config.dpiStages[i].dpi
        case .dpiStageColor(let i): confirmedConfig.dpiStages[i].color = config.dpiStages[i].color
        case .lod: confirmedConfig.lodMm = config.lodMm
        case .debounce: confirmedConfig.debounceMs = config.debounceMs
        case .motionSync: confirmedConfig.motionSync = config.motionSync
        case .angleSnapping: confirmedConfig.angleSnapping = config.angleSnapping
        case .rippleControl: confirmedConfig.rippleControl = config.rippleControl
        case .powerMode: confirmedConfig.powerModeHP = config.powerModeHP
        case .dpiLed: confirmedConfig.dpiLed = config.dpiLed
        case .ledBar: confirmedConfig.ledBar = config.ledBar
        case .idleLightsOff: confirmedConfig.idleLightsOffUnits = config.idleLightsOffUnits
        case .moveOffLed: confirmedConfig.moveOffLed = config.moveOffLed
        case .sensorSleep: confirmedConfig.sensorSleepUnits = config.sensorSleepUnits
        case .keyBinding(let k): confirmedConfig.keys[k] = config.keys[k]
        case .profile: confirmedStatus.profile = status.profile
        case .longRange: confirmedStatus.longRange = status.longRange
        case .dongleRgb: confirmedStatus.dongleRgb = status.dongleRgb
        }

        switch key {
        case .profile, .longRange, .dongleRgb, .ledBar:
            break
        default:
            persistActiveProfileConfig()
        }
    }

    private func runFieldMutation(
        key: ConfigFieldKey,
        gen: UInt64,
        successNote: String,
        action: @escaping @Sendable () async throws -> Void
    ) async {
        await enqueueOperation { [weak self] in
            guard let self else { return }
            if self.exclusiveOperation != nil {
                if self.generation(for: key) == gen {
                    self.revertField(key)
                }
                self.errorBanner = "Another maintenance operation is currently running."
                return
            }
            guard self.connected else {
                if self.generation(for: key) == gen {
                    self.revertField(key)
                }
                return
            }
            do {
                try await action()
                self.commitConfirmedField(key)
                self.errorBanner = nil
                self.statusMessage = successNote
            } catch {
                if self.generation(for: key) == gen {
                    self.revertField(key)
                }
                self.handleError(error)
            }
        }
    }

    private func runDebouncedFieldMutation(
        key: ConfigFieldKey,
        gen: UInt64,
        delay: Duration = .milliseconds(160),
        successNote: String,
        action: @escaping @Sendable () async throws -> Void
    ) async {
        debounceTasks[key]?.cancel()
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            await self?.runFieldMutation(key: key, gen: gen, successNote: successNote, action: action)
        }
        debounceTasks[key] = task
        await task.value
    }

    // MARK: - Public Connection & Refresh API

    public func connect() async {
        await enqueueOperation { [weak self] in
            guard let self else { return }
            self.isSyncing = true
            self.errorBanner = nil
            do {
                try await self.device.open()
                self.connected = true
                self.needsInputMonitoringPermission = false
                self.statusMessage = "Connected to Noir M1-Nex"
                self.ensureAttachmentMonitorStarted()
            } catch {
                self.connected = false
                self.isSyncing = false
                self.ensureAttachmentMonitorStarted()
                if let noirErr = error as? NoirError, noirErr == .permissionDenied {
                    self.needsInputMonitoringPermission = true
                    self.errorBanner = noirErr.localizedDescription
                    self.statusMessage = "Input Monitoring permission required"
                } else {
                    self.needsInputMonitoringPermission = false
                    self.handleError(error)
                }
                return
            }
            self.isSyncing = false
            await self.performRefreshInternal(syncHostToMouse: true)
        }
    }

    public func disconnect() async {
        await enqueueOperation { [weak self] in
            guard let self else { return }
            await self.device.close()
            self.handleDisconnect()
            self.errorBanner = nil
        }
    }

    public func refreshAll() async {
        for task in debounceTasks.values {
            task.cancel()
        }
        debounceTasks.removeAll()
        await enqueueOperation { [weak self] in
            await self?.performRefreshInternal()
        }
    }

    public func syncCurrentDpiOnActivate() async {
        guard connected, !isSyncing, exclusiveOperation == nil else { return }
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            guard let stage = try? await self.device.readCurrentDpiStage() else { return }
            let clamped = min(Int(self.config.maxDpiStages), Int(stage))
            if self.config.activeDpiStage != UInt8(clamped) {
                self.config.activeDpiStage = UInt8(clamped)
                self.confirmedConfig.activeDpiStage = UInt8(clamped)
                self.persistActiveProfileConfig()
                let dpiVal = self.config.dpiStages[clamped].dpi
                self.statusMessage = "Stage \(clamped + 1) (\(dpiVal) DPI)"
            }
        }
    }

    public func clearPacketLog() {
        packetLog.removeAll()
    }

    // MARK: - Overview & Wireless

    public func setProfile(_ profile: UInt8) async {
        let previousProfile = hostProfiles.activeProfile
        if !debounceTasks.isEmpty {
            for task in debounceTasks.values {
                task.cancel()
            }
            debounceTasks.removeAll()
            hostProfiles.customizedProfiles[Int(previousProfile)] = config
            saveHostProfiles()
        }

        let clamped = min(3, profile)
        let gen = nextGeneration(for: .profile)
        let targetConfig = hostProfiles.customizedProfiles[Int(clamped)] ?? MouseConfig.defaultConfig

        status.profile = clamped
        confirmedStatus.profile = clamped
        hostProfiles.activeProfile = clamped
        saveHostProfiles()
        config = targetConfig

        await enqueueOperation { [weak self] in
            guard let self else { return }
            if !self.connected {
                if self.generation(for: .profile) == gen {
                    self.confirmedConfig = targetConfig
                }
                return
            }
            guard self.exclusiveOperation == nil else {
                self.errorBanner = "Another maintenance operation is currently running."
                return
            }
            do {
                try await self.device.applyConfig(targetConfig)
                if self.generation(for: .profile) == gen {
                    self.confirmedConfig = targetConfig
                    self.errorBanner = nil
                    self.statusMessage = "Profile \(clamped + 1) active"
                }
            } catch {
                self.handleError(error)
            }
        }
    }

    public func setLongRange(_ enabled: Bool) async {
        let gen = nextGeneration(for: .longRange)
        status.longRange = enabled
        await runFieldMutation(key: .longRange, gen: gen, successNote: "RF Boost \(enabled ? "enabled" : "disabled")") { [device] in
            try await device.setLongRange(enabled)
        }
    }

    public func setDongleRgb(_ mode: UInt8) async {
        let gen = nextGeneration(for: .dongleRgb)
        status.dongleRgb.mode = mode
        status.dongleRgb.modeName = DongleRgbInfo.name(forMode: mode)
        await runFieldMutation(key: .dongleRgb, gen: gen, successNote: "Receiver LED updated") { [device] in
            try await device.setDongleRgb(mode)
        }
    }

    // MARK: - Sensor & DPI

    public func setPollingRate(_ rate: UInt16) async {
        let gen = nextGeneration(for: .pollingRate)
        config.pollingRate = rate
        let reg = NoirProtocol.pollingRateToReg(rate)
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        await runFieldMutation(key: .pollingRate, gen: gen, successNote: "Polling rate \(rate) Hz") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.reportRate.rawValue, data: [reg, chk])
        }
    }

    public func setMaxDpiStages(_ count: Int) async {
        let clampedCount = max(1, min(8, count))
        let maxIndex = UInt8(clampedCount - 1)
        let gen = nextGeneration(for: .maxDpiStages)
        config.maxDpiStages = maxIndex
        for i in 0..<8 {
            config.dpiStages[i].enabled = UInt8(i) <= maxIndex
        }
        let chkMax = UInt8((0x55 - Int(maxIndex)) & 0xFF)
        await runFieldMutation(key: .maxDpiStages, gen: gen, successNote: "Active DPI stages: \(clampedCount)") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.maxDpi.rawValue, data: [maxIndex, chkMax])
        }
        if config.activeDpiStage > maxIndex {
            await setActiveDpiStage(Int(maxIndex))
        }
    }

    public func setActiveDpiStage(_ stage: Int) async {
        let clamped = UInt8(max(0, min(Int(config.maxDpiStages), stage)))
        let gen = nextGeneration(for: .activeDpiStage)
        config.activeDpiStage = clamped
        let chk = UInt8((0x55 - Int(clamped)) & 0xFF)
        await runFieldMutation(key: .activeDpiStage, gen: gen, successNote: "Active DPI stage: \(clamped + 1)") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.currentDpi.rawValue, data: [clamped, chk])
        }
    }

    public func setDpiStageValue(stage: Int, dpi: UInt32, debounced: Bool = false) async {
        guard (0..<8).contains(stage) else { return }
        let key = ConfigFieldKey.dpiStageValue(stage)
        let gen = nextGeneration(for: key)
        config.dpiStages[stage].dpi = dpi
        let reg = NoirProtocol.dpiToReg(dpi)
        let chk = UInt8((0x55 - Int(reg) * 2) & 0xFF)
        let addr = NoirProtocol.FlashOffset.dpiPresets.rawValue + UInt16(stage * 4)
        let action: @Sendable () async throws -> Void = { [device] in
            try await device.writeFlash(address: addr, data: [reg, reg, 0x00, chk])
        }
        if debounced {
            await runDebouncedFieldMutation(key: key, gen: gen, successNote: "Stage \(stage + 1) set to \(dpi) DPI", action: action)
        } else {
            await runFieldMutation(key: key, gen: gen, successNote: "Stage \(stage + 1) set to \(dpi) DPI", action: action)
        }
    }

    public func setDpiStageColor(stage: Int, color: RGBColor, debounced: Bool = false) async {
        guard (0..<8).contains(stage) else { return }
        let key = ConfigFieldKey.dpiStageColor(stage)
        let gen = nextGeneration(for: key)
        config.dpiStages[stage].color = color
        let chk = UInt8((0x55 - (Int(color.r) + Int(color.g) + Int(color.b))) & 0xFF)
        let addr = NoirProtocol.FlashOffset.dpiColors.rawValue + UInt16(stage * 4)
        let action: @Sendable () async throws -> Void = { [device] in
            try await device.writeFlash(address: addr, data: [color.r, color.g, color.b, chk])
        }
        if debounced {
            await runDebouncedFieldMutation(key: key, gen: gen, successNote: "Stage \(stage + 1) color updated", action: action)
        } else {
            await runFieldMutation(key: key, gen: gen, successNote: "Stage \(stage + 1) color updated", action: action)
        }
    }

    public func setLod(_ mm: UInt8) async {
        let clamped: UInt8 = mm == 2 ? 2 : 1
        let reg: UInt8 = clamped == 1 ? 0x00 : 0x01
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .lod)
        config.lodMm = clamped
        await runFieldMutation(key: .lod, gen: gen, successNote: "LOD set to \(clamped) mm") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.silenceHeight.rawValue, data: [reg, chk])
        }
    }

    public func setDebounce(_ ms: UInt8, debounced: Bool = false) async {
        let clamped = min(12, ms)
        let chk = UInt8((0x55 - Int(clamped)) & 0xFF)
        let gen = nextGeneration(for: .debounce)
        config.debounceMs = clamped
        let action: @Sendable () async throws -> Void = { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.keyDebounce.rawValue, data: [clamped, chk])
        }
        if debounced {
            await runDebouncedFieldMutation(key: .debounce, gen: gen, successNote: "Debounce \(clamped) ms", action: action)
        } else {
            await runFieldMutation(key: .debounce, gen: gen, successNote: "Debounce \(clamped) ms", action: action)
        }
    }

    public func setMotionSync(_ enabled: Bool) async {
        let reg: UInt8 = enabled ? 0x01 : 0x00
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .motionSync)
        config.motionSync = enabled
        await runFieldMutation(key: .motionSync, gen: gen, successNote: "Motion Sync \(enabled ? "ON" : "OFF")") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.motionSync.rawValue, data: [reg, chk])
        }
    }

    public func setAngleSnapping(_ enabled: Bool) async {
        let reg: UInt8 = enabled ? 0x01 : 0x00
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .angleSnapping)
        config.angleSnapping = enabled
        await runFieldMutation(key: .angleSnapping, gen: gen, successNote: "Angle Snapping \(enabled ? "ON" : "OFF")") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.angleSnapping.rawValue, data: [reg, chk])
        }
    }

    public func setRippleControl(_ enabled: Bool) async {
        let reg: UInt8 = enabled ? 0x01 : 0x00
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .rippleControl)
        config.rippleControl = enabled
        await runFieldMutation(key: .rippleControl, gen: gen, successNote: "Ripple Control \(enabled ? "ON" : "OFF")") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.rippleControl.rawValue, data: [reg, chk])
        }
    }

    public func setPowerMode(highPerformance: Bool) async {
        let reg: UInt8 = highPerformance ? 0x01 : 0x00
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .powerMode)
        config.powerModeHP = highPerformance
        await runFieldMutation(key: .powerMode, gen: gen, successNote: "Sensor mode \(highPerformance ? "HP" : "LP")") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.sensorPowerMode.rawValue, data: [reg, chk])
        }
    }

    // MARK: - Lighting & Sleep

    public func setDpiLed(_ newConfig: DpiLedConfig, debounced: Bool = false) async {
        var normalized = newConfig
        normalized.enabled = normalized.mode > 0
        let gen = nextGeneration(for: .dpiLed)
        config.dpiLed = normalized
        let payload = normalized.encodedPayload()
        let action: @Sendable () async throws -> Void = { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.dpiLed.rawValue, data: payload)
        }
        if debounced {
            await runDebouncedFieldMutation(key: .dpiLed, gen: gen, successNote: "DPI logo lighting updated", action: action)
        } else {
            await runFieldMutation(key: .dpiLed, gen: gen, successNote: "DPI logo lighting updated", action: action)
        }
    }

    public func setLedBar(_ newConfig: LedBarConfig, debounced: Bool = false) async {
        var normalized = newConfig
        normalized.enabled = normalized.mode > 0
        let gen = nextGeneration(for: .ledBar)
        config.ledBar = normalized
        let payload = normalized.encodedPayload()
        let action: @Sendable () async throws -> Void = { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.ledBar.rawValue, data: payload)
        }
        if debounced {
            await runDebouncedFieldMutation(key: .ledBar, gen: gen, successNote: "Chassis LED strip updated", action: action)
        } else {
            await runFieldMutation(key: .ledBar, gen: gen, successNote: "Chassis LED strip updated", action: action)
        }
    }

    public func setIdleLightsOff(units: UInt8) async {
        let clamped = max(1, units)
        let chk = UInt8((0x55 - Int(clamped)) & 0xFF)
        let gen = nextGeneration(for: .idleLightsOff)
        config.idleLightsOffUnits = clamped
        await runFieldMutation(key: .idleLightsOff, gen: gen, successNote: "Idle lights timer updated") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.allLedOffTime.rawValue, data: [clamped, chk])
        }
    }

    public func setMoveOffLed(_ enabled: Bool) async {
        let reg: UInt8 = enabled ? 0x01 : 0x00
        let chk = UInt8((0x55 - Int(reg)) & 0xFF)
        let gen = nextGeneration(for: .moveOffLed)
        config.moveOffLed = enabled
        await runFieldMutation(key: .moveOffLed, gen: gen, successNote: "Move-Off-LED \(enabled ? "ON" : "OFF")") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.moveOffLed.rawValue, data: [reg, chk])
        }
    }

    public func setSensorSleep(units: UInt8) async {
        let clamped = max(1, units)
        let chk = UInt8((0x55 - Int(clamped)) & 0xFF)
        let gen = nextGeneration(for: .sensorSleep)
        config.sensorSleepUnits = clamped
        await runFieldMutation(key: .sensorSleep, gen: gen, successNote: "Sensor sleep timer updated") { [device] in
            try await device.writeFlash(address: NoirProtocol.FlashOffset.sensorSleepTime.rawValue, data: [clamped, chk])
        }
    }

    // MARK: - Key Bindings

    public func setKeyBinding(keyIndex: Int, action: KeyAction) async {
        guard (0..<16).contains(keyIndex) else { return }

        // Guard: keep at least one Left Click button bound
        let willHaveLeftClick = config.keys.enumerated().contains { idx, binding in
            let effective = idx == keyIndex ? action : binding.action
            return effective == .mouse(.left)
        }
        guard willHaveLeftClick else {
            errorBanner = "At least one button must remain assigned to Left Click."
            return
        }

        let fieldKey = ConfigFieldKey.keyBinding(keyIndex)
        let gen = nextGeneration(for: fieldKey)
        config.keys[keyIndex].action = action
        let payload = config.keys[keyIndex].encodedChunk()
        let addr = NoirProtocol.FlashOffset.keyMap.rawValue + UInt16(keyIndex * 4)

        await runFieldMutation(key: fieldKey, gen: gen, successNote: "Button \(keyIndex + 1) mapped") { [device] in
            try await device.writeFlash(address: addr, data: payload)
        }
    }

    public func resetKeyBinding(keyIndex: Int) async {
        guard (0..<16).contains(keyIndex) else { return }
        let def = KeyBinding.defaultAction(forButton: UInt8(keyIndex + 1))
        await setKeyBinding(keyIndex: keyIndex, action: def)
    }

    // MARK: - Shortcuts & Macros

    public func setShortcut(slot: Int, combo: String) async {
        guard (1...16).contains(slot) else { return }
        let payload: [UInt8]
        do {
            payload = try ShortcutCodec.encode(combo: combo)
        } catch {
            errorBanner = error.localizedDescription
            return
        }

        let addr = NoirProtocol.FlashOffset.shortcuts.rawValue + UInt16((slot - 1) * 32)
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                try await self.device.writeFlash(address: addr, data: payload)
                self.errorBanner = nil
                await self.performRefreshInternal()
                self.statusMessage = "Shortcut slot \(slot) programmed"
            } catch {
                self.handleError(error)
                if self.connected { await self.performRefreshInternal() }
            }
        }
    }

    public func clearShortcut(slot: Int) async {
        guard (1...16).contains(slot) else { return }
        let addr = NoirProtocol.FlashOffset.shortcuts.rawValue + UInt16((slot - 1) * 32)
        let erased = [UInt8](repeating: 0xFF, count: 32)
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                try await self.device.writeFlash(address: addr, data: erased)
                self.errorBanner = nil
                await self.performRefreshInternal()
                self.statusMessage = "Shortcut slot \(slot) cleared"
            } catch {
                self.handleError(error)
                if self.connected { await self.performRefreshInternal() }
            }
        }
    }

    public func inspectMacro(slot: Int) async {
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                self.inspectedMacro = try await self.device.inspectMacro(slot: slot)
                self.errorBanner = nil
                self.statusMessage = "Inspected macro slot \(slot)"
            } catch {
                self.handleError(error)
            }
        }
    }

    public func clearMacro(slot: Int) async {
        guard (1...16).contains(slot) else { return }
        let addr = NoirProtocol.FlashOffset.macros.rawValue + UInt16((slot - 1) * 384)
        let erased = [UInt8](repeating: 0xFF, count: 384)
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                try await self.device.writeFlash(address: addr, data: erased)
                if self.inspectedMacro?.slot == slot {
                    self.inspectedMacro = nil
                }
                self.errorBanner = nil
                await self.performRefreshInternal()
                self.statusMessage = "Macro slot \(slot) cleared"
            } catch {
                self.handleError(error)
                if self.connected { await self.performRefreshInternal() }
            }
        }
    }

    public func exportMacro(slot: Int, to url: URL) async {
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                let doc = try await self.device.exportMacro(slot: slot)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(doc)
                try data.write(to: url, options: .atomic)
                self.errorBanner = nil
                self.statusMessage = "Exported macro slot \(slot)"
            } catch {
                self.handleError(error)
            }
        }
    }

    public func importMacro(slot: Int, from url: URL) async {
        guard (1...16).contains(slot) else { return }
        let encoded: [UInt8]
        do {
            let raw = try Data(contentsOf: url)
            let doc = try JSONDecoder().decode(MacroExportDocument.self, from: raw)
            encoded = try MacroCodec.encode(document: doc)
        } catch {
            errorBanner = "Invalid macro JSON: \(error.localizedDescription)"
            return
        }

        let addr = NoirProtocol.FlashOffset.macros.rawValue + UInt16((slot - 1) * 384)
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                try await self.device.writeFlash(address: addr, data: encoded)
                self.errorBanner = nil
                await self.performRefreshInternal()
                self.statusMessage = "Imported macro into slot \(slot)"
            } catch {
                self.handleError(error)
                if self.connected { await self.performRefreshInternal() }
            }
        }
    }

    // MARK: - Pairing, Backup, Restore, Reset

    public func enterDonglePairing() async {
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                try await self.device.enterPairing(cid: self.status.cid, mid: self.status.mid)
                self.errorBanner = nil
                self.statusMessage = "2.4G pairing started. Bring mouse near receiver."
            } catch {
                self.handleError(error)
            }
        }
    }

    public func queryPairStatus() async {
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            do {
                let st = try await self.device.getPairingStatus()
                self.status.pairStatus = st
                self.confirmedStatus.pairStatus = st
                self.errorBanner = nil
                self.statusMessage = "Pairing status updated"
            } catch {
                self.handleError(error)
            }
        }
    }

    public func backupFlash(to url: URL) async {
        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            self.exclusiveOperation = .backup
            defer { self.exclusiveOperation = nil }
            do {
                let data = try await self.device.backupFlash()
                try data.write(to: url, options: .atomic)
                self.errorBanner = nil
                self.statusMessage = "Backup saved (\(data.count) bytes)"
            } catch {
                self.handleError(error)
            }
        }
    }

    public func restoreFlash(from url: URL) async {
        for task in debounceTasks.values {
            task.cancel()
        }
        debounceTasks.removeAll()

        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            self.exclusiveOperation = .restore
            defer { self.exclusiveOperation = nil }
            do {
                try await self.device.restoreFlash(from: url)
                self.errorBanner = nil
                if self.connected {
                    let snap = try await self.device.refreshAll()
                    self.hostProfiles.customizedProfiles[Int(self.status.profile)] = snap.config
                    self.saveHostProfiles()
                    await self.performRefreshInternal()
                }
                self.statusMessage = "Flash backup restored"
            } catch {
                self.handleError(error)
                if self.connected {
                    await self.performRefreshInternal()
                }
            }
        }
    }

    public func factoryReset() async {
        for task in debounceTasks.values {
            task.cancel()
        }
        debounceTasks.removeAll()

        await enqueueOperation { [weak self] in
            guard let self, self.connected, self.exclusiveOperation == nil else { return }
            self.exclusiveOperation = .factoryReset
            defer { self.exclusiveOperation = nil }
            do {
                try await self.device.factoryReset()
                self.hostProfiles.customizedProfiles.removeValue(forKey: Int(self.status.profile))
                self.saveHostProfiles()
                self.errorBanner = nil
                if self.connected {
                    await self.performRefreshInternal()
                }
                self.statusMessage = "Factory defaults restored"
            } catch {
                self.handleError(error)
                if self.connected {
                    await self.performRefreshInternal()
                }
            }
        }
    }
}
