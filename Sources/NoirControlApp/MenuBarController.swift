import SwiftUI
import AppKit
import Observation
import NoirCore

@MainActor
@Observable
final class MenuBarController: NSObject, NSWindowDelegate, NSPopoverDelegate {
    private(set) var isMainWindowVisible: Bool = true

    @ObservationIgnored private let store: DeviceStore
    @ObservationIgnored private let onQuit: () -> Void
    @ObservationIgnored private var statusItem: NSStatusItem?
    @ObservationIgnored private let popover = NSPopover()
    @ObservationIgnored private var hostingController: NSHostingController<MenuBarView>?
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private var isObservingStore = false
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    @ObservationIgnored private var windowKeyObserver: NSObjectProtocol?
    @ObservationIgnored private var lastButtonConnected: Bool?
    @ObservationIgnored private var lastButtonTitle: String?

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

    init(store: DeviceStore, onQuit: @escaping () -> Void) {
        self.store = store
        self.onQuit = onQuit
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

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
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
                if self.popover.isShown {
                    self.popover.appearance = self.appearanceMode.nsAppearance
                }
                self.updateStatusItemButton()
            }
        }
    }

    func attachMainWindow(_ window: NSWindow) {
        guard mainWindow !== window else { return }
        mainWindow = window
        window.delegate = self
        isMainWindowVisible = window.isVisible
        if let existing = windowKeyObserver {
            NotificationCenter.default.removeObserver(existing)
        }
        windowKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isMainWindowVisible = true
            }
        }
    }

    func openMainWindow() {
        popover.performClose(nil)
        reopenMainWindowIfNeeded()
    }

    func reopenMainWindowIfNeeded() {
        isMainWindowVisible = true
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if let window = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func hideMainWindowToMenuBar() {
        popover.performClose(nil)
        isMainWindowVisible = false
        GLBSceneLoader.purgeCache()
        for window in NSApp.windows where window === mainWindow || (window.canBecomeMain && !window.isSheet) {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }
            window.orderOut(nil)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isMainWindowVisible else { return }
            NSApplication.shared.setActivationPolicy(.accessory)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === mainWindow {
            hideMainWindowToMenuBar()
            return false
        }
        return true
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        hostingController = nil
    }

    private func ensurePopoverContent() {
        guard hostingController == nil else { return }
        let rootView = MenuBarView(
            store: store,
            onOpenMainWindow: { [weak self] in
                self?.openMainWindow()
            },
            onQuit: { [weak self] in
                self?.onQuit()
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        hostingController = hosting
        popover.contentViewController = hosting
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem?.button else { return }
        ensurePopoverContent()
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
        let isConnected = store.connected
        let summaryTitle: String
        if showStatusText && isConnected {
            let idx = Int(store.config.activeDpiStage)
            let activeDpi = (idx >= 0 && idx < store.config.dpiStages.count) ? store.config.dpiStages[idx].dpi : 800
            summaryTitle = store.status.isWired
                ? " \(activeDpi)"
                : " \(activeDpi) · \(store.status.battery.level)%"
        } else {
            summaryTitle = ""
        }

        if lastButtonConnected != isConnected {
            lastButtonConnected = isConnected
            button.image = isConnected ? NoirTheme.menuBarConnectedIcon : NoirTheme.menuBarOfflineIcon
        }
        if lastButtonTitle != summaryTitle {
            lastButtonTitle = summaryTitle
            button.title = summaryTitle
            if summaryTitle.isEmpty {
                button.imagePosition = .imageOnly
            } else {
                button.imagePosition = .imageLeading
                button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            }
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

    @MainActor
    final class Coordinator {
        weak var lastWindow: NSWindow?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            if let window = view.window, coordinator.lastWindow !== window {
                coordinator.lastWindow = window
                onWindowAvailable(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window, context.coordinator.lastWindow === window {
            return
        }
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            if let window = nsView.window, coordinator.lastWindow !== window {
                coordinator.lastWindow = window
                onWindowAvailable(window)
            }
        }
    }
}
