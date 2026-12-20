import XCTest
@testable import NoirCore

@MainActor
final class DeviceStoreTests: XCTestCase {
    func testConnectProfileInlineRefreshAndPacketCap() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)

        await store.connect()
        XCTAssertTrue(store.connected)
        XCTAssertEqual(store.config.pollingRate, 1000)

        await store.setProfile(1)
        XCTAssertEqual(store.status.profile, 1)
        XCTAssertEqual(store.confirmedStatus.profile, 1)
        XCTAssertNil(store.errorBanner)

        // Packet log caps at 200 entries even after heavy refresh traffic
        await store.refreshAll()
        XCTAssertLessThanOrEqual(store.packetLog.count, 200)
        XCTAssertGreaterThan(store.packetLog.count, 0)
        store.clearPacketLog()
        XCTAssertTrue(store.packetLog.isEmpty)
    }

    func testPerFieldRollbackPreservesOtherEditsAndNewerGenerations() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)
        await store.connect()

        // First set angle snapping ON (succeeds)
        await store.setAngleSnapping(true)
        XCTAssertTrue(store.config.angleSnapping)
        XCTAssertTrue(store.confirmedConfig.angleSnapping)

        // Now force write error on ripple control only
        await mock.setForceBadWriteAck(true)
        await store.setRippleControl(true)
        XCTAssertFalse(store.config.rippleControl, "Failed ripple field must roll back")
        XCTAssertTrue(store.config.angleSnapping, "Unrelated confirmed edit must remain intact")
        XCTAssertNotNil(store.errorBanner)
    }

    func testLeftClickGuardAndMaxDpiStagesClamping() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)
        await store.connect()

        // Guard prevents unbinding the only Left Click button
        await store.setKeyBinding(keyIndex: 0, action: .disabled)
        XCTAssertEqual(store.config.keys[0].action, .mouse(.left))
        XCTAssertNotNil(store.errorBanner)

        // If another button is mapped to Left Click first, unbinding Button 1 succeeds
        await store.setKeyBinding(keyIndex: 5, action: .mouse(.left))
        await store.setKeyBinding(keyIndex: 0, action: .disabled)
        XCTAssertEqual(store.config.keys[0].action, .disabled)

        // Reducing maxDpiStages clamps activeDpiStage when active stage exceeds new count
        await store.setActiveDpiStage(6)
        XCTAssertEqual(store.config.activeDpiStage, 6)
        await store.setMaxDpiStages(3) // 3 stages -> indices 0..2
        XCTAssertEqual(store.config.maxDpiStages, 2)
        XCTAssertEqual(store.config.activeDpiStage, 2)
    }

    func testShortcutMacroAndDisconnectClearsState() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)
        await store.connect()

        await store.setShortcut(slot: 1, combo: "Ctrl+C")
        XCTAssertEqual(store.shortcuts[0].combo, "Ctrl+C")

        await store.clearShortcut(slot: 1)
        XCTAssertTrue(store.shortcuts[0].empty)

        // Remote disconnect clears connected, isSyncing, exclusiveOperation
        await mock.triggerRemoteDisconnect()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(store.connected)
        XCTAssertFalse(store.isSyncing)
        XCTAssertNil(store.exclusiveOperation)
    }

    func testPermissionDeniedFlagAndAutoConnectOnAttachment() async throws {
        let mock = MockHIDTransport()
        await mock.setFailOpenError(.permissionDenied)
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)

        await store.connect()
        XCTAssertFalse(store.connected)
        XCTAssertTrue(store.needsInputMonitoringPermission)

        // Grant permission and simulate device attach event
        await mock.setFailOpenError(nil)
        await mock.triggerRemoteAttach()
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(store.connected)
        XCTAssertFalse(store.needsInputMonitoringPermission)
    }

    func testHardwareDpiButtonPressUpdatesActiveDpiStageViaStatusChanged() async throws {
        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor)

        await store.connect()
        XCTAssertTrue(store.connected)
        XCTAssertEqual(store.config.activeDpiStage, 0)

        // Simulate physical mouse DPI Cycle button updating flash[0x04] and pushing 0x0A
        await mock.setFlashByte(offset: 0x04, value: 3)
        await mock.triggerRemoteStatusChanged(DeviceStatusChangedEvent(dpiChanged: true))
        try await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(store.config.activeDpiStage, 3)
        XCTAssertEqual(store.confirmedConfig.activeDpiStage, 3)

        // Switching to Profile 2 (default stage 0) and back to Profile 1 preserves stage 3
        await store.setProfile(1)
        XCTAssertEqual(store.config.activeDpiStage, 0)
        await store.setProfile(0)
        XCTAssertEqual(store.config.activeDpiStage, 3)
    }

    func testHostProfilesHoldDefaultsPersistPerProfileAndApplyToMouse() async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("noir-host-profile-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let mock = MockHIDTransport()
        let actor = NoirDeviceActor(transport: mock)
        let store = DeviceStore(device: actor, profileStoreURL: tempURL)

        await store.connect()
        XCTAssertEqual(store.status.profile, 0)
        XCTAssertEqual(store.config.pollingRate, MouseConfig.defaultConfig.pollingRate)

        // Customize Profile 1 on host + mouse
        await store.setPollingRate(500)
        await store.setAngleSnapping(true)
        XCTAssertEqual(store.config.pollingRate, 500)
        XCTAssertTrue(store.config.angleSnapping)

        // Switch to untouched Profile 2 -> holds default settings and applies them to mouse without 0x0F
        let txCountBeforeSwitch = await mock.sentPackets.count
        await store.setProfile(1)
        XCTAssertEqual(store.status.profile, 1)
        XCTAssertEqual(store.config.pollingRate, 1000)
        XCTAssertFalse(store.config.angleSnapping)

        let txAfterSwitch = await mock.sentPackets.dropFirst(txCountBeforeSwitch)
        XCTAssertFalse(
            txAfterSwitch.contains(where: { $0.count > 1 && $0[1] == NoirProtocol.UsbCommand.setCurrentConfig.rawValue }),
            "Host-managed profiles must not send unsupported 0x0F setCurrentConfig"
        )

        // Customize Profile 2 independently
        await store.setPollingRate(2000)
        await store.setRippleControl(true)

        // Switch back to Profile 1 -> restores Profile 1 host config and writes it to mouse
        await store.setProfile(0)
        XCTAssertEqual(store.config.pollingRate, 500)
        XCTAssertTrue(store.config.angleSnapping)
        XCTAssertFalse(store.config.rippleControl)

        // Re-create store from same host file -> persists activeProfile and customized profiles
        let actor2 = NoirDeviceActor(transport: mock)
        let reloadedStore = DeviceStore(device: actor2, profileStoreURL: tempURL)
        await reloadedStore.connect()
        XCTAssertEqual(reloadedStore.status.profile, 0)
        XCTAssertEqual(reloadedStore.config.pollingRate, 500)
        XCTAssertTrue(reloadedStore.config.angleSnapping)

        // Profile 2 retains its saved host config; Profile 3 remains default
        await reloadedStore.setProfile(1)
        XCTAssertEqual(reloadedStore.config.pollingRate, 2000)
        XCTAssertTrue(reloadedStore.config.rippleControl)

        await reloadedStore.setProfile(2)
        XCTAssertEqual(reloadedStore.config.pollingRate, MouseConfig.defaultConfig.pollingRate)
        XCTAssertFalse(reloadedStore.config.rippleControl)

        // Factory reset clears active profile customization back to default
        await reloadedStore.setProfile(0)
        await reloadedStore.factoryReset()
        XCTAssertEqual(reloadedStore.config.pollingRate, MouseConfig.defaultConfig.pollingRate)
        XCTAssertFalse(reloadedStore.config.angleSnapping)
    }
}
