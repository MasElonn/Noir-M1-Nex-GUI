import Foundation

public enum ShortcutCodec {
    public static func decode(slot: Int, bytes: [UInt8]) -> ShortcutSlot {
        guard bytes.count == 32 else {
            return ShortcutSlot.emptySlot(slot)
        }
        if bytes.allSatisfy({ $0 == 0xFF }) {
            return ShortcutSlot.emptySlot(slot)
        }

        let count = bytes[0]
        guard (2...6).contains(count), count % 2 == 0 else {
            return ShortcutSlot.emptySlot(slot)
        }

        let chkOffset = 1 + Int(count) * 3
        guard chkOffset < 32 else {
            return ShortcutSlot.emptySlot(slot)
        }

        let sum = bytes[0..<chkOffset].reduce(0) { $0 + Int($1) }
        let expectedChk = UInt8((0x55 - sum) & 0xFF)
        if bytes[chkOffset] != expectedChk {
            return ShortcutSlot(
                slot: slot,
                empty: false,
                combo: String(format: "Corrupt (0x%02X != 0x%02X)", bytes[chkOffset], expectedChk),
                count: count,
                decodeError: String(format: "Checksum mismatch (expected 0x%02X, got 0x%02X)", expectedChk, bytes[chkOffset])
            )
        }

        let numPresses = Int(count / 2)
        var names: [String] = []
        names.reserveCapacity(numPresses)

        for i in 0..<numPresses {
            let off = 1 + i * 3
            let stByte = bytes[off]
            let hidCode = UInt16(bytes[off + 1]) | (UInt16(bytes[off + 2]) << 8)
            let hidType = stByte & 0x0F

            let name: String
            switch hidType {
            case 0:
                name = HIDKeyTables.modifierNamesByCode[hidCode] ?? String(format: "Mod_%02X", hidCode)
            case 1:
                name = HIDKeyTables.keyboardNamesByCode[hidCode] ?? String(format: "Key_%02X", hidCode)
            case 2:
                name = HIDKeyTables.mediaNamesByCode[hidCode] ?? String(format: "Media_%04X", hidCode)
            case 4:
                name = HIDKeyTables.mouseButtonNamesByCode[hidCode] ?? String(format: "Mouse_%02X", hidCode)
            default:
                name = String(format: "Type%d_%02X", hidType, hidCode)
            }
            names.append(name)
        }

        return ShortcutSlot(
            slot: slot,
            empty: false,
            combo: names.joined(separator: "+"),
            count: count,
            decodeError: nil
        )
    }

    public static func encode(combo: String) throws -> [UInt8] {
        let parts = combo
            .split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        guard (1...3).contains(parts.count) else {
            throw NoirError.invalidInput("Shortcut combination must contain 1 to 3 keys.")
        }

        var actions: [(hidType: UInt8, hidCode: UInt16)] = []
        actions.reserveCapacity(parts.count)

        for part in parts {
            if let mod = HIDKeyTables.modifierCode(for: part) {
                actions.append((0, mod))
            } else if let key = HIDKeyTables.keyboardCode(for: part) {
                actions.append((1, key))
            } else if let media = HIDKeyTables.mediaCode(for: part) {
                actions.append((2, media))
            } else if let mouse = HIDKeyTables.mouseButtonCode(for: part) {
                actions.append((4, mouse))
            } else {
                throw NoirError.invalidInput("Unknown key '\(part)'.")
            }
        }

        let count = UInt8(actions.count * 2)
        var buf = [UInt8](repeating: 0xFF, count: 32)
        buf[0] = count

        var idx = 1
        for (hType, hCode) in actions {
            buf[idx] = 0x80 | (hType & 0x0F)
            buf[idx + 1] = UInt8(hCode & 0xFF)
            buf[idx + 2] = UInt8((hCode >> 8) & 0xFF)
            idx += 3
        }
        for (hType, hCode) in actions.reversed() {
            buf[idx] = 0x40 | (hType & 0x0F)
            buf[idx + 1] = UInt8(hCode & 0xFF)
            buf[idx + 2] = UInt8((hCode >> 8) & 0xFF)
            idx += 3
        }

        let chkOffset = 1 + Int(count) * 3
        let sum = buf[0..<chkOffset].reduce(0) { $0 + Int($1) }
        buf[chkOffset] = UInt8((0x55 - sum) & 0xFF)
        return buf
    }
}

public struct MacroEventDTO: Codable, Sendable, Hashable {
    public var step: Int?
    public var state: String
    public var type: String
    public var key: String?
    public var code: UInt16?
    public var delayMs: Int?

    public enum CodingKeys: String, CodingKey {
        case step
        case state
        case type
        case key
        case code
        case delayMs = "delay_ms"
    }

    public init(step: Int? = nil, state: String, type: String, key: String? = nil, code: UInt16? = nil, delayMs: Int? = nil) {
        self.step = step
        self.state = state
        self.type = type
        self.key = key
        self.code = code
        self.delayMs = delayMs
    }
}

public struct MacroExportDocument: Codable, Sendable, Hashable {
    public var slot: Int?
    public var name: String
    public var count: Int?
    public var events: [MacroEventDTO]

    public init(slot: Int? = nil, name: String, count: Int? = nil, events: [MacroEventDTO]) {
        self.slot = slot
        self.name = name
        self.count = count
        self.events = events
    }
}

public enum MacroCodec {
    public static func decodeHeader(slot: Int, bytes: [UInt8]) -> MacroSlot {
        guard bytes.count >= 32 else {
            return MacroSlot.emptySlot(slot)
        }
        let nameLen = Int(bytes[0])
        let count = bytes[31]
        let isEmpty = bytes.prefix(32).allSatisfy({ $0 == 0xFF }) || nameLen == 0xFF || !(2...70).contains(count)
        if isEmpty {
            return MacroSlot.emptySlot(slot)
        }
        let name: String
        if nameLen > 0 && nameLen <= 29 {
            let raw = Array(bytes[1..<(1 + nameLen)])
            name = String(bytes: raw, encoding: .ascii)?
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0")) ?? "Macro \(slot)"
        } else {
            name = "Macro \(slot)"
        }
        return MacroSlot(slot: slot, empty: false, name: name.isEmpty ? "Macro \(slot)" : name, count: count)
    }

    public static func decode(slot: Int, bytes: [UInt8]) throws -> MacroDetail? {
        guard bytes.count == 384 else {
            throw NoirError.invalidPayloadLength
        }
        if bytes.allSatisfy({ $0 == 0xFF }) {
            return nil
        }

        let header = decodeHeader(slot: slot, bytes: bytes)
        let count = bytes[31]
        guard (2...70).contains(count) else {
            return nil
        }

        let chkOffset = 32 + Int(count) * 5
        guard chkOffset < 384 else {
            throw NoirError.invalidPayloadLength
        }

        let sum = bytes[31..<chkOffset].reduce(0) { $0 + Int($1) }
        let expectedChk = UInt8((0x55 - sum) & 0xFF)
        guard bytes[chkOffset] == expectedChk else {
            throw NoirError.checksumMismatch(expected: expectedChk, actual: bytes[chkOffset])
        }

        var events: [MacroEvent] = []
        events.reserveCapacity(Int(count))

        for i in 0..<Int(count) {
            let off = 32 + i * 5
            let stByte = bytes[off]
            let hidCode = UInt16(bytes[off + 1]) | (UInt16(bytes[off + 2]) << 8)
            let delayMs = (UInt16(bytes[off + 3]) << 8) | UInt16(bytes[off + 4])
            let state = MacroEventState.from(bits: stByte)
            let hidType = MacroEventType.from(nibble: stByte)

            let keyName: String
            switch hidType {
            case .modify:
                keyName = HIDKeyTables.modifierNamesByCode[hidCode] ?? String(format: "0x%02X", hidCode)
            case .normal:
                keyName = (HIDKeyTables.keyboardNamesByCode[hidCode] ?? String(format: "0x%02X", hidCode)).uppercased()
            case .mouse:
                keyName = HIDKeyTables.mouseButtonNamesByCode[hidCode] ?? String(format: "0x%02X", hidCode)
            case .media:
                keyName = HIDKeyTables.mediaNamesByCode[hidCode] ?? String(format: "0x%04X", hidCode)
            default:
                keyName = String(format: "0x%04X", hidCode)
            }

            events.append(MacroEvent(
                step: i + 1,
                state: state,
                hidType: hidType,
                key: keyName,
                code: hidCode,
                delayMs: delayMs
            ))
        }

        return MacroDetail(slot: slot, name: header.name, events: events)
    }

    public static func encode(name: String, events: [MacroEvent]) throws -> [UInt8] {
        guard (2...70).contains(events.count) else {
            throw NoirError.invalidInput("Macro must contain between 2 and 70 events.")
        }

        let asciiBytes = Array(name.utf8).map { $0 < 0x80 ? $0 : UInt8(ascii: "?") }.prefix(29)
        var buf = [UInt8](repeating: 0xFF, count: 384)
        buf[0] = UInt8(asciiBytes.count)
        for (i, b) in asciiBytes.enumerated() {
            buf[1 + i] = b
        }
        if asciiBytes.count < 30 {
            for i in (1 + asciiBytes.count)..<31 {
                buf[i] = 0x00
            }
        }

        let count = events.count
        buf[31] = UInt8(count)

        for (i, ev) in events.enumerated() {
            let off = 32 + i * 5
            buf[off] = ev.state.stateBits | (ev.hidType.rawCode & 0x0F)
            buf[off + 1] = UInt8(ev.code & 0xFF)
            buf[off + 2] = UInt8((ev.code >> 8) & 0xFF)
            buf[off + 3] = UInt8((ev.delayMs >> 8) & 0xFF)
            buf[off + 4] = UInt8(ev.delayMs & 0xFF)
        }

        let chkOffset = 32 + count * 5
        let sum = buf[31..<chkOffset].reduce(0) { $0 + Int($1) }
        buf[chkOffset] = UInt8((0x55 - sum) & 0xFF)
        return buf
    }

    public static func encode(document: MacroExportDocument) throws -> [UInt8] {
        guard (2...70).contains(document.events.count) else {
            throw NoirError.invalidInput("Macro JSON must contain between 2 and 70 events.")
        }

        var resolved: [MacroEvent] = []
        resolved.reserveCapacity(document.events.count)

        for (idx, dto) in document.events.enumerated() {
            let stateStr = dto.state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let state: MacroEventState
            switch stateStr {
            case "down": state = .down
            case "up": state = .up
            case "null": state = .null
            default:
                throw NoirError.invalidInput("Invalid macro event state '\(dto.state)' at step \(idx + 1).")
            }

            var hidType = MacroEventType.from(string: dto.type) ?? .normal
            var code = dto.code ?? 0

            if code == 0 {
                let keyStr = (dto.key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if keyStr.isEmpty {
                    if hidType != .moveXY && state != .null {
                        throw NoirError.invalidInput("Missing key/code in macro event step \(idx + 1).")
                    }
                } else if let mod = HIDKeyTables.modifierCode(for: keyStr) {
                    hidType = .modify
                    code = mod
                } else if let k = HIDKeyTables.keyboardCode(for: keyStr) {
                    hidType = .normal
                    code = k
                } else if let m = HIDKeyTables.mouseButtonCode(for: keyStr) {
                    hidType = .mouse
                    code = m
                } else if let med = HIDKeyTables.mediaCode(for: keyStr) {
                    hidType = .media
                    code = med
                } else {
                    throw NoirError.invalidInput("Unrecognized key '\(keyStr)' in macro event step \(idx + 1).")
                }
            }

            let rawDelay = dto.delayMs ?? 10
            let clampedDelay = UInt16(max(0, min(65535, rawDelay)))
            resolved.append(MacroEvent(
                step: dto.step ?? (idx + 1),
                state: state,
                hidType: hidType,
                key: dto.key ?? "",
                code: code,
                delayMs: clampedDelay
            ))
        }

        return try encode(name: document.name, events: resolved)
    }

    public static func toExportDocument(_ detail: MacroDetail) -> MacroExportDocument {
        let dtos = detail.events.map { ev in
            MacroEventDTO(
                step: ev.step,
                state: ev.state.rawValue,
                type: ev.hidType.stringName,
                key: ev.key,
                code: ev.code,
                delayMs: Int(ev.delayMs)
            )
        }
        return MacroExportDocument(slot: detail.slot, name: detail.name, count: dtos.count, events: dtos)
    }
}

public enum FlashBackupCodec {
    public static func wrapBackup(_ flash: Data) throws -> Data {
        guard flash.count == NoirProtocol.maxFlashSize else {
            throw NoirError.invalidPayloadLength
        }
        var header = [UInt8](repeating: 0, count: NoirProtocol.officialHeaderSize)
        header.replaceSubrange(0..<NoirProtocol.officialCompanyHeader.count, with: NoirProtocol.officialCompanyHeader)
        header.replaceSubrange(32..<(32 + NoirProtocol.officialSensorHeader.count), with: NoirProtocol.officialSensorHeader)

        var out = Data(header)
        out.append(flash)
        return out
    }

    public static func unwrapAndValidateRestore(fileURL: URL) throws -> Data {
        let vals = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard vals.isRegularFile == true else {
            throw NoirError.invalidInput("Selected backup path is not a regular file.")
        }
        let validSizes = [NoirProtocol.maxFlashSize, NoirProtocol.maxFlashSize + NoirProtocol.officialHeaderSize]
        if let fileSize = vals.fileSize, !validSizes.contains(fileSize) {
            throw NoirError.invalidInput("Invalid backup size (\(fileSize) bytes). Expected 6,912 or 6,976 bytes.")
        }

        let raw = try Data(contentsOf: fileURL)
        let flashData: Data
        if raw.count == NoirProtocol.maxFlashSize + NoirProtocol.officialHeaderSize {
            let prefix = Array(raw.prefix(NoirProtocol.officialCompanyHeader.count))
            guard prefix == NoirProtocol.officialCompanyHeader else {
                throw NoirError.invalidInput("Unrecognized 64-byte backup header (expected 'Compx Inc').")
            }
            flashData = raw.dropFirst(NoirProtocol.officialHeaderSize)
        } else if raw.count == NoirProtocol.maxFlashSize {
            flashData = raw
        } else {
            throw NoirError.invalidInput("Invalid backup size (\(raw.count) bytes). Expected 6,912 or 6,976 bytes.")
        }

        let expectedRateChk = UInt8((0x55 - Int(flashData[flashData.startIndex])) & 0xFF)
        let actualRateChk = flashData[flashData.index(after: flashData.startIndex)]
        guard actualRateChk == expectedRateChk else {
            throw NoirError.checksumMismatch(expected: expectedRateChk, actual: actualRateChk)
        }
        return Data(flashData)
    }
}
