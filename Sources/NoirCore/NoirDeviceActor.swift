import Foundation

public actor NoirDeviceActor {
    private let transport: HIDTransport
    private let packetContinuation: AsyncStream<PacketLogEntry>.Continuation

    public nonisolated let packetStream: AsyncStream<PacketLogEntry>
    public nonisolated var disconnectEvents: AsyncStream<Void> { transport.disconnectEvents }
    public nonisolated var attachmentEvents: AsyncStream<Void> { transport.attachmentEvents }
    public nonisolated var statusChangeEvents: AsyncStream<DeviceStatusChangedEvent> { transport.statusChangeEvents }

    // Non-reentrant FIFO serialization gate to prevent Swift actor reentrancy across awaits
    private var isExecuting = false
    private var waitQueue: [CheckedContinuation<Void, Never>] = []

    public init(transport: HIDTransport = IOKitHIDTransport()) {
        self.transport = transport

        var pktCont: AsyncStream<PacketLogEntry>.Continuation!
        self.packetStream = AsyncStream(bufferingPolicy: .bufferingNewest(200)) { pktCont = $0 }
        self.packetContinuation = pktCont
    }

    deinit {
        packetContinuation.finish()
    }

    private func performExclusive<T: Sendable>(_ operation: () async throws -> T) async throws -> T {
        if isExecuting {
            await withCheckedContinuation { cont in
                waitQueue.append(cont)
            }
        }
        isExecuting = true
        defer {
            if !waitQueue.isEmpty {
                let next = waitQueue.removeFirst()
                next.resume()
            } else {
                isExecuting = false
            }
        }
        return try await operation()
    }

    public func isConnected() async -> Bool {
        await transport.isConnected
    }

    public func isWired() async -> Bool {
        await transport.isWired
    }

    public func startAttachmentMonitor() async {
        await transport.startAttachmentMonitor()
    }

    public func open() async throws {
        try await performExclusive {
            try await transport.open()
        }
    }

    public func close() async {
        await transport.close()
    }

    private func logPacket(direction: PacketLogEntry.Direction, packet: [UInt8], note: String = "") {
        let cmd = packet.count > 1 ? packet[1] : 0
        packetContinuation.yield(PacketLogEntry(direction: direction, command: cmd, bytes: packet, note: note))
    }

    private func sendCommand(
        _ cmd: NoirProtocol.UsbCommand,
        status: UInt8 = 0x00,
        address: UInt16 = 0,
        data: [UInt8] = [],
        timeout: Duration = .milliseconds(450),
        note: String = ""
    ) async throws -> [UInt8] {
        let pkt = NoirProtocol.buildPacket(cmd: cmd, status: status, address: address, data: data)
        logPacket(direction: .tx, packet: pkt, note: note)
        let resp = try await transport.sendAndReceive(pkt, matchingCommand: cmd.rawValue, timeout: timeout)
        logPacket(direction: .rx, packet: resp, note: note)
        guard resp.count >= NoirProtocol.packetLength, resp[0] == NoirProtocol.reportID, resp[1] == cmd.rawValue else {
            throw NoirError.unexpectedAck(resp)
        }
        return resp
    }

    private func sendAckCommand(
        _ cmd: NoirProtocol.UsbCommand,
        address: UInt16 = 0,
        data: [UInt8] = [],
        timeout: Duration = .milliseconds(500),
        note: String = ""
    ) async throws {
        let resp = try await sendCommand(cmd, address: address, data: data, timeout: timeout, note: note)
        guard resp[2] == 0x00 || resp[2] == 0x01 else {
            throw NoirError.unexpectedAck(resp)
        }
    }

    @discardableResult
    private func unlockDriverInternal() async -> Bool {
        do {
            let resp = try await sendCommand(.pcDriverStatus, data: [0x01], timeout: .milliseconds(300), note: "Unlock")
            try? await Task.sleep(for: .milliseconds(15))
            return resp[1] == NoirProtocol.UsbCommand.pcDriverStatus.rawValue
        } catch {
            return false
        }
    }

    public func unlockDriver() async -> Bool {
        (try? await performExclusive {
            await unlockDriverInternal()
        }) ?? false
    }

    public func getBattery() async throws -> BatteryInfo {
        try await performExclusive {
            await unlockDriverInternal()
            let resp = try await sendCommand(.batteryLevel, timeout: .milliseconds(400), note: "Battery")
            let voltage = (UInt16(resp[8]) << 8) | UInt16(resp[9])
            return BatteryInfo(level: resp[6], isCharging: resp[7] != 0, voltageMv: voltage)
        }
    }

    public func getVersion() async throws -> String {
        try await performExclusive {
            try await getVersionInternal()
        }
    }

    private func getVersionInternal() async throws -> String {
        await unlockDriverInternal()
        let resp = try await sendCommand(.readVersion, timeout: .milliseconds(400), note: "Version")
        let v = (UInt16(resp[6]) << 8) | UInt16(resp[7])
        return String(format: "v%x.%02x", v >> 8, v & 0xFF)
    }

    private func getCidMidInternal() async throws -> (UInt8, UInt8) {
        await unlockDriverInternal()
        let resp = try await sendCommand(.readCidMid, timeout: .milliseconds(400), note: "CID/MID")
        return (resp[6], resp[7])
    }

    private func getProfileInternal() async throws -> UInt8 {
        await unlockDriverInternal()
        let resp = try await sendCommand(.getCurrentConfig, timeout: .milliseconds(400), note: "Get Profile")
        return min(3, resp[6])
    }

    public func setProfile(_ profileIndex: UInt8) async throws {
        let clamped = min(3, profileIndex)
        try await performExclusive {
            await unlockDriverInternal()
            try await sendAckCommand(.setCurrentConfig, data: [clamped], timeout: .milliseconds(500), note: "Set Profile \(clamped + 1)")
        }
    }

    public func setLongRange(_ enable: Bool) async throws {
        try await performExclusive {
            await unlockDriverInternal()
            var data = [UInt8](repeating: 0, count: 10)
            data[0] = enable ? 0x01 : 0x00
            try await sendAckCommand(.setLongRange, data: data, timeout: .milliseconds(500), note: "Long Range")
        }
    }

    public func setDongleRgb(_ mode: UInt8) async throws {
        try await performExclusive {
            await unlockDriverInternal()
            var data = [UInt8](repeating: 0, count: 10)
            data[0] = mode
            try await sendAckCommand(.set4kDongleRgb, data: data, timeout: .milliseconds(500), note: "Dongle LED")
        }
    }

    public func getPairingStatus() async throws -> UInt8 {
        try await performExclusive {
            await unlockDriverInternal()
            let resp = try await sendCommand(.getPairState, timeout: .milliseconds(400), note: "Pair Status")
            return resp[6]
        }
    }

    public func enterPairing(cid: UInt8, mid: UInt8) async throws {
        try await performExclusive {
            await unlockDriverInternal()
            try await sendAckCommand(.dongleEnterPair, data: [cid, mid], timeout: .milliseconds(600), note: "Dongle Pair")
        }
    }

    public func factoryReset() async throws {
        try await performExclusive {
            await unlockDriverInternal()
            try await sendAckCommand(.clearSetting, timeout: .milliseconds(800), note: "Factory Reset")
        }
    }

    private func readFlashChunkInternal(address: UInt16, length: Int) async throws -> [UInt8] {
        let chunkLen = max(1, min(10, length))
        var pkt = [UInt8](repeating: 0, count: NoirProtocol.packetLength)
        pkt[0] = NoirProtocol.reportID
        pkt[1] = NoirProtocol.UsbCommand.readFlash.rawValue
        pkt[2] = 0x00
        pkt[3] = UInt8((address >> 8) & 0xFF)
        pkt[4] = UInt8(address & 0xFF)
        pkt[5] = UInt8(chunkLen)
        pkt[16] = NoirProtocol.calcChecksum(Array(pkt[0..<16]))

        logPacket(direction: .tx, packet: pkt, note: String(format: "Read 0x%04X (%dB)", address, chunkLen))
        let resp = try await transport.sendAndReceive(pkt, matchingCommand: NoirProtocol.UsbCommand.readFlash.rawValue, timeout: .milliseconds(400))
        logPacket(direction: .rx, packet: resp, note: String(format: "Read 0x%04X", address))

        guard resp.count >= 6 + chunkLen, resp[0] == NoirProtocol.reportID, resp[1] == NoirProtocol.UsbCommand.readFlash.rawValue else {
            throw NoirError.unexpectedAck(resp)
        }
        return Array(resp[6..<(6 + chunkLen)])
    }

    private func readFlashInternal(address: UInt16, count: Int) async throws -> [UInt8] {
        guard count > 0 else {
            throw NoirError.invalidPayloadLength
        }
        guard Int(address) + count <= NoirProtocol.maxFlashSize else {
            throw NoirError.invalidFlashAddress
        }
        await unlockDriverInternal()

        var out: [UInt8] = []
        out.reserveCapacity(count)
        var curr = Int(address)
        let end = curr + count

        while curr < end {
            let chunkLen = min(10, end - curr)
            let chunk: [UInt8]
            do {
                chunk = try await readFlashChunkInternal(address: UInt16(curr), length: chunkLen)
            } catch NoirError.timeout {
                chunk = try await readFlashChunkInternal(address: UInt16(curr), length: chunkLen)
            }
            out.append(contentsOf: chunk)
            curr += chunkLen
            if curr < end {
                try? await Task.sleep(for: .milliseconds(2))
            }
        }
        return out
    }

    private func writeFlashChunkInternal(address: UInt16, data: [UInt8]) async throws {
        guard (1...10).contains(data.count) else {
            throw NoirError.invalidPayloadLength
        }
        await unlockDriverInternal()

        do {
            try await sendAckCommand(
                .writeFlash,
                address: address,
                data: data,
                timeout: .milliseconds(500),
                note: String(format: "Write 0x%04X (%dB)", address, data.count)
            )
        } catch NoirError.timeout {
            try await sendAckCommand(
                .writeFlash,
                address: address,
                data: data,
                timeout: .milliseconds(500),
                note: String(format: "Retry Write 0x%04X (%dB)", address, data.count)
            )
        }
    }

    private func writeFlashInternal(address: UInt16, data: [UInt8]) async throws {
        guard !data.isEmpty else {
            throw NoirError.invalidPayloadLength
        }
        guard Int(address) + data.count <= NoirProtocol.maxFlashSize else {
            throw NoirError.invalidFlashAddress
        }

        var idx = 0
        var curr = Int(address)
        while idx < data.count {
            let chunkLen = min(10, data.count - idx)
            let chunk = Array(data[idx..<(idx + chunkLen)])
            try await writeFlashChunkInternal(address: UInt16(curr), data: chunk)
            curr += chunkLen
            idx += chunkLen
            if idx < data.count {
                try? await Task.sleep(for: .milliseconds(4))
            }
        }
    }

    public func readFlash(address: UInt16, count: Int) async throws -> [UInt8] {
        try await performExclusive {
            try await readFlashInternal(address: address, count: count)
        }
    }

    public func writeFlash(address: UInt16, data: [UInt8]) async throws {
        try await performExclusive {
            try await writeFlashInternal(address: address, data: data)
        }
    }

    public func applyConfig(_ config: MouseConfig) async throws {
        try await performExclusive {
            let currentBytes = try await readFlashInternal(address: 0x0000, count: 192)
            let currentConfig = try? MouseConfig.parse(fromFlash: currentBytes)
            let slices = config.encodeFlashSlices(differingFrom: currentConfig)
            for slice in slices {
                try await writeFlashChunkInternal(address: slice.address, data: slice.data)
                try? await Task.sleep(for: .milliseconds(4))
            }
        }
    }

    public func readCurrentDpiStage() async throws -> UInt8 {
        try await performExclusive {
            let bytes = try await readFlashInternal(address: NoirProtocol.FlashOffset.currentDpi.rawValue, count: 2)
            return min(7, bytes[0])
        }
    }

    public func readPollingRate() async throws -> UInt16 {
        try await performExclusive {
            let bytes = try await readFlashInternal(address: NoirProtocol.FlashOffset.reportRate.rawValue, count: 2)
            return NoirProtocol.regToPollingRate(bytes[0])
        }
    }

    public func readDpiLed() async throws -> DpiLedConfig {
        try await performExclusive {
            let bytes = try await readFlashInternal(address: NoirProtocol.FlashOffset.dpiLed.rawValue, count: 8)
            return DpiLedConfig.parse(flashSlice: bytes)
        }
    }

    public func readLedBar() async throws -> LedBarConfig {
        try await performExclusive {
            let bytes = try await readFlashInternal(address: NoirProtocol.FlashOffset.ledBar.rawValue, count: 9)
            return LedBarConfig.parse(flashSlice: bytes)
        }
    }

    public func refreshAll() async throws -> DeviceRefreshSnapshot {
        try await performExclusive {
            let wired = await transport.isWired
            let version = (try? await getVersionInternal()) ?? "Unknown"
            let (cid, mid) = (try? await getCidMidInternal()) ?? (0, 0)
            let profile = (try? await getProfileInternal()) ?? 0

            // Best-effort wireless/dongle queries
            var battery = BatteryInfo()
            var longRange = false
            var dongleRgb = DongleRgbInfo()
            var pairStatus: UInt8 = 0

            if !wired {
                if let resp = try? await sendCommand(.batteryLevel, timeout: .milliseconds(350), note: "Battery") {
                    let mv = (UInt16(resp[8]) << 8) | UInt16(resp[9])
                    battery = BatteryInfo(level: resp[6], isCharging: resp[7] != 0, voltageMv: mv)
                }
                if let resp = try? await sendCommand(.getLongRange, timeout: .milliseconds(350), note: "Long Range") {
                    longRange = resp[6] != 0
                }
                if let resp = try? await sendCommand(.get4kDongleRgb, timeout: .milliseconds(350), note: "Dongle LED") {
                    let mode = resp[6]
                    dongleRgb = DongleRgbInfo(
                        mode: mode,
                        modeName: DongleRgbInfo.name(forMode: mode),
                        color1: RGBColor(r: resp[7], g: resp[8], b: resp[9]),
                        color2: RGBColor(r: resp[10], g: resp[11], b: resp[12]),
                        color3: RGBColor(r: resp[13], g: resp[14], b: resp[15])
                    )
                }
                if let resp = try? await sendCommand(.getPairState, timeout: .milliseconds(350), note: "Pair Status") {
                    pairStatus = resp[6]
                }
            }

            let status = DeviceStatus(
                battery: battery,
                version: version,
                cid: cid,
                mid: mid,
                profile: profile,
                longRange: longRange,
                dongleRgb: dongleRgb,
                pairStatus: pairStatus,
                isWired: wired
            )

            // Core config block (192 bytes)
            let configBytes = try await readFlashInternal(address: 0x0000, count: 192)
            let config = try MouseConfig.parse(fromFlash: configBytes)

            // Shortcuts (16 * 32 = 512 bytes)
            let scRaw = try await readFlashInternal(address: NoirProtocol.FlashOffset.shortcuts.rawValue, count: 16 * 32)
            let shortcuts = (0..<16).map { i in
                let slice = Array(scRaw[(i * 32)..<((i + 1) * 32)])
                return ShortcutCodec.decode(slot: i + 1, bytes: slice)
            }

            // Macros summary (16 * 32-byte header reads, marking unreadable headers empty)
            var macros: [MacroSlot] = []
            macros.reserveCapacity(16)
            for i in 0..<16 {
                let addr = NoirProtocol.FlashOffset.macros.rawValue + UInt16(i * 384)
                if let hdr = try? await readFlashInternal(address: addr, count: 32) {
                    macros.append(MacroCodec.decodeHeader(slot: i + 1, bytes: hdr))
                } else {
                    macros.append(MacroSlot.emptySlot(i + 1))
                }
            }

            return DeviceRefreshSnapshot(status: status, config: config, shortcuts: shortcuts, macros: macros)
        }
    }

    public func inspectMacro(slot: Int) async throws -> MacroDetail? {
        guard (1...16).contains(slot) else {
            throw NoirError.invalidInput("Macro slot must be between 1 and 16.")
        }
        return try await performExclusive {
            let addr = NoirProtocol.FlashOffset.macros.rawValue + UInt16((slot - 1) * 384)
            let raw = try await readFlashInternal(address: addr, count: 384)
            return try MacroCodec.decode(slot: slot, bytes: raw)
        }
    }

    public func exportMacro(slot: Int) async throws -> MacroExportDocument {
        guard let detail = try await inspectMacro(slot: slot) else {
            throw NoirError.invalidInput("Macro slot \(slot) is empty.")
        }
        return MacroCodec.toExportDocument(detail)
    }

    public func backupFlash() async throws -> Data {
        try await performExclusive {
            let raw = try await readFlashInternal(address: 0x0000, count: NoirProtocol.maxFlashSize)
            return try FlashBackupCodec.wrapBackup(Data(raw))
        }
    }

    public func restoreFlash(from fileURL: URL) async throws {
        let flashData = try FlashBackupCodec.unwrapAndValidateRestore(fileURL: fileURL)
        try await performExclusive {
            try await writeFlashInternal(address: 0x0000, data: Array(flashData))
        }
    }
}
