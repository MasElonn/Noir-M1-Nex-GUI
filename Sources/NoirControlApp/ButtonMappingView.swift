import SwiftUI
import NoirCore

struct ButtonMappingView: View {
    let store: DeviceStore
    @State private var editingButtonIndex: Int?
    @State private var hoveredButtonIndex: Int?

    var body: some View {
        NoirPageShell(
            title: "Button Mapping",
            subtitle: "Click any physical button on the 3D shell or select a slot below to customize its hardware binding."
        ) {
            Mouse3DPanel(
                store: store,
                height: 270,
                selectedButtonIndex: editingButtonIndex ?? hoveredButtonIndex,
                interactiveButtons: true
            ) { btnIdx in
                editingButtonIndex = btnIdx
            }

            // Primary & Side Buttons
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Primary & Side Navigation",
                        subtitle: "Core click switches and left-side thumb buttons (highlighted in 3D on hover)"
                    )

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach([0, 1, 2, 3, 4], id: \.self) { idx in
                            buttonCard(index: idx, name: primaryAndSideName(for: idx + 1))
                        }
                    }
                }
            }

            // Hardware & DPI Controls
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Top & Hardware Functions",
                        subtitle: "DPI cycle switch and virtual onboard function slots"
                    )

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(5..<12, id: \.self) { idx in
                            buttonCard(index: idx, name: extraName(for: idx + 1))
                        }
                    }
                }
            }

            // Extended Programmable Slots
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Extended Programmable Slots",
                        subtitle: "Slots 13–16 stored in the onboard keymap table"
                    )

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(12..<16, id: \.self) { idx in
                            buttonCard(index: idx, name: extraName(for: idx + 1))
                        }
                    }
                }
            }
        }
        .sheet(item: Binding(
            get: { editingButtonIndex.map { ButtonSheetSelection(index: $0) } },
            set: { editingButtonIndex = $0?.index }
        )) { selection in
            KeyActionEditorSheet(
                store: store,
                buttonIndex: selection.index,
                currentAction: store.config.keys[selection.index].action
            )
        }
    }

    private func buttonCard(index: Int, name: String) -> some View {
        let binding = store.config.keys[index]
        let defaultAction = KeyBinding.defaultAction(forButton: binding.keyNum)
        let isModified = binding.action != defaultAction
        let isHovered = hoveredButtonIndex == index
        let catColor = binding.action.categoryColor

        return HStack(spacing: 10) {
            NoirKeycapBadge(
                label: "B\(index + 1)",
                highlighted: isHovered || isModified,
                compact: true
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Image(systemName: binding.action.categoryIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(catColor)
                    Text(binding.action.summary(buttonNumber: index + 1))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isModified ? catColor : .secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if isModified {
                Button {
                    Task { await store.resetKeyBinding(keyIndex: index) }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(NoirTheme.controlFill, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Reset to default")
            }

            Button("Edit") {
                editingButtonIndex = index
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(isHovered ? NoirTheme.cardElevated : NoirTheme.controlFill.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isHovered ? NoirTheme.accent.opacity(0.75) : (isModified ? catColor.opacity(0.35) : NoirTheme.border),
                    lineWidth: isHovered ? 1.4 : 1
                )
        )
        .onHover { hovering in
            guard (0...5).contains(index) else { return }
            if hovering {
                hoveredButtonIndex = index
            } else if hoveredButtonIndex == index {
                hoveredButtonIndex = nil
            }
        }
    }

    private func primaryAndSideName(for num: Int) -> String {
        switch num {
        case 1: return "Left Click"
        case 2: return "Right Click"
        case 3: return "Middle Click"
        case 4: return "Back (Side 1)"
        case 5: return "Forward (Side 2)"
        default: return "Button \(num)"
        }
    }

    private func extraName(for num: Int) -> String {
        switch num {
        case 6: return "DPI Loop"
        case 7: return "DPI Up"
        case 8: return "DPI Down"
        case 9: return "Polling Rate Switch"
        case 10: return "RGB Lamp Toggle"
        case 11: return "DPI Lock / Sniper"
        case 12: return "Fire Key"
        default: return "Programmable Slot \(num)"
        }
    }
}

struct ButtonSheetSelection: Identifiable {
    let index: Int
    var id: Int { index }
}

private enum KeyActionCategory: String, CaseIterable, Identifiable {
    case mouse = "Mouse Button"
    case dpi = "DPI Control"
    case scrollH = "Horizontal Scroll"
    case scrollV = "Vertical Scroll"
    case fire = "Fire / Burst"
    case shortcut = "Shortcut Slot"
    case media = "Media / Consumer Key"
    case macro = "Macro Slot"
    case pollingRate = "Polling Rate Switch"
    case rgbLamp = "RGB Lamp Toggle"
    case profileSwitch = "Profile Switch"
    case dpiLock = "DPI Lock (Sniper)"
    case disabled = "Disabled"
    case custom = "Custom Raw"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .mouse: return "computermouse.fill"
        case .dpi, .dpiLock: return "scope"
        case .scrollH, .scrollV: return "arrow.up.arrow.down"
        case .fire: return "bolt.fill"
        case .shortcut: return "command"
        case .media: return "play.circle.fill"
        case .macro: return "list.bullet.rectangle"
        case .pollingRate: return "gauge.with.needle"
        case .rgbLamp: return "lightbulb.fill"
        case .profileSwitch: return "square.stack.3d.up.fill"
        case .disabled: return "nosign"
        case .custom: return "wrench.adjustable"
        }
    }
}

struct KeyActionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: DeviceStore
    let buttonIndex: Int

    @State private var category: KeyActionCategory
    @State private var mouseButton: MouseButtonCode = .left
    @State private var dpiAction: DpiKeyAction = .loop
    @State private var scrollDir: ScrollDirection = .first
    @State private var fireInterval: Int = 10
    @State private var fireBurst: Int = 3
    @State private var mediaCode: UInt16 = 0x00CD
    @State private var macroSlot: Int = 1
    @State private var macroRepeat: Int = 1
    @State private var lampParam: UInt8 = 0x04
    @State private var dpiLockValue: UInt32 = 800
    @State private var rawType: UInt8 = 0
    @State private var rawP1: UInt8 = 0
    @State private var rawP2: UInt8 = 0

    init(store: DeviceStore, buttonIndex: Int, currentAction: KeyAction) {
        self.store = store
        self.buttonIndex = buttonIndex

        switch currentAction {
        case .disabled:
            _category = State(initialValue: .disabled)
        case .mouse(let btn):
            _category = State(initialValue: .mouse)
            _mouseButton = State(initialValue: btn)
        case .dpi(let act):
            _category = State(initialValue: .dpi)
            _dpiAction = State(initialValue: act)
        case .scrollHorizontal(let dir):
            _category = State(initialValue: .scrollH)
            _scrollDir = State(initialValue: dir)
        case .scrollVertical(let dir):
            _category = State(initialValue: .scrollV)
            _scrollDir = State(initialValue: dir)
        case .fire(let interval, let burst):
            _category = State(initialValue: .fire)
            _fireInterval = State(initialValue: Int(max(10, interval)))
            _fireBurst = State(initialValue: Int(min(3, burst)))
        case .shortcut:
            _category = State(initialValue: .shortcut)
        case .media(let code):
            _category = State(initialValue: .media)
            _mediaCode = State(initialValue: code)
        case .macro(let slot, let repeatCount):
            _category = State(initialValue: .macro)
            _macroSlot = State(initialValue: Int(max(1, min(16, slot))))
            _macroRepeat = State(initialValue: Int(repeatCount))
        case .pollingRateSwitch:
            _category = State(initialValue: .pollingRate)
        case .rgbLampToggle(let param):
            _category = State(initialValue: .rgbLamp)
            _lampParam = State(initialValue: param)
        case .profileSwitch:
            _category = State(initialValue: .profileSwitch)
        case .dpiLock(let dpi):
            _category = State(initialValue: .dpiLock)
            _dpiLockValue = State(initialValue: dpi)
        case .custom(let t, let p1, let p2):
            _category = State(initialValue: .custom)
            _rawType = State(initialValue: t)
            _rawP1 = State(initialValue: p1)
            _rawP2 = State(initialValue: p2)
        }
    }

    var body: some View {
        let previewAction = buildAction()

        VStack(spacing: 0) {
            // Sheet Header
            HStack(spacing: 12) {
                NoirKeycapBadge(label: "B\(buttonIndex + 1)", highlighted: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configure Button \(buttonIndex + 1)")
                        .font(.system(size: 16, weight: .bold))
                    Text("Preview: \(previewAction.summary(buttonNumber: buttonIndex + 1))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(previewAction.categoryColor)
                }
                Spacer()
            }
            .padding(18)
            .background(NoirTheme.cardElevated)

            NoirHairlineDivider()

            // Two-Pane Category + Parameter Body
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(KeyActionCategory.allCases) { cat in
                            if cat != .custom || category == .custom {
                                let selected = category == cat
                                Button {
                                    category = cat
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: cat.icon)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .frame(width: 16)
                                            .foregroundStyle(selected ? Color.white : NoirTheme.accent)
                                        Text(cat.rawValue)
                                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        Spacer()
                                    }
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? NoirTheme.accent : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(width: 210)
                .background(NoirTheme.sidebar)

                Rectangle()
                    .fill(NoirTheme.border)
                    .frame(width: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(category.rawValue)
                            .font(.system(size: 14, weight: .semibold))

                        NoirCard(padding: 14, cornerRadius: 12) {
                            VStack(alignment: .leading, spacing: 12) {
                                parameterEditor
                            }
                        }
                    }
                    .padding(20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NoirTheme.canvas)
            }

            NoirHairlineDivider()

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Apply Mapping") {
                    let chosen = buildAction()
                    dismiss()
                    Task { await store.setKeyBinding(keyIndex: buttonIndex, action: chosen) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            .background(NoirTheme.cardElevated)
        }
        .frame(width: 600, height: 420)
    }

    @ViewBuilder
    private var parameterEditor: some View {
        switch category {
        case .mouse:
            Picker("Mouse Function", selection: $mouseButton) {
                ForEach(MouseButtonCode.allCases) { btn in
                    Text(btn.label).tag(btn)
                }
            }
        case .dpi:
            Picker("DPI Function", selection: $dpiAction) {
                ForEach(DpiKeyAction.allCases) { act in
                    Text(act.label).tag(act)
                }
            }
        case .scrollH:
            NoirSegmentedPillBar(
                options: [
                    NoirPillOption(value: ScrollDirection.left, label: "Scroll Left"),
                    NoirPillOption(value: ScrollDirection.right, label: "Scroll Right"),
                ],
                selection: $scrollDir,
                compact: true
            )
        case .scrollV:
            NoirSegmentedPillBar(
                options: [
                    NoirPillOption(value: ScrollDirection.up, label: "Scroll Up"),
                    NoirPillOption(value: ScrollDirection.down, label: "Scroll Down"),
                ],
                selection: $scrollDir,
                compact: true
            )
        case .fire:
            Stepper(value: $fireInterval, in: 10...255, step: 5) {
                LabeledContent("Repeat Interval") {
                    Text("\(fireInterval) ms").monospacedDigit()
                }
            }
            NoirHairlineDivider()
            Stepper(value: $fireBurst, in: 0...3) {
                LabeledContent("Burst Count") {
                    Text(fireBurst == 0 ? "Hold to Repeat" : "\(fireBurst)x")
                        .monospacedDigit()
                }
            }
        case .shortcut:
            LabeledContent("Assigned Slot") {
                Text("Shortcut Slot \(buttonIndex + 1) (\(store.shortcuts[buttonIndex].combo))")
                    .foregroundStyle(.secondary)
            }
        case .media:
            Picker("Media / Consumer Key", selection: $mediaCode) {
                if !HIDKeyTables.mediaCodes.contains(where: { $0.code == mediaCode }) {
                    Text(String(format: "Custom (0x%04X)", mediaCode)).tag(mediaCode)
                }
                ForEach(HIDKeyTables.mediaCodes) { entry in
                    Text(entry.label).tag(entry.code)
                }
            }
        case .macro:
            Picker("Macro Slot", selection: $macroSlot) {
                ForEach(1...16, id: \.self) { slot in
                    let macro = store.macros[slot - 1]
                    Text("Slot \(slot): \(macro.name)").tag(slot)
                }
            }
            NoirHairlineDivider()
            Stepper(value: $macroRepeat, in: 0...255) {
                LabeledContent("Repeat Count") {
                    Text(macroRepeat == 0 ? "Until Released" : "\(macroRepeat)x")
                        .monospacedDigit()
                }
            }
        case .rgbLamp:
            Picker("Lighting Target", selection: $lampParam) {
                Text("All Lights On/Off").tag(UInt8(0x00))
                Text("Light Strip On/Off").tag(UInt8(0x03))
                Text("Cycle Light Effects").tag(UInt8(0x04))
            }
        case .dpiLock:
            Picker("Locked Sensitivity", selection: $dpiLockValue) {
                ForEach(NoirProtocol.dpiTable, id: \.dpi) { entry in
                    Text("\(entry.dpi) DPI").tag(entry.dpi)
                }
            }
        case .pollingRate:
            Text("Cycles onboard polling rates directly on the mouse.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .profileSwitch:
            Text("Cycles onboard flash profiles (Profile 1 through Profile 4).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .disabled:
            Text("Disables physical input events for this button.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .custom:
            LabeledContent("Raw Bytes") {
                Text(String(format: "Type 0x%02X · P1 0x%02X · P2 0x%02X", rawType, rawP1, rawP2))
                    .monospaced()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func buildAction() -> KeyAction {
        switch category {
        case .disabled: return .disabled
        case .mouse: return .mouse(mouseButton)
        case .dpi: return .dpi(dpiAction)
        case .scrollH: return .scrollHorizontal(scrollDir)
        case .scrollV: return .scrollVertical(scrollDir)
        case .fire: return .fire(intervalMs: UInt8(fireInterval), burstCount: UInt8(fireBurst))
        case .shortcut: return .shortcut
        case .media: return .media(mediaCode)
        case .macro: return .macro(slot: UInt8(macroSlot), repeatCount: UInt8(macroRepeat))
        case .pollingRate: return .pollingRateSwitch
        case .rgbLamp: return .rgbLampToggle(modeParam: lampParam)
        case .profileSwitch: return .profileSwitch
        case .dpiLock: return .dpiLock(dpi: dpiLockValue)
        case .custom: return .custom(keyType: rawType, param1: rawP1, param2: rawP2)
        }
    }
}
