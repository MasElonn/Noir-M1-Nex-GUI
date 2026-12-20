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
        NoirPageShell(title: "Shortcuts & Macros") {
            // Shortcut Composer
            NoirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader("Program Shortcut", subtitle: "Up to 2 modifiers + 1 key") {
                        Picker("Slot", selection: $selectedShortcutSlot) {
                            ForEach(1...16, id: \.self) { slot in
                                Text("Slot \(slot)").tag(slot)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 100)
                    }

                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            modifierToggle("Ctrl", isOn: $useCtrl)
                            modifierToggle("Shift", isOn: $useShift)
                            modifierToggle("Alt", isOn: $useAlt)
                            modifierToggle("Cmd", isOn: $useCmd)
                        }

                        Picker("Key", selection: $selectedPrimaryKey) {
                            ForEach(HIDKeyTables.keyboardEntries) { entry in
                                Text(entry.label).tag(entry.key)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)

                        Spacer()

                        Button("Apply (\(composedCombo))") {
                            let combo = composedCombo
                            Task { await store.setShortcut(slot: selectedShortcutSlot, combo: combo) }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    NoirHairlineDivider()

                    HStack(spacing: 6) {
                        Text("Presets")
                            .font(.system(size: 11.5))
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

            // Stored Shortcuts (16 Slots)
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Shortcuts (16 Slots)")

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 6
                    ) {
                        ForEach(store.shortcuts) { slot in
                            let isTarget = selectedShortcutSlot == slot.slot
                            HStack(spacing: 8) {
                                Text("S\(slot.slot)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isTarget ? NoirTheme.accent : .secondary)
                                    .frame(width: 26, alignment: .leading)

                                Text(slot.decodeError ?? slot.combo)
                                    .font(.system(size: 12))
                                    .foregroundStyle(slot.decodeError != nil ? NoirTheme.danger : (slot.empty ? .secondary : .primary))
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if !slot.empty {
                                    Button {
                                        Task { await store.clearShortcut(slot: slot.slot) }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Clear Slot \(slot.slot)")
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isTarget ? NoirTheme.controlFill : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(isTarget ? NoirTheme.accent.opacity(0.6) : NoirTheme.border, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .onTapGesture {
                                selectedShortcutSlot = slot.slot
                            }
                        }
                    }
                }
            }

            // Onboard Macros
            NoirGroup {
                VStack(alignment: .leading, spacing: 10) {
                    NoirSectionHeader("Macros (16 Slots)")

                    VStack(spacing: 6) {
                        ForEach(store.macros) { macro in
                            let isInspected = store.inspectedMacro?.slot == macro.slot
                            HStack(spacing: 10) {
                                Text("M\(macro.slot)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isInspected ? NoirTheme.accent : .secondary)
                                    .frame(width: 28, alignment: .leading)

                                Text(macro.name)
                                    .font(.system(size: 12.5, weight: macro.empty ? .regular : .medium))
                                    .foregroundStyle(macro.empty ? .secondary : .primary)

                                if !macro.empty {
                                    Text("· \(macro.count) events")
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
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("Clear", role: .destructive) {
                                        Task { await store.clearMacro(slot: macro.slot) }
                                    }
                                    .buttonStyle(.borderless)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isInspected ? NoirTheme.controlFill : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(isInspected ? NoirTheme.accent.opacity(0.6) : NoirTheme.border, lineWidth: 1)
                            )
                        }
                    }
                }
            }

            // Inspected Macro Timeline
            if let detail = store.inspectedMacro {
                NoirGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        NoirSectionHeader(
                            "Macro Slot \(detail.slot): \(detail.name)",
                            subtitle: "\(detail.events.count) events"
                        )

                        if detail.events.isEmpty {
                            Text("No events recorded.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(spacing: 4) {
                                ForEach(detail.events) { ev in
                                    HStack(spacing: 10) {
                                        Text("#\(ev.step)")
                                            .font(.system(size: 11))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .frame(width: 30, alignment: .leading)

                                        Text(ev.state.rawValue.uppercased())
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 44, alignment: .leading)

                                        NoirKeycapBadge(label: ev.key, compact: true)

                                        Text(ev.hidType.stringName)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)

                                        Spacer()

                                        Text("\(ev.delayMs) ms")
                                            .font(.system(size: 11.5))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 3)
                                    if ev.id != detail.events.last?.id {
                                        Divider()
                                    }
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
                .font(.system(size: 12, weight: isOn.wrappedValue ? .semibold : .regular))
                .foregroundStyle(isOn.wrappedValue ? NoirTheme.onAccent : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isOn.wrappedValue ? Color.primary : NoirTheme.controlFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isOn.wrappedValue ? Color.clear : NoirTheme.border, lineWidth: 1)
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
