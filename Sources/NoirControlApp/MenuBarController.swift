import SwiftUI
import AppKit
import NoirCore

@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    private let store: DeviceStore
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var hostingController: NSHostingController<MenuBarView>?
    private weak var mainWindow: NSWindow?
    private var isObservingStore = false
    private var defaultsObserver: NSObjectProtocol?

    private var appearanceMode: AppAppearanceMode {
        let raw = UserDefaults.standard.string(forKey: "noir.appearanceMode") ?? AppAppearanceMode.dark.rawValue
        return AppAppearanceMode(rawValue: raw) ?? .dark
    }

    private var layoutMode: MenuBarLayoutMode {
        let raw = UserDefaults.standard.string(forKey: "noir.menuBarLayout") ?? MenuBarLayoutMode.spacious.rawValue
        return MenuBarLayoutMode(rawValue: raw) ?? .spacious
    }

    private var showStatusText: Bool {
        UserDefaults.standard.bool(forKey: "noir.menuBarShowStatus")
    }

    private var defaultTab: MenuBarTab {
        let raw = UserDefaults.standard.string(forKey: "noir.menuBarDefaultTab") ?? MenuBarTab.general.rawValue
        return MenuBarTab(rawValue: raw) ?? .general
    }

    init(store: DeviceStore) {
        self.store = store
        super.init()
    }

    func start() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Noir M1-Nex"
        }
        statusItem = item

        let rootView = MenuBarView(
            store: store,
            onOpenMainWindow: { [weak self] in
                self?.openMainWindow()
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        hostingController = hosting

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hosting
        popover.appearance = appearanceMode.nsAppearance

        updateStatusItemButton()

        if !isObservingStore {
            isObservingStore = true
            observeStore()
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.popover.appearance = self.appearanceMode.nsAppearance
                self.updateStatusItemButton()
            }
        }
    }

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        window.delegate = self
    }

    func openMainWindow() {
        popover.performClose(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if let window = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func reopenMainWindowIfNeeded() {
        if let window = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === mainWindow {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem?.button else { return }
        popover.appearance = appearanceMode.nsAppearance
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        if store.connected && !store.isSyncing && store.exclusiveOperation == nil {
            Task { await store.syncCurrentDpiOnActivate() }
        }
    }

    private func observeStore() {
        withObservationTracking {
            _ = store.connected
            _ = store.status.isWired
            _ = store.status.battery.level
            _ = store.config.activeDpiStage
            _ = store.config.dpiStages
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusItemButton()
                self.observeStore()
            }
        }
    }

    private func updateStatusItemButton() {
        guard let button = statusItem?.button else { return }
        button.image = store.connected ? NoirTheme.menuBarConnectedIcon : NoirTheme.menuBarOfflineIcon

        if showStatusText && store.connected {
            let idx = Int(store.config.activeDpiStage)
            let activeDpi = (idx >= 0 && idx < store.config.dpiStages.count) ? store.config.dpiStages[idx].dpi : 800
            let summary = store.status.isWired
                ? " \(activeDpi)"
                : " \(activeDpi) · \(store.status.battery.level)%"
            button.title = summary
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
        }
    }
}

extension AppAppearanceMode {
    var nsAppearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        case .system: return nil
        }
    }
}

struct MainWindowAccessor: NSViewRepresentable {
    let onWindowAvailable: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onWindowAvailable(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                onWindowAvailable(window)
            }
        }
    }
}
