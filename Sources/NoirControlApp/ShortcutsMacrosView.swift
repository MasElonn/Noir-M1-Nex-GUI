import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NoirCore

struct ShortcutsMacrosView: View {
    let store: DeviceStore

    @State private var selectedShortcutSlot: Int = 1
    @State private var useCtrl: Bool = true
    @State private var useShift: Bool = false
    @State private var useAlt: Bool = false
    @State private var useCmd: Bool = false
    @State private var selectedPrimaryKey: String = "c"

    var body: some View {
        NoirPageShell(
            title: "Shortcuts & Macros",
            subtitle: "Program multi-key combinations and inspect or import 16-slot hardware macros."
        ) {
            // Shortcut Composer Card
            NoirCard {
                VStack(alignment: .leading, spacing: 14) {
                    NoirSectionHeader(
                        "Program Onboard Shortcut",
                        subtitle: "Hardware supports up to 3 simultaneous keys (2 modifiers + 1 primary key)"
                    ) {
                        Picker("Target Slot", selection: $selectedShortcutSlot) {
                            ForEach(1...16, id: \.self) { slot in
                                Text("Slot \(slot)").tag(slot)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }

                    // Keycap Preview Well
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            let tokens = composedTokens
                            ForEach(Array(tokens.enumerated()), id: \.offset) { idx, token in
                                if idx > 0 {
                                    Text("+")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                NoirKeycapBadge(
                                    label: token,
                                    highlighted: idx == tokens.count - 1
                                )
                            }
                        }

                        Spacer()

                        Button("Apply to Slot \(selectedShortcutSlot)") {
                            let combo = composedCombo
                            Task { await store.setShortcut(slot: selectedShortcutSlot, combo: combo) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(12)
                    .background(NoirTheme.cardElevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(NoirTheme.border, lineWidth: 1)
                    )

                    // Modifiers + Primary Key + Presets
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            modifierToggle("Ctrl", isOn: $useCtrl)
                            modifierToggle("Shift", isOn: $useShift)
                            modifierToggle("Alt", isOn: $useAlt)
                            modifierToggle("Cmd", isOn: $useCmd)
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            Text("Key")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("Primary Key", selection: $selectedPrimaryKey) {
                                ForEach(HIDKeyTables.keyboardEntries) { entry in
                                    Text(entry.label).tag(entry.key)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 140)
                        }
                    }

                    NoirHairlineDivider()

                    HStack(spacing: 6) {
                        Text("Quick Presets")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        ForEach(["Ctrl+C", "Ctrl+V", "Cmd+C", "Cmd+V", "Ctrl+Shift+Esc", "Alt+Tab"], id: \.self) { preset in
                            Button(preset) {
                                applyPresetToBuilder(preset)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            // Stored Shortcuts Grid (16 Slots)
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Stored Shortcuts (16 Slots)",
                        subtitle: "Click any slot to target it in the composer above; bind via Button Mapping"
                    )

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 8
                    ) {
                        ForEach(store.shortcuts) { slot in
                            let isTarget = selectedShortcutSlot == slot.slot
                            HStack(spacing: 10) {
                                Text("S\(slot.slot)")
                                    .font(.system(size: 11, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(isTarget ? .white : (slot.empty ? .secondary : NoirTheme.accent))
                                    .frame(width: 28, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(isTarget ? NoirTheme.accent : NoirTheme.controlFill)
                                    )

                                Text(slot.decodeError ?? slot.combo)
                                    .font(.system(size: 12, weight: slot.empty ? .regular : .semibold))
                                    .foregroundStyle(slot.decodeError != nil ? NoirTheme.danger : (slot.empty ? .secondary : .primary))
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if !slot.empty {
                                    Button {
                                        Task { await store.clearShortcut(slot: slot.slot) }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 20, height: 20)
                                            .background(NoirTheme.controlFill, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Clear Slot \(slot.slot)")
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(isTarget ? NoirTheme.cardElevated : NoirTheme.controlFill.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        isTarget ? NoirTheme.accent.opacity(0.7) : NoirTheme.border,
                                        lineWidth: isTarget ? 1.3 : 1
                                    )
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .onTapGesture {
                                selectedShortcutSlot = slot.slot
                            }
                        }
                    }
                }
            }

            // Onboard Hardware Macros
            NoirCard {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Onboard Hardware Macros (16 Slots)",
                        subtitle: "Import JSON sequences, export existing macros, or inspect recorded event timelines"
                    )

                    VStack(spacing: 8) {
                        ForEach(store.macros) { macro in
                            let isInspected = store.inspectedMacro?.slot == macro.slot
                            HStack(spacing: 12) {
                                Text("M\(macro.slot)")
                                    .font(.system(size: 11, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(isInspected ? .white : (macro.empty ? .secondary : NoirTheme.accent))
                                    .frame(width: 32, height: 26)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isInspected ? NoirTheme.accent : NoirTheme.controlFill)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(macro.name)
                                        .font(.system(size: 12.5, weight: macro.empty ? .regular : .semibold))
                                        .foregroundStyle(macro.empty ? .secondary : .primary)
                                    Text(macro.empty ? "Empty slot" : "\(macro.count) recorded events")
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button("Import…") {
                                    presentMacroImportPanel(slot: macro.slot)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                if !macro.empty {
                                    Button("Export…") {
                                        presentMacroExportPanel(slot: macro.slot, defaultName: macro.name)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("Inspect") {
                                        Task { await store.inspectMacro(slot: macro.slot) }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)

                                    Button("Clear", role: .destructive) {
                                        Task { await store.clearMacro(slot: macro.slot) }
                                    }
                                    .buttonStyle(.borderless)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isInspected ? NoirTheme.cardElevated : NoirTheme.controlFill.opacity(0.45))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isInspected ? NoirTheme.accent.opacity(0.7) : NoirTheme.border,
                                        lineWidth: 1
                                    )
                            )
                        }
                    }
                }
            }

            // Inspected Macro Timeline
            if let detail = store.inspectedMacro {
                NoirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        NoirSectionHeader(
                            "Macro Timeline · Slot \(detail.slot): \(detail.name)",
                            subtitle: "\(detail.events.count) hardware timing steps"
                        )

                        if detail.events.isEmpty {
                            Text("No events recorded in this slot.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        } else {
                            let maxDelay = max(1, detail.events.map(\.delayMs).max() ?? 1)
                            VStack(spacing: 6) {
                                ForEach(detail.events) { ev in
                                    let isDown = ev.state.rawValue.lowercased() == "down"
                                    HStack(spacing: 10) {
                                        Text("#\(ev.step)")
                                            .font(.system(size: 11, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .frame(width: 34, alignment: .leading)

                                        Text(ev.state.rawValue.uppercased())
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(isDown ? NoirTheme.accent : NoirTheme.info)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(
                                                (isDown ? NoirTheme.accent : NoirTheme.info).opacity(0.14),
                                                in: Capsule()
                                            )
                                            .frame(width: 56, alignment: .center)

                                        NoirKeycapBadge(label: ev.key, compact: true)

                                        Text(ev.hidType.stringName)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)

                                        Spacer()

                                        // Delay bar + ms value
                                        HStack(spacing: 8) {
                                            GeometryReader { geo in
                                                let ratio = CGFloat(ev.delayMs) / CGFloat(maxDelay)
                                                ZStack(alignment: .leading) {
                                                    Capsule().fill(NoirTheme.controlFill)
                                                    Capsule()
                                                        .fill(NoirTheme.accent.opacity(0.75))
                                                        .frame(width: max(4, geo.size.width * ratio))
                                                }
                                            }
                                            .frame(width: 72, height: 5)

                                            Text("\(ev.delayMs) ms")
                                                .font(.system(size: 11.5, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                                .frame(width: 54, alignment: .trailing)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(NoirTheme.cardElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func modifierToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isOn.wrappedValue ? .semibold : .medium))
                .foregroundStyle(isOn.wrappedValue ? Color.white : Color.primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isOn.wrappedValue ? NoirTheme.accent : NoirTheme.controlFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isOn.wrappedValue ? NoirTheme.accent : NoirTheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var composedTokens: [String] {
        var parts: [String] = []
        if useCtrl { parts.append("Ctrl") }
        if useShift { parts.append("Shift") }
        if useAlt { parts.append("Alt") }
        if useCmd { parts.append("Cmd") }
        if parts.count > 2 {
            parts = Array(parts.prefix(2))
        }
        parts.append(selectedPrimaryKey.uppercased())
        return parts
    }

    private var composedCombo: String {
        composedTokens.joined(separator: "+")
    }

    private func applyPresetToBuilder(_ preset: String) {
        let tokens = preset.split(separator: "+").map { $0.lowercased() }
        useCtrl = tokens.contains("ctrl")
        useShift = tokens.contains("shift")
        useAlt = tokens.contains("alt")
        useCmd = tokens.contains("cmd") || tokens.contains("win")
        if let last = tokens.last, HIDKeyTables.keyboardCode(for: last) != nil {
            selectedPrimaryKey = last
        }
    }

    private func presentMacroExportPanel(slot: Int, defaultName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let safeName = defaultName.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeName)_slot\(slot).json"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.exportMacro(slot: slot, to: url) }
        }
    }

    private func presentMacroImportPanel(slot: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await store.importMacro(slot: slot, from: url) }
        }
    }
}
