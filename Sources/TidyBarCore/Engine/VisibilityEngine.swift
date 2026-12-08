import AppKit
import Foundation

/// 可插拔的隐藏策略协调器。
/// - macOS 14–26：使用经典 Spacer 分隔符收起左侧项目；
/// - macOS 27+：避免超宽 Spacer 触发 `MenuBarAgent` 异常，仅在存在实质布局变化且用户授权书签时同步位置偏移，
///   同时严格区分 `hidden` 与 `alwaysHidden` 分区，不在普通展开时暴露 `alwaysHidden`。
@MainActor
public final class VisibilityEngine {
    public enum ResolvedBackend: String, Sendable {
        case menuBarAgentAssisted = "macOS 27 协同模式"
        case spacerSeparator = "经典分隔符模式"
    }

    private var spacerItem: NSStatusItem?
    private let plistBridge: MenuBarPlistBridge
    private var lastAppliedPlistUpdates: [String: Double] = [:]

    public init(plistBridge: MenuBarPlistBridge) {
        self.plistBridge = plistBridge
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

    public func applyVisibility(
        mode: HidingBackendMode,
        isRevealed: Bool,
        includeAlwaysHidden: Bool,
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
        hiddenItems: [MenuBarItem],
        alwaysHiddenItems: [MenuBarItem],
        shownItems: [MenuBarItem],
        bookmarkData: Data?
    ) {
        guard bookmarkData != nil else { return }

        var updates: [String: Double] = [:]
        var nextShownOffset = 240.0
        for item in shownItems {
            guard let key = item.menuBarPlistKey, !item.isSystemItem else { continue }
            updates[key] = nextShownOffset
            nextShownOffset += 34.0
        }

        // 动态避让所有已显示项，防止 shownItems 超过 5 个时与展开态隐藏项位置重叠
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
