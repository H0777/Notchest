import AppKit
import SwiftUI

// Name the property-wrapper type explicitly, avoiding the newer SDK's same-named macro.
private typealias NotchestViewState<Value> = SwiftUI.State<Value>
private struct NotchestMotionKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var notchestMotionEnabled: Bool {
        get { self[NotchestMotionKey.self] }
        set { self[NotchestMotionKey.self] = newValue }
    }
}

// Physical coordinates keep the RTL reversal explicit and independent of layout mirroring.
private struct PageShift: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: animatableData, y: 0))
    }
}

extension IslandMotion {
    static func direction<T: Equatable>(from start: T, to end: T, in order: [T], rtl: Bool) -> CGFloat {
        guard let a = order.firstIndex(of: start), let b = order.firstIndex(of: end),
              abs(a - b) == 1 else { return 0 }
        return CGFloat(b - a) * (rtl ? -1 : 1)
    }

    func pageAnimation(enabled: Bool) -> Animation? {
        enabled ? .timingCurve(0.22, 0.68, 0.26, 1, duration: navigationDuration) : nil
    }

    func pageTransition(enabled: Bool, direction: CGFloat = 0) -> AnyTransition {
        guard enabled else { return .identity }
        let entry = direction == 0 ? AnyTransition.opacity : AnyTransition.opacity.combined(with:
            .modifier(active: PageShift(animatableData: direction * 10), identity: PageShift(animatableData: 0)))
        // Remove the previous page immediately so only one native editor or terminal owns input.
        return .asymmetric(insertion: entry, removal: .identity)
    }
}

/// Shared identity and surfaces. Glass belongs to navigation; content uses quieter inset panels.
enum NotchestPalette {
    static func accent(_ theme: String?) -> Color {
        switch theme {
        case "aurora": return Color(red: 0.34, green: 0.85, blue: 1)
        case "ice": return Color(red: 0.72, green: 0.88, blue: 1)
        case "lime": return Color(red: 0.77, green: 0.95, blue: 0.46)
        case "blue": return Color(red: 0.43, green: 0.73, blue: 1)
        case "purple": return Color(red: 0.77, green: 0.70, blue: 1)
        case "orange": return Color(red: 1, green: 0.76, blue: 0.54)
        default: return Color(red: 0.34, green: 0.85, blue: 1)
        }
    }
    static let cyan = Color(red: 0.30, green: 0.84, blue: 1)
    static let violet = Color(red: 0.72, green: 0.55, blue: 1)
    static let mint = Color(red: 0.34, green: 0.91, blue: 0.72)
    static let coral = Color(red: 1, green: 0.57, blue: 0.46)
    static let amber = Color(red: 1, green: 0.76, blue: 0.36)
    static let rose = Color(red: 1, green: 0.49, blue: 0.73)
    static func tabColor(_ tab: NotchestTab) -> Color {
        switch tab {
        case .home: return cyan
        case .developer: return violet
        case .tools: return mint
        case .focus: return coral
        case .clipboard: return mint
        case .shelf: return amber
        case .notes: return rose
        case .planner: return mint
        case .settings: return notchestAccent
        }
    }
    // Aurora Orbit identity. These colors also drive the editable SVG and icon generator.
    static let brandOrbit: [Color] = [
        Color(red: 0.07, green: 0.90, blue: 0.83),
        Color(red: 0.09, green: 0.81, blue: 1),
        Color(red: 0.27, green: 0.41, blue: 1),
        Color(red: 0.63, green: 0.28, blue: 1),
        Color(red: 1, green: 0.28, blue: 0.62)
    ]
    static let brandNucleus: [Color] = [
        Color(red: 1, green: 0.89, blue: 0.64),
        Color(red: 1, green: 0.61, blue: 0.41),
        Color(red: 1, green: 0.29, blue: 0.51),
        Color(red: 0.72, green: 0.18, blue: 0.82)
    ]
    static let ink = Color(red: 0.037, green: 0.057, blue: 0.093)
    static let secondary = Color.white.opacity(0.82)

    static func iconSurface(_ tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(tint.opacity(0.12))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
            }
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            NSColor.black.setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: 2, y: 5, width: 16, height: 10))
            let transform = AffineTransform(translationByX: -10, byY: -10)
            ring.transform(using: transform)
            ring.transform(using: AffineTransform(rotationByDegrees: 32))
            ring.transform(using: AffineTransform(translationByX: 10, byY: 10))
            ring.lineWidth = 2.1
            ring.stroke()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 7.4, y: 7.4, width: 5.2, height: 5.2)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Notchest"
        return image
    }
}

struct NotchestMark: View {
    var monochrome = false
    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            ZStack {
                Ellipse()
                    .stroke(
                        LinearGradient(
                            colors: monochrome ? [notchestAccent, notchestAccent] : NotchestPalette.brandOrbit,
                            startPoint: .leading, endPoint: .trailing
                        ),
                        lineWidth: size * 0.109
                    )
                    .frame(width: size * 0.83, height: size * 0.49)
                    .rotationEffect(.degrees(-32))
                Circle()
                    .fill(LinearGradient(
                        colors: monochrome ? [notchestAccent, notchestAccent] : NotchestPalette.brandNucleus,
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .frame(width: size * 0.26, height: size * 0.26)
            }.frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct IslandCornerGeometry: Equatable {
    var compactHeight: CGFloat
    var expandedHeight: CGFloat

    func progress(at height: CGFloat) -> CGFloat {
        guard expandedHeight > compactHeight else { return 0 }
        return min(1, max(0, (height - compactHeight) / (expandedHeight - compactHeight)))
    }

    func radius(at height: CGFloat) -> CGFloat { 17 + 13 * progress(at: height) }

    func contentVisibility(at height: CGFloat) -> CGFloat {
        // Let the window make room before revealing controls, then settle before full size.
        let t = min(1, max(0, (progress(at: height) - 0.12) / 0.62))
        return t * t * (3 - 2 * t)
    }
}

/// Masks the native material and its SwiftUI content together as the panel changes size.
final class NotchestWindowBackdrop: NSView {
    let contentContainer = NSView()
    private let outlineMask = CAShapeLayer()
    private var corners = IslandCornerGeometry(compactHeight: 34, expandedHeight: 544)
    private var maskedBounds = CGRect.null
    private var maskedRadius: CGFloat = 0
    private var legacyBackdrop: NSVisualEffectView?
    private var legacyMasks = [Int: NSImage]()

    func configureCornerRadii(compactHeight: CGFloat, expandedHeight: CGFloat) {
        let geometry = IslandCornerGeometry(compactHeight: compactHeight, expandedHeight: expandedHeight)
        guard geometry != corners else { return }
        corners = geometry
        needsLayout = true
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.mask = outlineMask
        contentContainer.frame = bounds
        contentContainer.autoresizingMask = [.width, .height]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.style = .clear
            glass.cornerRadius = 0
            glass.tintColor = NSColor(calibratedRed: 0.035, green: 0.055, blue: 0.095, alpha: 0.04)
            glass.contentView = contentContainer
            glass.autoresizingMask = [.width, .height]
            addSubview(glass)
        } else {
            let visual = NSVisualEffectView(frame: bounds)
            visual.material = .underWindowBackground
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.autoresizingMask = [.width, .height]
            visual.addSubview(contentContainer)
            legacyBackdrop = visual
            addSubview(visual)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layout() {
        super.layout()
        let radius = corners.radius(at: bounds.height)
        guard !bounds.isEmpty, bounds != maskedBounds || radius != maskedRadius else { return }
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        guard let outline = IslandOutline.path(in: bounds, radius: radius).copy(using: &flip) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outlineMask.frame = bounds
        outlineMask.path = outline
        if let legacyBackdrop {
            let image = legacyMask(radius: Int(radius.rounded()))
            if legacyBackdrop.maskImage !== image { legacyBackdrop.maskImage = image }
        }
        CATransaction.commit()
        maskedBounds = bounds
        maskedRadius = radius
    }

    // The older material needs its own alpha mask. Stretch only the straight
    // edges so resizes can reuse small images with the same corner curvature.
    private func legacyMask(radius: Int) -> NSImage {
        if let cached = legacyMasks[radius] { return cached }
        let r = CGFloat(radius)
        let size = CGSize(width: 4 * r, height: 2 * r + 1)
        let path = IslandOutline.path(in: CGRect(origin: .zero, size: size), radius: r)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
        let side = ceil(1.6 * r)
        image.capInsets = NSEdgeInsets(top: ceil(0.6 * r), left: side, bottom: r, right: side)
        image.resizingMode = .stretch
        legacyMasks[radius] = image
        return image
    }
}

struct NotchestIslandSurface: View {
    let expansion: CGFloat
    var opacity: Double = 0.62
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if reduceTransparency || contrast == .increased {
                NotchestPalette.ink
            } else {
                // Protect unboxed labels against white windows at maximum transparency.
                NotchestPalette.ink.opacity(opacity * (0.8 + 0.2 * expansion))
                LinearGradient(colors: [NotchestPalette.ink.opacity(0.46), NotchestPalette.ink.opacity(0.55),
                                        NotchestPalette.ink.opacity(0.37), NotchestPalette.ink.opacity(0.60)],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [NotchestPalette.ink.opacity(0.53 - 0.18 * expansion), NotchestPalette.ink.opacity(0.10)],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.72))
                LinearGradient(colors: [NotchestPalette.cyan.opacity(0.08), .clear, NotchestPalette.violet.opacity(0.09)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }.allowsHitTesting(false)
    }
}

private struct NotchestInsetSurface: View {
    var radius: CGFloat
    var tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let outline = tint ?? .white
        shape
            .fill(reduceTransparency || contrast == .increased ? Color(white: 0.13) : NotchestPalette.ink.opacity(0.47))
            .overlay {
                shape.fill(outline.opacity(tint == nil ? 0.024 : 0.065))
            }
            .overlay {
                shape.strokeBorder(outline.opacity(contrast == .increased ? 0.52 : (tint == nil ? 0.12 : 0.19)), lineWidth: 0.75)
            }
    }
}

private struct NotchestGlassControl: ViewModifier {
    var selected: Bool
    var radius: CGFloat
    var tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let color = tint ?? notchestAccent
        if reduceTransparency || contrast == .increased {
            content.background(selected ? color.opacity(0.25) : Color(white: 0.15), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.5 : 0.16), lineWidth: 0.8))
        } else {
            content.background(selected ? color.opacity(0.18) : .white.opacity(0.055), in: shape)
                .overlay(shape.strokeBorder((selected ? color : .white).opacity(selected ? 0.34 : 0.14), lineWidth: 0.7))
        }
    }
}

struct NotchestPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.notchestMotionEnabled) private var motionEnabled
    func makeBody(configuration: Configuration) -> some View {
        let animate = motionEnabled && !reduceMotion
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1)
            .scaleEffect(animate && configuration.isPressed ? 0.98 : 1)
            .animation(animate ? .easeOut(duration: configuration.isPressed ? 0.09 : 0.18) : nil, value: configuration.isPressed)
    }
}

private struct NotchestHover: ViewModifier {
    @NotchestViewState private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.notchestMotionEnabled) private var motionEnabled
    let radius: CGFloat
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(hovered ? 0.045 : 0)).allowsHitTesting(false))
            .onHover { hovered = $0 }
            .animation(reduceMotion || !motionEnabled ? nil : .easeOut(duration: hovered ? 0.12 : 0.19), value: hovered)
    }
}

extension View {
    func notchestPanel(cornerRadius: CGFloat = 14, tint: Color? = nil) -> some View {
        background { NotchestInsetSurface(radius: cornerRadius, tint: tint) }
    }
    func notchestGlass(selected: Bool = false, radius: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(NotchestGlassControl(selected: selected, radius: radius, tint: tint))
    }
    func notchestHover(radius: CGFloat = 14) -> some View {
        modifier(NotchestHover(radius: radius))
    }
}
