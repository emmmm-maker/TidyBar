import AppKit
import Observation
import SwiftUI
import TidyBarCore

@MainActor
@Observable
private final class QuickSearchModel {
    var query: String = ""
    var selectedIndex: Int = 0
}

/// Spotlight 风格菜单栏快速搜索浮窗：自动跟随 macOS 26/27 原生 Liquid Glass 材质与系统明暗外观，
/// 刷新外观时原地更新容器以保留输入法组字与焦点状态。
@MainActor
final class QuickSearchPanelController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let model = QuickSearchModel()
    private var panel: NSPanel?
    private var hostingView: NSHostingView<QuickSearchContentView>?
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func teardown() {
        removeMonitors()
        panel?.orderOut(nil)
    }

    func show() {
        model.query = ""
        model.selectedIndex = 0

        let appearance = appState.settings.appearance
        let hosting = NSHostingView(
            rootView: QuickSearchContentView(appState: appState, model: model)
        )
        hosting.sizingOptions = .intrinsicContentSize
        self.hostingView = hosting

        let panel = ensurePanel()
        panel.appearance = appearance.themeMode.nsAppearance
        panel.contentView = NativeSurfaceBuilder.makeContainerView(
            wrapping: hosting,
            style: appearance.materialStyle,
            cornerRadius: 18
        )

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let screen {
            let width: CGFloat = 460
            let height: CGFloat = 340
            let x = screen.visibleFrame.midX - width / 2
            let y = screen.visibleFrame.maxY - height - 90
            panel.setFrame(CGRect(x: x, y: y, width: width, height: height), display: true)
        }

        panel.invalidateShadow()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installMonitors()
    }

    func refreshAppearanceIfVisible() {
        guard let panel, panel.isVisible, appState.isQuickSearchVisible else { return }
        let appearance = appState.settings.appearance
        panel.appearance = appearance.themeMode.nsAppearance

        if !NativeSurfaceBuilder.updateInPlace(
            containerView: panel.contentView,
            style: appearance.materialStyle,
            cornerRadius: 18
        ) {
            let hosting = hostingView ?? {
                let created = NSHostingView(rootView: QuickSearchContentView(appState: appState, model: model))
                created.sizingOptions = .intrinsicContentSize
                return created
            }()
            self.hostingView = hosting
            panel.contentView = NativeSurfaceBuilder.makeContainerView(
                wrapping: hosting,
                style: appearance.materialStyle,
                cornerRadius: 18
            )
        }
        panel.invalidateShadow()
    }

    func hide() {
        removeMonitors()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        appState.hideQuickSearch()
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 340),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hasShadow = true
        self.panel = panel
        return panel
    }

    private func installMonitors() {
        removeMonitors()

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                if !panel.frame.contains(NSEvent.mouseLocation) {
                    self.appState.hideQuickSearch()
                }
            }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible, event.window === panel else {
                return event
            }
            let count = self.filteredItems().count
            switch event.keyCode {
            case 53: // Esc
                self.appState.hideQuickSearch()
                return nil
            case 125: // Down Arrow
                if count > 0 {
                    self.model.selectedIndex = min(self.model.selectedIndex + 1, count - 1)
                }
                return nil
            case 126: // Up Arrow
                if count > 0 {
                    self.model.selectedIndex = max(self.model.selectedIndex - 1, 0)
                }
                return nil
            case 36, 76: // Return / Enter
                let items = self.filteredItems()
                if !items.isEmpty {
                    let safeIdx = max(0, min(self.model.selectedIndex, items.count - 1))
                    self.appState.activateItem(items[safeIdx])
                }
                return nil
            default:
                return event
            }
        }
    }

    private func removeMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func filteredItems() -> [MenuBarItem] {
        let trimmed = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return appState.discoveredItems }
        return appState.discoveredItems.filter { item in
            item.displayName.localizedCaseInsensitiveContains(trimmed)
                || item.appName.localizedCaseInsensitiveContains(trimmed)
                || item.bundleIdentifier.localizedCaseInsensitiveContains(trimmed)
                || appState.effectiveSection(for: item.id).displayTitle.localizedCaseInsensitiveContains(trimmed)
        }
    }
}

private struct QuickSearchContentView: View {
    let appState: AppState
    @Bindable var model: QuickSearchModel
    @FocusState private var searchFocused: Bool

    private var filteredItems: [MenuBarItem] {
        let trimmed = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return appState.discoveredItems }
        return appState.discoveredItems.filter { item in
            item.displayName.localizedCaseInsensitiveContains(trimmed)
                || item.appName.localizedCaseInsensitiveContains(trimmed)
                || item.bundleIdentifier.localizedCaseInsensitiveContains(trimmed)
                || appState.effectiveSection(for: item.id).displayTitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索菜单栏项目...", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text(appState.discoveredItems.isEmpty ? "尚未扫描到菜单栏项目" : "没有匹配的项目")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                                let section = appState.effectiveSection(for: item.id)
                                Button {
                                    appState.activateItem(item)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: appState.image(for: item))
                                            .resizable()
                                            .interpolation(.high)
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 22, height: 22)

                                        Text(item.displayName)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1)

                                        Spacer()

                                        Text(section.displayTitle)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(index == model.selectedIndex ? Color.accentColor.opacity(0.20) : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: model.selectedIndex) { _, newValue in
                        withAnimation(.easeOut(duration: 0.1)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
            }
        }
        .onAppear {
            searchFocused = true
        }
        .onChange(of: model.query) { _, _ in
            model.selectedIndex = 0
        }
    }
}
