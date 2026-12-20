import SwiftUI
import SceneKit
import AppKit
import NoirCore

private struct MainWindowVisibleKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var isMainWindowVisible: Bool {
        get { self[MainWindowVisibleKey.self] }
        set { self[MainWindowVisibleKey.self] = newValue }
    }
}

struct Mouse3DPanel: View {
    let store: DeviceStore
    var height: CGFloat = 280
    var selectedButtonIndex: Int?
    var interactiveButtons: Bool = true
    var onSelectButton: ((Int) -> Void)?

    @AppStorage("noir.mouseFinish") private var finishRaw: String = MouseFinish.white.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isMainWindowVisible) private var isMainWindowVisible
    @State private var cameraPreset: CameraPreset = .perspective
    @State private var presetTrigger: Int = 0
    @State private var hoveredPart: Mouse3DPart?
    @State private var isViewVisible: Bool = true

    private var finish: MouseFinish {
        MouseFinish(rawValue: finishRaw) ?? .white
    }

    private var needsAnimation: Bool {
        store.config.dpiLed.enabled && store.config.dpiLed.mode == 2
    }

    private var activeStageColor: NoirCore.RGBColor {
        let idx = Int(store.config.activeDpiStage)
        guard idx >= 0 && idx < store.config.dpiStages.count else {
            return NoirCore.RGBColor(r: 255, g: 255, b: 255)
        }
        return store.config.dpiStages[idx].color
    }

    var body: some View {
        ZStack(alignment: .top) {
            if isMainWindowVisible {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !needsAnimation || !isViewVisible)) { context in
                    MouseSCNRepresentable(
                        finish: finish,
                        cameraPreset: cameraPreset,
                        presetTrigger: presetTrigger,
                        selectedPart: selectedButtonIndex.flatMap { Mouse3DPart.from(buttonIndex: $0) },
                        hoveredPart: interactiveButtons ? hoveredPart : nil,
                        dpiLed: store.config.dpiLed,
                        activeStageColor: activeStageColor,
                        reduceMotion: reduceMotion,
                        animationTime: context.date.timeIntervalSinceReferenceDate,
                        onHoverPart: { part in
                            if interactiveButtons {
                                hoveredPart = (part?.buttonIndex != nil) ? part : nil
                            }
                        },
                        onSelectPart: { part in
                            if interactiveButtons, let btnIdx = part.buttonIndex {
                                onSelectButton?(btnIdx)
                            }
                        },
                        onVisibilityChange: { visible in
                            if isViewVisible != visible {
                                isViewVisible = visible
                            }
                        }
                    )
                }
            } else {
                Color.clear
            }

            VStack {
                NoirGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if interactiveButtons,
                           let activePart = hoveredPart ?? selectedButtonIndex.flatMap({ Mouse3DPart.from(buttonIndex: $0) }),
                           let btnIdx = activePart.buttonIndex,
                           btnIdx < store.config.keys.count {
                            let binding = store.config.keys[btnIdx]
                            Text("B\(btnIdx + 1) · \(binding.action.summary(buttonNumber: btnIdx + 1))")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .noirLiquidGlass(in: Capsule())
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                finishSwatchButton(.white, fill: Color(white: 0.90), label: "White")
                                finishSwatchButton(.black, fill: Color(white: 0.16), label: "Black")
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .noirLiquidGlass(in: Capsule(), interactive: true)

                            HStack(spacing: 2) {
                                ForEach(CameraPreset.allCases) { preset in
                                    let selected = cameraPreset == preset
                                    Button {
                                        cameraPreset = preset
                                        presetTrigger &+= 1
                                    } label: {
                                        Text(preset.rawValue)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? .primary : .secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(selected ? Color.primary.opacity(0.13) : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .noirLiquidGlass(in: Capsule(), interactive: true)

                            Button {
                                cameraPreset = .perspective
                                presetTrigger &+= 1
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.system(size: 10.5, weight: .medium))
                                    Text("Reset")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                            .noirLiquidGlass(in: Capsule(), interactive: true)
                            .help("Reset 3D mouse position")
                        }
                    }
                }
                Spacer()
            }
        }
        .frame(height: height)
    }

    private func finishSwatchButton(_ target: MouseFinish, fill: Color, label: String) -> some View {
        let selected = finish == target
        return Button {
            finishRaw = target.rawValue
        } label: {
            Circle()
                .fill(fill)
                .frame(width: 13, height: 13)
                .overlay(
                    Circle().strokeBorder(
                        selected ? Color.primary : Color.gray.opacity(0.45),
                        lineWidth: selected ? 2 : 0.75
                    )
                )
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

private struct MouseSCNRepresentable: NSViewRepresentable {
    let finish: MouseFinish
    let cameraPreset: CameraPreset
    let presetTrigger: Int
    let selectedPart: Mouse3DPart?
    let hoveredPart: Mouse3DPart?
    let dpiLed: DpiLedConfig
    let activeStageColor: NoirCore.RGBColor
    let reduceMotion: Bool
    let animationTime: TimeInterval
    let onHoverPart: (Mouse3DPart?) -> Void
    let onSelectPart: (Mouse3DPart) -> Void
    let onVisibilityChange: (Bool) -> Void

    final class Coordinator {
        var mouseRoot: SCNNode?
        var cameraNode: SCNNode?
        var lightingTargets: GLBSceneLoader.LightingTargets?
        var lastPresetTrigger: Int = -1
        var lastFinish: MouseFinish?
        var lastSelected: Mouse3DPart?
        var lastHovered: Mouse3DPart?
        var lastDpiLed: DpiLedConfig?
        var lastStageColor: NoirCore.RGBColor?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> InteractiveSCNView {
        let scnView = InteractiveSCNView()
        scnView.allowsCameraControl = false
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = .clear
        scnView.preferredFramesPerSecond = 60

        let scene = SCNScene()
        scnView.scene = scene

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 175
        ambient.light?.color = NSColor(white: 0.96, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 500
        keyLight.light?.color = NSColor(srgbRed: 1.0, green: 0.98, blue: 0.95, alpha: 1.0)
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3.0, -Float.pi / 4.2, 0)
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 210
        fillLight.light?.color = NSColor(srgbRed: 0.86, green: 0.92, blue: 1.0, alpha: 1.0)
        fillLight.eulerAngles = SCNVector3(-Float.pi / 4.0, Float.pi * 0.72, 0)
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 240
        rimLight.light?.color = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.92, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 8.0, Float.pi, 0)
        scene.rootNode.addChildNode(rimLight)

        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.01
        cameraNode.camera?.zFar = 2.0
        cameraNode.camera?.fieldOfView = 32
        scene.rootNode.addChildNode(cameraNode)
        scnView.pointOfView = cameraNode
        scnView.setCameraNode(cameraNode)
        scnView.setIdleSpinEnabled(!reduceMotion)
        context.coordinator.cameraNode = cameraNode

        if let root = GLBSceneLoader.loadMouseSceneRoot() {
            scene.rootNode.addChildNode(root)
            context.coordinator.mouseRoot = root
            let targets = GLBSceneLoader.lightingTargets(in: root)
            context.coordinator.lightingTargets = targets
            GLBSceneLoader.applyFinish(finish, to: root)
            GLBSceneLoader.applyHighlight(selected: selectedPart, hovered: hoveredPart, finish: finish, to: root)
            GLBSceneLoader.applyLighting(
                dpiLed: dpiLed,
                activeStageColor: activeStageColor,
                finish: finish,
                time: animationTime,
                to: targets
            )
            context.coordinator.lastDpiLed = dpiLed
            context.coordinator.lastStageColor = activeStageColor
        }

        scnView.setPreset(cameraPreset, animated: false)
        scnView.setHasSelection(selectedPart != nil)
        context.coordinator.lastPresetTrigger = presetTrigger
        context.coordinator.lastFinish = finish
        context.coordinator.lastSelected = selectedPart
        context.coordinator.lastHovered = hoveredPart

        scnView.onHoverPart = onHoverPart
        scnView.onSelectPart = onSelectPart
        scnView.onVisibilityChange = onVisibilityChange
        scnView.updatePlaybackState()
        return scnView
    }

    func updateNSView(_ scnView: InteractiveSCNView, context: Context) {
        scnView.onHoverPart = onHoverPart
        scnView.onSelectPart = onSelectPart
        scnView.onVisibilityChange = onVisibilityChange
        scnView.setIdleSpinEnabled(!reduceMotion)
        scnView.setHasSelection(selectedPart != nil)

        if context.coordinator.lastPresetTrigger != presetTrigger {
            scnView.setPreset(cameraPreset, animated: !reduceMotion)
            context.coordinator.lastPresetTrigger = presetTrigger
        }

        guard let root = context.coordinator.mouseRoot else { return }

        let finishChanged = context.coordinator.lastFinish != finish
        let highlightChanged = finishChanged ||
            context.coordinator.lastSelected != selectedPart ||
            context.coordinator.lastHovered != hoveredPart

        if finishChanged {
            GLBSceneLoader.applyFinish(finish, to: root)
        }
        if highlightChanged {
            GLBSceneLoader.applyHighlight(selected: selectedPart, hovered: hoveredPart, finish: finish, to: root)
            context.coordinator.lastFinish = finish
            context.coordinator.lastSelected = selectedPart
            context.coordinator.lastHovered = hoveredPart
        }

        let isBreathing = dpiLed.enabled && dpiLed.mode == 2
        let lightingChanged = finishChanged ||
            context.coordinator.lastDpiLed != dpiLed ||
            context.coordinator.lastStageColor != activeStageColor

        if isBreathing || lightingChanged, let targets = context.coordinator.lightingTargets {
            GLBSceneLoader.applyLighting(
                dpiLed: dpiLed,
                activeStageColor: activeStageColor,
                finish: finish,
                time: animationTime,
                to: targets
            )
            context.coordinator.lastDpiLed = dpiLed
            context.coordinator.lastStageColor = activeStageColor
            if !scnView.isPlaying {
                scnView.needsDisplay = true
            }
        }
    }

    static func dismantleNSView(_ scnView: InteractiveSCNView, coordinator: Coordinator) {
        scnView.teardown()
        coordinator.mouseRoot = nil
        coordinator.cameraNode = nil
        coordinator.lightingTargets = nil
    }
}

private final class OrbitState: @unchecked Sendable {
    private let lock = NSLock()
    weak var cameraNode: SCNNode?

    let minDistance: Float = 0.145
    let maxDistance: Float = 0.275
    let minPitch: Float = -0.30
    let maxPitch: Float = 1.46
    let idleDelay: TimeInterval = 2.0
    let idleReturnRate: Float = 1.4
    let idleSpinSpeed: Float = 0.14 // slow continuous turntable spin when idle

    var homeYaw: Float = -2.42
    var homePitch: Float = 0.52
    var homeDistance: Float = 0.195

    var yaw: Float = -2.42
    var pitch: Float = 0.52
    var distance: Float = 0.195
    var activePreset: CameraPreset = .perspective
    var isDragging: Bool = false
    var isHovering: Bool = false
    var hasSelection: Bool = false
    var idleSpinEnabled: Bool = true
    var lastInteractionTime: TimeInterval = CACurrentMediaTime()
    var lastRenderTime: TimeInterval?

    func withLock<T>(_ body: (OrbitState) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(self)
    }

    func clamp(_ value: Float, min minVal: Float, max maxVal: Float) -> Float {
        Swift.max(minVal, Swift.min(maxVal, value))
    }

    func cameraPositionLocked() -> SCNVector3 {
        let d = CGFloat(clamp(distance, min: minDistance, max: maxDistance))
        let p = CGFloat(clamp(pitch, min: minPitch, max: maxPitch))
        let y = CGFloat(yaw)
        return SCNVector3(
            d * cos(p) * sin(y),
            d * sin(p),
            d * cos(p) * cos(y)
        )
    }
}

final class InteractiveSCNView: SCNView, SCNSceneRendererDelegate {
    var onHoverPart: ((Mouse3DPart?) -> Void)?
    var onSelectPart: ((Mouse3DPart) -> Void)?
    var onVisibilityChange: ((Bool) -> Void)?

    private let orbit = OrbitState()
    private var downPoint: NSPoint?
    private var trackingAreaRef: NSTrackingArea?
    private var presetAnimationEndTime: TimeInterval = 0
    private var playbackWakeTask: Task<Void, Never>?
    private var windowObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var lastReportedVisibility: Bool?

    convenience init() {
        self.init(frame: .zero, options: nil)
    }

    override init(frame frameRect: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frameRect, options: options)
        delegate = self
        installAppObservers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delegate = self
        installAppObservers()
    }

    func teardown() {
        playbackWakeTask?.cancel()
        playbackWakeTask = nil
        removeWindowObservers()
        for token in appObservers {
            NotificationCenter.default.removeObserver(token)
        }
        appObservers.removeAll()
        isPlaying = false
        delegate = nil
        scene = nil
    }

    private func installAppObservers() {
        let center = NotificationCenter.default
        let handleVisibility: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updatePlaybackState()
            }
        }
        appObservers.append(center.addObserver(forName: NSApplication.didHideNotification, object: NSApp, queue: .main, using: handleVisibility))
        appObservers.append(center.addObserver(forName: NSApplication.didUnhideNotification, object: NSApp, queue: .main, using: handleVisibility))
        appObservers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main, using: handleVisibility))
        appObservers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: NSApp, queue: .main, using: handleVisibility))
    }

    private func removeWindowObservers() {
        for token in windowObservers {
            NotificationCenter.default.removeObserver(token)
        }
        windowObservers.removeAll()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeWindowObservers()
        if let win = window {
            let center = NotificationCenter.default
            let handleVisibility: @Sendable (Notification) -> Void = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePlaybackState()
                }
            }
            windowObservers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main, using: handleVisibility))
        }
        updatePlaybackState()
    }

    private var isWindowActuallyVisible: Bool {
        guard let win = window,
              NSApp.isActive,
              !NSApp.isHidden,
              win.isVisible,
              !win.isMiniaturized,
              win.occlusionState.contains(.visible)
        else { return false }
        return true
    }

    func updatePlaybackState() {
        playbackWakeTask?.cancel()
        playbackWakeTask = nil

        let visible = isWindowActuallyVisible
        if lastReportedVisibility != visible {
            lastReportedVisibility = visible
            onVisibilityChange?(visible)
        }

        guard visible else {
            if isPlaying {
                isPlaying = false
            }
            orbit.withLock { $0.lastRenderTime = nil }
            return
        }

        let now = CACurrentMediaTime()
        let (shouldPlay, targetFPS, wakeDelay): (Bool, Int, TimeInterval?) = orbit.withLock { state in
            let presetAnimating = now < presetAnimationEndTime
            let canIdleSpin = state.idleSpinEnabled &&
                state.activePreset == .perspective &&
                !state.hasSelection &&
                !state.isHovering &&
                !state.isDragging

            if presetAnimating {
                let remaining = presetAnimationEndTime - now
                return (true, 60, canIdleSpin ? remaining : remaining + 0.02)
            }

            if canIdleSpin {
                let elapsed = now - state.lastInteractionTime
                if elapsed >= state.idleDelay {
                    return (true, 30, nil)
                }
                return (false, 60, state.idleDelay - elapsed)
            }

            return (false, 60, nil)
        }

        if preferredFramesPerSecond != targetFPS {
            preferredFramesPerSecond = targetFPS
        }

        if isPlaying != shouldPlay {
            if !shouldPlay {
                orbit.withLock { $0.lastRenderTime = nil }
            }
            isPlaying = shouldPlay
        }

        if let wakeDelay {
            let clamped = max(0.02, wakeDelay)
            playbackWakeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(clamped))
                guard !Task.isCancelled else { return }
                self?.updatePlaybackState()
            }
        }
    }

    func setCameraNode(_ node: SCNNode) {
        orbit.withLock { $0.cameraNode = node }
    }

    func setIdleSpinEnabled(_ enabled: Bool) {
        let changed = orbit.withLock { state -> Bool in
            guard state.idleSpinEnabled != enabled else { return false }
            state.idleSpinEnabled = enabled
            return true
        }
        if changed {
            updatePlaybackState()
        }
    }

    func setHasSelection(_ hasSelection: Bool) {
        let changed = orbit.withLock { state -> Bool in
            guard state.hasSelection != hasSelection else { return false }
            state.hasSelection = hasSelection
            return true
        }
        if changed {
            updatePlaybackState()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func setPreset(_ preset: CameraPreset, animated: Bool) {
        let now = CACurrentMediaTime()
        let (cam, pos) = orbit.withLock { state -> (SCNNode?, SCNVector3) in
            let target: (Float, Float, Float) = switch preset {
            case .perspective: (-2.42, 0.52, 0.195)
            case .top: (0.0, 1.46, 0.195)
            case .front: (-Float.pi, 0.32, 0.185)
            case .side: (-Float.pi / 2.0, 0.11, 0.19)
            case .rear: (0.39, 0.50, 0.185)
            }
            state.activePreset = preset
            state.homeYaw = target.0
            state.homePitch = target.1
            state.homeDistance = target.2
            state.yaw = target.0
            state.pitch = target.1
            state.distance = target.2
            state.lastInteractionTime = now
            return (state.cameraNode, state.cameraPositionLocked())
        }
        if animated {
            presetAnimationEndTime = now + 0.34
        }
        applyCameraTransform(cam: cam, pos: pos, animated: animated)
        updatePlaybackState()
    }

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let now = CACurrentMediaTime()
        let update: (SCNNode, SCNVector3)? = orbit.withLock { state in
            defer { state.lastRenderTime = time }
            guard state.idleSpinEnabled,
                  state.activePreset == .perspective,
                  !state.isDragging,
                  !state.isHovering,
                  !state.hasSelection,
                  (now - state.lastInteractionTime) >= state.idleDelay,
                  let prev = state.lastRenderTime,
                  let cam = state.cameraNode
            else { return nil }

            let dt = Float(min(0.1, max(0.0, time - prev)))
            let alpha = 1.0 - exp(-state.idleReturnRate * dt)
            let dp = state.homePitch - state.pitch
            let dd = state.homeDistance - state.distance
            state.pitch = abs(dp) < 0.001
                ? state.homePitch
                : state.clamp(state.pitch + dp * alpha, min: state.minPitch, max: state.maxPitch)
            state.distance = abs(dd) < 0.0005
                ? state.homeDistance
                : state.clamp(state.distance + dd * alpha, min: state.minDistance, max: state.maxDistance)
            state.yaw += dt * state.idleSpinSpeed
            return (cam, state.cameraPositionLocked())
        }

        if let (cam, pos) = update {
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            cam.position = pos
            cam.look(at: SCNVector3(0, 0, 0))
            SCNTransaction.commit()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        orbit.withLock { $0.isHovering = true }
        updatePlaybackState()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let wasHovering = orbit.withLock { state -> Bool in
            let prev = state.isHovering
            state.isHovering = true
            return prev
        }
        if !wasHovering {
            updatePlaybackState()
        }
        let loc = convert(event.locationInWindow, from: nil)
        onHoverPart?(hitPart(at: loc))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        let now = CACurrentMediaTime()
        orbit.withLock { state in
            state.isHovering = false
            state.lastInteractionTime = now
        }
        onHoverPart?(nil)
        updatePlaybackState()
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        let now = CACurrentMediaTime()
        orbit.withLock { state in
            state.isDragging = true
            state.lastInteractionTime = now
        }
        updatePlaybackState()
    }

    override func mouseDragged(with event: NSEvent) {
        let now = CACurrentMediaTime()
        let (cam, pos) = orbit.withLock { state -> (SCNNode?, SCNVector3?) in
            guard state.isDragging else { return (nil, nil) }
            state.yaw -= Float(event.deltaX) * 0.01
            state.pitch = state.clamp(state.pitch + Float(event.deltaY) * 0.01, min: state.minPitch, max: state.maxPitch)
            state.lastInteractionTime = now
            return (state.cameraNode, state.cameraPositionLocked())
        }
        if let pos {
            applyCameraTransform(cam: cam, pos: pos, animated: false)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let now = CACurrentMediaTime()
        orbit.withLock { state in
            state.isDragging = false
            state.lastInteractionTime = now
        }
        let upPoint = convert(event.locationInWindow, from: nil)
        updatePlaybackState()
        guard let down = downPoint else { return }
        downPoint = nil
        let dx = upPoint.x - down.x
        let dy = upPoint.y - down.y
        if hypot(dx, dy) < 5.0, let part = hitPart(at: upPoint) {
            onSelectPart?(part)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let dy = Float(event.scrollingDeltaY)
        guard abs(dy) > abs(Float(event.scrollingDeltaX)) else {
            super.scrollWheel(with: event)
            return
        }
        let scale: Float = event.hasPreciseScrollingDeltas ? 0.0006 : 0.008
        let now = CACurrentMediaTime()
        let result = orbit.withLock { state -> (SCNNode?, SCNVector3)? in
            let next = state.clamp(state.distance + dy * scale, min: state.minDistance, max: state.maxDistance)
            guard next != state.distance else { return nil }
            state.distance = next
            state.lastInteractionTime = now
            return (state.cameraNode, state.cameraPositionLocked())
        }

        if let (cam, pos) = result {
            applyCameraTransform(cam: cam, pos: pos, animated: false)
            updatePlaybackState()
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }

    override func magnify(with event: NSEvent) {
        let now = CACurrentMediaTime()
        let result = orbit.withLock { state -> (SCNNode?, SCNVector3)? in
            let next = state.clamp(state.distance - Float(event.magnification) * 0.14, min: state.minDistance, max: state.maxDistance)
            guard next != state.distance else { return nil }
            state.distance = next
            state.lastInteractionTime = now
            return (state.cameraNode, state.cameraPositionLocked())
        }
        if let (cam, pos) = result {
            applyCameraTransform(cam: cam, pos: pos, animated: false)
            updatePlaybackState()
        }
    }

    private func applyCameraTransform(cam: SCNNode?, pos: SCNVector3, animated: Bool) {
        guard let cam else { return }
        let update = {
            cam.position = pos
            cam.look(at: SCNVector3(0, 0, 0))
        }
        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.28
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            update()
            SCNTransaction.commit()
        } else {
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            update()
            SCNTransaction.commit()
        }
    }

    private func hitPart(at point: NSPoint) -> Mouse3DPart? {
        let hits = hitTest(point, options: [
            SCNHitTestOption.searchMode: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.ignoreHiddenNodes: true,
        ])
        for hit in hits {
            var cur: SCNNode? = hit.node
            while let node = cur {
                if let name = node.name, name.hasPrefix("part:") {
                    return Mouse3DPart(rawValue: String(name.dropFirst(5)))
                }
                cur = node.parent
            }
        }
        return nil
    }
}
