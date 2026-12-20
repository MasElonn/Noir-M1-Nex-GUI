import SwiftUI
import AppKit
import NoirCore

private enum PacketFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case tx = "TX"
    case rx = "RX"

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
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("HID Packet Inspector")
                        .font(.system(size: 15, weight: .semibold))
                    Text("\(store.packetLog.count) frames")
                        .font(.system(size: 11.5))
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
                .frame(width: 150)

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
            .padding(16)
            .background(NoirTheme.surface)

            Divider()

            if filteredEntries.isEmpty {
                VStack(spacing: 8) {
                    Text("No Packets Captured")
                        .font(.system(size: 14, weight: .medium))
                    Text("Connect the mouse or change a setting to capture HID traffic.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredEntries) { entry in
                            HStack(spacing: 10) {
                                Text(entry.direction.rawValue)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(entry.direction == .tx ? NoirTheme.accent : .secondary)
                                    .frame(width: 24, alignment: .leading)

                                Text(String(format: "0x%02X", entry.command))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)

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
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    .padding(14)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .frame(width: 760, height: 480)
    }
}
