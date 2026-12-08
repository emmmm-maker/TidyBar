import AppKit
import SwiftUI
import TidyBarCore

extension AppearanceThemeMode {
    @MainActor
    var nsAppearance: NSAppearance? {
        switch self {
        case .system:
            return nil
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }
}

/// 减弱透明度模式下的动态背景容器：通过 `updateLayer()` 与 `effectiveAppearance` 动态解析系统语义色，
/// 保证深色模式、浅色模式与运行期明暗切换始终保持高对比可读性。
@MainActor
final class ReducedTransparencySurfaceView: NSView {
    var surfaceCornerRadius: CGFloat {
        didSet {
            layer?.cornerRadius = surfaceCornerRadius
            needsDisplay = true
        }
    }

    init(cornerRadius: CGFloat) {
        self.surfaceCornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1.0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.cornerRadius = surfaceCornerRadius
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsDisplay = true
    }
}

/// 经典磨砂毛玻璃容器：配置九宫格 `maskImage` 裁剪无边框窗口阴影，并动态响应明暗切换描边色。
@MainActor
final class ClassicFrostedSurfaceView: NSVisualEffectView {
    var surfaceCornerRadius: CGFloat {
        didSet {
            updateRoundedMask()
            needsDisplay = true
        }
    }

    init(material: NSVisualEffectView.Material, cornerRadius: CGFloat) {
        self.surfaceCornerRadius = cornerRadius
        super.init(frame: .zero)
        self.material = material
        self.blendingMode = .behindWindow
        self.state = .active
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75
        updateRoundedMask()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        super.updateLayer()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = surfaceCornerRadius
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsDisplay = true
    }

    private func updateRoundedMask() {
        layer?.cornerRadius = surfaceCornerRadius
        maskImage = Self.makeStretchableMaskImage(cornerRadius: surfaceCornerRadius)
    }

    private static func makeStretchableMaskImage(cornerRadius: CGFloat) -> NSImage {
        let r = max(1, ceil(cornerRadius))
        let side = r * 2 + 2
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

/// 统一构建适配 macOS 26/27 原生 Liquid Glass (`NSGlassEffectView`)、经典磨砂与减弱透明度的面板宿主容器。
@MainActor
enum NativeSurfaceBuilder {
    enum SurfaceKind: Equatable {
        case liquidGlass
        case classicFrosted
        case reducedTransparency
    }

    static var supportsLiquidGlass: Bool {
        if #available(macOS 26.0, *) {
            return true
        }
        return false
    }

    static func desiredSurfaceKind(for style: FloatingBarMaterialStyle) -> SurfaceKind {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            return .reducedTransparency
        }
        if #available(macOS 26.0, *), style != .classicFrosted {
            return .liquidGlass
        }
        return .classicFrosted
    }

    static func currentSurfaceKind(of containerView: NSView?) -> SurfaceKind? {
        guard let containerView else { return nil }
        if containerView is ReducedTransparencySurfaceView {
            return .reducedTransparency
        }
        if #available(macOS 26.0, *), containerView is NSGlassEffectView {
            return .liquidGlass
        }
        if containerView is ClassicFrostedSurfaceView {
            return .classicFrosted
        }
        return nil
    }

    /// 尝试原地更新同类型容器（保留内部 NSHostingView 的焦点、IME 组字与滚动位置）；返回 false 时调用方再重建容器。
    @discardableResult
    static func updateInPlace(
        containerView: NSView?,
        style: FloatingBarMaterialStyle,
        cornerRadius: CGFloat
    ) -> Bool {
        guard let containerView, currentSurfaceKind(of: containerView) == desiredSurfaceKind(for: style) else {
            return false
        }

        if let reduced = containerView as? ReducedTransparencySurfaceView {
            reduced.surfaceCornerRadius = cornerRadius
            return true
        }

        if #available(macOS 26.0, *), let glassView = containerView as? NSGlassEffectView {
            applyGlassStyle(style, to: glassView, cornerRadius: cornerRadius)
            return true
        }

        if let frosted = containerView as? ClassicFrostedSurfaceView {
            frosted.material = (style == .clearLiquidGlass) ? .menu : .hudWindow
            frosted.surfaceCornerRadius = cornerRadius
            return true
        }

        return false
    }

    static func makeContainerView(
        wrapping contentView: NSView,
        style: FloatingBarMaterialStyle,
        cornerRadius: CGFloat
    ) -> NSView {
        contentView.removeFromSuperview()
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor

        switch desiredSurfaceKind(for: style) {
        case .reducedTransparency:
            let container = ReducedTransparencySurfaceView(cornerRadius: cornerRadius)
            embed(contentView, inside: container)
            return container

        case .liquidGlass:
            if #available(macOS 26.0, *) {
                let glassView = NSGlassEffectView()
                applyGlassStyle(style, to: glassView, cornerRadius: cornerRadius)
                glassView.contentView = contentView
                return glassView
            }
            let fallback = ClassicFrostedSurfaceView(material: .hudWindow, cornerRadius: cornerRadius)
            embed(contentView, inside: fallback)
            return fallback

        case .classicFrosted:
            let material: NSVisualEffectView.Material = (style == .clearLiquidGlass) ? .menu : .hudWindow
            let container = ClassicFrostedSurfaceView(material: material, cornerRadius: cornerRadius)
            embed(contentView, inside: container)
            return container
        }
    }

    static func updateCornerRadius(_ radius: CGFloat, on containerView: NSView) {
        if #available(macOS 26.0, *), let glass = containerView as? NSGlassEffectView {
            glass.cornerRadius = radius
            return
        }
        if let frosted = containerView as? ClassicFrostedSurfaceView {
            frosted.surfaceCornerRadius = radius
            return
        }
        if let reduced = containerView as? ReducedTransparencySurfaceView {
            reduced.surfaceCornerRadius = radius
            return
        }
        containerView.layer?.cornerRadius = radius
    }

    @available(macOS 26.0, *)
    private static func applyGlassStyle(
        _ style: FloatingBarMaterialStyle,
        to glassView: NSGlassEffectView,
        cornerRadius: CGFloat
    ) {
        glassView.cornerRadius = cornerRadius
        switch style {
        case .systemLiquidGlass:
            glassView.style = .regular
            glassView.tintColor = nil
        case .clearLiquidGlass:
            glassView.style = .clear
            glassView.tintColor = nil
        case .tintedLiquidGlass:
            glassView.style = .regular
            // 动态解析系统强调色，保证随系统强调色与浅/深色外观实时更新
            glassView.tintColor = NSColor(name: nil) { _ in
                NSColor.controlAccentColor.withAlphaComponent(0.18)
            }
        case .classicFrosted:
            glassView.style = .regular
            glassView.tintColor = nil
        }
    }

    private static func embed(_ child: NSView, inside parent: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }
}

/// SwiftUI 预览卡片专用修饰器：在 macOS 26/27 上直接调用原生 `.glassEffect(...)` 展示真实液态玻璃质感。
struct LiquidGlassPreviewSurface: ViewModifier {
    let style: FloatingBarMaterialStyle
    let cornerRadius: CGFloat
    let useCapsule: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), style != .classicFrosted {
            let glass: Glass = {
                switch style {
                case .systemLiquidGlass:
                    return .regular
                case .clearLiquidGlass:
                    return .clear
                case .tintedLiquidGlass:
                    return .regular.tint(Color.accentColor.opacity(0.24))
                case .classicFrosted:
                    return .regular
                }
            }()

            if useCapsule {
                content.glassEffect(glass, in: Capsule())
            } else {
                content.glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        } else {
            if useCapsule {
                content
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
            } else {
                content
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                    )
            }
        }
    }
}
