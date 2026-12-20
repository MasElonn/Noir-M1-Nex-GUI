import Foundation

public struct RGBColor: Sendable, Hashable, Codable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct DpiStage: Sendable, Hashable, Codable, Identifiable {
    public let id: Int // 0...7
    public var dpi: UInt32
    public var color: RGBColor
    public var enabled: Bool

    public init(id: Int, dpi: UInt32, color: RGBColor, enabled: Bool) {
        self.id = id
        self.dpi = dpi
        self.color = color
        self.enabled = enabled
    }
}

public struct DpiLedConfig: Sendable, Hashable, Codable {
    public var mode: UInt8 // 0=Off, 1=Static, 2=Breathing
    public var brightness: UInt8 // 1...10
    public var speed: UInt8 // 1...5
    public var enabled: Bool

    public init(mode: UInt8, brightness: UInt8, speed: UInt8, enabled: Bool) {
        self.mode = mode
        self.brightness = brightness
        self.speed = speed
        self.enabled = enabled
    }

    public static func parse(flashSlice data: [UInt8]) -> DpiLedConfig {
        let m = data.count > 0 ? data[0] : 1
        let b = data.count > 2 ? NoirProtocol.regToDpiBrightness(data[2]) : 10
        let s = data.count > 4 ? max(1, min(5, data[4])) : 3
        let en = data.count > 6 ? (data[6] != 0) : (m > 0)
        return DpiLedConfig(mode: m, brightness: b, speed: s, enabled: en)
    }

    public func encodedPayload() -> [UInt8] {
        let bVal = NoirProtocol.dpiBrightnessToReg(brightness)
        let enVal: UInt8 = mode > 0 ? 0x01 : 0x00
        return [
            mode, UInt8((0x55 - Int(mode)) & 0xFF),
            bVal, UInt8((0x55 - Int(bVal)) & 0xFF),
            speed, UInt8((0x55 - Int(speed)) & 0xFF),
            enVal, UInt8((0x55 - Int(enVal)) & 0xFF),
        ]
    }
}

public struct LedBarConfig: Sendable, Hashable, Codable {
    // 0=Off, 1=Rainbow Moving, 2=Static, 3=Rainbow Fixed, 4=Neon, 5=Rainbow Flicker, 6=Colorful Fixed
    public var mode: UInt8
    public var color: RGBColor
    public var speed: UInt8 // 1...10
    public var brightness: UInt8 // 0...10
    public var enabled: Bool

    public var effectiveMode: UInt8 {
        enabled ? mode : 0
    }

    public init(mode: UInt8, color: RGBColor, speed: UInt8, brightness: UInt8, enabled: Bool) {
        self.mode = mode
        self.color = color
        self.speed = speed
        self.brightness = brightness
        self.enabled = enabled
    }

    public static func parse(flashSlice data: [UInt8]) -> LedBarConfig {
        let m = data.count > 0 ? data[0] : 1
        let c = data.count > 3 ? RGBColor(r: data[1], g: data[2], b: data[3]) : RGBColor(r: 0, g: 0, b: 0)
        let s = data.count > 4 ? max(1, min(10, data[4])) : 5
        let b = data.count > 5 ? min(10, data[5]) : 7
        let en = data.count > 7 ? (data[7] != 0) : (m > 0)
        return LedBarConfig(mode: m, color: c, speed: s, brightness: b, enabled: en)
    }

    public func encodedPayload() -> [UInt8] {
        let enVal: UInt8 = mode > 0 ? 0x01 : 0x00
        let sum = Int(mode) + Int(color.r) + Int(color.g) + Int(color.b) + Int(speed) + Int(brightness)
        let chk1 = UInt8((0x55 - sum) & 0xFF)
        let chk2 = UInt8((0x55 - Int(enVal)) & 0xFF)
        return [mode, color.r, color.g, color.b, speed, brightness, chk1, enVal, chk2]
    }
}

public enum MouseButtonCode: UInt8, Sendable, CaseIterable, Codable, Identifiable {
    case left = 0x01
    case right = 0x02
    case middle = 0x04
    case back = 0x08
    case forward = 0x10

    public var id: UInt8 { rawValue }

    public var label: String {
        switch self {
        case .left: return "Left Click"
        case .right: return "Right Click"
        case .middle: return "Middle Click"
        case .back: return "Back (Side 1)"
        case .forward: return "Forward (Side 2)"
        }
    }
}

public enum DpiKeyAction: UInt8, Sendable, CaseIterable, Codable, Identifiable {
    case loop = 0x01
    case up = 0x02
    case down = 0x03

    public var id: UInt8 { rawValue }

    public var label: String {
        switch self {
        case .loop: return "DPI Cycle (Loop)"
        case .up: return "DPI +"
        case .down: return "DPI -"
        }
    }
}

public enum ScrollDirection: UInt8, Sendable, CaseIterable, Codable, Identifiable {
    case first = 0x01 // Left or Up
    case second = 0x02 // Right or Down

    public var id: UInt8 { rawValue }

    public static var left: ScrollDirection { .first }
    public static var right: ScrollDirection { .second }
    public static var up: ScrollDirection { .first }
    public static var down: ScrollDirection { .second }
}

public enum KeyAction: Sendable, Hashable, Codable {
    case disabled
    case mouse(MouseButtonCode)
    case dpi(DpiKeyAction)
    case scrollHorizontal(ScrollDirection)
    case scrollVertical(ScrollDirection)
    case fire(intervalMs: UInt8, burstCount: UInt8)
    case shortcut
    case media(UInt16)
    case macro(slot: UInt8, repeatCount: UInt8)
    case pollingRateSwitch
    case rgbLampToggle(modeParam: UInt8)
    case profileSwitch
    case dpiLock(dpi: UInt32)
    case custom(keyType: UInt8, param1: UInt8, param2: UInt8)

    public func encodeBytes() -> (type: UInt8, p1: UInt8, p2: UInt8) {
        switch self {
        case .disabled:
            return (0x00, 0x00, 0x00)
        case .mouse(let btn):
            return (0x01, btn.rawValue, 0x00)
        case .dpi(let action):
            return (0x02, action.rawValue, 0x00)
        case .scrollHorizontal(let dir):
            return (0x03, dir.rawValue, 0x00)
        case .scrollVertical(let dir):
            return (0x0B, dir.rawValue, 0x00)
        case .fire(let intervalMs, let burstCount):
            let clampedInterval = max(10, intervalMs)
            let clampedBurst = min(3, burstCount)
            return (0x04, clampedInterval, clampedBurst)
        case .shortcut:
            return (0x05, 0x00, 0x00)
        case .media(let code):
            let safeCode = code == 0 ? 0x00CD : code
            return (0x05, UInt8(safeCode & 0xFF), UInt8((safeCode >> 8) & 0xFF))
        case .macro(let slot, let repeatCount):
            let clampedSlot = max(UInt8(1), min(UInt8(16), slot))
            return (0x06, clampedSlot - 1, repeatCount)
        case .pollingRateSwitch:
            return (0x07, 0x00, 0x00)
        case .rgbLampToggle(let modeParam):
            return (0x08, modeParam, 0x00)
        case .profileSwitch:
            return (0x09, 0x00, 0x00)
        case .dpiLock(let dpi):
            return (0x0A, NoirProtocol.dpiToReg(dpi), 0x00)
        case .custom(let keyType, let param1, let param2):
            return (keyType, param1, param2)
        }
    }

    public static func decode(type: UInt8, param1: UInt8, param2: UInt8) -> KeyAction {
        switch type {
        case 0x00:
            return param1 == 0 && param2 == 0 ? .disabled : .custom(keyType: type, param1: param1, param2: param2)
        case 0x01:
            if let btn = MouseButtonCode(rawValue: param1), param2 == 0 {
                return .mouse(btn)
            }
            return .custom(keyType: type, param1: param1, param2: param2)
        case 0x02:
            if let dpi = DpiKeyAction(rawValue: param1), param2 == 0 {
                return .dpi(dpi)
            }
            return .custom(keyType: type, param1: param1, param2: param2)
        case 0x03:
            if let dir = ScrollDirection(rawValue: param1), param2 == 0 {
                return .scrollHorizontal(dir)
            }
            return .custom(keyType: type, param1: param1, param2: param2)
        case 0x0B:
            if let dir = ScrollDirection(rawValue: param1), param2 == 0 {
                return .scrollVertical(dir)
            }
            return .custom(keyType: type, param1: param1, param2: param2)
        case 0x04:
            return .fire(intervalMs: param1, burstCount: param2)
        case 0x05:
            let code = UInt16(param1) | (UInt16(param2) << 8)
            return code == 0 ? .shortcut : .media(code)
        case 0x06:
            if param1 < 16 {
                return .macro(slot: param1 + 1, repeatCount: param2)
            }
            return .custom(keyType: type, param1: param1, param2: param2)
        case 0x07:
            return param1 == 0 && param2 == 0 ? .pollingRateSwitch : .custom(keyType: type, param1: param1, param2: param2)
        case 0x08:
            return param2 == 0 ? .rgbLampToggle(modeParam: param1) : .custom(keyType: type, param1: param1, param2: param2)
        case 0x09:
            return param1 == 0 && param2 == 0 ? .profileSwitch : .custom(keyType: type, param1: param1, param2: param2)
        case 0x0A:
            return param2 == 0 ? .dpiLock(dpi: NoirProtocol.regToDpi(param1)) : .custom(keyType: type, param1: param1, param2: param2)
        default:
            return .custom(keyType: type, param1: param1, param2: param2)
        }
    }

    public func summary(buttonNumber: Int) -> String {
        switch self {
        case .disabled:
            return "Disabled"
        case .mouse(let btn):
            return btn.label
        case .dpi(let dpi):
            return dpi.label
        case .scrollHorizontal(let dir):
            return dir == .first ? "Scroll Left" : "Scroll Right"
        case .scrollVertical(let dir):
            return dir == .first ? "Scroll Up" : "Scroll Down"
        case .fire(let interval, let burst):
            if burst == 0 {
                return "Fire Key (\(interval) ms, hold)"
            }
            return "Fire Key (\(interval) ms, \(burst)x)"
        case .shortcut:
            return "Shortcut Slot \(buttonNumber)"
        case .media(let code):
            return HIDKeyTables.mediaNamesByCode[code] ?? String(format: "Media 0x%04X", code)
        case .macro(let slot, let repeatCount):
            return "Macro Slot \(slot) (Repeat \(repeatCount)x)"
        case .pollingRateSwitch:
            return "Polling Rate Switch"
        case .rgbLampToggle(let param):
            switch param {
            case 0x00: return "All Lights On/Off"
            case 0x03: return "Light Strip On/Off"
            case 0x04: return "Cycle Light Effects"
            default: return String(format: "RGB Light Toggle (0x%02X)", param)
            }
        case .profileSwitch:
            return "Profile Switch (1–4)"
        case .dpiLock(let dpi):
            return "DPI Lock (\(dpi) DPI)"
        case .custom(let t, let p1, let p2):
            return String(format: "Custom (0x%02X: %02X %02X)", t, p1, p2)
        }
    }
}

public struct KeyBinding: Sendable, Hashable, Codable, Identifiable {
    public let keyNum: UInt8 // 1...16
    public var action: KeyAction

    public var id: UInt8 { keyNum }

    public init(keyNum: UInt8, action: KeyAction) {
        self.keyNum = keyNum
        self.action = action
    }

    public func encodedChunk() -> [UInt8] {
        let (t, p1, p2) = action.encodeBytes()
        let chk = UInt8((0x55 - (Int(t) + Int(p1) + Int(p2))) & 0xFF)
        return [t, p1, p2, chk]
    }

    public static func defaultAction(forButton keyNum: UInt8) -> KeyAction {
        switch keyNum {
        case 1: return .mouse(.left)
        case 2: return .mouse(.right)
        case 3: return .mouse(.middle)
        case 4: return .mouse(.back)
        case 5: return .mouse(.forward)
        case 6: return .dpi(.loop)
        case 7: return .dpi(.up)
        case 8: return .dpi(.down)
        case 9: return .pollingRateSwitch
        case 10: return .rgbLampToggle(modeParam: 0x04)
        case 11: return .dpiLock(dpi: NoirProtocol.regToDpi(0x04))
        case 12: return .fire(intervalMs: 10, burstCount: 3)
        case 13: return .rgbLampToggle(modeParam: 0x00)
        default: return .disabled
        }
    }
}

public struct MouseConfig: Sendable, Hashable, Codable {
    public var pollingRate: UInt16
    public var maxDpiStages: UInt8 // 0...7 representing 1...8 stages
    public var activeDpiStage: UInt8 // 0...7
    public var lodMm: UInt8 // 1 or 2
    public var debounceMs: UInt8 // 0...12
    public var motionSync: Bool
    public var angleSnapping: Bool
    public var rippleControl: Bool
    public var powerModeHP: Bool
    public var idleLightsOffUnits: UInt8 // 10-second register ticks
    public var moveOffLed: Bool
    public var sensorSleepUnits: UInt8 // 10-second register ticks
    public var dpiStages: [DpiStage] // count 8
    public var dpiLed: DpiLedConfig
    public var ledBar: LedBarConfig
    public var keys: [KeyBinding] // count 16

    public static var defaultConfig: MouseConfig {
        let defaultDpis: [UInt32] = [600, 800, 1200, 2000, 3200, 5000, 6000, 6000]
        let defaultColors: [RGBColor] = [
            RGBColor(r: 255, g: 0, b: 0),
            RGBColor(r: 0, g: 0, b: 255),
            RGBColor(r: 0, g: 255, b: 0),
            RGBColor(r: 255, g: 128, b: 0),
            RGBColor(r: 0, g: 255, b: 255),
            RGBColor(r: 15, g: 240, b: 172),
            RGBColor(r: 255, g: 255, b: 255),
            RGBColor(r: 125, g: 125, b: 255),
        ]
        let stages = (0..<8).map { idx in
            DpiStage(id: idx, dpi: defaultDpis[idx], color: defaultColors[idx], enabled: true)
        }
        let keys = (1...16).map { k in
            let num = UInt8(k)
            return KeyBinding(keyNum: num, action: KeyBinding.defaultAction(forButton: num))
        }
        return MouseConfig(
            pollingRate: 1000,
            maxDpiStages: 7,
            activeDpiStage: 0,
            lodMm: 1,
            debounceMs: 8,
            motionSync: false,
            angleSnapping: false,
            rippleControl: false,
            powerModeHP: false,
            idleLightsOffUnits: 6, // 1 min
            moveOffLed: false,
            sensorSleepUnits: 3, // 30 sec
            dpiStages: stages,
            dpiLed: DpiLedConfig(mode: 1, brightness: 10, speed: 3, enabled: true),
            ledBar: LedBarConfig(mode: 1, color: RGBColor(r: 255, g: 0, b: 255), speed: 7, brightness: 9, enabled: false),
            keys: keys
        )
    }

    public static func parse(fromFlash data: [UInt8]) throws -> MouseConfig {
        guard data.count >= 192 else {
            throw NoirError.invalidPayloadLength
        }

        let pollingRate = NoirProtocol.regToPollingRate(data[0])
        let maxDpiStages = min(7, data[0x02])
        let activeDpiStage = min(7, data[0x04])
        let lodMm: UInt8 = data[0x0A] == 0 ? 1 : 2

        let dpiStages: [DpiStage] = (0..<8).map { i in
            let pOff = 0x0C + i * 4
            let cOff = 0x2C + i * 4
            return DpiStage(
                id: i,
                dpi: NoirProtocol.regToDpi(data[pOff]),
                color: RGBColor(r: data[cOff], g: data[cOff + 1], b: data[cOff + 2]),
                enabled: UInt8(i) <= maxDpiStages
            )
        }

        let dpiLed = DpiLedConfig.parse(flashSlice: Array(data[0x4C..<0x54]))
        let ledBar = LedBarConfig.parse(flashSlice: Array(data[0xA0..<0xA9]))

        let debounceMs = min(12, data[0xA9])
        let motionSync = data[0xAB] != 0
        let idleLightsOffUnits = data[0xAD]
        let angleSnapping = data[0xAF] != 0
        let rippleControl = data[0xB1] != 0
        let moveOffLed = data[0xB3] != 0
        let sensorSleepUnits = data[0xB7]
        let powerModeHP = data[0xB9] == 1

        let keys: [KeyBinding] = (0..<16).map { k in
            let kOff = 0x60 + k * 4
            let action = KeyAction.decode(type: data[kOff], param1: data[kOff + 1], param2: data[kOff + 2])
            return KeyBinding(keyNum: UInt8(k + 1), action: action)
        }

        return MouseConfig(
            pollingRate: pollingRate,
            maxDpiStages: maxDpiStages,
            activeDpiStage: activeDpiStage,
            lodMm: lodMm,
            debounceMs: debounceMs,
            motionSync: motionSync,
            angleSnapping: angleSnapping,
            rippleControl: rippleControl,
            powerModeHP: powerModeHP,
            idleLightsOffUnits: idleLightsOffUnits,
            moveOffLed: moveOffLed,
            sensorSleepUnits: sensorSleepUnits,
            dpiStages: dpiStages,
            dpiLed: dpiLed,
            ledBar: ledBar,
            keys: keys
        )
    }

    public func encodeFlashSlices(differingFrom baseline: MouseConfig? = nil) -> [(address: UInt16, data: [UInt8])] {
        let records = encodeAllAlignedFlashRecords()
        guard let baseline else { return records }
        let baselineRecords = baseline.encodeAllAlignedFlashRecords()
        return zip(records, baselineRecords).compactMap { target, current in
            target.data == current.data ? nil : target
        }
    }

    private func encodeAllAlignedFlashRecords() -> [(address: UInt16, data: [UInt8])] {
        let rateReg = NoirProtocol.pollingRateToReg(pollingRate)
        let rateChk = UInt8((0x55 - Int(rateReg)) & 0xFF)
        let maxDpi = min(7, maxDpiStages)
        let maxChk = UInt8((0x55 - Int(maxDpi)) & 0xFF)
        let actDpi = min(maxDpi, activeDpiStage)
        let actChk = UInt8((0x55 - Int(actDpi)) & 0xFF)

        let lodReg: UInt8 = lodMm == 2 ? 0x01 : 0x00
        let lodChk = UInt8((0x55 - Int(lodReg)) & 0xFF)

        var records: [(address: UInt16, data: [UInt8])] = [
            (NoirProtocol.FlashOffset.reportRate.rawValue, [rateReg, rateChk]),
            (NoirProtocol.FlashOffset.maxDpi.rawValue, [maxDpi, maxChk]),
            (NoirProtocol.FlashOffset.currentDpi.rawValue, [actDpi, actChk]),
            (NoirProtocol.FlashOffset.silenceHeight.rawValue, [lodReg, lodChk]),
        ]

        for i in 0..<8 {
            let stage = i < dpiStages.count ? dpiStages[i] : MouseConfig.defaultConfig.dpiStages[i]
            let reg = NoirProtocol.dpiToReg(stage.dpi)
            let pChk = UInt8((0x55 - Int(reg) * 2) & 0xFF)
            records.append((NoirProtocol.FlashOffset.dpiPresets.rawValue + UInt16(i * 4), [reg, reg, 0x00, pChk]))
        }

        for i in 0..<8 {
            let stage = i < dpiStages.count ? dpiStages[i] : MouseConfig.defaultConfig.dpiStages[i]
            let c = stage.color
            let cChk = UInt8((0x55 - (Int(c.r) + Int(c.g) + Int(c.b))) & 0xFF)
            records.append((NoirProtocol.FlashOffset.dpiColors.rawValue + UInt16(i * 4), [c.r, c.g, c.b, cChk]))
        }

        var normalizedLed = dpiLed
        normalizedLed.enabled = normalizedLed.mode > 0
        records.append((NoirProtocol.FlashOffset.dpiLed.rawValue, normalizedLed.encodedPayload()))

        for k in 0..<16 {
            let binding = k < keys.count
                ? keys[k]
                : KeyBinding(keyNum: UInt8(k + 1), action: KeyBinding.defaultAction(forButton: UInt8(k + 1)))
            records.append((NoirProtocol.FlashOffset.keyMap.rawValue + UInt16(k * 4), binding.encodedChunk()))
        }

        let deb = min(12, debounceMs)
        let debChk = UInt8((0x55 - Int(deb)) & 0xFF)
        let ms: UInt8 = motionSync ? 0x01 : 0x00
        let msChk = UInt8((0x55 - Int(ms)) & 0xFF)
        let idle = max(1, idleLightsOffUnits)
        let idleChk = UInt8((0x55 - Int(idle)) & 0xFF)
        let ang: UInt8 = angleSnapping ? 0x01 : 0x00
        let angChk = UInt8((0x55 - Int(ang)) & 0xFF)
        let rip: UInt8 = rippleControl ? 0x01 : 0x00
        let ripChk = UInt8((0x55 - Int(rip)) & 0xFF)
        let mov: UInt8 = moveOffLed ? 0x01 : 0x00
        let movChk = UInt8((0x55 - Int(mov)) & 0xFF)
        let slp = max(1, sensorSleepUnits)
        let slpChk = UInt8((0x55 - Int(slp)) & 0xFF)
        let pwr: UInt8 = powerModeHP ? 0x01 : 0x00
        let pwrChk = UInt8((0x55 - Int(pwr)) & 0xFF)

        records.append((NoirProtocol.FlashOffset.keyDebounce.rawValue, [deb, debChk]))
        records.append((NoirProtocol.FlashOffset.motionSync.rawValue, [ms, msChk]))
        records.append((NoirProtocol.FlashOffset.allLedOffTime.rawValue, [idle, idleChk]))
        records.append((NoirProtocol.FlashOffset.angleSnapping.rawValue, [ang, angChk]))
        records.append((NoirProtocol.FlashOffset.rippleControl.rawValue, [rip, ripChk]))
        records.append((NoirProtocol.FlashOffset.moveOffLed.rawValue, [mov, movChk]))
        records.append((NoirProtocol.FlashOffset.sensorSleepTime.rawValue, [slp, slpChk]))
        records.append((NoirProtocol.FlashOffset.sensorPowerMode.rawValue, [pwr, pwrChk]))

        return records
    }

    public func matchesCoreHardwareSettings(_ other: MouseConfig) -> Bool {
        pollingRate == other.pollingRate &&
        maxDpiStages == other.maxDpiStages &&
        activeDpiStage == other.activeDpiStage &&
        lodMm == other.lodMm &&
        debounceMs == other.debounceMs &&
        motionSync == other.motionSync &&
        angleSnapping == other.angleSnapping &&
        rippleControl == other.rippleControl &&
        powerModeHP == other.powerModeHP &&
        idleLightsOffUnits == other.idleLightsOffUnits &&
        moveOffLed == other.moveOffLed &&
        sensorSleepUnits == other.sensorSleepUnits &&
        (0..<8).allSatisfy { idx in
            let a = idx < dpiStages.count ? dpiStages[idx] : nil
            let b = idx < other.dpiStages.count ? other.dpiStages[idx] : nil
            return a?.dpi == b?.dpi && a?.color == b?.color
        } &&
        dpiLed == other.dpiLed &&
        keys == other.keys
    }
}

public struct HostProfilesData: Sendable, Hashable, Codable {
    public var activeProfile: UInt8 // 0...3
    public var customizedProfiles: [Int: MouseConfig]

    public init(activeProfile: UInt8 = 0, customizedProfiles: [Int: MouseConfig] = [:]) {
        self.activeProfile = min(3, activeProfile)
        self.customizedProfiles = customizedProfiles
    }
}

public struct BatteryInfo: Sendable, Hashable, Codable {
    public var level: UInt8
    public var isCharging: Bool
    public var voltageMv: UInt16

    public init(level: UInt8 = 0, isCharging: Bool = false, voltageMv: UInt16 = 0) {
        self.level = level
        self.isCharging = isCharging
        self.voltageMv = voltageMv
    }
}

public struct DongleRgbInfo: Sendable, Hashable, Codable {
    public var mode: UInt8
    public var modeName: String
    public var color1: RGBColor
    public var color2: RGBColor
    public var color3: RGBColor

    public init(
        mode: UInt8 = 0,
        modeName: String = "Off",
        color1: RGBColor = RGBColor(r: 0, g: 0, b: 0),
        color2: RGBColor = RGBColor(r: 0, g: 0, b: 0),
        color3: RGBColor = RGBColor(r: 0, g: 0, b: 0)
    ) {
        self.mode = mode
        self.modeName = modeName
        self.color1 = color1
        self.color2 = color2
        self.color3 = color3
    }

    public static func name(forMode mode: UInt8) -> String {
        switch mode {
        case 0: return "Off"
        case 1: return "Connection & Rate"
        case 2: return "Battery Level"
        case 3: return "Low Battery Warning Only"
        default: return "Custom (\(mode))"
        }
    }
}

public struct DeviceStatus: Sendable, Hashable, Codable {
    public var battery: BatteryInfo
    public var version: String
    public var cid: UInt8
    public var mid: UInt8
    public var profile: UInt8 // 0...3
    public var longRange: Bool
    public var dongleRgb: DongleRgbInfo
    public var pairStatus: UInt8
    public var isWired: Bool

    public init(
        battery: BatteryInfo = BatteryInfo(),
        version: String = "Unknown",
        cid: UInt8 = 0,
        mid: UInt8 = 0,
        profile: UInt8 = 0,
        longRange: Bool = false,
        dongleRgb: DongleRgbInfo = DongleRgbInfo(),
        pairStatus: UInt8 = 0,
        isWired: Bool = false
    ) {
        self.battery = battery
        self.version = version
        self.cid = cid
        self.mid = mid
        self.profile = profile
        self.longRange = longRange
        self.dongleRgb = dongleRgb
        self.pairStatus = pairStatus
        self.isWired = isWired
    }
}

public struct ShortcutSlot: Sendable, Hashable, Codable, Identifiable {
    public let slot: Int // 1...16
    public var empty: Bool
    public var combo: String
    public var count: UInt8
    public var decodeError: String?

    public var id: Int { slot }

    public init(slot: Int, empty: Bool, combo: String, count: UInt8, decodeError: String? = nil) {
        self.slot = slot
        self.empty = empty
        self.combo = combo
        self.count = count
        self.decodeError = decodeError
    }

    public static func emptySlot(_ slot: Int) -> ShortcutSlot {
        ShortcutSlot(slot: slot, empty: true, combo: "(Empty)", count: 0, decodeError: nil)
    }
}

public struct MacroSlot: Sendable, Hashable, Codable, Identifiable {
    public let slot: Int // 1...16
    public var empty: Bool
    public var name: String
    public var count: UInt8

    public var id: Int { slot }

    public init(slot: Int, empty: Bool, name: String, count: UInt8) {
        self.slot = slot
        self.empty = empty
        self.name = name
        self.count = count
    }

    public static func emptySlot(_ slot: Int) -> MacroSlot {
        MacroSlot(slot: slot, empty: true, name: "(Empty)", count: 0)
    }
}

public enum MacroEventState: String, Sendable, Hashable, Codable {
    case down
    case up
    case null

    public var stateBits: UInt8 {
        switch self {
        case .down: return 0x80
        case .up: return 0x40
        case .null: return 0x00
        }
    }

    public static func from(bits: UInt8) -> MacroEventState {
        switch (bits >> 6) & 0x03 {
        case 2: return .down
        case 1: return .up
        default: return .null
        }
    }
}

public enum MacroEventType: Sendable, Hashable, Codable {
    case modify
    case normal
    case media
    case power
    case mouse
    case moveXY
    case unknown(UInt8)

    public var rawCode: UInt8 {
        switch self {
        case .modify: return 0
        case .normal: return 1
        case .media: return 2
        case .power: return 3
        case .mouse: return 4
        case .moveXY: return 5
        case .unknown(let code): return code & 0x0F
        }
    }

    public var stringName: String {
        switch self {
        case .modify: return "modify"
        case .normal: return "normal"
        case .media: return "media"
        case .power: return "power"
        case .mouse: return "mouse"
        case .moveXY: return "move_xy"
        case .unknown(let code): return "type_\(code)"
        }
    }

    public static func from(nibble: UInt8) -> MacroEventType {
        switch nibble & 0x0F {
        case 0: return .modify
        case 1: return .normal
        case 2: return .media
        case 3: return .power
        case 4: return .mouse
        case 5: return .moveXY
        case let other: return .unknown(other)
        }
    }

    public static func from(string: String) -> MacroEventType? {
        switch string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "modify": return .modify
        case "normal": return .normal
        case "media": return .media
        case "power": return .power
        case "mouse": return .mouse
        case "move_xy": return .moveXY
        default: return nil
        }
    }
}

public struct MacroEvent: Sendable, Hashable, Identifiable {
    public let step: Int
    public var state: MacroEventState
    public var hidType: MacroEventType
    public var key: String
    public var code: UInt16
    public var delayMs: UInt16

    public var id: Int { step }

    public init(step: Int, state: MacroEventState, hidType: MacroEventType, key: String, code: UInt16, delayMs: UInt16) {
        self.step = step
        self.state = state
        self.hidType = hidType
        self.key = key
        self.code = code
        self.delayMs = delayMs
    }
}

public struct MacroDetail: Sendable, Hashable {
    public let slot: Int
    public let name: String
    public let events: [MacroEvent]

    public init(slot: Int, name: String, events: [MacroEvent]) {
        self.slot = slot
        self.name = name
        self.events = events
    }
}

public struct DeviceRefreshSnapshot: Sendable, Hashable {
    public var status: DeviceStatus
    public var config: MouseConfig
    public var shortcuts: [ShortcutSlot]
    public var macros: [MacroSlot]

    public init(status: DeviceStatus, config: MouseConfig, shortcuts: [ShortcutSlot], macros: [MacroSlot]) {
        self.status = status
        self.config = config
        self.shortcuts = shortcuts
        self.macros = macros
    }
}

public struct PacketLogEntry: Sendable, Hashable, Identifiable {
    public enum Direction: String, Sendable, Hashable {
        case tx = "TX"
        case rx = "RX"
    }

    public let id: UUID
    public let timestamp: Date
    public let direction: Direction
    public let command: UInt8
    public let bytes: [UInt8]
    public let note: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        direction: Direction,
        command: UInt8,
        bytes: [UInt8],
        note: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.direction = direction
        self.command = command
        self.bytes = bytes
        self.note = note
    }

    public var hexString: String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

public enum ExclusiveOperation: String, Sendable, Hashable {
    case backup = "Backing up onboard flash…"
    case restore = "Restoring onboard flash…"
    case factoryReset = "Restoring factory defaults…"
}

public enum ConfigFieldKey: Hashable, Sendable {
    case pollingRate
    case maxDpiStages
    case activeDpiStage
    case dpiStageValue(Int)
    case dpiStageColor(Int)
    case lod
    case debounce
    case motionSync
    case angleSnapping
    case rippleControl
    case powerMode
    case dpiLed
    case ledBar
    case idleLightsOff
    case moveOffLed
    case sensorSleep
    case keyBinding(Int)
    case profile
    case longRange
    case dongleRgb
}

public struct DeviceStatusChangedEvent: Sendable, Equatable {
    public let dpiChanged: Bool
    public let reportRateChanged: Bool
    public let configChanged: Bool
    public let dpiLedChanged: Bool
    public let logoLedChanged: Bool
    public let ledBarChanged: Bool
    public let batteryChanged: Bool

    public var hasAnyChange: Bool {
        dpiChanged || reportRateChanged || configChanged || dpiLedChanged || logoLedChanged || ledBarChanged || batteryChanged
    }

    public init(
        dpiChanged: Bool = false,
        reportRateChanged: Bool = false,
        configChanged: Bool = false,
        dpiLedChanged: Bool = false,
        logoLedChanged: Bool = false,
        ledBarChanged: Bool = false,
        batteryChanged: Bool = false
    ) {
        self.dpiChanged = dpiChanged
        self.reportRateChanged = reportRateChanged
        self.configChanged = configChanged
        self.dpiLedChanged = dpiLedChanged
        self.logoLedChanged = logoLedChanged
        self.ledBarChanged = ledBarChanged
        self.batteryChanged = batteryChanged
    }

    public init?(packet: [UInt8]) {
        guard packet.count >= NoirProtocol.packetLength,
              packet[0] == NoirProtocol.reportID,
              packet[1] == NoirProtocol.UsbCommand.statusChanged.rawValue
        else {
            return nil
        }
        self.dpiChanged = packet[6] != 0
        self.reportRateChanged = packet[7] != 0
        self.configChanged = packet[8] != 0
        self.dpiLedChanged = packet[9] != 0
        self.logoLedChanged = packet[10] != 0
        self.ledBarChanged = packet[11] != 0
        self.batteryChanged = packet[12] != 0
    }
}

public enum NoirError: Error, Sendable, Equatable, LocalizedError {
    case deviceNotFound
    case permissionDenied
    case openFailed(Int32)
    case writeFailed(Int32)
    case timeout
    case disconnected
    case invalidPayloadLength
    case invalidFlashAddress
    case checksumMismatch(expected: UInt8, actual: UInt8)
    case unexpectedAck([UInt8])
    case invalidInput(String)

    public var errorDescription: String? {
        switch self {
        case .deviceNotFound:
            return "Noir M1-Nex vendor configuration endpoint not found."
        case .permissionDenied:
            return "macOS Input Monitoring permission is required to access Noir M1-Nex."
        case .openFailed(let status):
            return "Failed to open HID device (IOReturn \(status))."
        case .writeFailed(let status):
            return "Failed to write HID report (IOReturn \(status))."
        case .timeout:
            return "Mouse did not respond in time. Move the mouse to wake it if asleep."
        case .disconnected:
            return "Mouse disconnected."
        case .invalidPayloadLength:
            return "Invalid packet or payload length."
        case .invalidFlashAddress:
            return "Flash read/write range exceeds 6,912-byte onboard memory."
        case .checksumMismatch(let expected, let actual):
            return String(format: "Checksum mismatch (expected 0x%02X, got 0x%02X).", expected, actual)
        case .unexpectedAck(let pkt):
            let hex = pkt.map { String(format: "%02X", $0) }.joined(separator: " ")
            return "Unexpected device response: \(hex)"
        case .invalidInput(let msg):
            return msg
        }
    }
}
