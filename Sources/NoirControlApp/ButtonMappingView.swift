import SwiftUI
import NoirCore

struct ButtonMappingView: View {
    let store: DeviceStore
    @State private var editingButtonIndex: Int?
    @State private var hoveredButtonIndex: Int?

    var body: some View {
        NoirPageShell(
            title: "Buttons",
            subtitle: "Click a button on the mouse or choose a slot below."
        ) {
            Mouse3DPanel(
                store: store,
                height: 260,
                selectedButtonIndex: editingButtonIndex ?? hoveredButtonIndex,
                interactiveButtons: true
            ) { btnIdx in
                editingButtonIndex = btnIdx
            }

            // Primary & Side
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Primary & Side")

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        ForEach([0, 1, 2, 3, 4], id: \.self) { idx in
                            buttonRow(index: idx, name: primaryAndSideName(for: idx + 1))
                        }
                    }
                }
            }

            // Top & Functions
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Top & Functions")

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        ForEach(5..<12, id: \.self) { idx in
                            buttonRow(index: idx, name: extraName(for: idx + 1))
                        }
                    }
                }
            }

            // Extended Slots
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Extended Slots")

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        ForEach(12..<16, id: \.self) { idx in
                            buttonRow(index: idx, name: extraName(for: idx + 1))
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

    private func buttonRow(index: Int, name: String) -> some View {
        let binding = store.config.keys[index]
        let defaultAction = KeyBinding.defaultAction(forButton: binding.keyNum)
        let isModified = binding.action != defaultAction
        let isHovered = hoveredButtonIndex == index

        return HStack(spacing: 10) {
            NoirKeycapBadge(
                label: "B\(index + 1)",
                highlighted: isHovered || isModified,
                compact: true
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)

                Text(binding.action.summary(buttonNumber: index + 1))
                    .font(.system(size: 11.5))
                    .foregroundStyle(isModified ? NoirTheme.accent : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isModified {
                Button {
                    Task { await store.resetKeyBinding(keyIndex: index) }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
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
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? NoirTheme.controlFill : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isHovered ? NoirTheme.accent.opacity(0.6) : NoirTheme.border,
                    lineWidth: 1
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
        case 4: return "Back"
        case 5: return "Forward"
        default: return "Button \(num)"
        }
    }

    private func extraName(for num: Int) -> String {
        switch num {
        case 6: return "DPI Cycle"
        case 7: return "DPI Up"
        case 8: return "DPI Down"
        case 9: return "Polling Rate Switch"
        case 10: return "Light Toggle"
        case 11: return "DPI Lock"
        case 12: return "Fire Key"
        default: return "Slot \(num)"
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
    case media = "Media Key"
    case macro = "Macro Slot"
    case pollingRate = "Polling Rate Switch"
    case rgbLamp = "DPI Light Toggle"
    case profileSwitch = "Profile Switch"
    case dpiLock = "DPI Lock (Sniper)"
    case disabled = "Disabled"
    case custom = "Custom Raw"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .mouse: return "computermouse"
        case .dpi, .dpiLock: return "scope"
        case .scrollH, .scrollV: return "arrow.up.arrow.down"
        case .fire: return "bolt"
        case .shortcut: return "command"
        case .media: return "play.circle"
        case .macro: return "list.bullet.rectangle"
        case .pollingRate: return "gauge.with.needle"
        case .rgbLamp: return "lightbulb"
        case .profileSwitch: return "square.stack.3d.up"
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
    @State private var lampParam: UInt8 = 0x00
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
            HStack(spacing: 10) {
                NoirKeycapBadge(label: "B\(buttonIndex + 1)", highlighted: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Button \(buttonIndex + 1)")
                        .font(.system(size: 15, weight: .semibold))
                    Text(previewAction.summary(buttonNumber: buttonIndex + 1))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(NoirTheme.surface)

            Divider()

            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(KeyActionCategory.allCases) { cat in
                            if cat != .custom || category == .custom {
                                let selected = category == cat
                                Button {
                                    category = cat
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: cat.icon)
                                            .font(.system(size: 12))
                                            .frame(width: 16)
                                            .foregroundStyle(selected ? NoirTheme.onAccent : .secondary)
                                        Text(cat.rawValue)
                                            .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                                        Spacer()
                                    }
                                    .foregroundStyle(selected ? NoirTheme.onAccent : Color.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? Color.primary : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(width: 200)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.rawValue)
                            .font(.system(size: 13.5, weight: .semibold))

                        NoirGroup {
                            VStack(alignment: .leading, spacing: 10) {
                                parameterEditor
                            }
                        }
                    }
                    .padding(18)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
            }

            Divider()

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Apply") {
                    let chosen = buildAction()
                    dismiss()
                    Task { await store.setKeyBinding(keyIndex: buttonIndex, action: chosen) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
            .background(NoirTheme.surface)
        }
        .frame(width: 580, height: 400)
    }

    @ViewBuilder
    private var parameterEditor: some View {
        switch category {
        case .mouse:
            Picker("Function", selection: $mouseButton) {
                ForEach(MouseButtonCode.allCases) { btn in
                    Text(btn.label).tag(btn)
                }
            }
        case .dpi:
            Picker("DPI Action", selection: $dpiAction) {
                ForEach(DpiKeyAction.allCases) { act in
                    Text(act.label).tag(act)
                }
            }
        case .scrollH:
            NoirSegmentedBar(
                options: [
                    NoirPillOption(value: ScrollDirection.left, label: "Scroll Left"),
                    NoirPillOption(value: ScrollDirection.right, label: "Scroll Right"),
                ],
                selection: $scrollDir
            )
        case .scrollV:
            NoirSegmentedBar(
                options: [
                    NoirPillOption(value: ScrollDirection.up, label: "Scroll Up"),
                    NoirPillOption(value: ScrollDirection.down, label: "Scroll Down"),
                ],
                selection: $scrollDir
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
                Text("Slot \(buttonIndex + 1) (\(store.shortcuts[buttonIndex].combo))")
                    .foregroundStyle(.secondary)
            }
        case .media:
            Picker("Media Key", selection: $mediaCode) {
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
            Picker("Action", selection: $lampParam) {
                Text("DPI Light On/Off").tag(UInt8(0x00))
                Text("Cycle Light Mode").tag(UInt8(0x04))
                if lampParam != 0x00 && lampParam != 0x04 {
                    Text(String(format: "Custom (0x%02X)", lampParam)).tag(lampParam)
                }
            }
        case .dpiLock:
            Picker("Locked DPI", selection: $dpiLockValue) {
                ForEach(NoirProtocol.dpiTable, id: \.dpi) { entry in
                    Text("\(entry.dpi) DPI").tag(entry.dpi)
                }
            }
        case .pollingRate:
            Text("Cycles onboard polling rates.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .profileSwitch:
            Text("Cycles onboard profiles (1 through 4).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .disabled:
            Text("Disables this button.")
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
