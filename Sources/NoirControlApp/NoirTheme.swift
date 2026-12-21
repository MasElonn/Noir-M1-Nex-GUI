import SwiftUI
import AppKit
import NoirCore

// MARK: - Native macOS Surface Tokens & Translucency

enum NoirTheme {
    static let canvas = Color.clear
    static let surface = Color.primary.opacity(0.055)
    static let controlFill = Color.primary.opacity(0.07)
    static let border = Color(nsColor: .separatorColor).opacity(0.50)
    static let accent = Color.primary
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark ? .black : .white
    })
    static let monoTint = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark ? NSColor(white: 0.48, alpha: 1.0) : NSColor(white: 0.24, alpha: 1.0)
    })
    static let toggleTint = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0.29, green: 0.58, blue: 0.96, alpha: 1.0)
            : NSColor(srgbRed: 0.18, green: 0.47, blue: 0.90, alpha: 1.0)
    })

    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let danger = Color(nsColor: .systemRed)

    static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )

    static func batterySymbol(for level: UInt8) -> String {
        switch level {
        case 0...15: return "battery.0"
        case 16...35: return "battery.25"
        case 36...65: return "battery.50"
        case 66...89: return "battery.75"
        default: return "battery.100"
        }
    }

    static let menuBarConnectedIcon: NSImage = makeMenuBarIcon(alpha: 1.0)
    static let menuBarOfflineIcon: NSImage = makeMenuBarIcon(alpha: 0.5)

    private static func makeMenuBarIcon(alpha: CGFloat) -> NSImage {
        let targetSize = NSSize(width: 16, height: 16)
        let logoURL = Bundle.main.url(forResource: "noir-logo", withExtension: "png")
            ?? Bundle.module.url(forResource: "noir-logo", withExtension: "png")

        if let logoURL,
           let srcImage = NSImage(contentsOf: logoURL),
           let srcRep = srcImage.representations.compactMap({ $0 as? NSBitmapImageRep }).first {
            let w = srcRep.pixelsWide
            let h = srcRep.pixelsHigh
            if let tmplRep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: w,
                pixelsHigh: h,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) {
                for y in 0..<h {
                    for x in 0..<w {
                        guard let c = srcRep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                        let lum = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
                        let cutoutMask = max(0.0, min(1.0, (lum - 0.32) / 0.38))
                        let outAlpha = c.alphaComponent * (1.0 - cutoutMask) * alpha
                        tmplRep.setColor(
                            NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: outAlpha),
                            atX: x,
                            y: y
                        )
                    }
                }
                let image = NSImage(size: targetSize)
                image.addRepresentation(tmplRep)
                image.isTemplate = true
                return image
            }
        }

        // Vector fallback matching the Noir Gear rounded-squircle + negative-space N cutout
        let image = NSImage(size: targetSize, flipped: true) { rect in
            NSGraphicsContext.current?.saveGraphicsState()
            let outer = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.26, yRadius: rect.height * 0.26)
            outer.windingRule = .evenOdd

            let insetRect = rect.insetBy(dx: rect.width * 0.29, dy: rect.height * 0.27)
            let gap = insetRect.width * 0.20

            let topRight = NSBezierPath()
            topRight.move(to: NSPoint(x: insetRect.minX + gap, y: insetRect.minY))
            topRight.line(to: NSPoint(x: insetRect.maxX, y: insetRect.minY))
            topRight.line(to: NSPoint(x: insetRect.maxX, y: insetRect.maxY - gap))
            topRight.close()
            outer.append(topRight)

            let bottomLeft = NSBezierPath()
            bottomLeft.move(to: NSPoint(x: insetRect.minX, y: insetRect.minY + gap))
            bottomLeft.line(to: NSPoint(x: insetRect.minX, y: insetRect.maxY))
            bottomLeft.line(to: NSPoint(x: insetRect.maxX - gap, y: insetRect.maxY))
            bottomLeft.close()
            outer.append(bottomLeft)

            NSColor.black.withAlphaComponent(alpha).setFill()
            outer.fill()
            NSGraphicsContext.current?.restoreGraphicsState()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
    }
}

struct NoirGlassContainer<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func noirLiquidGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            let style: Glass = interactive ? .regular.interactive() : .regular
            self.glassEffect(style, in: shape)
        } else {
            self
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(NoirTheme.border, lineWidth: 0.75))
        }
    }
}

// MARK: - Noir Gear Brand Mark

struct NoirGearLogoView: View {
    var size: CGFloat = 22

    private static let cachedLogo: NSImage? = {
        let url = Bundle.main.url(forResource: "noir-logo", withExtension: "png")
            ?? Bundle.module.url(forResource: "noir-logo", withExtension: "png")
        guard let url else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let nsImage = Self.cachedLogo {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .accessibilityHidden(true)
        } else {
            NoirLogoMark(size: size, color: .primary)
        }
    }
}

struct NoirLogoMark: View {
    var size: CGFloat = 18
    var color: Color = .primary

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let r = w * 0.18
            let gap = w * 0.14

            let clipRect = CGRect(origin: .zero, size: canvasSize)
            let clipPath = Path(roundedRect: clipRect, cornerRadius: r, style: .continuous)
            ctx.clip(to: clipPath)

            var topRight = Path()
            topRight.move(to: CGPoint(x: gap, y: 0))
            topRight.addLine(to: CGPoint(x: w, y: 0))
            topRight.addLine(to: CGPoint(x: w, y: h - gap))
            topRight.closeSubpath()
            ctx.fill(topRight, with: .color(color))

            var bottomLeft = Path()
            bottomLeft.move(to: CGPoint(x: 0, y: gap))
            bottomLeft.addLine(to: CGPoint(x: 0, y: h))
            bottomLeft.addLine(to: CGPoint(x: w - gap, y: h))
            bottomLeft.closeSubpath()
            ctx.fill(bottomLeft, with: .color(color))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Grouped Layout Primitives

struct NoirGroup<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoirTheme.border, lineWidth: 0.75)
        )
    }
}

struct NoirSectionHeader<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let accessory: Accessory

    init(_ title: String, subtitle: String? = nil, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            accessory
        }
    }
}

struct NoirPageShell<HeaderAccessory: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let headerAccessory: HeaderAccessory
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder headerAccessory: () -> HeaderAccessory = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 20, weight: .semibold))
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    headerAccessory
                }

                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 28)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }
}

struct NoirHairlineDivider: View {
    var body: some View {
        Divider()
    }
}

// MARK: - Controls

struct NoirSettingRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 5)
    }
}

struct NoirPillOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

struct NoirSegmentedBar<Value: Hashable>: View {
    let options: [NoirPillOption<Value>]
    @Binding var selection: Value
    var compact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var segNS

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    if reduceMotion {
                        selection = option.value
                    } else {
                        withAnimation(.snappy(duration: 0.2)) {
                            selection = option.value
                        }
                    }
                } label: {
                    Text(option.label)
                        .font(.system(size: compact ? 11 : 12, weight: isSelected ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, compact ? 4 : 5)
                        .padding(.horizontal, compact ? 4 : 8)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(NoirTheme.border, lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "active-seg", in: segNS)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(NoirTheme.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct NoirSwitch: View {
    @Binding var isOn: Bool
    var controlSize: ControlSize = .regular

    var body: some View {
        Toggle("", isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(controlSize)
            .tint(NoirTheme.toggleTint)
    }
}

struct NoirPrecisionSlider: View {
    let title: String
    var subtitle: String? = nil
    let valueLabel: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var disabled: Bool = false
    var onCommit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13))
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Slider(value: $value, in: range, step: step) { editing in
                if !editing {
                    onCommit()
                }
            }
        }
        .opacity(disabled ? 0.45 : 1.0)
        .disabled(disabled)
    }
}

struct NoirKeycapBadge: View {
    let label: String
    var highlighted: Bool = false
    var compact: Bool = false

    var body: some View {
        Text(label)
            .font(.system(size: compact ? 11 : 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(highlighted ? NoirTheme.onAccent : Color.primary)
            .padding(.horizontal, compact ? 7 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(highlighted ? Color.primary : NoirTheme.controlFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(highlighted ? Color.clear : NoirTheme.border, lineWidth: 0.75)
            )
    }
}

extension KeyAction {
    var categoryIcon: String {
        switch self {
        case .disabled: return "nosign"
        case .mouse: return "computermouse"
        case .dpi, .dpiLock: return "scope"
        case .scrollHorizontal, .scrollVertical: return "arrow.up.arrow.down"
        case .fire: return "bolt"
        case .shortcut: return "command"
        case .media: return "play.circle"
        case .macro: return "list.bullet.rectangle"
        case .pollingRateSwitch: return "gauge.with.needle"
        case .rgbLampToggle: return "lightbulb"
        case .profileSwitch: return "square.stack.3d.up"
        case .custom: return "wrench.adjustable"
        }
    }
}
