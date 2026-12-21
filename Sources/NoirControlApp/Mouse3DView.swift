import SwiftUI
import SceneKit
import AppKit
import simd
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

private struct PresetTransition {
    let startTime: TimeInterval
    let duration: TimeInterval
    let startYaw: Float
    let yawDelta: Float
    let startPitch: Float
    let targetPitch: Float
    let startDistance: Float
    let targetDistance: Float
}

@MainActor
private final class OrbitState {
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
    var presetTransition: PresetTransition?
    var isDragging: Bool = false
    var isHovering: Bool = false
    var hasSelection: Bool = false
    var idleSpinEnabled: Bool = true
    var lastInteractionTime: TimeInterval = CACurrentMediaTime()
    var lastStepTime: TimeInterval?

    func clamp(_ value: Float, min minVal: Float, max maxVal: Float) -> Float {
        Swift.max(minVal, Swift.min(maxVal, value))
    }

    func normalizeAngle(_ angle: Float) -> Float {
        var wrapped = angle.truncatingRemainder(dividingBy: 2.0 * .pi)
        if wrapped > .pi { wrapped -= 2.0 * .pi }
        if wrapped < -.pi { wrapped += 2.0 * .pi }
        return wrapped
    }

    func shortestAngleDelta(from start: Float, to target: Float) -> Float {
        normalizeAngle(target - start)
    }

    func cameraTransform() -> (SIMD3<Float>, simd_quatf) {
        let d = clamp(distance, min: minDistance, max: maxDistance)
        let p = clamp(pitch, min: minPitch, max: maxPitch)
        let y = normalizeAngle(yaw)
        let pos = SIMD3<Float>(
            d * cos(p) * sin(y),
            d * sin(p),
            d * cos(p) * cos(y)
        )
        let orient = simd_quatf(angle: y, axis: SIMD3<Float>(0, 1, 0))
            * simd_quatf(angle: -p, axis: SIMD3<Float>(1, 0, 0))
        return (pos, orient)
    }
}

final class InteractiveSCNView: SCNView {
    var onHoverPart: ((Mouse3DPart?) -> Void)?
    var onSelectPart: ((Mouse3DPart) -> Void)?
    var onVisibilityChange: ((Bool) -> Void)?

    private let orbit = OrbitState()
    private var downPoint: NSPoint?
    private var lastDragPoint: NSPoint?
    private var trackingAreaRef: NSTrackingArea?
    private var displayLink: CADisplayLink?
    private var playbackWakeTask: Task<Void, Never>?
    private var windowObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var lastReportedVisibility: Bool?

    convenience init() {
        self.init(frame: .zero, options: nil)
    }

    override init(frame frameRect: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frameRect, options: options)
        installAppObservers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installAppObservers()
    }

    func teardown() {
        playbackWakeTask?.cancel()
        playbackWakeTask = nil
        displayLink?.invalidate()
        displayLink = nil
        removeWindowObservers()
        for token in appObservers {
            NotificationCenter.default.removeObserver(token)
        }
        appObservers.removeAll()
        isPlaying = false
        scene = nil
    }

    private func clearTransientPointerState() {
        downPoint = nil
        lastDragPoint = nil
        let hadHover = orbit.isHovering
        orbit.isDragging = false
        orbit.isHovering = false
        if hadHover {
            onHoverPart?(nil)
        }
    }

    private func installAppObservers() {
        let center = NotificationCenter.default
        let handleVisibility: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updatePlaybackState()
            }
        }
        let handleResign: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clearTransientPointerState()
                self?.updatePlaybackState()
            }
        }
        appObservers.append(center.addObserver(forName: NSApplication.didHideNotification, object: NSApp, queue: .main, using: handleResign))
        appObservers.append(center.addObserver(forName: NSApplication.didUnhideNotification, object: NSApp, queue: .main, using: handleVisibility))
        appObservers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main, using: handleResign))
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
        displayLink?.invalidate()
        displayLink = nil

        if let win = window {
            let center = NotificationCenter.default
            let handleVisibility: @Sendable (Notification) -> Void = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePlaybackState()
                }
            }
            let handleResign: @Sendable (Notification) -> Void = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.clearTransientPointerState()
                    self?.updatePlaybackState()
                }
            }
            windowObservers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: win, queue: .main, using: handleVisibility))
            windowObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: win, queue: .main, using: handleResign))
            windowObservers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main, using: handleResign))

            let link = displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            displayLink = link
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
            displayLink?.isPaused = true
            if isPlaying {
                isPlaying = false
            }
            orbit.lastStepTime = nil
            return
        }

        let now = CACurrentMediaTime()
        let shouldPlay: Bool
        let targetFPS: Int
        let wakeDelay: TimeInterval?

        if orbit.presetTransition != nil {
            shouldPlay = true
            targetFPS = 60
            wakeDelay = nil
        } else {
            let canIdleSpin = orbit.idleSpinEnabled &&
                orbit.activePreset == .perspective &&
                !orbit.hasSelection &&
                !orbit.isHovering &&
                !orbit.isDragging

            if canIdleSpin {
                let elapsed = now - orbit.lastInteractionTime
                if elapsed >= orbit.idleDelay {
                    shouldPlay = true
                    targetFPS = 30
                    wakeDelay = nil
                } else {
                    shouldPlay = false
                    targetFPS = 60
                    wakeDelay = orbit.idleDelay - elapsed
                }
            } else {
                shouldPlay = false
                targetFPS = 60
                wakeDelay = nil
            }
        }

        if preferredFramesPerSecond != targetFPS {
            preferredFramesPerSecond = targetFPS
        }

        displayLink?.preferredFrameRateRange = CAFrameRateRange(
            minimum: Float(targetFPS),
            maximum: Float(targetFPS),
            preferred: Float(targetFPS)
        )
        displayLink?.isPaused = !shouldPlay

        if isPlaying != shouldPlay {
            if !shouldPlay {
                orbit.lastStepTime = nil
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
        orbit.cameraNode = node
    }

    func setIdleSpinEnabled(_ enabled: Bool) {
        guard orbit.idleSpinEnabled != enabled else { return }
        orbit.idleSpinEnabled = enabled
        updatePlaybackState()
    }

    func setHasSelection(_ hasSelection: Bool) {
        guard orbit.hasSelection != hasSelection else { return }
        orbit.hasSelection = hasSelection
        updatePlaybackState()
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
        let target: (Float, Float, Float) = switch preset {
        case .perspective: (-2.42, 0.52, 0.195)
        case .top: (0.0, 1.46, 0.195)
        case .front: (-Float.pi, 0.32, 0.185)
        case .side: (-Float.pi / 2.0, 0.11, 0.19)
        case .rear: (0.39, 0.50, 0.185)
        }
        let targetYaw = orbit.normalizeAngle(target.0)
        let targetPitch = orbit.clamp(target.1, min: orbit.minPitch, max: orbit.maxPitch)
        let targetDistance = orbit.clamp(target.2, min: orbit.minDistance, max: orbit.maxDistance)

        orbit.activePreset = preset
        orbit.homeYaw = targetYaw
        orbit.homePitch = targetPitch
        orbit.homeDistance = targetDistance
        orbit.lastInteractionTime = now

        if animated {
            orbit.presetTransition = PresetTransition(
                startTime: now,
                duration: 0.28,
                startYaw: orbit.yaw,
                yawDelta: orbit.shortestAngleDelta(from: orbit.yaw, to: targetYaw),
                startPitch: orbit.pitch,
                targetPitch: targetPitch,
                startDistance: orbit.distance,
                targetDistance: targetDistance
            )
            orbit.lastStepTime = now
        } else {
            orbit.presetTransition = nil
            orbit.yaw = targetYaw
            orbit.pitch = targetPitch
            orbit.distance = targetDistance
            applyCamera()
        }
        updatePlaybackState()
    }

    @objc private func handleDisplayLink(_ sender: CADisplayLink) {
        let now = CACurrentMediaTime()
        let prev = orbit.lastStepTime
        orbit.lastStepTime = now

        if let tr = orbit.presetTransition {
            let progress = Float(min(1.0, max(0.0, (now - tr.startTime) / tr.duration)))
            let eased = progress * progress * (3.0 - 2.0 * progress)
            orbit.yaw = orbit.normalizeAngle(tr.startYaw + tr.yawDelta * eased)
            orbit.pitch = tr.startPitch + (tr.targetPitch - tr.startPitch) * eased
            orbit.distance = tr.startDistance + (tr.targetDistance - tr.startDistance) * eased
            applyCamera()
            if progress >= 1.0 {
                orbit.presetTransition = nil
                orbit.lastInteractionTime = now
                updatePlaybackState()
            }
            return
        }

        guard orbit.idleSpinEnabled,
              orbit.activePreset == .perspective,
              !orbit.isDragging,
              !orbit.isHovering,
              !orbit.hasSelection,
              (now - orbit.lastInteractionTime) >= orbit.idleDelay,
              let prev
        else { return }

        let dt = Float(min(0.1, max(0.0, now - prev)))
        let alpha = 1.0 - exp(-orbit.idleReturnRate * dt)
        let dp = orbit.homePitch - orbit.pitch
        let dd = orbit.homeDistance - orbit.distance
        orbit.pitch = abs(dp) < 0.001
            ? orbit.homePitch
            : orbit.clamp(orbit.pitch + dp * alpha, min: orbit.minPitch, max: orbit.maxPitch)
        orbit.distance = abs(dd) < 0.0005
            ? orbit.homeDistance
            : orbit.clamp(orbit.distance + dd * alpha, min: orbit.minDistance, max: orbit.maxDistance)
        orbit.yaw = orbit.normalizeAngle(orbit.yaw + dt * orbit.idleSpinSpeed)
        applyCamera()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        orbit.isHovering = true
        updatePlaybackState()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if !orbit.isHovering {
            orbit.isHovering = true
            updatePlaybackState()
        }
        let loc = convert(event.locationInWindow, from: nil)
        onHoverPart?(hitPart(at: loc))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        orbit.isHovering = false
        orbit.lastInteractionTime = CACurrentMediaTime()
        onHoverPart?(nil)
        updatePlaybackState()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        downPoint = point
        lastDragPoint = point
        orbit.presetTransition = nil
        orbit.isDragging = true
        orbit.lastInteractionTime = CACurrentMediaTime()
        updatePlaybackState()
    }

    override func mouseDragged(with event: NSEvent) {
        guard orbit.isDragging else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx: Float
        let dy: Float
        if let prev = lastDragPoint {
            dx = max(-80.0, min(80.0, Float(point.x - prev.x)))
            dy = max(-80.0, min(80.0, Float(point.y - prev.y)))
        } else {
            dx = max(-80.0, min(80.0, Float(event.deltaX)))
            dy = max(-80.0, min(80.0, -Float(event.deltaY)))
        }
        lastDragPoint = point

        orbit.presetTransition = nil
        orbit.yaw = orbit.normalizeAngle(orbit.yaw - dx * 0.01)
        orbit.pitch = orbit.clamp(orbit.pitch - dy * 0.01, min: orbit.minPitch, max: orbit.maxPitch)
        orbit.lastInteractionTime = CACurrentMediaTime()
        applyCamera()
    }

    override func mouseUp(with event: NSEvent) {
        lastDragPoint = nil
        orbit.isDragging = false
        orbit.lastInteractionTime = CACurrentMediaTime()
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
        let next = orbit.clamp(orbit.distance + dy * scale, min: orbit.minDistance, max: orbit.maxDistance)
        guard next != orbit.distance else {
            nextResponder?.scrollWheel(with: event)
            return
        }
        orbit.presetTransition = nil
        orbit.distance = next
        orbit.lastInteractionTime = CACurrentMediaTime()
        applyCamera()
        updatePlaybackState()
    }

    override func magnify(with event: NSEvent) {
        let next = orbit.clamp(orbit.distance - Float(event.magnification) * 0.14, min: orbit.minDistance, max: orbit.maxDistance)
        guard next != orbit.distance else { return }
        orbit.presetTransition = nil
        orbit.distance = next
        orbit.lastInteractionTime = CACurrentMediaTime()
        applyCamera()
        updatePlaybackState()
    }

    private func applyCamera() {
        guard let cam = orbit.cameraNode else { return }
        let (pos, orient) = orbit.cameraTransform()
        cam.removeAllAnimations()
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        cam.simdPosition = pos
        cam.simdOrientation = orient
        SCNTransaction.commit()
        if !isPlaying {
            needsDisplay = true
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
