import XCTest
@testable import NoirCore

final class ProtocolConstantsTests: XCTestCase {
    func testChecksumMatchesPythonAndRustFormula() {
        let header: [UInt8] = [0x08, 0x02, 0x00, 0x00, 0x00, 0x01, 0x01] + Array(repeating: 0, count: 9)
        let chk = NoirProtocol.calcChecksum(header)
        let sum = header.reduce(0) { $0 + Int($1) }
        XCTAssertEqual((sum + Int(chk)) & 0xFF, 0x55)
    }

    func testBuildPacketLayoutAndPayloadClamp() {
        let longData = Array(UInt8(1)...UInt8(15))
        let pkt = NoirProtocol.buildPacket(cmd: .writeFlash, status: 0x00, address: 0x01A4, data: longData)
        XCTAssertEqual(pkt.count, 17)
        XCTAssertEqual(pkt[0], 0x08)
        XCTAssertEqual(pkt[1], 0x07)
        XCTAssertEqual(pkt[2], 0x00)
        XCTAssertEqual(pkt[3], 0x01)
        XCTAssertEqual(pkt[4], 0xA4)
        XCTAssertEqual(pkt[5], 10)
        XCTAssertEqual(Array(pkt[6..<16]), Array(UInt8(1)...UInt8(10)))
        XCTAssertEqual(pkt[16], NoirProtocol.calcChecksum(Array(pkt[0..<16])))
    }

    func testDpiTableExactRoundTripAndSnap() {
        XCTAssertEqual(NoirProtocol.dpiTable.count, 21)
        for (dpi, reg) in NoirProtocol.dpiTable {
            XCTAssertEqual(NoirProtocol.dpiToReg(dpi), reg)
            XCTAssertEqual(NoirProtocol.regToDpi(reg), dpi)
        }
        // Intermediate value snaps via approximation on encode and nearest table on decode
        let reg1500 = NoirProtocol.dpiToReg(1500)
        XCTAssertEqual(reg1500, 0x23)
        XCTAssertEqual(NoirProtocol.regToDpi(reg1500), 1600)
        // Clamping out-of-range
        XCTAssertEqual(NoirProtocol.dpiToReg(10), 0x01)
        XCTAssertEqual(NoirProtocol.dpiToReg(50000), 0xEB)
    }

    func testDpiBrightnessTable() {
        XCTAssertEqual(NoirProtocol.dpiBrightnessToReg(1), 16)
        XCTAssertEqual(NoirProtocol.dpiBrightnessToReg(5), 128)
        XCTAssertEqual(NoirProtocol.dpiBrightnessToReg(10), 255)
        XCTAssertEqual(NoirProtocol.dpiBrightnessToReg(99), 128)
    }

    func testHIDKeyTablesCoverModifiersKeyboardAndAll18MediaCodes() {
        XCTAssertEqual(HIDKeyTables.modifierCode(for: "Cmd"), 0x08)
        XCTAssertEqual(HIDKeyTables.modifierCode(for: "ctrl"), 0x01)
        XCTAssertEqual(HIDKeyTables.keyboardCode(for: "A"), 0x04)
        XCTAssertEqual(HIDKeyTables.keyboardCode(for: "esc"), 0x29)
        XCTAssertEqual(HIDKeyTables.keyboardCode(for: "f12"), 0x45)
        XCTAssertEqual(HIDKeyTables.mediaCodes.count, 18)
        XCTAssertEqual(HIDKeyTables.mediaCode(for: "play_pause"), 0x00CD)
        XCTAssertEqual(HIDKeyTables.mediaCode(for: "refresh"), 0x0227)
        XCTAssertEqual(HIDKeyTables.mouseButtonCode(for: "forward"), 0x10)
    }
}
