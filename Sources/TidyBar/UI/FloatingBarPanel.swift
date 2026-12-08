import AppKit
import SwiftUI
import TidyBarCore

/// 悬浮栏原生面板控制器：在 macOS 26/27 上以 `NSGlassEffectView` 原生液态玻璃承载内容，
/// 显式控制 `NSHostingView.sizingOptions` 防止覆写面板尺寸，支持原地刷新材质与系统外观响应。
@MainActor
final class FloatingBarPanelController {
    private let appState: AppState
    private let statusBarFrameProvider: () -> CGRect?
    private let statusBarWindowProvider: () -> NSWindow?
    private var panel: NSPanel?
    private var hostingView: NSHostingView<FloatingBarContentView>?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var visibilityToken: Int = 0

    init(
        appState: AppState,
        statusBarFrameProvider: @escaping () -> CGRect?,
        statusBarWindowProvider: @escaping () -> NSWindow?
    ) {
        self.appState = appState
        self.statusBarFrameProvider = statusBarFrameProvider
        self.statusBarWindowProvider = statusBarWindowProvider
    }

    func teardown() {
        removeDismissMonitors()
        panel?.orderOut(nil)
    }

    func show() {
        guard let screen = targetScreen(preserveCurrentPosition: false) else { return }
        visibilityToken &+= 1
        let appearance = appState.settings.appearance

        let hosting = makeHostingView()
        self.hostingView = hosting

        let size = computePanelSize(for: hosting, on: screen)
        let targetFrame = computeFrame(size: size, on: screen, preservedMidX: nil)
        let effectiveRadius = effectiveCornerRadius(forHeight: size.height, appearance: appearance)

        let panel = ensurePanel()
        // 先设置 panel.appearance，再挂载容器，确保首次绘制即按正确明暗外观解析语义色
        panel.appearance = appearance.themeMode.nsAppearance
        panel.hasShadow = appearance.showShadow
        panel.contentView = NativeSurfaceBuilder.makeContainerView(
            wrapping: hosting,
            style: appearance.materialStyle,
            cornerRadius: effectiveRadius
        )
        panel.setFrame(targetFrame, display: true)
        panel.invalidateShadow()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            var startFrame = targetFrame
            startFrame.origin.y += 6
            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(targetFrame, display: true)
            }
        }

        installDismissMonitors()
    }

    func refreshAppearanceIfVisible() {
        guard let panel, panel.isVisible, appState.isFloatingBarVisible,
              let screen = targetScreen(preserveCurrentPosition: true)
        else {
            return
        }

        let appearance = appState.settings.appearance
        let hosting = hostingView ?? makeHostingView()
        self.hostingView = hosting

        let preservedMidX = (appearance.anchor == .atMouseLocation) ? panel.frame.midX : nil
        let size = computePanelSize(for: hosting, on: screen)
        let frame = computeFrame(size: size, on: screen, preservedMidX: preservedMidX)
        let radius = effectiveCornerRadius(forHeight: size.height, appearance: appearance)

        panel.appearance = appearance.themeMode.nsAppearance
        panel.hasShadow = appearance.showShadow

        if !NativeSurfaceBuilder.updateInPlace(
            containerView: panel.contentView,
            style: appearance.materialStyle,
            cornerRadius: radius
        ) {
            panel.contentView = NativeSurfaceBuilder.makeContainerView(
                wrapping: hosting,
                style: appearance.materialStyle,
                cornerRadius: radius
            )
        }

        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    func hide() {
        visibilityToken &+= 1
        let expectedToken = visibilityToken
        removeDismissMonitors()
        guard let panel, panel.isVisible else { return }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, self.visibilityToken == expectedToken, !self.appState.isFloatingBarVisible else {
                    return
                }
                panel?.orderOut(nil)
            }
        }
    }

    private func makeHostingView() -> NSHostingView<FloatingBarContentView> {
        let hosting = NSHostingView(
            rootView: FloatingBarContentView(appState: appState) { [weak self] in
                self?.relayoutPanelIfVisible()
            }
        )
        // 仅用 intrinsicContentSize 计算 fittingSize，避免 Auto Layout 反向覆写 panel.setFrame 导致居中偏移或超宽溢出
        hosting.sizingOptions = .intrinsicContentSize
        return hosting
    }

    private func relayoutPanelIfVisible() {
        guard let panel, panel.isVisible, appState.isFloatingBarVisible,
              let hostingView, let container = panel.contentView,
              let screen = targetScreen(preserveCurrentPosition: true)
        else {
            return
        }
        let appearance = appState.settings.appearance
        let preservedMidX = (appearance.anchor == .atMouseLocation) ? panel.frame.midX : nil
        let size = computePanelSize(for: hostingView, on: screen)
        let newFrame = computeFrame(size: size, on: screen, preservedMidX: preservedMidX)
        let radius = effectiveCornerRadius(forHeight: size.height, appearance: appearance)

        NativeSurfaceBuilder.updateCornerRadius(radius, on: container)
        panel.setFrame(newFrame, display: true)
        panel.invalidateShadow()
    }

    private func effectiveCornerRadius(forHeight height: CGFloat, appearance: AppearanceSettings) -> CGFloat {
        let halfHeight = max(1, height / 2.0)
        if appearance.useCapsuleShape {
            return halfHeight
        }
        return min(max(0, CGFloat(appearance.cornerRadius)), halfHeight)
    }

    private func computePanelSize(for hosting: NSView, on screen: NSScreen) -> CGSize {
        let maxPanelWidth = max(260, screen.visibleFrame.width - 32)
        let fittingSize = hosting.fittingSize
        let width = max(220, min(fittingSize.width, maxPanelWidth))
        let height = max(46, fittingSize.height)
        return CGSize(width: width, height: height)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 50),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        self.panel = panel
        return panel
    }

    private func targetScreen(preserveCurrentPosition: Bool) -> NSScreen? {
        if preserveCurrentPosition,
           appState.settings.appearance.anchor == .atMouseLocation,
           let currentScreen = panel?.screen {
            return currentScreen
        }
        switch appState.settings.appearance.anchor {
        case .belowStatusItem:
            if let buttonFrame = statusBarFrameProvider(),
               let matched = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: buttonFrame.midX, y: buttonFrame.midY)) }) {
                return matched
            }
        case .atMouseLocation, .centeredUnderMenuBar:
            let mouse = NSEvent.mouseLocation
            if let matched = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
                return matched
            }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func computeFrame(size: CGSize, on screen: NSScreen, preservedMidX: CGFloat?) -> CGRect {
        let visibleFrame = screen.visibleFrame
        let originY = visibleFrame.maxY - size.height - 6

        let desiredMidX: CGFloat
        if let preservedMidX {
            desiredMidX = preservedMidX
        } else {
            switch appState.settings.appearance.anchor {
            case .belowStatusItem:
                desiredMidX = statusBarFrameProvider()?.midX ?? visibleFrame.midX
            case .atMouseLocation:
                desiredMidX = NSEvent.mouseLocation.x
            case .centeredUnderMenuBar:
                desiredMidX = visibleFrame.midX
            }
        }

        let minX = visibleFrame.minX + 12
        let maxX = visibleFrame.maxX - size.width - 12
        let clampedX = max(minX, min(desiredMidX - size.width / 2, maxX))
        return CGRect(x: clampedX, y: originY, width: size.width, height: size.height)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                let mouse = NSEvent.mouseLocation
                if panel.frame.contains(mouse) { return }
                if let buttonFrame = self.statusBarFrameProvider(), buttonFrame.contains(mouse) { return }
                self.appState.hideFloatingBar()
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if event.window === panel || event.window === self.statusBarWindowProvider() {
                return event
            }
            if let win = event.window, win.level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
                return event
            }
            self.appState.hideFloatingBar()
            return event
        }
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
    }
}

private struct FloatingBarContentView: View {
    let appState: AppState
    let onContentSizeChanged: () -> Void
    @State private var hoveredID: String?

    var body: some View {
        let appearance = appState.settings.appearance
        let items = appState.floatingBarItems

        HStack(spacing: CGFloat(appearance.itemSpacing)) {
            if !appState.permissions.accessibilityGranted {
                emptyActionView(
                    symbol: "lock.shield",
                    title: "需要辅助功能权限",
                    actionTitle: "前往授权"
                ) {
                    appState.hideFloatingBar()
                    appState.permissionManager.requestAccessibilityPermission()
                }
            } else if items.isEmpty {
                emptyActionView(
                    symbol: "tray",
                    title: "隐藏分区暂无项目",
                    actionTitle: "整理菜单栏"
                ) {
                    appState.hideFloatingBar()
                    appState.onOpenSettings?()
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: CGFloat(appearance.itemSpacing)) {
                        ForEach(items) { item in
                            FloatingBarItemButton(
                                item: item,
                                image: appState.image(for: item),
                                iconSize: appearance.iconSize,
                                showLabel: appearance.showItemLabels,
                                isHovered: hoveredID == item.id,
                                onHoverChange: { hovering in
                                    hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                                },
                                onClick: {
                                    appState.activateItem(item, rightClick: false)
                                },
                                onMoveToShown: {
                                    appState.moveItem(item.id, to: .shown)
                                },
                                onMoveToAlwaysHidden: {
                                    appState.moveItem(item.id, to: .alwaysHidden)
                                }
                            )
                        }
                    }
                }
                .fixedSize(horizontal: items.count <= 14, vertical: true)

                Divider()
                    .frame(height: 18)
                    .padding(.horizontal, 2)

                Button {
                    appState.hideFloatingBar()
                    appState.toggleQuickSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("快速搜索")
                .accessibilityLabel("快速搜索菜单栏项目")

                Button {
                    appState.hideFloatingBar()
                    appState.onOpenSettings?()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("打开设置")
                .accessibilityLabel("打开 TidyBar 设置")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .onChange(of: items.map(\.id)) { _, _ in
            DispatchQueue.main.async {
                onContentSizeChanged()
            }
        }
        .onChange(of: appState.permissions.accessibilityGranted) { _, _ in
            DispatchQueue.main.async {
                onContentSizeChanged()
            }
        }
        .onChange(of: appState.isShowingAll) { _, _ in
            DispatchQueue.main.async {
                onContentSizeChanged()
            }
        }
        .onHover { hovering in
            if hovering {
                appState.pauseAutoHideTimer()
            } else {
                appState.resetAutoHideTimer()
            }
        }
    }

    private func emptyActionView(
        symbol: String,
        title: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Button(actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 4)
    }
}

private struct FloatingBarItemButton: View {
    let item: MenuBarItem
    let image: NSImage
    let iconSize: Double
    let showLabel: Bool
    let isHovered: Bool
    let onHoverChange: (Bool) -> Void
    let onClick: () -> Void
    let onMoveToShown: () -> Void
    let onMoveToAlwaysHidden: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 5) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: iconSize, height: iconSize)
                if showLabel {
                    Text(item.displayName)
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, showLabel ? 9 : 6)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isHovered ? Color.primary.opacity(0.12) : Color.clear)
            )
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChange)
        .help(item.displayName)
        .accessibilityLabel(item.displayName)
        .contextMenu {
            Button("移回「显示」分区", action: onMoveToShown)
            Button("移至「始终隐藏」", action: onMoveToAlwaysHidden)
        }
    }
}
