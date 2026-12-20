import Foundation

public enum NoirProtocol {
    public static let vid: UInt16 = 0x3554
    public static let pidWired: UInt16 = 0xF500
    public static let pidWireless: UInt16 = 0xF501

    public static let reportID: UInt8 = 0x08
    public static let packetLength: Int = 17
    public static let maxFlashSize: Int = 6912
    public static let officialHeaderSize: Int = 64
    public static let officialCompanyHeader = Array("Compx Inc".utf8)
    public static let officialSensorHeader = Array("3311".utf8)

    public enum UsbCommand: UInt8, Sendable {
        case pcDriverStatus = 0x02
        case deviceOnline = 0x03
        case batteryLevel = 0x04
        case dongleEnterPair = 0x05
        case getPairState = 0x06
        case writeFlash = 0x07
        case readFlash = 0x08
        case clearSetting = 0x09
        case statusChanged = 0x0A
        case getCurrentConfig = 0x0E
        case setCurrentConfig = 0x0F
        case readCidMid = 0x10
        case readVersion = 0x12
        case set4kDongleRgb = 0x14
        case get4kDongleRgb = 0x15
        case setLongRange = 0x16
        case getLongRange = 0x17
    }

    public enum FlashOffset: UInt16, Sendable {
        case reportRate = 0x00
        case maxDpi = 0x02
        case currentDpi = 0x04
        case xSpindown = 0x06
        case ySpindown = 0x08
        case silenceHeight = 0x0A
        case dpiPresets = 0x0C
        case dpiColors = 0x2C
        case dpiLed = 0x4C
        case keyMap = 0x60
        case ledBar = 0xA0
        case keyDebounce = 0xA9
        case motionSync = 0xAB
        case allLedOffTime = 0xAD
        case angleSnapping = 0xAF
        case rippleControl = 0xB1
        case moveOffLed = 0xB3
        case sensorCustomSleep = 0xB5
        case sensorSleepTime = 0xB7
        case sensorPowerMode = 0xB9
        case shortcuts = 0x100
        case macros = 0x300
    }

    public static let pollingRates: [(hz: UInt16, reg: UInt8)] = [
        (125, 0x08),
        (250, 0x04),
        (500, 0x02),
        (1000, 0x01),
        (2000, 0x10),
        (4000, 0x20),
    ]

    public static func pollingRateToReg(_ hz: UInt16) -> UInt8 {
        pollingRates.first(where: { $0.hz == hz })?.reg ?? 0x01
    }

    public static func regToPollingRate(_ reg: UInt8) -> UInt16 {
        pollingRates.first(where: { $0.reg == reg })?.hz ?? 1000
    }

    // PAW3311 register to DPI mapping
    public static let dpiTable: [(dpi: UInt32, reg: UInt8)] = [
        (200, 0x04),
        (400, 0x09),
        (600, 0x0E),
        (800, 0x12),
        (1000, 0x16),
        (1200, 0x1C),
        (1400, 0x20),
        (1600, 0x25),
        (1800, 0x2A),
        (2000, 0x30),
        (2400, 0x38),
        (2800, 0x42),
        (3200, 0x4B),
        (3600, 0x54),
        (4000, 0x5E),
        (4800, 0x71),
        (5000, 0x75),
        (6000, 0x8D),
        (6400, 0x96),
        (8000, 0xBC),
        (10000, 0xEB),
    ]

    public static func calcChecksum(_ buf16: [UInt8]) -> UInt8 {
        let sum = buf16.prefix(16).reduce(0) { $0 + Int($1) }
        return UInt8((0x55 - sum) & 0xFF)
    }

    public static func buildPacket(
        cmd: UsbCommand,
        status: UInt8 = 0x00,
        address: UInt16 = 0,
        data: [UInt8] = []
    ) -> [UInt8] {
        var pkt = [UInt8](repeating: 0, count: packetLength)
        pkt[0] = reportID
        pkt[1] = cmd.rawValue
        pkt[2] = status
        pkt[3] = UInt8((address >> 8) & 0xFF)
        pkt[4] = UInt8(address & 0xFF)
        let chunkLen = min(data.count, 10)
        pkt[5] = UInt8(chunkLen)
        if chunkLen > 0 {
            pkt.replaceSubrange(6..<(6 + chunkLen), with: data.prefix(chunkLen))
        }
        pkt[16] = calcChecksum(Array(pkt[0..<16]))
        return pkt
    }

    public static func dpiToReg(_ dpi: UInt32) -> UInt8 {
        if let exact = dpiTable.first(where: { $0.dpi == dpi }) {
            return exact.reg
        }
        let approx = Int((Double(dpi) * 0.02353).rounded())
        return UInt8(max(0x01, min(0xEB, approx)))
    }

    public static func regToDpi(_ reg: UInt8) -> UInt32 {
        if let exact = dpiTable.first(where: { $0.reg == reg }) {
            return exact.dpi
        }
        var bestDpi: UInt32 = 800
        var minDiff = Int.max
        for (dpi, tableReg) in dpiTable {
            let diff = abs(Int(tableReg) - Int(reg))
            if diff < minDiff {
                minDiff = diff
                bestDpi = dpi
            }
        }
        return bestDpi
    }

    public static func dpiBrightnessToReg(_ level: UInt8) -> UInt8 {
        switch level {
        case 1: return 16
        case 2: return 30
        case 3: return 60
        case 4: return 90
        case 5: return 128
        case 6: return 150
        case 7: return 180
        case 8: return 210
        case 9: return 230
        case 10: return 255
        default: return 128
        }
    }

    public static func regToDpiBrightness(_ raw: UInt8) -> UInt8 {
        switch raw {
        case 0...20: return 1
        case 21...45: return 2
        case 46...75: return 3
        case 76...110: return 4
        case 111...140: return 5
        case 141...165: return 6
        case 166...195: return 7
        case 196...220: return 8
        case 221...245: return 9
        default: return 10
        }
    }
}

public enum HIDKeyTables {
    public struct MediaEntry: Sendable, Hashable, Identifiable {
        public let id: UInt16
        public let key: String
        public let label: String
        public var code: UInt16 { id }
    }

    public struct KeyboardEntry: Sendable, Hashable, Identifiable {
        public let id: UInt16
        public let key: String
        public let label: String
        public var code: UInt16 { id }
    }

    public struct ModifierEntry: Sendable, Hashable, Identifiable {
        public let id: UInt16
        public let key: String
        public let label: String
        public var code: UInt16 { id }
    }

    public static let modifiers: [String: UInt16] = [
        "ctrl": 0x01, "lctrl": 0x01,
        "shift": 0x02, "lshift": 0x02,
        "alt": 0x04, "lalt": 0x04, "opt": 0x04, "option": 0x04,
        "win": 0x08, "lwin": 0x08, "cmd": 0x08, "gui": 0x08, "command": 0x08,
        "rctrl": 0x10,
        "rshift": 0x20,
        "ralt": 0x40, "ropt": 0x40,
        "rwin": 0x80, "rcmd": 0x80,
    ]

    public static let modifierEntries: [ModifierEntry] = [
        ModifierEntry(id: 0x01, key: "ctrl", label: "Ctrl"),
        ModifierEntry(id: 0x02, key: "shift", label: "Shift"),
        ModifierEntry(id: 0x04, key: "alt", label: "Alt / Option"),
        ModifierEntry(id: 0x08, key: "cmd", label: "Cmd / Win"),
        ModifierEntry(id: 0x10, key: "rctrl", label: "Right Ctrl"),
        ModifierEntry(id: 0x20, key: "rshift", label: "Right Shift"),
        ModifierEntry(id: 0x40, key: "ralt", label: "Right Alt"),
        ModifierEntry(id: 0x80, key: "rcmd", label: "Right Cmd"),
    ]

    public static let modifierNamesByCode: [UInt16: String] = [
        0x01: "Ctrl",
        0x02: "Shift",
        0x04: "Alt",
        0x08: "Win",
        0x10: "RCtrl",
        0x20: "RShift",
        0x40: "RAlt",
        0x80: "RWin",
    ]

    public static let keyboardEntries: [KeyboardEntry] = [
        KeyboardEntry(id: 0x04, key: "a", label: "A"),
        KeyboardEntry(id: 0x05, key: "b", label: "B"),
        KeyboardEntry(id: 0x06, key: "c", label: "C"),
        KeyboardEntry(id: 0x07, key: "d", label: "D"),
        KeyboardEntry(id: 0x08, key: "e", label: "E"),
        KeyboardEntry(id: 0x09, key: "f", label: "F"),
        KeyboardEntry(id: 0x0A, key: "g", label: "G"),
        KeyboardEntry(id: 0x0B, key: "h", label: "H"),
        KeyboardEntry(id: 0x0C, key: "i", label: "I"),
        KeyboardEntry(id: 0x0D, key: "j", label: "J"),
        KeyboardEntry(id: 0x0E, key: "k", label: "K"),
        KeyboardEntry(id: 0x0F, key: "l", label: "L"),
        KeyboardEntry(id: 0x10, key: "m", label: "M"),
        KeyboardEntry(id: 0x11, key: "n", label: "N"),
        KeyboardEntry(id: 0x12, key: "o", label: "O"),
        KeyboardEntry(id: 0x13, key: "p", label: "P"),
        KeyboardEntry(id: 0x14, key: "q", label: "Q"),
        KeyboardEntry(id: 0x15, key: "r", label: "R"),
        KeyboardEntry(id: 0x16, key: "s", label: "S"),
        KeyboardEntry(id: 0x17, key: "t", label: "T"),
        KeyboardEntry(id: 0x18, key: "u", label: "U"),
        KeyboardEntry(id: 0x19, key: "v", label: "V"),
        KeyboardEntry(id: 0x1A, key: "w", label: "W"),
        KeyboardEntry(id: 0x1B, key: "x", label: "X"),
        KeyboardEntry(id: 0x1C, key: "y", label: "Y"),
        KeyboardEntry(id: 0x1D, key: "z", label: "Z"),
        KeyboardEntry(id: 0x1E, key: "1", label: "1"),
        KeyboardEntry(id: 0x1F, key: "2", label: "2"),
        KeyboardEntry(id: 0x20, key: "3", label: "3"),
        KeyboardEntry(id: 0x21, key: "4", label: "4"),
        KeyboardEntry(id: 0x22, key: "5", label: "5"),
        KeyboardEntry(id: 0x23, key: "6", label: "6"),
        KeyboardEntry(id: 0x24, key: "7", label: "7"),
        KeyboardEntry(id: 0x25, key: "8", label: "8"),
        KeyboardEntry(id: 0x26, key: "9", label: "9"),
        KeyboardEntry(id: 0x27, key: "0", label: "0"),
        KeyboardEntry(id: 0x28, key: "enter", label: "Enter"),
        KeyboardEntry(id: 0x29, key: "esc", label: "Esc"),
        KeyboardEntry(id: 0x2A, key: "backspace", label: "Backspace"),
        KeyboardEntry(id: 0x2B, key: "tab", label: "Tab"),
        KeyboardEntry(id: 0x2C, key: "space", label: "Space"),
        KeyboardEntry(id: 0x2D, key: "-", label: "-"),
        KeyboardEntry(id: 0x2E, key: "=", label: "="),
        KeyboardEntry(id: 0x2F, key: "[", label: "["),
        KeyboardEntry(id: 0x30, key: "]", label: "]"),
        KeyboardEntry(id: 0x31, key: "\\", label: "\\"),
        KeyboardEntry(id: 0x33, key: ";", label: ";"),
        KeyboardEntry(id: 0x34, key: "'", label: "'"),
        KeyboardEntry(id: 0x35, key: "`", label: "`"),
        KeyboardEntry(id: 0x36, key: ",", label: ","),
        KeyboardEntry(id: 0x37, key: ".", label: "."),
        KeyboardEntry(id: 0x38, key: "/", label: "/"),
        KeyboardEntry(id: 0x39, key: "capslock", label: "Caps Lock"),
        KeyboardEntry(id: 0x3A, key: "f1", label: "F1"),
        KeyboardEntry(id: 0x3B, key: "f2", label: "F2"),
        KeyboardEntry(id: 0x3C, key: "f3", label: "F3"),
        KeyboardEntry(id: 0x3D, key: "f4", label: "F4"),
        KeyboardEntry(id: 0x3E, key: "f5", label: "F5"),
        KeyboardEntry(id: 0x3F, key: "f6", label: "F6"),
        KeyboardEntry(id: 0x40, key: "f7", label: "F7"),
        KeyboardEntry(id: 0x41, key: "f8", label: "F8"),
        KeyboardEntry(id: 0x42, key: "f9", label: "F9"),
        KeyboardEntry(id: 0x43, key: "f10", label: "F10"),
        KeyboardEntry(id: 0x44, key: "f11", label: "F11"),
        KeyboardEntry(id: 0x45, key: "f12", label: "F12"),
        KeyboardEntry(id: 0x46, key: "printscreen", label: "Print Screen"),
        KeyboardEntry(id: 0x47, key: "scrolllock", label: "Scroll Lock"),
        KeyboardEntry(id: 0x48, key: "pause", label: "Pause"),
        KeyboardEntry(id: 0x49, key: "insert", label: "Insert"),
        KeyboardEntry(id: 0x4A, key: "home", label: "Home"),
        KeyboardEntry(id: 0x4B, key: "pageup", label: "Page Up"),
        KeyboardEntry(id: 0x4C, key: "delete", label: "Delete"),
        KeyboardEntry(id: 0x4D, key: "end", label: "End"),
        KeyboardEntry(id: 0x4E, key: "pagedown", label: "Page Down"),
        KeyboardEntry(id: 0x4F, key: "right", label: "Right"),
        KeyboardEntry(id: 0x50, key: "left", label: "Left"),
        KeyboardEntry(id: 0x51, key: "down", label: "Down"),
        KeyboardEntry(id: 0x52, key: "up", label: "Up"),
    ]

    public static let keyboardAliases: [String: UInt16] = {
        var map = [String: UInt16]()
        for entry in keyboardEntries {
            map[entry.key] = entry.code
        }
        map["return"] = 0x28
        map["escape"] = 0x29
        map["del"] = 0x4C
        map["back"] = 0x2A
        return map
    }()

    public static let keyboardNamesByCode: [UInt16: String] = {
        var map = [UInt16: String]()
        for entry in keyboardEntries {
            map[entry.code] = entry.label
        }
        return map
    }()

    // All 18 consumer HID codes from Noir M1 Nex/Language/0-English.xml:254-271
    public static let mediaCodes: [MediaEntry] = [
        MediaEntry(id: 0x00CD, key: "play_pause", label: "Play / Pause"),
        MediaEntry(id: 0x00B5, key: "next", label: "Next Track"),
        MediaEntry(id: 0x00B6, key: "prev", label: "Previous Track"),
        MediaEntry(id: 0x00B7, key: "stop", label: "Stop Media"),
        MediaEntry(id: 0x00E2, key: "mute", label: "Mute"),
        MediaEntry(id: 0x00E9, key: "vol_up", label: "Volume Up"),
        MediaEntry(id: 0x00EA, key: "vol_down", label: "Volume Down"),
        MediaEntry(id: 0x0183, key: "media_player", label: "Media Player"),
        MediaEntry(id: 0x018A, key: "email", label: "Email"),
        MediaEntry(id: 0x0192, key: "calc", label: "Calculator"),
        MediaEntry(id: 0x0194, key: "my_computer", label: "My Computer"),
        MediaEntry(id: 0x0223, key: "home_page", label: "Home Page"),
        MediaEntry(id: 0x0221, key: "search", label: "Search"),
        MediaEntry(id: 0x0225, key: "web_forward", label: "Web Forward"),
        MediaEntry(id: 0x0224, key: "web_back", label: "Web Back"),
        MediaEntry(id: 0x0226, key: "web_stop", label: "Web Stop"),
        MediaEntry(id: 0x0227, key: "refresh", label: "Web Refresh"),
        MediaEntry(id: 0x022A, key: "favorites", label: "Favorites"),
    ]

    public static let mediaAliases: [String: UInt16] = {
        var map = [String: UInt16]()
        for entry in mediaCodes {
            map[entry.key] = entry.code
            map[entry.label.lowercased()] = entry.code
        }
        return map
    }()

    public static let mediaNamesByCode: [UInt16: String] = {
        var map = [UInt16: String]()
        for entry in mediaCodes {
            map[entry.code] = entry.label
        }
        return map
    }()

    public static let mouseButtons: [String: UInt16] = [
        "left": 0x01,
        "right": 0x02,
        "middle": 0x04,
        "back": 0x08,
        "forward": 0x10,
    ]

    public static let mouseButtonNamesByCode: [UInt16: String] = [
        0x01: "Left Click",
        0x02: "Right Click",
        0x04: "Middle Click",
        0x08: "Back",
        0x10: "Forward",
    ]

    public static func modifierCode(for name: String) -> UInt16? {
        modifiers[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    public static func keyboardCode(for name: String) -> UInt16? {
        keyboardAliases[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    public static func mediaCode(for name: String) -> UInt16? {
        mediaAliases[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    public static func mouseButtonCode(for name: String) -> UInt16? {
        mouseButtons[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }
}
