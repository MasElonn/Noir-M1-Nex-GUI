import SwiftUI
import AppKit
import NoirCore

// MARK: - Noir Brand & Adaptive Surface Tokens

enum NoirTheme {
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        })
    }

    // Core Surfaces
    static let canvas = dynamic(
        dark: NSColor(srgbRed: 0.055, green: 0.059, blue: 0.075, alpha: 1.0),
        light: NSColor(srgbRed: 0.953, green: 0.957, blue: 0.969, alpha: 1.0)
    )

    static let sidebar = dynamic(
        dark: NSColor(srgbRed: 0.075, green: 0.080, blue: 0.100, alpha: 1.0),
        light: NSColor(srgbRed: 0.922, green: 0.929, blue: 0.945, alpha: 1.0)
    )

    static let card = dynamic(
        dark: NSColor(srgbRed: 0.094, green: 0.102, blue: 0.125, alpha: 1.0),
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0)
    )

    static let cardElevated = dynamic(
        dark: NSColor(srgbRed: 0.125, green: 0.135, blue: 0.165, alpha: 1.0),
        light: NSColor(srgbRed: 0.968, green: 0.972, blue: 0.980, alpha: 1.0)
    )

    static let controlFill = dynamic(
        dark: NSColor(srgbRed: 0.145, green: 0.157, blue: 0.192, alpha: 1.0),
        light: NSColor(srgbRed: 0.925, green: 0.933, blue: 0.949, alpha: 1.0)
    )

    // Borders
    static let border = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.085),
        light: NSColor(white: 0.0, alpha: 0.075)
    )

    static let borderStrong = dynamic(
        dark: NSColor(white: 1.0, alpha: 0.15),
        light: NSColor(white: 0.0, alpha: 0.14)
    )

    // Noir Signature Scroll-Wheel Burnt Orange Accent
    static let accent = dynamic(
        dark: NSColor(srgbRed: 1.000, green: 0.435, blue: 0.180, alpha: 1.0),
        light: NSColor(srgbRed: 0.918, green: 0.345, blue: 0.047, alpha: 1.0)
    )

    static let accentGlow = dynamic(
        dark: NSColor(srgbRed: 1.000, green: 0.435, blue: 0.180, alpha: 0.22),
        light: NSColor(srgbRed: 0.918, green: 0.345, blue: 0.047, alpha: 0.12)
    )

    // Semantic Status
    static let success = dynamic(
        dark: NSColor(srgbRed: 0.204, green: 0.827, blue: 0.478, alpha: 1.0),
        light: NSColor(srgbRed: 0.086, green: 0.639, blue: 0.290, alpha: 1.0)
    )

    static let warning = dynamic(
        dark: NSColor(srgbRed: 0.980, green: 0.706, blue: 0.200, alpha: 1.0),
        light: NSColor(srgbRed: 0.851, green: 0.467, blue: 0.024, alpha: 1.0)
    )

    static let danger = dynamic(
        dark: NSColor(srgbRed: 0.969, green: 0.333, blue: 0.333, alpha: 1.0),
        light: NSColor(srgbRed: 0.863, green: 0.149, blue: 0.149, alpha: 1.0)
    )

    static let info = dynamic(
        dark: NSColor(srgbRed: 0.329, green: 0.745, blue: 0.973, alpha: 1.0),
        light: NSColor(srgbRed: 0.008, green: 0.518, blue: 0.780, alpha: 1.0)
    )

    // Stage Studio Gradients
    static let stageTop = dynamic(
        dark: NSColor(srgbRed: 0.095, green: 0.104, blue: 0.130, alpha: 1.0),
        light: NSColor(srgbRed: 0.925, green: 0.933, blue: 0.949, alpha: 1.0)
    )

    static let stageBottom = dynamic(
        dark: NSColor(srgbRed: 0.045, green: 0.048, blue: 0.062, alpha: 1.0),
        light: NSColor(srgbRed: 0.847, green: 0.863, blue: 0.890, alpha: 1.0)
    )

    static let lightingStageTop = Color(red: 0.075, green: 0.082, blue: 0.105)
    static let lightingStageBottom = Color(red: 0.032, green: 0.035, blue: 0.048)
}

// MARK: - Noir Geometric Emblem

/// Recreates the signature diagonal-split square Noir mark found on the M1-Nex shell.
struct NoirLogoMark: View {
    var size: CGFloat = 22
    var color: Color = .primary
    var accentCorner: Color = NoirTheme.accent

    var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let r = w * 0.18
            let gap = w * 0.09

            // Outer rounded square silhouette clipped
            let clipRect = CGRect(origin: .zero, size: canvasSize)
            let clipPath = Path(roundedRect: clipRect, cornerRadius: r, style: .continuous)
            ctx.clip(to: clipPath)

            // Upper-right triangle
            var topRight = Path()
            topRight.move(to: CGPoint(x: gap, y: 0))
            topRight.addLine(to: CGPoint(x: w, y: 0))
            topRight.addLine(to: CGPoint(x: w, y: h - gap))
            topRight.closeSubpath()
            ctx.fill(topRight, with: .color(color))

            // Lower-left triangle
            var bottomLeft = Path()
            bottomLeft.move(to: CGPoint(x: 0, y: gap))
            bottomLeft.addLine(to: CGPoint(x: 0, y: h))
            bottomLeft.addLine(to: CGPoint(x: w - gap, y: h))
            bottomLeft.closeSubpath()
            ctx.fill(bottomLeft, with: .color(color.opacity(0.88)))

            // Precision diagonal slash accent
            var slash = Path()
            slash.move(to: CGPoint(x: 0, y: 0))
            slash.addLine(to: CGPoint(x: gap * 0.85, y: 0))
            slash.addLine(to: CGPoint(x: w, y: h - gap * 0.85))
            slash.addLine(to: CGPoint(x: w, y: h))
            slash.addLine(to: CGPoint(x: w - gap * 0.85, y: h))
            slash.addLine(to: CGPoint(x: 0, y: gap * 0.85))
            slash.closeSubpath()
            ctx.fill(slash, with: .color(accentCorner))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Surface & Layout Primitives

struct NoirCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoirTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(NoirTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 3)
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
    let subtitle: String
    @ViewBuilder let headerAccessory: HeaderAccessory
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String,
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
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.system(size: 24, weight: .bold, design: .default))
                            .tracking(-0.4)
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    headerAccessory
                }
                .padding(.bottom, 2)

                content
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 32)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(NoirTheme.canvas)
    }
}

struct NoirHairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(NoirTheme.border)
            .frame(height: 1)
    }
}

// MARK: - Interactive Controls

struct NoirSettingRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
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
        .padding(.vertical, 6)
    }
}

struct NoirPillOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var sublabel: String? = nil
    var id: Value { value }
}

struct NoirSegmentedPillBar<Value: Hashable>: View {
    let options: [NoirPillOption<Value>]
    @Binding var selection: Value
    var compact: Bool = false

    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                        selection = option.value
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(option.label)
                            .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                            .monospacedDigit()
                        if let sub = option.sublabel {
                            Text(sub)
                                .font(.system(size: 10, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        }
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.86))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 5 : 7)
                    .padding(.horizontal, compact ? 8 : 10)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(NoirTheme.accent)
                                .matchedGeometryEffect(id: "active-pill", in: pillNS)
                                .shadow(color: NoirTheme.accent.opacity(0.32), radius: 6, x: 0, y: 2)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(NoirTheme.controlFill)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoirTheme.border, lineWidth: 1)
        )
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(disabled ? .secondary : NoirTheme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(disabled ? NoirTheme.controlFill : NoirTheme.accentGlow)
                    .clipShape(Capsule())
            }

            Slider(value: $value, in: range, step: step) { editing in
                if !editing {
                    onCommit()
                }
            }
            .tint(NoirTheme.accent)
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
            .font(.system(size: compact ? 11 : 12.5, weight: .semibold, design: .rounded))
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .padding(.horizontal, compact ? 8 : 11)
            .padding(.vertical, compact ? 4 : 6)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(highlighted ? NoirTheme.accent : NoirTheme.cardElevated)
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            highlighted ? NoirTheme.accent.opacity(0.6) : NoirTheme.borderStrong,
                            lineWidth: 1
                        )
                }
            )
            .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 1.5)
    }
}

struct NoirMetricTile: View {
    let icon: String
    let label: String
    let value: String
    var accentColor: Color = NoirTheme.accent
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accentColor.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value)
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(NoirTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NoirTheme.border, lineWidth: 1)
        )
    }
}

extension KeyAction {
    var categoryColor: Color {
        switch self {
        case .disabled: return .secondary
        case .mouse: return NoirTheme.info
        case .dpi, .dpiLock: return NoirTheme.accent
        case .scrollHorizontal, .scrollVertical: return Color.teal
        case .fire: return NoirTheme.danger
        case .shortcut, .macro: return Color.purple
        case .media: return Color.pink
        case .pollingRateSwitch, .profileSwitch: return NoirTheme.success
        case .rgbLampToggle: return Color.yellow
        case .custom: return .secondary
        }
    }

    var categoryIcon: String {
        switch self {
        case .disabled: return "nosign"
        case .mouse: return "computermouse.fill"
        case .dpi, .dpiLock: return "scope"
        case .scrollHorizontal, .scrollVertical: return "arrow.up.arrow.down"
        case .fire: return "bolt.fill"
        case .shortcut: return "command"
        case .media: return "play.circle.fill"
        case .macro: return "list.bullet.rectangle"
        case .pollingRateSwitch: return "gauge.with.needle"
        case .rgbLampToggle: return "lightbulb.fill"
        case .profileSwitch: return "square.stack.3d.up.fill"
        case .custom: return "wrench.adjustable"
        }
    }
}
