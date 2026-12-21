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

@MainActor
final class NoirAppDelegate: NSObject, NSApplicationDelegate {
    let store = DeviceStore()
    lazy var menuBarController = MenuBarController(
        store: store,
        onQuit: { [weak self] in
            self?.quitFromMenuBar()
        }
    )

    private var allowTermination = false
    private var powerOffObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarController.start()
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.allowTermination = true
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            menuBarController.reopenMainWindowIfNeeded()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if allowTermination {
            return .terminateNow
        }
        menuBarController.hideMainWindowToMenuBar()
        return .terminateCancel
    }

    func quitFromMenuBar() {
        allowTermination = true
        NSApplication.shared.terminate(nil)
    }
}

@main
struct NoirControlApp: App {
    @NSApplicationDelegateAdaptor(NoirAppDelegate.self) private var appDelegate
    @State private var showingPacketInspector = false
    @AppStorage("noir.appearanceMode") private var appearanceMode: AppAppearanceMode = .dark

    init() {
        // Ensure SwiftPM-launched binary behaves as a regular foreground GUI app
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Noir M1-Nex", id: "main") {
            ContentView(
                store: appDelegate.store,
                showingPacketInspector: $showingPacketInspector,
                appearanceMode: $appearanceMode,
                onWindowAvailable: { window in
                    appDelegate.menuBarController.attachMainWindow(window)
                }
            )
            .tint(NoirTheme.monoTint)
            .preferredColorScheme(appearanceMode.colorScheme)
            .environment(\.isMainWindowVisible, appDelegate.menuBarController.isMainWindowVisible)
            .frame(minWidth: 880, minHeight: 600)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1060, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Sync From Mouse") {
                    Task { await appDelegate.store.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!appDelegate.store.connected || appDelegate.store.isSyncing || appDelegate.store.exclusiveOperation != nil)

                Button("Toggle Packet Inspector") {
                    showingPacketInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
    }
}
