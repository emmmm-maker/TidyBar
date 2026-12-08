import AppKit
import ApplicationServices
import Foundation
import Observation
import TidyBarCore

/// TidyBar 全局响应式应用状态与核心协调器。
@MainActor
@Observable
final class AppState {
    var workspace: TidyBarWorkspaceData
    var discoveredItems: [MenuBarItem] = []
    var permissions: PermissionStatus = PermissionStatus()
    var diagnostics: ScanDiagnosticReport = ScanDiagnosticReport()
    var environment: SystemEnvironmentSnapshot = SystemEnvironmentSnapshot()
    var temporarilyRevealedIDs: Set<String> = []

    var isScanning: Bool = false
    /// 是否处于展开显示隐藏项的状态（无论是否启用悬浮栏，都控制底层 VisibilityEngine 展开态）。
    var isHiddenRevealed: Bool = false
    var isFloatingBarVisible: Bool = false
    var isShowingAll: Bool = false
    var isQuickSearchVisible: Bool = false
    var isSettingsWindowVisible: Bool = false
    var statusBanner: String?
    /// 截图缓存更新计数，递增时驱动 SwiftUI 视图自动刷新实时小图标。
    var snapshotRevision: Int = 0

    let permissionManager = PermissionManager()
    let profileStore = ProfileStore()
    let launchAtLoginService = LaunchAtLoginService()
    let snapshotService = MenuBarSnapshotService()
    let activator = MenuBarItemActivator()
    let scanner = AXMenuBarScanner()
    let hotkeyManager = GlobalHotkeyManager()
    let triggerEngine = TriggerEngine()
    let plistBridge: MenuBarPlistBridge
    let visibilityEngine: VisibilityEngine

    @ObservationIgnored private var liveElements: [String: AXUIElement] = [:]
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var autoHideTimer: Timer?
    @ObservationIgnored private var persistTask: Task<Void, Never>?
    @ObservationIgnored private var debounceScanTask: Task<Void, Never>?
    @ObservationIgnored private var activeScanTask: Task<Void, Never>?
    @ObservationIgnored private var postActivationHideTask: Task<Void, Never>?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var scanGeneration: Int = 0

    @ObservationIgnored var onFloatingBarVisibilityChanged: ((Bool) -> Void)?
    @ObservationIgnored var onQuickSearchVisibilityChanged: ((Bool) -> Void)?
    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored var onOpenOnboarding: (() -> Void)?
    @ObservationIgnored var onControlIconStyleChanged: (() -> Void)?
    @ObservationIgnored var onEmptyBarClickSettingChanged: (() -> Void)?
    @ObservationIgnored var onFloatingBarAppearanceChanged: (() -> Void)?
    @ObservationIgnored var onQuickSearchAppearanceChanged: (() -> Void)?
    @ObservationIgnored var onCancelActiveHotkeyRecording: (() -> Void)?

    init() {
        let loadResult = profileStore.loadWithStatus()
        self.workspace = loadResult.workspace
        self.plistBridge = MenuBarPlistBridge(permissionManager: permissionManager)
        self.visibilityEngine = VisibilityEngine(plistBridge: plistBridge)
        self.workspace.settings.launchAtLogin = launchAtLoginService.isEnabled

        self.plistBridge.onBookmarkRefreshed = { [weak self] refreshedData in
            guard let self else { return }
            self.workspace.settings.menuBarPlistBookmark = refreshedData
            self.schedulePersistWorkspace()
        }

        if loadResult.recoveredFromCorruption {
            self.statusBanner = "检测到旧配置文件损坏，已备份并恢复默认配置"
        }
    }

    var activeProfileIndex: Int {
        workspace.profiles.firstIndex(where: { $0.id == workspace.activeProfileID }) ?? 0
    }

    var activeProfile: LayoutProfile {
        get { workspace.profiles[activeProfileIndex] }
        set {
            var normalized = newValue
            normalized.normalize()
            workspace.profiles[activeProfileIndex] = normalized
            schedulePersistWorkspace()
            syncVisibility()
        }
    }

    var settings: AppSettings {
        get { workspace.settings }
        set {
            let previous = workspace.settings
            workspace.settings = newValue
            schedulePersistWorkspace()

            if previous.toggleBarHotkey != newValue.toggleBarHotkey
                || previous.quickSearchHotkey != newValue.quickSearchHotkey
                || previous.showAllHotkey != newValue.showAllHotkey {
                let failed = hotkeyManager.registerAll(settings: newValue)
                if !failed.isEmpty {
                    let names = failed.map(\.displayTitle).joined(separator: "、")
                    showTransientBanner("快捷键注册冲突（可能被系统或其他应用占用）：\(names)")
                }
            }

            if previous.appearance.controlIconStyle != newValue.appearance.controlIconStyle {
                onControlIconStyleChanged?()
            }

            if previous.appearance.themeMode != newValue.appearance.themeMode {
                NSApp.appearance = newValue.appearance.themeMode.nsAppearance
            }

            if previous.clickEmptyMenuBarToToggle != newValue.clickEmptyMenuBarToToggle {
                onEmptyBarClickSettingChanged?()
            }

            if !newValue.autoHideEnabled {
                autoHideTimer?.invalidate()
                autoHideTimer = nil
            } else if previous.autoHideDelay != newValue.autoHideDelay && isHiddenRevealed {
                scheduleAutoHideIfNeeded()
            }

            if previous.hideBackendMode != newValue.hideBackendMode
                || previous.keepControlIconPinnedRight != newValue.keepControlIconPinnedRight {
                syncVisibility()
            }

            if previous.includeOptionalSystemItems != newValue.includeOptionalSystemItems {
                refreshMenuBarItems(captureSnapshots: isSettingsWindowVisible || isFloatingBarVisible)
            }

            // 先处理关闭悬浮栏，再按需刷新外观，避免正在收起的面板被无意义重建
            if previous.appearance.floatingBarEnabled != newValue.appearance.floatingBarEnabled
                && !newValue.appearance.floatingBarEnabled
                && isFloatingBarVisible {
                isFloatingBarVisible = false
                onFloatingBarVisibilityChanged?(false)
            } else if previous.appearance != newValue.appearance {
                onFloatingBarAppearanceChanged?()
            }

            if previous.appearance.themeMode != newValue.appearance.themeMode
                || previous.appearance.materialStyle != newValue.appearance.materialStyle {
                onQuickSearchAppearanceChanged?()
            }
        }
    }

    var resolvedBackendTitle: String {
        visibilityEngine.resolvedBackend(for: workspace.settings.hideBackendMode).rawValue
    }

    func items(in section: MenuBarSection) -> [MenuBarItem] {
        let profile = activeProfile
        let order: [String]
        switch section {
        case .shown:
            order = profile.shownOrder
        case .hidden:
            order = profile.hiddenOrder
        case .alwaysHidden:
            order = profile.alwaysHiddenOrder
        }

        let matched = discoveredItems.filter { effectiveSection(for: $0.id) == section }
        let orderMap = Dictionary(
            order.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        return matched.sorted { lhs, rhs in
            let lIdx = orderMap[lhs.id] ?? Int.max
            let rIdx = orderMap[rhs.id] ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.frame.minX < rhs.frame.minX
        }
    }

    var floatingBarItems: [MenuBarItem] {
        if isShowingAll {
            let hidden = items(in: .hidden)
            let alwaysHidden = items(in: .alwaysHidden)
            let combined = hidden + alwaysHidden
            return combined.isEmpty ? discoveredItems : combined
        }
        return items(in: .hidden)
    }

    func effectiveSection(for itemID: String) -> MenuBarSection {
        let configured = activeProfile.section(for: itemID)
        if configured != .shown && temporarilyRevealedIDs.contains(itemID) {
            return .shown
        }
        return configured
    }

    func start() {
        NSApp.appearance = workspace.settings.appearance.themeMode.nsAppearance
        refreshPermissions()

        hotkeyManager.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
        _ = hotkeyManager.registerAll(settings: workspace.settings)

        triggerEngine.onEnvironmentChanged = { [weak self] snapshot in
            guard let self else { return }
            self.environment = snapshot
            let triggered = TriggerEvaluator.triggeredItemIDs(
                rules: self.workspace.triggers,
                environment: snapshot
            )
            if triggered != self.temporarilyRevealedIDs {
                self.temporarilyRevealedIDs = triggered
                self.syncVisibility()
            }
        }
        triggerEngine.start()

        installWorkspaceObservers()
        refreshMenuBarItems(captureSnapshots: false)

        // 后台定期同步项目列表但不主动截屏，避免周期性闪烁 macOS 屏幕录制隐私指示点
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshPermissions()
                if self.permissions.accessibilityGranted {
                    let shouldCapture = self.isFloatingBarVisible || self.isQuickSearchVisible || self.isSettingsWindowVisible
                    self.refreshMenuBarItems(silent: true, captureSnapshots: shouldCapture)
                }
            }
        }

        if !workspace.settings.hasCompletedOnboarding || !permissions.accessibilityGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.onOpenOnboarding?()
            }
        }
    }

    func stop() {
        persistTask?.cancel()
        persistTask = nil
        persistWorkspaceImmediately()

        refreshTimer?.invalidate()
        refreshTimer = nil
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        debounceScanTask?.cancel()
        debounceScanTask = nil
        activeScanTask?.cancel()
        activeScanTask = nil
        postActivationHideTask?.cancel()
        postActivationHideTask = nil

        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        triggerEngine.stop()
        hotkeyManager.teardown()
        visibilityEngine.teardown()
    }

    func refreshPermissions() {
        permissions = permissionManager.currentStatus(bookmarkData: workspace.settings.menuBarPlistBookmark)
    }

    func refreshMenuBarItems(silent: Bool = false, captureSnapshots: Bool = true) {
        refreshPermissions()
        guard permissions.accessibilityGranted else {
            discoveredItems = []
            liveElements = [:]
            isScanning = false
            return
        }

        scanGeneration += 1
        let currentGen = scanGeneration
        if !silent {
            isScanning = true
        }

        let plistPositions = plistBridge.readPositions(bookmarkData: workspace.settings.menuBarPlistBookmark)
        let includeSystem = workspace.settings.includeOptionalSystemItems
        activeScanTask?.cancel()
        activeScanTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.scanner.scanAsync(plistPositions: plistPositions, includeSystemItems: includeSystem)
            guard !Task.isCancelled, currentGen == self.scanGeneration else { return }

            self.discoveredItems = result.items
            self.liveElements = result.liveElements
            self.diagnostics = result.diagnostics
            self.isScanning = false

            var profile = self.activeProfile
            let before = profile
            profile.registerDiscoveredItems(result.items.map(\.id))
            if profile != before {
                self.workspace.profiles[self.activeProfileIndex] = profile
                self.schedulePersistWorkspace()
            }

            self.syncVisibility()

            if captureSnapshots {
                let style = self.workspace.settings.appearance.iconDisplayStyle
                let updated = await self.snapshotService.refreshLiveSnapshots(for: result.items, style: style)
                if updated {
                    self.snapshotRevision &+= 1
                }
            }
        }
    }

    func moveItem(_ itemID: String, to section: MenuBarSection, at index: Int? = nil) {
        var profile = activeProfile
        profile.assign(itemID: itemID, to: section, at: index)
        activeProfile = profile
        showTransientBanner("已移至「\(section.displayTitle)」")
    }

    /// 激活菜单栏项：先关闭悬浮面板（不提前把底层 Spacer 收回 10000pt），完成点击后再按需还原。
    func activateItem(_ item: MenuBarItem, rightClick: Bool = false) {
        postActivationHideTask?.cancel()
        hideQuickSearch()

        if isFloatingBarVisible {
            isFloatingBarVisible = false
            onFloatingBarVisibilityChanged?(false)
        }

        let wasRevealed = isHiddenRevealed
        if !wasRevealed && effectiveSection(for: item.id) != .shown {
            isHiddenRevealed = true
            syncVisibility()
        }

        let element = liveElements[item.id]
        let outcome = activator.activate(item: item, liveElement: element, rightClick: rightClick)
        if case .failed(let message) = outcome {
            showTransientBanner(message)
        } else if case .activatedFallbackApp = outcome {
            showTransientBanner("已切换到「\(item.displayName)」")
        }

        // 延迟一小段时间后再恢复折叠态，避免目标菜单刚准备弹出就被 Spacer 推走
        if workspace.settings.autoHideEnabled {
            let delay = max(1.5, workspace.settings.autoHideDelay)
            postActivationHideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, !self.isFloatingBarVisible else { return }
                self.isHiddenRevealed = false
                self.isShowingAll = false
                self.syncVisibility()
            }
        }
    }

    func toggleFloatingBar(includeAlwaysHidden: Bool = false) {
        if isHiddenRevealed && isShowingAll == includeAlwaysHidden {
            hideFloatingBar()
        } else {
            showFloatingBar(includeAlwaysHidden: includeAlwaysHidden)
        }
    }

    func showFloatingBar(includeAlwaysHidden: Bool = false) {
        postActivationHideTask?.cancel()
        isShowingAll = includeAlwaysHidden
        isHiddenRevealed = true

        if permissions.accessibilityGranted {
            refreshMenuBarItems(silent: true, captureSnapshots: true)
        }

        if workspace.settings.appearance.floatingBarEnabled {
            isFloatingBarVisible = true
            onFloatingBarVisibilityChanged?(true)
        } else {
            isFloatingBarVisible = false
            onFloatingBarVisibilityChanged?(false)
        }

        syncVisibility()
        scheduleAutoHideIfNeeded()
    }

    func hideFloatingBar() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        postActivationHideTask?.cancel()

        let hadFloating = isFloatingBarVisible
        let hadReveal = isHiddenRevealed
        guard hadFloating || hadReveal else { return }

        isFloatingBarVisible = false
        isHiddenRevealed = false
        isShowingAll = false
        if hadFloating {
            onFloatingBarVisibilityChanged?(false)
        }
        syncVisibility()
    }

    func resetAutoHideTimer() {
        guard isHiddenRevealed else { return }
        scheduleAutoHideIfNeeded()
    }

    func pauseAutoHideTimer() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
    }

    func toggleQuickSearch() {
        if isQuickSearchVisible {
            hideQuickSearch()
        } else {
            if permissions.accessibilityGranted {
                refreshMenuBarItems(silent: true, captureSnapshots: true)
            }
            isQuickSearchVisible = true
            onQuickSearchVisibilityChanged?(true)
        }
    }

    func hideQuickSearch() {
        guard isQuickSearchVisible else { return }
        isQuickSearchVisible = false
        onQuickSearchVisibilityChanged?(false)
    }

    func selectProfile(_ id: UUID) {
        guard workspace.profiles.contains(where: { $0.id == id }) else { return }
        workspace.activeProfileID = id
        schedulePersistWorkspace()
        syncVisibility()
        showTransientBanner("已切换预设：\(activeProfile.name)")
    }

    func createProfile(name: String, duplicateCurrent: Bool) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var newProfile = duplicateCurrent ? activeProfile : LayoutProfile(name: trimmed)
        newProfile.id = UUID()
        newProfile.name = trimmed
        newProfile.normalize()
        newProfile.updatedAt = Date()
        workspace.profiles.append(newProfile)
        workspace.activeProfileID = newProfile.id
        schedulePersistWorkspace()
        syncVisibility()
    }

    func deleteProfile(_ id: UUID) {
        guard workspace.profiles.count > 1 else { return }
        workspace.profiles.removeAll { $0.id == id }
        if workspace.activeProfileID == id {
            workspace.activeProfileID = workspace.profiles[0].id
        }
        schedulePersistWorkspace()
        syncVisibility()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            workspace.settings.launchAtLogin = launchAtLoginService.isEnabled
            schedulePersistWorkspace()
        } catch {
            workspace.settings.launchAtLogin = launchAtLoginService.isEnabled
            showTransientBanner("开机自启设置失败：请将 TidyBar 放入「应用程序」文件夹后重试")
        }
    }

    func requestMenuBarPlistAuthorization() {
        switch permissionManager.requestMenuBarPlistAccess() {
        case .authorized(let bookmark):
            workspace.settings.menuBarPlistBookmark = bookmark
            persistWorkspaceImmediately()
            refreshPermissions()
            refreshMenuBarItems(captureSnapshots: true)
            showTransientBanner("已获得 com.apple.MenuBar.plist 访问权限")
        case .invalidSelection(let reason):
            showTransientBanner(reason)
        case .cancelled:
            break
        }
    }

    func restoreOriginalMenuBarPositions() {
        let ok = plistBridge.restoreInitialBackup(bookmarkData: workspace.settings.menuBarPlistBookmark)
        showTransientBanner(ok ? "已恢复原始菜单栏布局备份" : "恢复失败或暂无可恢复的备份")
    }

    func updateTriggers(_ triggers: [TriggerRule]) {
        workspace.triggers = triggers
        schedulePersistWorkspace()
        temporarilyRevealedIDs = TriggerEvaluator.triggeredItemIDs(rules: triggers, environment: environment)
        syncVisibility()
    }

    func completeOnboarding() {
        workspace.settings.hasCompletedOnboarding = true
        persistWorkspaceImmediately()
    }

    func image(for item: MenuBarItem) -> NSImage {
        // 读取 snapshotRevision 以建立 SwiftUI Observation 依赖，实时截图更新后自动重绘
        _ = snapshotRevision
        return snapshotService.image(for: item, style: workspace.settings.appearance.iconDisplayStyle)
    }

    func showTransientBanner(_ message: String) {
        statusBanner = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.statusBanner == message {
                self?.statusBanner = nil
            }
        }
    }

    func schedulePersistWorkspace() {
        persistTask?.cancel()
        persistTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.persistWorkspaceImmediately()
        }
    }

    func persistWorkspaceImmediately() {
        do {
            try profileStore.save(workspace)
        } catch {
            showTransientBanner("保存配置失败：\(error.localizedDescription)")
        }
    }

    private func syncVisibility() {
        visibilityEngine.applyVisibility(
            mode: workspace.settings.hideBackendMode,
            isRevealed: isHiddenRevealed,
            includeAlwaysHidden: isShowingAll,
            keepControlIconPinnedRight: workspace.settings.keepControlIconPinnedRight,
            hiddenItems: items(in: .hidden),
            alwaysHiddenItems: items(in: .alwaysHidden),
            shownItems: items(in: .shown),
            bookmarkData: workspace.settings.menuBarPlistBookmark
        )
    }

    private func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .toggleFloatingBar:
            toggleFloatingBar(includeAlwaysHidden: false)
        case .openQuickSearch:
            toggleQuickSearch()
        case .toggleShowAll:
            toggleFloatingBar(includeAlwaysHidden: true)
        }
    }

    private func scheduleAutoHideIfNeeded() {
        autoHideTimer?.invalidate()
        guard workspace.settings.autoHideEnabled else { return }
        let delay = max(1.5, workspace.settings.autoHideDelay)
        autoHideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideFloatingBar()
            }
        }
    }

    private func installWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in names {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.permissions.accessibilityGranted else { return }
                    // 单一防抖任务：避免打开多进程应用时同时排队数十次全量扫描
                    self.debounceScanTask?.cancel()
                    self.debounceScanTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(700))
                        guard !Task.isCancelled, let self else { return }
                        let shouldCapture = self.isFloatingBarVisible || self.isQuickSearchVisible || self.isSettingsWindowVisible
                        self.refreshMenuBarItems(silent: true, captureSnapshots: shouldCapture)
                    }
                }
            }
            workspaceObservers.append(obs)
        }
    }
}
