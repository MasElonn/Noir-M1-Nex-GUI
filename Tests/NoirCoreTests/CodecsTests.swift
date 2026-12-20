import XCTest
@testable import NoirCore

final class CodecsTests: XCTestCase {
    func testShortcutCodecEncodeDecodeAndErrors() throws {
        let encoded = try ShortcutCodec.encode(combo: "Ctrl+Shift+Esc")
        XCTAssertEqual(encoded.count, 32)
        let decoded = ShortcutCodec.decode(slot: 1, bytes: encoded)
        XCTAssertFalse(decoded.empty)
        XCTAssertNil(decoded.decodeError)
        XCTAssertEqual(decoded.count, 6)
        XCTAssertEqual(decoded.combo, "Ctrl+Shift+Esc")

        // Empty / odd / out-of-range
        let erased = [UInt8](repeating: 0xFF, count: 32)
        XCTAssertTrue(ShortcutCodec.decode(slot: 2, bytes: erased).empty)

        var oddCount = encoded
        oddCount[0] = 3
        XCTAssertTrue(ShortcutCodec.decode(slot: 3, bytes: oddCount).empty)

        // Checksum mismatch
        var corrupt = encoded
        corrupt[1 + 6 * 3] ^= 0xFF
        let bad = ShortcutCodec.decode(slot: 4, bytes: corrupt)
        XCTAssertFalse(bad.empty)
        XCTAssertNotNil(bad.decodeError)

        // Reject invalid combo sizes and unknown keys
        XCTAssertThrowsError(try ShortcutCodec.encode(combo: ""))
        XCTAssertThrowsError(try ShortcutCodec.encode(combo: "Ctrl+Shift+Alt+A"))
        XCTAssertThrowsError(try ShortcutCodec.encode(combo: "Ctrl+NonExistentKey"))
    }

    func testMacroCodecRoundTripChecksumAndPythonJSONCompat() throws {
        let longName = String(repeating: "X", count: 40)
        let events = [
            MacroEvent(step: 1, state: .down, hidType: .normal, key: "A", code: 0x04, delayMs: 25),
            MacroEvent(step: 2, state: .up, hidType: .normal, key: "A", code: 0x04, delayMs: 10),
        ]
        let raw = try MacroCodec.encode(name: longName, events: events)
        XCTAssertEqual(raw.count, 384)
        XCTAssertEqual(raw[0], 29)
        XCTAssertEqual(raw[31], 2)
        // Checksum strictly over bytes[31..<42]
        let chkOffset = 32 + 2 * 5
        let sum = raw[31..<chkOffset].reduce(0) { $0 + Int($1) }
        XCTAssertEqual(raw[chkOffset], UInt8((0x55 - sum) & 0xFF))

        let detail = try MacroCodec.decode(slot: 1, bytes: raw)
        XCTAssertEqual(detail?.name.count, 29)
        XCTAssertEqual(detail?.events.count, 2)
        XCTAssertEqual(detail?.events[0].delayMs, 25)

        // Corrupt macro throws checksumMismatch
        var corrupt = raw
        corrupt[chkOffset] ^= 0x01
        XCTAssertThrowsError(try MacroCodec.decode(slot: 1, bytes: corrupt)) { error in
            guard case .checksumMismatch = error as? NoirError else {
                return XCTFail("Expected checksumMismatch, got \(error)")
            }
        }

        // Empty macro returns nil
        XCTAssertNil(try MacroCodec.decode(slot: 1, bytes: [UInt8](repeating: 0xFF, count: 384)))

        // Reject < 2 or > 70 events
        XCTAssertThrowsError(try MacroCodec.encode(name: "One", events: [events[0]]))
        let tooMany = (1...71).map {
            MacroEvent(step: $0, state: .down, hidType: .normal, key: "A", code: 0x04, delayMs: 1)
        }
        XCTAssertThrowsError(try MacroCodec.encode(name: "Many", events: tooMany))

        // Python JSON compatibility: optional slot/count, delay_ms key, case-insensitive key resolution
        let pythonJSON = """
        {
          "name": "QuickBuy",
          "events": [
            {"state": "down", "type": "normal", "key": "B", "code": 0, "delay_ms": 15},
            {"state": "up", "type": "normal", "key": "B"}
          ]
        }
        """.data(using: .utf8)!
        let doc = try JSONDecoder().decode(MacroExportDocument.self, from: pythonJSON)
        let importedBytes = try MacroCodec.encode(document: doc)
        let decodedImported = try MacroCodec.decode(slot: 3, bytes: importedBytes)
        XCTAssertEqual(decodedImported?.name, "QuickBuy")
        XCTAssertEqual(decodedImported?.events[0].code, 0x05)
        XCTAssertEqual(decodedImported?.events[0].delayMs, 15)
        XCTAssertEqual(decodedImported?.events[1].delayMs, 10)

        // Unrecognized key with code 0 throws invalidInput
        let badJSON = """
        {
          "name": "Bad",
          "events": [
            {"state": "down", "type": "normal", "key": "NOT_A_KEY", "code": 0, "delay_ms": 10},
            {"state": "up", "type": "normal", "key": "A", "code": 4, "delay_ms": 10}
          ]
        }
        """.data(using: .utf8)!
        let badDoc = try JSONDecoder().decode(MacroExportDocument.self, from: badJSON)
        XCTAssertThrowsError(try MacroCodec.encode(document: badDoc))
    }

    func testFlashBackupCodecWrapAndRestoreValidation() throws {
        var raw = [UInt8](repeating: 0, count: NoirProtocol.maxFlashSize)
        raw[0] = 0x01
        raw[1] = 0x54 // 0x55 - 0x01

        let wrapped = try FlashBackupCodec.wrapBackup(Data(raw))
        XCTAssertEqual(wrapped.count, 6976)
        XCTAssertEqual(Array(wrapped.prefix(9)), NoirProtocol.officialCompanyHeader)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let headeredURL = tmpDir.appendingPathComponent("backup.bin")
        try wrapped.write(to: headeredURL)
        let restored = try FlashBackupCodec.unwrapAndValidateRestore(fileURL: headeredURL)
        XCTAssertEqual(restored.count, 6912)
        XCTAssertEqual(restored[0], 0x01)

        // Bad header magic on 6976 bytes
        var badHeader = wrapped
        badHeader[0] = 0x00
        let badHeaderURL = tmpDir.appendingPathComponent("bad_header.bin")
        try badHeader.write(to: badHeaderURL)
        XCTAssertThrowsError(try FlashBackupCodec.unwrapAndValidateRestore(fileURL: badHeaderURL))

        // Bad rate checksum
        var badChk = raw
        badChk[1] = 0x00
        let badChkURL = tmpDir.appendingPathComponent("bad_chk.bin")
        try Data(badChk).write(to: badChkURL)
        XCTAssertThrowsError(try FlashBackupCodec.unwrapAndValidateRestore(fileURL: badChkURL))

        // Wrong size & directory rejection
        let smallURL = tmpDir.appendingPathComponent("small.bin")
        try Data([1, 2, 3]).write(to: smallURL)
        XCTAssertThrowsError(try FlashBackupCodec.unwrapAndValidateRestore(fileURL: smallURL))
        XCTAssertThrowsError(try FlashBackupCodec.unwrapAndValidateRestore(fileURL: tmpDir))
    }
}
