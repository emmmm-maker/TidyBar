import AppKit
import Foundation

/// 可插拔的隐藏策略协调器。
/// - macOS 14–26：使用经典 Spacer 分隔符收起左侧项目；
/// - macOS 27+：避免超宽 Spacer 触发 `MenuBarAgent` 异常，仅在存在实质布局变化且用户授权书签时同步位置偏移，
///   同时支持将 TidyBar 主图标自动置右（紧贴系统区左侧），避免掉进 macOS 27 原生溢出折叠箭头内。
@MainActor
public final class VisibilityEngine {
    public enum ResolvedBackend: String, Sendable {
        case menuBarAgentAssisted = "macOS 27 协同模式"
        case spacerSeparator = "经典分隔符模式"
    }

    /// 控制图标默认 autosaveName，与 StatusBarController 保持一致。
    public nonisolated static let mainControlAutosaveName = "TidyBar.MainControl"

    private nonisolated static let coreRightSideSystemKeys: Set<String> = [
        "module:Clock",
        "module:BentoBox-0",
        "module:Battery",
        "module:WiFi",
        "status:com.apple.campo::Item-0"
    ]

    private var spacerItem: NSStatusItem?
    private let plistBridge: MenuBarPlistBridge
    private let selfBundleID: String
    private var lastAppliedPlistUpdates: [String: Double] = [:]

    public init(
        plistBridge: MenuBarPlistBridge,
        selfBundleID: String = Bundle.main.bundleIdentifier ?? "dev.tidybar.app"
    ) {
        self.plistBridge = plistBridge
        self.selfBundleID = selfBundleID
    }

    public static var isMacOS27OrNewer: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    public func resolvedBackend(for mode: HidingBackendMode) -> ResolvedBackend {
        switch mode {
        case .automatic:
            return Self.isMacOS27OrNewer ? .menuBarAgentAssisted : .spacerSeparator
        case .menuBarAgentAssisted:
            return .menuBarAgentAssisted
        case .spacerSeparator:
            return .spacerSeparator
        }
    }

    /// 根据当前系统核心图标（时钟、控制中心、电池、Wi-Fi）的位置偏移，计算紧贴系统区左侧的主图标置右权重。
    public nonisolated static func computeRightPinnedControlOffset(from existingPositions: [String: Double]) -> Double {
        let systemOffsets = existingPositions.compactMap { key, value -> Double? in
            guard coreRightSideSystemKeys.contains(key), value >= 0, value < 500 else { return nil }
            return value
        }
        let maxCoreSystemOffset = systemOffsets.max() ?? 210.0
        return maxCoreSystemOffset + 12.0
    }

    public func applyVisibility(
        mode: HidingBackendMode,
        isRevealed: Bool,
        includeAlwaysHidden: Bool,
        keepControlIconPinnedRight: Bool,
        hiddenItems: [MenuBarItem],
        alwaysHiddenItems: [MenuBarItem],
        shownItems: [MenuBarItem],
        bookmarkData: Data?
    ) {
        let backend = resolvedBackend(for: mode)
        switch backend {
        case .spacerSeparator:
            let hasAnyHidden = !hiddenItems.isEmpty || !alwaysHiddenItems.isEmpty
            applySpacerState(isRevealed: isRevealed, hasHiddenItems: hasAnyHidden)
        case .menuBarAgentAssisted:
            removeSpacerIfNeeded()
            applyMenuBarAgentOrdering(
                isRevealed: isRevealed,
                includeAlwaysHidden: includeAlwaysHidden,
                keepControlIconPinnedRight: keepControlIconPinnedRight,
                hiddenItems: hiddenItems,
                alwaysHiddenItems: alwaysHiddenItems,
                shownItems: shownItems,
                bookmarkData: bookmarkData
            )
        }
    }

    public func teardown() {
        removeSpacerIfNeeded()
        lastAppliedPlistUpdates.removeAll()
    }

    private func applySpacerState(isRevealed: Bool, hasHiddenItems: Bool) {
        guard hasHiddenItems else {
            removeSpacerIfNeeded()
            return
        }
        if spacerItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "TidyBar.HiddenSpacer"
            item.button?.title = ""
            item.button?.appearsDisabled = true
            spacerItem = item
        }

        if isRevealed {
            spacerItem?.length = 12
            spacerItem?.button?.title = "│"
        } else {
            spacerItem?.button?.title = ""
            spacerItem?.length = 10_000
        }
    }

    private func removeSpacerIfNeeded() {
        if let spacerItem {
            NSStatusBar.system.removeStatusItem(spacerItem)
            self.spacerItem = nil
        }
    }

    private func applyMenuBarAgentOrdering(
        isRevealed: Bool,
        includeAlwaysHidden: Bool,
        keepControlIconPinnedRight: Bool,
        hiddenItems: [MenuBarItem],
        alwaysHiddenItems: [MenuBarItem],
        shownItems: [MenuBarItem],
        bookmarkData: Data?
    ) {
        guard bookmarkData != nil else { return }

        let existingPositions = plistBridge.readPositions(bookmarkData: bookmarkData)
        let controlOffset = Self.computeRightPinnedControlOffset(from: existingPositions)

        var updates: [String: Double] = [:]

        // 将 TidyBar 自身主图标放在紧挨着系统核心区（Wi-Fi）左侧，优先露在系统原生溢出箭头之外
        if keepControlIconPinnedRight {
            let primarySelfKey = "status:\(selfBundleID)::\(Self.mainControlAutosaveName)"
            updates[primarySelfKey] = controlOffset
            let selfPrefix = "status:\(selfBundleID)::"
            for key in existingPositions.keys where key.hasPrefix(selfPrefix) {
                updates[key] = controlOffset
            }
        }

        var nextShownOffset = controlOffset + 34.0
        for item in shownItems {
            guard let key = item.menuBarPlistKey, !item.isSystemItem else { continue }
            updates[key] = nextShownOffset
            nextShownOffset += 34.0
        }

        // 动态避让所有已显示项，防止 shownItems 较多时与展开态隐藏项重叠
        var nextHiddenOffset = isRevealed ? max(420.0, nextShownOffset + 40.0) : 1400.0
        for item in hiddenItems {
            guard let key = item.menuBarPlistKey, !item.isSystemItem else { continue }
            updates[key] = nextHiddenOffset
            nextHiddenOffset += 34.0
        }

        // 始终隐藏项仅在用户显式“显示全部（Option+左键）”时才拉回
        var nextAlwaysHiddenOffset = (isRevealed && includeAlwaysHidden) ? (nextHiddenOffset + 20.0) : 2200.0
        for item in alwaysHiddenItems {
            guard let key = item.menuBarPlistKey, !item.isSystemItem else { continue }
            updates[key] = nextAlwaysHiddenOffset
            nextAlwaysHiddenOffset += 34.0
        }

        guard !updates.isEmpty, updates != lastAppliedPlistUpdates else { return }
        if plistBridge.updatePositions(updates, bookmarkData: bookmarkData) {
            lastAppliedPlistUpdates = updates
        }
    }
}
