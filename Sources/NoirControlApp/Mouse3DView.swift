import SwiftUI
import SceneKit
import AppKit
import NoirCore

struct Mouse3DPanel: View {
    let store: DeviceStore
    var height: CGFloat = 270
    var selectedButtonIndex: Int?
    var interactiveButtons: Bool = true
    var darkStudio: Bool = false
    var onSelectButton: ((Int) -> Void)?

    @AppStorage("noir.mouseFinish") private var finishRaw: String = MouseFinish.white.rawValue
    @State private var cameraPreset: CameraPreset = .perspective
    @State private var hoveredPart: Mouse3DPart?

    private var finish: MouseFinish {
        MouseFinish(rawValue: finishRaw) ?? .white
    }

    private var needsAnimation: Bool {
        let dpiAnim = store.config.dpiLed.enabled && store.config.dpiLed.mode == 2
        let barAnim = store.config.ledBar.enabled && [1, 4, 5, 6].contains(store.config.ledBar.mode)
        return dpiAnim || barAnim
    }

    private var activeStageIndex: Int {
        Int(store.config.activeDpiStage)
    }

    private var activeStageColor: NoirCore.RGBColor {
        let idx = activeStageIndex
        guard idx >= 0 && idx < store.config.dpiStages.count else {
            return NoirCore.RGBColor(r: 255, g: 255, b: 255)
        }
        return store.config.dpiStages[idx].color
    }

    private var ledAuraColor: Color {
        if store.config.ledBar.enabled && store.config.ledBar.mode == 2 {
            return store.config.ledBar.color.swiftUIColor
        }
        return activeStageColor.swiftUIColor
    }

    var body: some View {
        VStack(spacing: 0) {
            // 3D Stage Canvas
            ZStack {
                studioBackdrop

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !needsAnimation)) { context in
                    MouseSCNRepresentable(
                        finish: finish,
                        cameraPreset: cameraPreset,
                        selectedPart: selectedButtonIndex.flatMap { Mouse3DPart.from(buttonIndex: $0) },
                        hoveredPart: interactiveButtons ? hoveredPart : nil,
                        dpiLed: store.config.dpiLed,
                        activeStageColor: activeStageColor,
                        ledBar: store.config.ledBar,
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
                        }
                    )
                }

                // Floating Top Studio HUD
                VStack {
                    HStack(alignment: .top) {
                        // Top-left studio badge
                        HStack(spacing: 7) {
                            NoirLogoMark(
                                size: 14,
                                color: darkStudio ? .white : .primary,
                                accentCorner: NoirTheme.accent
                            )
                            Text("M1-NEX")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(darkStudio ? Color.white.opacity(0.88) : Color.primary.opacity(0.82))
                            Text("·")
                                .foregroundStyle(darkStudio ? Color.white.opacity(0.35) : Color.secondary)
                            Text(finish == .white ? "Chalk" : "Obsidian")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(darkStudio ? Color.white.opacity(0.60) : Color.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(
                                darkStudio ? Color.white.opacity(0.12) : NoirTheme.border,
                                lineWidth: 1
                            )
                        )

                        Spacer()

                        // Top-right Finish + Camera controls
                        HStack(spacing: 8) {
                            // Swatch finish selector
                            HStack(spacing: 4) {
                                finishSwatchButton(.white, fill: Color(white: 0.90), label: "Chalk White")
                                finishSwatchButton(.black, fill: Color(white: 0.14), label: "Obsidian Black")
                            }
                            .padding(3)
                            .background(darkStudio ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                            .clipShape(Capsule())

                            // Camera Angle pills
                            HStack(spacing: 2) {
                                ForEach(CameraPreset.allCases) { preset in
                                    let selected = cameraPreset == preset
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            cameraPreset = preset
                                        }
                                    } label: {
                                        Text(preset.rawValue)
                                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                            .foregroundStyle(
                                                selected
                                                    ? Color.white
                                                    : (darkStudio ? Color.white.opacity(0.75) : Color.primary.opacity(0.8))
                                            )
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule()
                                                    .fill(selected ? NoirTheme.accent : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(2)
                            .background(darkStudio ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                            .clipShape(Capsule())
                        }
                        .padding(5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(
                                darkStudio ? Color.white.opacity(0.12) : NoirTheme.border,
                                lineWidth: 1
                            )
                        )
                    }
                    .padding(12)

                    Spacer()
                }
            }
            .frame(height: height)
            .clipped()

            // Docked Stage Telemetry Bar
            Rectangle()
                .fill(darkStudio ? Color.white.opacity(0.08) : NoirTheme.border)
                .frame(height: 1)

            HStack(spacing: 12) {
                if let activePart = hoveredPart ?? selectedButtonIndex.flatMap({ Mouse3DPart.from(buttonIndex: $0) }),
                   let btnIdx = activePart.buttonIndex,
                   btnIdx < store.config.keys.count {
                    let binding = store.config.keys[btnIdx]
                    HStack(spacing: 8) {
                        Text("B\(btnIdx + 1)")
                            .font(.system(size: 10.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(NoirTheme.accent, in: Capsule())

                        Text(activePart.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(darkStudio ? Color.white : Color.primary)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(darkStudio ? Color.white.opacity(0.45) : Color.secondary)

                        Text(binding.action.summary(buttonNumber: btnIdx + 1))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(binding.action.categoryColor)
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: interactiveButtons ? "hand.tap" : "rotate.3d")
                            .font(.system(size: 11))
                            .foregroundStyle(darkStudio ? Color.white.opacity(0.55) : Color.secondary)
                        Text(interactiveButtons
                             ? "Drag to orbit · Scroll to zoom · Click any button on the shell to remap"
                             : "Drag to orbit · Scroll to zoom · Live LED simulation")
                            .font(.system(size: 11.5))
                            .foregroundStyle(darkStudio ? Color.white.opacity(0.62) : Color.secondary)
                    }
                }

                Spacer()

                HStack(spacing: 10) {
                    Text("\(store.config.pollingRate) Hz")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(darkStudio ? Color.white.opacity(0.75) : Color.secondary)

                    if activeStageIndex < store.config.dpiStages.count {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(activeStageColor.swiftUIColor)
                                .frame(width: 8, height: 8)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 0.5)
                                )
                            Text("\(store.config.dpiStages[activeStageIndex].dpi) DPI")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(darkStudio ? Color.white : Color.primary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            darkStudio ? Color.white.opacity(0.09) : NoirTheme.controlFill,
                            in: Capsule()
                        )
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(darkStudio ? Color(red: 0.06, green: 0.065, blue: 0.085) : NoirTheme.cardElevated)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(darkStudio ? Color.white.opacity(0.11) : NoirTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 6)
    }

    private func finishSwatchButton(_ target: MouseFinish, fill: Color, label: String) -> some View {
        let selected = finish == target
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                finishRaw = target.rawValue
            }
        } label: {
            Circle()
                .fill(fill)
                .frame(width: 14, height: 14)
                .overlay(
                    Circle()
                        .strokeBorder(
                            selected ? NoirTheme.accent : Color.gray.opacity(0.45),
                            lineWidth: selected ? 2.0 : 1.0
                        )
                )
        }
        .buttonStyle(.plain)
        .help(label)
    }

    @ViewBuilder
    private var studioBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: darkStudio
                    ? [NoirTheme.lightingStageTop, NoirTheme.lightingStageBottom]
                    : [NoirTheme.stageTop, NoirTheme.stageBottom],
                startPoint: .top,
                endPoint: .bottom
            )

            // Subtle ambient radial halo matching active LED / stage color
            RadialGradient(
                colors: [
                    ledAuraColor.opacity(darkStudio ? 0.16 : 0.09),
                    Color.clear
                ],
                center: .center,
                startRadius: 10,
                endRadius: 230
            )

            // Precision dot-matrix studio grid
            Canvas { ctx, size in
                let step: CGFloat = 20
                let dotColor = darkStudio ? Color.white.opacity(0.055) : Color.primary.opacity(0.05)
                var y: CGFloat = 12
                while y < size.height {
                    var x: CGFloat = 12
                    while x < size.width {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)),
                            with: .color(dotColor)
                        )
                        x += step
                    }
                    y += step
                }
            }
        }
    }
}

private struct MouseSCNRepresentable: NSViewRepresentable {
    let finish: MouseFinish
    let cameraPreset: CameraPreset
    let selectedPart: Mouse3DPart?
    let hoveredPart: Mouse3DPart?
    let dpiLed: DpiLedConfig
    let activeStageColor: NoirCore.RGBColor
    let ledBar: LedBarConfig
    let animationTime: TimeInterval
    let onHoverPart: (Mouse3DPart?) -> Void
    let onSelectPart: (Mouse3DPart) -> Void

    final class Coordinator {
        var mouseRoot: SCNNode?
        var cameraNode: SCNNode?
        var lastPreset: CameraPreset?
        var lastFinish: MouseFinish?
        var lastSelected: Mouse3DPart?
        var lastHovered: Mouse3DPart?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> InteractiveSCNView {
        let scnView = InteractiveSCNView()
        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = .clear

        let scene = SCNScene()
        scnView.scene = scene

        // Studio 3-point lighting tuned for crisp shell bevels and wheel contrast
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 175
        ambient.light?.color = NSColor(white: 0.96, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 520
        keyLight.light?.color = NSColor(srgbRed: 1.0, green: 0.98, blue: 0.95, alpha: 1.0)
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3.0, -Float.pi / 4.2, 0)
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 220
        fillLight.light?.color = NSColor(srgbRed: 0.86, green: 0.92, blue: 1.0, alpha: 1.0)
        fillLight.eulerAngles = SCNVector3(-Float.pi / 4.0, Float.pi * 0.72, 0)
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 260
        rimLight.light?.color = NSColor(srgbRed: 1.0, green: 0.96, blue: 0.92, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 8.0, Float.pi, 0)
        scene.rootNode.addChildNode(rimLight)

        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.005
        cameraNode.camera?.zFar = 5.0
        cameraNode.camera?.fieldOfView = 33
        scene.rootNode.addChildNode(cameraNode)
        scnView.pointOfView = cameraNode
        context.coordinator.cameraNode = cameraNode

        if let root = GLBSceneLoader.loadMouseSceneRoot() {
            scene.rootNode.addChildNode(root)
            context.coordinator.mouseRoot = root
            GLBSceneLoader.applyFinish(finish, to: root)
            GLBSceneLoader.applyHighlight(selected: selectedPart, hovered: hoveredPart, finish: finish, to: root)
            GLBSceneLoader.applyLighting(
                dpiLed: dpiLed,
                activeStageColor: activeStageColor,
                ledBar: ledBar,
                time: animationTime,
                to: root
            )
        }

        applyCamera(preset: cameraPreset, to: cameraNode, animated: false)
        context.coordinator.lastPreset = cameraPreset
        context.coordinator.lastFinish = finish

        scnView.onHoverPart = onHoverPart
        scnView.onSelectPart = onSelectPart
        return scnView
    }

    func updateNSView(_ scnView: InteractiveSCNView, context: Context) {
        scnView.onHoverPart = onHoverPart
        scnView.onSelectPart = onSelectPart

        if context.coordinator.lastPreset != cameraPreset, let cam = context.coordinator.cameraNode {
            applyCamera(preset: cameraPreset, to: cam, animated: true)
            context.coordinator.lastPreset = cameraPreset
        }

        guard let root = context.coordinator.mouseRoot else { return }

        if context.coordinator.lastFinish != finish ||
            context.coordinator.lastSelected != selectedPart ||
            context.coordinator.lastHovered != hoveredPart {
            GLBSceneLoader.applyFinish(finish, to: root)
            GLBSceneLoader.applyHighlight(selected: selectedPart, hovered: hoveredPart, finish: finish, to: root)
            context.coordinator.lastFinish = finish
            context.coordinator.lastSelected = selectedPart
            context.coordinator.lastHovered = hoveredPart
        }

        GLBSceneLoader.applyLighting(
            dpiLed: dpiLed,
            activeStageColor: activeStageColor,
            ledBar: ledBar,
            time: animationTime,
            to: root
        )
    }

    private func applyCamera(preset: CameraPreset, to cam: SCNNode, animated: Bool) {
        let pos: SCNVector3
        switch preset {
        case .perspective:
            pos = SCNVector3(-0.11, 0.095, -0.125)
        case .top:
            pos = SCNVector3(0.0, 0.19, 0.008)
        case .side:
            pos = SCNVector3(-0.185, 0.02, 0.0)
        case .rear:
            pos = SCNVector3(0.06, 0.085, 0.145)
        }

        let apply = {
            cam.position = pos
            cam.look(at: SCNVector3(0, 0, 0))
        }
        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.35
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            apply()
            SCNTransaction.commit()
        } else {
            apply()
        }
    }
}

final class InteractiveSCNView: SCNView {
    var onHoverPart: ((Mouse3DPart?) -> Void)?
    var onSelectPart: ((Mouse3DPart) -> Void)?

    private var downPoint: NSPoint?
    private var trackingAreaRef: NSTrackingArea?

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

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let loc = convert(event.locationInWindow, from: nil)
        onHoverPart?(hitPart(at: loc))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverPart?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        let upPoint = convert(event.locationInWindow, from: nil)
        super.mouseUp(with: event)
        guard let down = downPoint else { return }
        downPoint = nil
        let dx = upPoint.x - down.x
        let dy = upPoint.y - down.y
        if hypot(dx, dy) < 5.0, let part = hitPart(at: upPoint) {
            onSelectPart?(part)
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
