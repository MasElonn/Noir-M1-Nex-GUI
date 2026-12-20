import SwiftUI
import AppKit
import NoirCore

private enum PacketFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case tx = "TX Out"
    case rx = "RX In"

    var id: String { rawValue }
}

struct PacketInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: DeviceStore
    @State private var filter: PacketFilter = .all

    private var filteredEntries: [PacketLogEntry] {
        let reversed = Array(store.packetLog.reversed())
        switch filter {
        case .all: return reversed
        case .tx: return reversed.filter { $0.direction == .tx }
        case .rx: return reversed.filter { $0.direction == .rx }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(NoirTheme.accentGlow)
                        .frame(width: 38, height: 38)
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(NoirTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("HID Packet Inspector")
                        .font(.system(size: 16, weight: .bold))
                    Text("\(store.packetLog.count) captured 17-byte Report 0x08 frames")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer()

                Picker("Filter", selection: $filter) {
                    ForEach(PacketFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 190)

                Button("Copy") {
                    let dump = filteredEntries.map { entry in
                        "\(entry.direction.rawValue) [\(String(format: "0x%02X", entry.command))] \(entry.hexString) \(entry.note)"
                    }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(dump, forType: .string)
                }
                .buttonStyle(.bordered)
                .disabled(filteredEntries.isEmpty)

                Button("Clear") {
                    store.clearPacketLog()
                }
                .buttonStyle(.bordered)
                .disabled(store.packetLog.isEmpty)

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
            }
            .padding(18)
            .background(NoirTheme.cardElevated)

            NoirHairlineDivider()

            if filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No Packets Captured")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Connect the mouse or adjust a setting to inspect live HID traffic.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NoirTheme.canvas)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredEntries) { entry in
                            HStack(spacing: 12) {
                                Text(entry.direction.rawValue)
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(entry.direction == .tx ? NoirTheme.accent : NoirTheme.success)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(
                                        (entry.direction == .tx ? NoirTheme.accent : NoirTheme.success).opacity(0.14),
                                        in: Capsule()
                                    )

                                Text(String(format: "0x%02X", entry.command))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(NoirTheme.controlFill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                                Text(entry.hexString)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)

                                Spacer(minLength: 8)

                                if !entry.note.isEmpty {
                                    Text(entry.note)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(NoirTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(NoirTheme.border, lineWidth: 1)
                            )
                        }
                    }
                    .padding(16)
                }
                .background(NoirTheme.canvas)
            }
        }
        .frame(width: 780, height: 500)
    }
}
