import XCTest
@testable import NoirCore

final class MouseModelsTests: XCTestCase {
    func testParseRejectsTruncatedFlash() {
        XCTAssertThrowsError(try MouseConfig.parse(fromFlash: [UInt8](repeating: 0, count: 191))) { error in
            XCTAssertEqual(error as? NoirError, .invalidPayloadLength)
        }
    }

    func testParseFullFlashConfigAndDefaults() throws {
        var flash = [UInt8](repeating: 0, count: 192)
        flash[0x00] = 0x10 // 2000 Hz
        flash[0x02] = 5    // 6 stages (0..5)
        flash[0x04] = 2    // stage 3 active
        flash[0x0A] = 1    // 2mm LOD

        // Stage 0 = 800 DPI (0x12), Stage 2 = 3200 DPI (0x4B)
        flash[0x0C] = 0x12
        flash[0x0C + 8] = 0x4B
        flash[0x2C] = 255; flash[0x2D] = 10; flash[0x2E] = 20

        // DPI LED: mode 2 (Breathing), brightness reg 180 (7), speed 4, enabled 1
        flash[0x4C] = 2
        flash[0x4E] = 180
        flash[0x50] = 4
        flash[0x52] = 1

        // LED Bar: mode 4 (Neon), RGB(10,20,30), speed 8, brightness 6, enabled 0
        flash[0xA0] = 4
        flash[0xA1] = 10; flash[0xA2] = 20; flash[0xA3] = 30
        flash[0xA4] = 8
        flash[0xA5] = 6
        flash[0xA7] = 0

        flash[0xA9] = 4 // debounce 4ms
        flash[0xAB] = 1 // motion sync on
        flash[0xAD] = 30 // 5 min (30 * 10s)
        flash[0xAF] = 1 // angle snapping on
        flash[0xB1] = 1 // ripple on
        flash[0xB3] = 1 // move off led on
        flash[0xB7] = 6 // sensor sleep 1 min (6 * 10s)
        flash[0xB9] = 1 // HP

        // Keys: Button 4 (idx 3) = Back (0x08), Button 5 (idx 4) = Forward (0x10)
        flash[0x60 + 3 * 4] = 0x01; flash[0x60 + 3 * 4 + 1] = 0x08
        flash[0x60 + 4 * 4] = 0x01; flash[0x60 + 4 * 4 + 1] = 0x10

        let cfg = try MouseConfig.parse(fromFlash: flash)
        XCTAssertEqual(cfg.pollingRate, 2000)
        XCTAssertEqual(cfg.maxDpiStages, 5)
        XCTAssertEqual(cfg.activeDpiStage, 2)
        XCTAssertEqual(cfg.lodMm, 2)
        XCTAssertEqual(cfg.dpiStages[0].dpi, 800)
        XCTAssertEqual(cfg.dpiStages[0].color, RGBColor(r: 255, g: 10, b: 20))
        XCTAssertEqual(cfg.dpiStages[2].dpi, 3200)
        XCTAssertTrue(cfg.dpiStages[5].enabled)
        XCTAssertFalse(cfg.dpiStages[6].enabled)

        XCTAssertEqual(cfg.dpiLed.mode, 2)
        XCTAssertEqual(cfg.dpiLed.brightness, 7)
        XCTAssertEqual(cfg.dpiLed.speed, 4)
        XCTAssertTrue(cfg.dpiLed.enabled)

        XCTAssertEqual(cfg.ledBar.mode, 4)
        XCTAssertFalse(cfg.ledBar.enabled)
        XCTAssertEqual(cfg.ledBar.effectiveMode, 0)

        XCTAssertEqual(cfg.debounceMs, 4)
        XCTAssertTrue(cfg.motionSync)
        XCTAssertEqual(cfg.idleLightsOffUnits, 30)
        XCTAssertTrue(cfg.angleSnapping)
        XCTAssertTrue(cfg.rippleControl)
        XCTAssertTrue(cfg.moveOffLed)
        XCTAssertEqual(cfg.sensorSleepUnits, 6)
        XCTAssertTrue(cfg.powerModeHP)
        XCTAssertEqual(cfg.keys[3].action, .mouse(.back))
        XCTAssertEqual(cfg.keys[4].action, .mouse(.forward))
    }

    func testKeyAction14CasesEncodeDecodeAndDefaults() {
        let cases: [KeyAction] = [
            .disabled,
            .mouse(.left),
            .dpi(.loop),
            .scrollHorizontal(.left),
            .scrollVertical(.down),
            .fire(intervalMs: 25, burstCount: 3),
            .shortcut,
            .media(0x00CD),
            .macro(slot: 5, repeatCount: 2),
            .pollingRateSwitch,
            .rgbLampToggle(modeParam: 0x04),
            .profileSwitch,
            .dpiLock(dpi: 800),
            .custom(keyType: 0xFE, param1: 0x12, param2: 0x34),
        ]

        for action in cases {
            let (t, p1, p2) = action.encodeBytes()
            let decoded = KeyAction.decode(type: t, param1: p1, param2: p2)
            XCTAssertEqual(decoded, action)
        }

        // Macro slot clamping 1..16 -> 0..15 without UInt8 underflow
        XCTAssertEqual(KeyAction.macro(slot: 0, repeatCount: 1).encodeBytes().p1, 0)
        XCTAssertEqual(KeyAction.macro(slot: 99, repeatCount: 1).encodeBytes().p1, 15)

        // Default Button 4=Back (0x08), Button 5=Forward (0x10), Button 13=RGB toggle (0x00)
        let def = MouseConfig.defaultConfig
        XCTAssertEqual(def.keys[3].action, .mouse(.back))
        XCTAssertEqual(def.keys[4].action, .mouse(.forward))
        XCTAssertEqual(def.keys[12].action, .rgbLampToggle(modeParam: 0x00))
    }

    func testLightingEncodeForcesEnabledMatchingMode() {
        let dpiOff = DpiLedConfig(mode: 0, brightness: 5, speed: 3, enabled: true)
        XCTAssertEqual(dpiOff.encodedPayload()[6], 0x00)

        let dpiOn = DpiLedConfig(mode: 1, brightness: 5, speed: 3, enabled: false)
        XCTAssertEqual(dpiOn.encodedPayload()[6], 0x01)

        let barOff = LedBarConfig(mode: 0, color: RGBColor(r: 1, g: 2, b: 3), speed: 5, brightness: 8, enabled: true)
        XCTAssertEqual(barOff.encodedPayload()[7], 0x00)

        let barOn = LedBarConfig(mode: 2, color: RGBColor(r: 1, g: 2, b: 3), speed: 5, brightness: 8, enabled: false)
        XCTAssertEqual(barOn.encodedPayload()[7], 0x01)
    }

    func testEncodeFlashSlicesRoundTripsThroughParse() throws {
        var cfg = MouseConfig.defaultConfig
        cfg.pollingRate = 2000
        cfg.maxDpiStages = 4
        cfg.activeDpiStage = 2
        cfg.lodMm = 2
        cfg.debounceMs = 4
        cfg.motionSync = true
        cfg.angleSnapping = true
        cfg.rippleControl = true
        cfg.powerModeHP = true
        cfg.idleLightsOffUnits = 30
        cfg.moveOffLed = true
        cfg.sensorSleepUnits = 60
        cfg.dpiStages[2].dpi = 3200
        cfg.dpiStages[2].color = RGBColor(r: 12, g: 34, b: 56)
        cfg.dpiLed = DpiLedConfig(mode: 2, brightness: 7, speed: 4, enabled: true)
        cfg.keys[3].action = .media(0x00CD)

        var flash = [UInt8](repeating: 0, count: 192)
        for slice in cfg.encodeFlashSlices() {
            let start = Int(slice.address)
            flash.replaceSubrange(start..<(start + slice.data.count), with: slice.data)
        }

        let parsed = try MouseConfig.parse(fromFlash: flash)
        XCTAssertTrue(cfg.matchesCoreHardwareSettings(parsed))
        XCTAssertEqual(parsed.pollingRate, 2000)
        XCTAssertEqual(parsed.maxDpiStages, 4)
        XCTAssertEqual(parsed.activeDpiStage, 2)
        XCTAssertEqual(parsed.dpiStages[2].dpi, 3200)
        XCTAssertEqual(parsed.dpiStages[2].color, RGBColor(r: 12, g: 34, b: 56))
        XCTAssertEqual(parsed.keys[3].action, .media(0x00CD))
    }
}
