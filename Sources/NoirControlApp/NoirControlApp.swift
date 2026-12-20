import SwiftUI
import AppKit
import NoirCore

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case dark = "Dark"
    case light = "Light"
    case system = "Auto"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    var icon: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }
}

@main
struct NoirControlApp: App {
    @State private var store = DeviceStore()
    @State private var showingPacketInspector = false
    @AppStorage("noir.appearanceMode") private var appearanceRaw: String = AppAppearanceMode.dark.rawValue

    private var appearanceMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: appearanceRaw) ?? .dark
    }

    init() {
        // Ensure SwiftPM-launched binary behaves as a regular foreground GUI app
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Noir M1-Nex") {
            ContentView(
                store: store,
                showingPacketInspector: $showingPacketInspector,
                appearanceMode: Binding(
                    get: { appearanceMode },
                    set: { appearanceRaw = $0.rawValue }
                )
            )
            .tint(NoirTheme.accent)
            .preferredColorScheme(appearanceMode.colorScheme)
            .frame(minWidth: 880, minHeight: 620)
            .task {
                await store.connect()
            }
        }
        .defaultSize(width: 1060, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Sync From Mouse") {
                    Task { await store.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!store.connected || store.isSyncing || store.exclusiveOperation != nil)

                Button("Toggle Packet Inspector") {
                    showingPacketInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
    }
}
