import XCTest
@testable import NoirCore

internal actor MockHIDTransport: HIDTransport {
    private let disconnectCont: AsyncStream<Void>.Continuation
    public nonisolated let disconnectEvents: AsyncStream<Void>
    private let attachCont: AsyncStream<Void>.Continuation
    public nonisolated let attachmentEvents: AsyncStream<Void>
    private let statusCont: AsyncStream<DeviceStatusChangedEvent>.Continuation
    public nonisolated let statusChangeEvents: AsyncStream<DeviceStatusChangedEvent>

    private var connected = false
    private var pid: UInt16 = NoirProtocol.pidWireless
    var flash: [UInt8]
    var version: (UInt8, UInt8) = (0x01, 0x31)
    var cidMid: (UInt8, UInt8) = (22, 2)
    var profile: UInt8 = 0
    var longRange: Bool = false
    var dongleRgbMode: UInt8 = 1
    var pairStatus: UInt8 = 0
    var battery: (UInt8, UInt8, UInt16) = (85, 0, 4100)

    var unlockShouldTimeout = false
    var wirelessQueriesTimeout = false
    var failNextWriteChunkCount = 0
    var forceBadWriteAck = false
    var failWritesStartingAtOffset: Int?
    var failWriteWithDisconnect = false
    var artificialReadDelay: Duration = .zero
    var failOpenError: NoirError?
    private(set) var sentPackets: [[UInt8]] = []
    private(set) var activeConcurrentCalls = 0
    private(set) var maxObservedConcurrentCalls = 0

    init(flash: [UInt8] = [UInt8](repeating: 0xFF, count: NoirProtocol.maxFlashSize)) {
        var cont: AsyncStream<Void>.Continuation!
        self.disconnectEvents = AsyncStream { cont = $0 }
        self.disconnectCont = cont

        var aCont: AsyncStream<Void>.Continuation!
        self.attachmentEvents = AsyncStream { aCont = $0 }
        self.attachCont = aCont

        var sCont: AsyncStream<DeviceStatusChangedEvent>.Continuation!
        self.statusChangeEvents = AsyncStream { sCont = $0 }
        self.statusCont = sCont
        self.flash = flash
        // Seed valid default config bytes in 0..<192
        for i in 0..<192 {
            self.flash[i] = 0x00
        }
        self.flash[0] = 0x01
        self.flash[1] = 0x54
        self.flash[0x02] = 7
        self.flash[0x04] = 0
        self.flash[0x0A] = 0
        self.flash[0x0C] = 0x12 // 800 DPI
        self.flash[0x4C] = 1
        self.flash[0x4E] = 255
        self.flash[0x50] = 3
        self.flash[0x52] = 1
        self.flash[0xA0] = 1
        self.flash[0xA4] = 5
        self.flash[0xA5] = 7
        self.flash[0xA7] = 1
        self.flash[0xA9] = 8
        self.flash[0xAD] = 6
        self.flash[0xB7] = 3
        for k in 0..<16 {
            let def = KeyBinding.defaultAction(forButton: UInt8(k + 1)).encodeBytes()
            let off = 0x60 + k * 4
            self.flash[off] = def.type
            self.flash[off + 1] = def.p1
            self.flash[off + 2] = def.p2
            self.flash[off + 3] = UInt8((0x55 - (Int(def.type) + Int(def.p1) + Int(def.p2))) & 0xFF)
        }
    }

    var isConnected: Bool { connected }
    var productID: UInt16? { connected ? pid : nil }
    var isWired: Bool { connected && pid == NoirProtocol.pidWired }

    func setProductID(_ newPid: UInt16) { pid = newPid }
    func setWirelessQueriesTimeout(_ value: Bool) { wirelessQueriesTimeout = value }
    func setUnlockTimeout(_ value: Bool) { unlockShouldTimeout = value }
    func setFailNextWriteChunkCount(_ count: Int) { failNextWriteChunkCount = count }
    func setForceBadWriteAck(_ value: Bool) { forceBadWriteAck = value }
    func setFailWritesStartingAtOffset(_ offset: Int?) { failWritesStartingAtOffset = offset }
    func setFailWriteWithDisconnect(_ value: Bool) { failWriteWithDisconnect = value }
    func setArtificialReadDelay(_ delay: Duration) { artificialReadDelay = delay }
    func setFailOpenError(_ error: NoirError?) { failOpenError = error }
    func clearSentPackets() { sentPackets.removeAll() }

    func triggerRemoteAttach() {
        attachCont.yield(())
    }

    func triggerRemoteStatusChanged(_ event: DeviceStatusChangedEvent) {
        statusCont.yield(event)
    }

    func setFlashByte(offset: Int, value: UInt8) {
        flash[offset] = value
    }

    func triggerRemoteDisconnect() {
        connected = false
        disconnectCont.yield(())
    }

    func startAttachmentMonitor() async {}

    func open() async throws {
        if let failOpenError {
            throw failOpenError
        }
        connected = true
    }

    func close() async {
        connected = false
    }

    func sendAndReceive(_ packet: [UInt8], matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8] {
        try await sendOutputReport(packet)
        return try await receiveInputReport(matchingCommand: matchingCommand, timeout: timeout)
    }

    private var pendingReply: [UInt8]?

    func sendOutputReport(_ packet: [UInt8]) async throws {
        guard connected else { throw NoirError.disconnected }
        guard packet.count == 17 else { throw NoirError.invalidPayloadLength }
        sentPackets.append(packet)

        let cmd = packet[1]
        let addr = (Int(packet[3]) << 8) | Int(packet[4])
        let len = Int(packet[5])

        activeConcurrentCalls += 1
        maxObservedConcurrentCalls = max(maxObservedConcurrentCalls, activeConcurrentCalls)
        defer { activeConcurrentCalls -= 1 }

        if cmd == NoirProtocol.UsbCommand.readFlash.rawValue && artificialReadDelay > .zero {
            try await Task.sleep(for: artificialReadDelay)
        }

        if cmd == NoirProtocol.UsbCommand.pcDriverStatus.rawValue && unlockShouldTimeout {
            pendingReply = nil
            return
        }

        if wirelessQueriesTimeout && [
            NoirProtocol.UsbCommand.batteryLevel.rawValue,
            NoirProtocol.UsbCommand.getLongRange.rawValue,
            NoirProtocol.UsbCommand.get4kDongleRgb.rawValue,
            NoirProtocol.UsbCommand.getPairState.rawValue,
        ].contains(cmd) {
            pendingReply = nil
            return
        }

        var resp = [UInt8](repeating: 0, count: 17)
        resp[0] = NoirProtocol.reportID
        resp[1] = cmd
        resp[2] = 0x00

        switch cmd {
        case NoirProtocol.UsbCommand.pcDriverStatus.rawValue:
            break
        case NoirProtocol.UsbCommand.readVersion.rawValue:
            resp[6] = version.0; resp[7] = version.1
        case NoirProtocol.UsbCommand.readCidMid.rawValue:
            resp[6] = cidMid.0; resp[7] = cidMid.1
        case NoirProtocol.UsbCommand.getCurrentConfig.rawValue:
            resp[6] = profile
        case NoirProtocol.UsbCommand.setCurrentConfig.rawValue:
            profile = packet[6]
        case NoirProtocol.UsbCommand.getLongRange.rawValue:
            resp[6] = longRange ? 1 : 0
        case NoirProtocol.UsbCommand.setLongRange.rawValue:
            longRange = packet[6] != 0
        case NoirProtocol.UsbCommand.get4kDongleRgb.rawValue:
            resp[6] = dongleRgbMode
        case NoirProtocol.UsbCommand.set4kDongleRgb.rawValue:
            dongleRgbMode = packet[6]
        case NoirProtocol.UsbCommand.getPairState.rawValue:
            resp[6] = pairStatus
        case NoirProtocol.UsbCommand.dongleEnterPair.rawValue:
            pairStatus = 1
        case NoirProtocol.UsbCommand.batteryLevel.rawValue:
            resp[6] = battery.0; resp[7] = battery.1
            resp[8] = UInt8((battery.2 >> 8) & 0xFF); resp[9] = UInt8(battery.2 & 0xFF)
        case NoirProtocol.UsbCommand.clearSetting.rawValue:
            flash[0] = 0x01; flash[1] = 0x54
        case NoirProtocol.UsbCommand.readFlash.rawValue:
            resp[3] = packet[3]; resp[4] = packet[4]; resp[5] = packet[5]
            for i in 0..<min(10, len) where addr + i < flash.count {
                resp[6 + i] = flash[addr + i]
            }
        case NoirProtocol.UsbCommand.writeFlash.rawValue:
            if failWriteWithDisconnect {
                connected = false
                disconnectCont.yield(())
                throw NoirError.disconnected
            }
            if failNextWriteChunkCount > 0 {
                failNextWriteChunkCount -= 1
                pendingReply = nil
                return
            }
            if let failOffset = failWritesStartingAtOffset, addr >= failOffset {
                resp[2] = 0xEE
                pendingReply = resp
                return
            }
            if forceBadWriteAck {
                resp[2] = 0xFF
                pendingReply = resp
                return
            }
            for i in 0..<min(10, len) where addr + i < flash.count {
                flash[addr + i] = packet[6 + i]
            }
        default:
            break
        }

        resp[16] = NoirProtocol.calcChecksum(Array(resp[0..<16]))
        pendingReply = resp
    }

    func receiveInputReport(matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8] {
        guard connected else { throw NoirError.disconnected }
        guard let pkt = pendingReply else {
            throw NoirError.timeout
        }
        if let want = matchingCommand, pkt[1] != want {
            throw NoirError.timeout
        }
        pendingReply = nil
        return pkt
    }
}

final class NoirDeviceActorTests: XCTestCase {
    func testFlashBoundsAndWriteRetryAndBadAck() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        try await actor.open()

        do {
            _ = try await actor.readFlash(address: 0, count: 0)
            XCTFail("Expected invalidPayloadLength")
        } catch let err as NoirError {
            XCTAssertEqual(err, .invalidPayloadLength)
        }

        do {
            _ = try await actor.readFlash(address: 6910, count: 5)
            XCTFail("Expected invalidFlashAddress")
        } catch let err as NoirError {
            XCTAssertEqual(err, .invalidFlashAddress)
        }

        // Single chunk timeout retries once and succeeds
        await mock.setFailNextWriteChunkCount(1)
        try await actor.writeFlash(address: 0x0000, data: [0x10, 0x45])
        let readBack = try await actor.readFlash(address: 0x0000, count: 2)
        XCTAssertEqual(readBack, [0x10, 0x45])

        // Bad ACK status fails
        await mock.setForceBadWriteAck(true)
        do {
            try await actor.writeFlash(address: 0x0000, data: [0x01, 0x54])
            XCTFail("Expected unexpectedAck")
        } catch let err as NoirError {
            guard case .unexpectedAck = err else {
                return XCTFail("Expected unexpectedAck, got \(err)")
            }
        }
    }

    func testNonFatalUnlockAndWiredGracefulDegradationAndSetters() async throws {
        let mock = MockHIDTransport()
        await mock.setProductID(NoirProtocol.pidWired)
        await mock.setUnlockTimeout(true)
        await mock.setWirelessQueriesTimeout(true)

        let actor = NoirDeviceActor(transport: mock)
        try await actor.open()

        let snapshot = try await actor.refreshAll()
        XCTAssertTrue(snapshot.status.isWired)
        XCTAssertEqual(snapshot.status.version, "v1.31")
        XCTAssertEqual(snapshot.config.pollingRate, 1000)

        try await actor.setProfile(2)
        try await actor.setLongRange(true)
        try await actor.setDongleRgb(2)
        let after = try await actor.refreshAll()
        XCTAssertEqual(after.status.profile, 2)
    }

    func testNonReentrantSerializationPreventsPacketInterleaving() async throws {
        let macroBytes = try MacroCodec.encode(
            name: "Combo",
            events: [
                MacroEvent(step: 1, state: .down, hidType: .normal, key: "A", code: 0x04, delayMs: 10),
                MacroEvent(step: 2, state: .up, hidType: .normal, key: "A", code: 0x04, delayMs: 10),
            ]
        )
        let baseAddr = Int(NoirProtocol.FlashOffset.macros.rawValue)
        let fullFlash = [UInt8](repeating: 0xFF, count: NoirProtocol.maxFlashSize)
        var seeded = fullFlash
        seeded.replaceSubrange(baseAddr..<(baseAddr + 384), with: macroBytes)
        let mock2 = MockHIDTransport(flash: seeded)
        await mock2.setArtificialReadDelay(.milliseconds(2))

        let actor = NoirDeviceActor(transport: mock2)
        try await actor.open()

        async let r1 = actor.refreshAll()
        async let r2 = actor.inspectMacro(slot: 1)
        let (snap, detail) = try await (r1, r2)
        XCTAssertEqual(snap.macros[0].name, "Combo")
        XCTAssertEqual(detail?.events.count, 2)
        let maxConcurrent = await mock2.maxObservedConcurrentCalls
        XCTAssertEqual(maxConcurrent, 1)

        var loggedCount = 0
        for await _ in actor.packetStream {
            loggedCount += 1
            if loggedCount >= 2 { break }
        }
        XCTAssertGreaterThanOrEqual(loggedCount, 2)
    }
}
