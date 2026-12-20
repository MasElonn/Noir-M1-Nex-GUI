import XCTest
@testable import NoirCore

final class HIDTransportTests: XCTestCase {
    func testEndpointSelectorExcludesMouseKeyboardConsumerAndPicksVendorInterface1() {
        let candidates: [HIDEndpointCandidate] = [
            HIDEndpointCandidate(id: 0, vendorID: 0x3554, productID: 0xF501, usagePage: 0x01, usage: 0x02, interfaceNumber: 0), // Mouse pointer
            HIDEndpointCandidate(id: 1, vendorID: 0x3554, productID: 0xF501, usagePage: 0x01, usage: 0x06, interfaceNumber: 1), // Keyboard
            HIDEndpointCandidate(id: 2, vendorID: 0x3554, productID: 0xF501, usagePage: 0x01, usage: 0x01, interfaceNumber: 0), // Generic pointer
            HIDEndpointCandidate(id: 3, vendorID: 0x3554, productID: 0xF501, usagePage: 0x01, usage: 0x80, interfaceNumber: 1), // System control
            HIDEndpointCandidate(id: 4, vendorID: 0x3554, productID: 0xF501, usagePage: 0x0C, usage: 0x01, interfaceNumber: 1), // Consumer
            HIDEndpointCandidate(id: 5, vendorID: 0x1234, productID: 0xF501, usagePage: 0xFF02, usage: 0x01, interfaceNumber: 1), // Wrong VID
            HIDEndpointCandidate(id: 6, vendorID: 0x3554, productID: 0x9999, usagePage: 0xFF02, usage: 0x01, interfaceNumber: 1), // Wrong PID
            HIDEndpointCandidate(id: 7, vendorID: 0x3554, productID: 0xF501, usagePage: 0xFF00, usage: 0x01, interfaceNumber: 0), // Generic vendor
            HIDEndpointCandidate(id: 8, vendorID: 0x3554, productID: 0xF501, usagePage: 0xFF02, usage: 0x02, interfaceNumber: 1), // Preferred vendor
        ]

        let selected = selectBestVendorEndpoint(candidates)
        XCTAssertEqual(selected?.id, 8)

        // When only mouse/keyboard exist, returns nil
        XCTAssertNil(selectBestVendorEndpoint(Array(candidates.prefix(7))))
    }

    func testCompositeInterfaceUsagePairsExpansionFindsVendorEndpoint() {
        let keyboardOnly = expandHIDDeviceCandidates(
            deviceIndex: 0,
            vendorID: 0x3554,
            productID: 0xF501,
            primaryUsagePage: 0x0001,
            primaryUsage: 0x0006,
            usagePairs: [(0x0001, 0x0006)],
            interfaceNumber: 0
        )
        let compositeMouseAndVendor = expandHIDDeviceCandidates(
            deviceIndex: 1,
            vendorID: 0x3554,
            productID: 0xF501,
            primaryUsagePage: 0x0001,
            primaryUsage: 0x0002,
            usagePairs: [(0x0001, 0x0002), (0x0001, 0x0001), (0xFF03, 0x0000), (0x000C, 0x0001), (0x0001, 0x0080), (0xFF02, 0x0002), (0xFF04, 0x0002)],
            interfaceNumber: 1
        )

        let selected = selectBestVendorEndpoint(keyboardOnly + compositeMouseAndVendor)
        XCTAssertEqual(selected?.id, 1)
        XCTAssertEqual(selected?.usagePage, 0xFF02)
    }

    func testReportBufferBuffersFastRepliesIgnoresMotionAndCancelsOnDisconnect() async throws {
        let buffer = HIDReportBuffer(capacity: 64)

        // Motion packet (report ID 0x01) is ignored
        buffer.enqueueInbound(reportID: 0x01, bytes: [UInt8](repeating: 0x01, count: 17))
        // Fast reply arriving BEFORE waiter is registered
        var reply = [UInt8](repeating: 0, count: 17)
        reply[0] = 0x08
        reply[1] = 0x04
        reply[6] = 85
        buffer.enqueueInbound(reportID: 0x08, bytes: reply)

        let got = try await buffer.awaitReport(matchingCommand: 0x04, timeout: .milliseconds(200))
        XCTAssertEqual(got[1], 0x04)
        XCTAssertEqual(got[6], 85)

        // Timeout rejects cleanly without leaking waiter
        do {
            _ = try await buffer.awaitReport(matchingCommand: 0x12, timeout: .milliseconds(30))
            XCTFail("Expected timeout")
        } catch let error as NoirError {
            XCTAssertEqual(error, .timeout)
        }

        // Disconnect cancels waiting caller
        let waitTask = Task {
            try await buffer.awaitReport(matchingCommand: 0x08, timeout: .seconds(5))
        }
        try await Task.sleep(for: .milliseconds(20))
        buffer.failAllWaiters(with: NoirError.disconnected)
        do {
            _ = try await waitTask.value
            XCTFail("Expected disconnected error")
        } catch let error as NoirError {
            XCTAssertEqual(error, .disconnected)
        }
    }

    func testStatusChangedPacketParsingAndUnsolicitedRouting() async throws {
        // Real captured DPI-changed HID input report from usbmon0 dpi change.pcapng
        let dpiChangedPacket: [UInt8] = [
            0x08, 0x0A, 0x00, 0x00, 0x00, 0x0A,
            0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x38
        ]
        let parsed = DeviceStatusChangedEvent(packet: dpiChangedPacket)
        XCTAssertEqual(parsed, DeviceStatusChangedEvent(dpiChanged: true))

        actor EventRecorder {
            var events: [DeviceStatusChangedEvent] = []
            func append(_ e: DeviceStatusChangedEvent) { events.append(e) }
        }
        let recorder = EventRecorder()
        let buffer = HIDReportBuffer(capacity: 64) { event in
            Task { await recorder.append(event) }
        }

        buffer.enqueueInbound(reportID: 0x08, bytes: dpiChangedPacket)
        try await Task.sleep(for: .milliseconds(30))

        let recorded = await recorder.events
        XCTAssertEqual(recorded, [DeviceStatusChangedEvent(dpiChanged: true)])

        // Verify unsolicited 0x0A does NOT pollute the synchronous command ring buffer
        do {
            _ = try await buffer.awaitReport(matchingCommand: 0x0A, timeout: .milliseconds(25))
            XCTFail("Expected unsolicited 0x0A not to be queued as command reply")
        } catch let error as NoirError {
            XCTAssertEqual(error, .timeout)
        }
    }
}
