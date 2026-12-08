import AppKit
import ApplicationServices
import Foundation

/// 单次扫描的诊断数据，用于在「诊断」页透明展示每个 App 的原始 AX 信息，便于排障与社区反馈。
public struct ScanDiagnosticReport: Sendable {
    public struct AppEntry: Identifiable, Sendable {
        public let id: String
        public let appName: String
        public let bundleIdentifier: String
        public let pid: pid_t
        public let discoveredCount: Int
        public let notes: String
    }

    public let timestamp: Date
    public let systemLanguage: String
    public let osVersion: String
    public let durationMilliseconds: Int
    public let totalRunningApps: Int
    public let totalItemsDiscovered: Int
    public let entries: [AppEntry]

    public init(
        timestamp: Date = Date(),
        systemLanguage: String = Locale.preferredLanguages.first ?? "unknown",
        osVersion: String = ProcessInfo.processInfo.operatingSystemVersionString,
        durationMilliseconds: Int = 0,
        totalRunningApps: Int = 0,
        totalItemsDiscovered: Int = 0,
        entries: [AppEntry] = []
    ) {
        self.timestamp = timestamp
        self.systemLanguage = systemLanguage
        self.osVersion = osVersion
        self.durationMilliseconds = durationMilliseconds
        self.totalRunningApps = totalRunningApps
        self.totalItemsDiscovered = totalItemsDiscovered
        self.entries = entries
    }
}

/// 纯函数分类器：完全语言无关地判定一个 AX 候选元素是否属于右侧状态菜单栏项。
/// 核心设计：绝不硬编码英文 `AXRoleDescription == "status menu"`，且结合多屏 Quartz 几何与 `kAXMenuBarAttribute` 排除左主菜单。
public enum MenuBarItemClassifier {
    public static let systemMenuBarHosts: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.TextInputMenuAgent",
        "com.apple.Spotlight",
        "com.apple.Siri"
    ]

    private static let ignoredAXIdentifiers: Set<String> = [
        "menu-bar-overflow-indicator",
        "menu-bar-overflow-indicator-expanded"
    ]

    /// 兼容多显示器的状态栏判定（支持传入所有显示器的 Quartz 坐标系 frame）。
    public static func isStatusMenuItem(
        _ candidate: AXCandidateDescriptor,
        displayQuartzFrames: [CGRect] = []
    ) -> Bool {
        if let axID = candidate.axIdentifier, ignoredAXIdentifiers.contains(axID) {
            return false
        }

        // 过滤整条菜单栏容器或明显超出状态栏尺寸的包装元素
        if candidate.frame.width > 420 || candidate.frame.height > 80 {
            return false
        }

        // 多屏菜单栏垂直带检查：若提供多屏列表，按所在屏幕顶部菜单栏带校验；否则回退单屏顶部 80pt
        if candidate.frame.width > 0 && candidate.frame.height > 0 {
            if !displayQuartzFrames.isEmpty {
                let matchesAnyDisplayTopBand = displayQuartzFrames.contains { display in
                    let inX = candidate.frame.midX >= display.minX - 20 && candidate.frame.midX <= display.maxX + 20
                    let inTopBand = candidate.frame.minY >= display.minY - 8 && candidate.frame.minY <= display.minY + 80
                    return inX && inTopBand
                }
                if !matchesAnyDisplayTopBand {
                    return false
                }
            } else if candidate.frame.minY > 80 {
                return false
            }
        }

        // 1. 来自标准 `AXExtrasMenuBar`：100% 语言无关且专用于右侧状态菜单栏
        if candidate.comesFromExtrasMenuBar {
            return hasMeaningfulGeometryOrIdentity(candidate)
        }

        // 2. 带有标准 `AXMenuExtra` 子角色
        if candidate.axSubrole == "AXMenuExtra" {
            return hasMeaningfulGeometryOrIdentity(candidate)
        }

        // 3. 系统菜单栏宿主（macOS 27 MenuBarAgent / ControlCenter / SystemUIServer 等）
        if systemMenuBarHosts.contains(candidate.bundleIdentifier) {
            if candidate.axRole == "AXMenuBar" || candidate.axRole == "AXApplication" {
                return false
            }
            return hasMeaningfulGeometryOrIdentity(candidate)
        }

        // 4. 拥有多条 AXMenuBar 的常规应用：index >= 1 为状态栏扩展条（主应用菜单栏已在扫描层排除）
        if candidate.totalMenuBars > 1 && candidate.menuBarIndex >= 1 {
            return isElementRoleEligible(candidate) && hasMeaningfulGeometryOrIdentity(candidate)
        }

        // 5. 纯后台/Accessory 应用（无 Dock 主菜单，单条菜单栏即状态图标条）
        if candidate.isAccessoryOrBackgroundApp {
            return isElementRoleEligible(candidate) && hasMeaningfulGeometryOrIdentity(candidate)
        }

        // 常规应用仅有主应用菜单栏（menuBarIndex == 0 且非 AXExtrasMenuBar）时一律拒绝，
        // 避免将 Safari/Xcode/Finder 等右侧主菜单（如“窗口 / 帮助 / Debug”）误判为状态栏图标。
        return false
    }

    public static func stableID(
        bundleIdentifier: String,
        axIdentifier: String?,
        plistKey: String?,
        itemIndex: Int
    ) -> String {
        if let plistKey, !plistKey.isEmpty {
            return "plist:\(plistKey)"
        }
        if let axIdentifier, !axIdentifier.isEmpty, !looksTransientUUID(axIdentifier) {
            return "ax:\(bundleIdentifier)::\(axIdentifier)"
        }
        return itemIndex == 0 ? "app:\(bundleIdentifier)" : "app:\(bundleIdentifier)::\(itemIndex)"
    }

    public static func resolveDisplayName(
        appName: String,
        bundleIdentifier: String,
        axTitle: String?,
        axDescription: String?,
        axIdentifier: String?
    ) -> String {
        let trimmedTitle = axTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedDesc = axDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if systemMenuBarHosts.contains(bundleIdentifier) {
            if let mapped = friendlySystemName(identifier: axIdentifier, title: trimmedTitle, desc: trimmedDesc) {
                return mapped
            }
            if !trimmedDesc.isEmpty { return trimmedDesc }
            if !trimmedTitle.isEmpty { return trimmedTitle }
        }

        if !appName.isEmpty && appName != "MenuBarAgent" && appName != "ControlCenter" {
            if !trimmedTitle.isEmpty && trimmedTitle != appName && trimmedTitle.count <= 20 {
                return "\(appName) (\(trimmedTitle))"
            }
            return appName
        }

        if !trimmedDesc.isEmpty { return trimmedDesc }
        if !trimmedTitle.isEmpty { return trimmedTitle }
        return bundleIdentifier
    }

    private static func isElementRoleEligible(_ candidate: AXCandidateDescriptor) -> Bool {
        guard let role = candidate.axRole else { return true }
        return role == "AXMenuBarItem" || role == "AXButton" || role == "AXGroup" || role == "AXPopUpButton"
    }

    private static func hasMeaningfulGeometryOrIdentity(_ candidate: AXCandidateDescriptor) -> Bool {
        let hasValidFrame = candidate.frame.width >= 2 && candidate.frame.height >= 2
        let hasIdentity = !(candidate.axIdentifier?.isEmpty ?? true)
            || !(candidate.axTitle?.isEmpty ?? true)
            || !(candidate.axDescription?.isEmpty ?? true)
        return hasValidFrame || hasIdentity
    }

    private static func looksTransientUUID(_ value: String) -> Bool {
        UUID(uuidString: value) != nil
    }

    private static func friendlySystemName(identifier: String?, title: String, desc: String) -> String? {
        let combined = "\(identifier ?? "") \(title) \(desc)".lowercased()
        if combined.contains("wifi") || combined.contains("wi-fi") { return "Wi-Fi" }
        if combined.contains("battery") || combined.contains("电池") { return "电池" }
        if combined.contains("clock") || combined.contains("时钟") { return "时钟" }
        if combined.contains("bentobox") || combined.contains("control center") || combined.contains("控制中心") { return "控制中心" }
        if combined.contains("bluetooth") || combined.contains("蓝牙") { return "蓝牙" }
        if combined.contains("sound") || combined.contains("volume") || combined.contains("声音") { return "声音" }
        if combined.contains("focus") || combined.contains("专注") { return "专注模式" }
        if combined.contains("timemachine") || combined.contains("时间机器") { return "时间机器" }
        if combined.contains("spotlight") || combined.contains("聚焦") { return "聚焦搜索" }
        if combined.contains("siri") { return "Siri" }
        if combined.contains("textinput") || combined.contains("输入法") { return "输入法" }
        if combined.contains("nowplaying") || combined.contains("正在播放") { return "正在播放" }
        return nil
    }
}

/// 在主线程采集的轻量运行进程快照，传递给后台队列执行非阻塞 AX IPC 扫描。
public struct RunningAppSnapshot: Sendable {
    public let pid: pid_t
    public let bundleIdentifier: String
    public let appName: String
    public let isAccessory: Bool
}

/// 扫描结果容器（跨线程安全转移到主线程）。
public struct MenuBarScanResult: @unchecked Sendable {
    public let items: [MenuBarItem]
    public let liveElements: [String: AXUIElement]
    public let diagnostics: ScanDiagnosticReport
}

/// 实时多语言菜单栏扫描器。
/// 所有跨进程 AX IPC 均在独立串行后台队列执行，彻底避免阻塞主线程 UI。
public final class AXMenuBarScanner: Sendable {
    private static let ignoredBundlePrefixes: [String] = [
        "com.apple.WebKit.",
        "com.apple.Safari.WebContent",
        "com.apple.quicklook.",
        "com.apple.appkit.xpc.",
        "com.apple.MTLCompilerService"
    ]

    private let selfBundleID: String
    private let axTimeout: Float = 0.2
    private let workerQueue = DispatchQueue(label: "dev.tidybar.ax-scanner", qos: .userInitiated)

    public init(selfBundleID: String = Bundle.main.bundleIdentifier ?? "dev.tidybar.app") {
        self.selfBundleID = selfBundleID
    }

    /// 异步执行全量扫描：先在主线程读取进程与屏幕快照，再切到后台串行队列做 AX IPC。
    public func scanAsync(
        plistPositions: [String: Double] = [:],
        includeSystemItems: Bool = true
    ) async -> MenuBarScanResult {
        let (apps, displayQuartzFrames, primaryWidth) = await MainActor.run {
            let snapshots = NSWorkspace.shared.runningApplications.compactMap { app -> RunningAppSnapshot? in
                guard !app.isTerminated else { return nil }
                let bid = app.bundleIdentifier ?? "pid.\(app.processIdentifier)"
                return RunningAppSnapshot(
                    pid: app.processIdentifier,
                    bundleIdentifier: bid,
                    appName: app.localizedName ?? bid,
                    isAccessory: app.activationPolicy != .regular
                )
            }
            let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 982
            let primaryWidth = NSScreen.screens.first?.frame.width ?? NSScreen.main?.frame.width ?? 1512
            let quartzFrames = NSScreen.screens.map { screen in
                CGRect(
                    x: screen.frame.minX,
                    y: primaryHeight - screen.frame.maxY,
                    width: screen.frame.width,
                    height: screen.frame.height
                )
            }
            return (snapshots, quartzFrames, primaryWidth)
        }

        return await withCheckedContinuation { continuation in
            workerQueue.async {
                let result = self.performScan(
                    runningApps: apps,
                    displayQuartzFrames: displayQuartzFrames,
                    primaryWidth: primaryWidth,
                    plistPositions: plistPositions,
                    includeSystemItems: includeSystemItems
                )
                continuation.resume(returning: result)
            }
        }
    }

    private func performScan(
        runningApps: [RunningAppSnapshot],
        displayQuartzFrames: [CGRect],
        primaryWidth: CGFloat,
        plistPositions: [String: Double],
        includeSystemItems: Bool
    ) -> MenuBarScanResult {
        let startTime = CFAbsoluteTimeGetCurrent()

        var discoveredItems: [MenuBarItem] = []
        var liveElements: [String: AXUIElement] = [:]
        var diagnosticEntries: [ScanDiagnosticReport.AppEntry] = []
        var usedIDs = Set<String>()
        var matchedPlistKeys = Set<String>()
        var singleIconBundlesFoundViaAX = Set<String>()

        let plistKeysByBundle = Self.groupPlistKeysByBundle(plistPositions)

        for app in runningApps {
            let bundleID = app.bundleIdentifier
            if bundleID == selfBundleID { continue }
            if Self.ignoredBundlePrefixes.contains(where: { bundleID.hasPrefix($0) }) { continue }

            let isSystemHost = MenuBarItemClassifier.systemMenuBarHosts.contains(bundleID)
            if isSystemHost && !includeSystemItems { continue }

            let bundlePlistKeys = plistKeysByBundle[bundleID] ?? []
            let scanned = scanApplication(
                app: app,
                isSystemHost: isSystemHost,
                displayQuartzFrames: displayQuartzFrames,
                primaryWidth: primaryWidth,
                plistKeys: bundlePlistKeys
            )

            if !scanned.isEmpty {
                // 仅当该 App 对应至多 1 个 plist 键时才标记单图标已匹配，避免多图标/系统模块被整包跳过
                if bundlePlistKeys.count <= 1 && !isSystemHost {
                    singleIconBundlesFoundViaAX.insert(bundleID)
                }

                for (rawItem, element) in scanned {
                    let uniqueID = makeUniqueID(rawItem.id, usedIDs: &usedIDs)
                    let item = uniqueID == rawItem.id ? rawItem : MenuBarItem(
                        id: uniqueID,
                        bundleIdentifier: rawItem.bundleIdentifier,
                        appName: rawItem.appName,
                        displayName: rawItem.displayName,
                        pid: rawItem.pid,
                        itemIndex: rawItem.itemIndex,
                        frame: rawItem.frame,
                        discoverySource: rawItem.discoverySource,
                        axRole: rawItem.axRole,
                        axSubrole: rawItem.axSubrole,
                        axRoleDescription: rawItem.axRoleDescription,
                        axIdentifier: rawItem.axIdentifier,
                        axTitle: rawItem.axTitle,
                        axDescription: rawItem.axDescription,
                        menuBarPlistKey: rawItem.menuBarPlistKey,
                        isSystemItem: rawItem.isSystemItem
                    )
                    if let key = item.menuBarPlistKey {
                        matchedPlistKeys.insert(key)
                    }
                    discoveredItems.append(item)
                    liveElements[item.id] = element
                }

                diagnosticEntries.append(
                    ScanDiagnosticReport.AppEntry(
                        id: "\(bundleID)#\(app.pid)",
                        appName: app.appName,
                        bundleIdentifier: bundleID,
                        pid: app.pid,
                        discoveredCount: scanned.count,
                        notes: scanned.map { "\($0.0.discoverySource.rawValue) [\($0.0.axRole ?? "?")/\($0.0.axRoleDescription ?? "-")]" }
                            .joined(separator: ", ")
                    )
                )
            }
        }

        // 若用户授权了 com.apple.MenuBar.plist，补充系统溢出折叠区中尚未通过 AX 发现的运行中条目
        if !plistPositions.isEmpty {
            let runningByBundle = Dictionary(
                runningApps.map { ($0.bundleIdentifier, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for (plistKey, positionOffset) in plistPositions.sorted(by: { $0.value > $1.value }) {
                guard !matchedPlistKeys.contains(plistKey) else { continue }
                guard let parsed = MenuBarPlistBridge.parseKey(plistKey) else { continue }
                guard parsed.bundleIdentifier != selfBundleID else { continue }
                if parsed.isSystemModule && !includeSystemItems { continue }
                if singleIconBundlesFoundViaAX.contains(parsed.bundleIdentifier) { continue }

                if !parsed.isSystemModule, runningByBundle[parsed.bundleIdentifier] == nil {
                    continue
                }

                let runningApp = runningByBundle[parsed.bundleIdentifier]
                let appName = runningApp?.appName ?? parsed.fallbackName
                let rawID = MenuBarItemClassifier.stableID(
                    bundleIdentifier: parsed.bundleIdentifier,
                    axIdentifier: nil,
                    plistKey: plistKey,
                    itemIndex: 0
                )
                let itemID = makeUniqueID(rawID, usedIDs: &usedIDs)

                // 对未通过 AX 扫到的溢出项不伪造虚假点击坐标，frame 保持 .zero（展示与排序靠 plistOffset 估算顺序）
                let estimatedX = max(0, primaryWidth - CGFloat(positionOffset))
                let item = MenuBarItem(
                    id: itemID,
                    bundleIdentifier: parsed.bundleIdentifier,
                    appName: appName,
                    displayName: MenuBarItemClassifier.resolveDisplayName(
                        appName: appName,
                        bundleIdentifier: parsed.bundleIdentifier,
                        axTitle: nil,
                        axDescription: nil,
                        axIdentifier: parsed.itemName
                    ),
                    pid: runningApp?.pid ?? 0,
                    itemIndex: 0,
                    frame: CGRect(x: estimatedX, y: 0, width: 0, height: 0),
                    discoverySource: .menuBarPlist,
                    menuBarPlistKey: plistKey,
                    isSystemItem: parsed.isSystemModule
                )
                discoveredItems.append(item)
                matchedPlistKeys.insert(plistKey)
            }
        }

        discoveredItems.sort { lhs, rhs in
            if abs(lhs.frame.minX - rhs.frame.minX) > 2 {
                return lhs.frame.minX < rhs.frame.minX
            }
            return lhs.displayName.localizedCompare(rhs.displayName) == .orderedAscending
        }

        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
        let diagnostics = ScanDiagnosticReport(
            durationMilliseconds: elapsedMs,
            totalRunningApps: runningApps.count,
            totalItemsDiscovered: discoveredItems.count,
            entries: diagnosticEntries.sorted { $0.appName.localizedCompare($1.appName) == .orderedAscending }
        )

        return MenuBarScanResult(
            items: discoveredItems,
            liveElements: liveElements,
            diagnostics: diagnostics
        )
    }

    private func scanApplication(
        app: RunningAppSnapshot,
        isSystemHost: Bool,
        displayQuartzFrames: [CGRect],
        primaryWidth: CGFloat,
        plistKeys: [String]
    ) -> [(MenuBarItem, AXUIElement)] {
        let appElement = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeout)

        var results: [(MenuBarItem, AXUIElement)] = []
        var visitedFrames: [CGRect] = []
        var slotCounter = 0
        // 仅在 App 唯一对应 1 个 plistKey 时才安全绑定，避免多图标应用按字典序错配
        let singleSafePlistKey = plistKeys.count == 1 ? plistKeys.first : nil

        // 路径 1（首选，完全语言无关）：直接读取标准 kAXExtrasMenuBarAttribute
        if let extrasBar = copyElementAttribute(appElement, attribute: kAXExtrasMenuBarAttribute) {
            let children = collectCandidateElements(from: extrasBar, maxDepth: isSystemHost ? 4 : 2)
            for element in children {
                if let item = buildItem(
                    element: element,
                    app: app,
                    isSystemHost: isSystemHost,
                    comesFromExtrasMenuBar: true,
                    menuBarIndex: 0,
                    totalMenuBars: 1,
                    itemIndex: slotCounter,
                    displayQuartzFrames: displayQuartzFrames,
                    primaryWidth: primaryWidth,
                    plistKey: slotCounter == 0 ? singleSafePlistKey : nil
                ) {
                    if !isDuplicateFrame(item.frame, in: visitedFrames) {
                        visitedFrames.append(item.frame)
                        results.append((item, element))
                        slotCounter += 1
                    }
                }
            }
        }

        // 路径 2：回退扫描 AXMenuBar 子树，但对常规应用显式排除主应用菜单栏（kAXMenuBarAttribute）
        if results.isEmpty {
            let mainAppMenuBar = !app.isAccessory && !isSystemHost
                ? copyElementAttribute(appElement, attribute: kAXMenuBarAttribute)
                : nil
            let allMenuBars = copyChildren(appElement).filter {
                copyStringAttribute($0, attribute: kAXRoleAttribute) == "AXMenuBar"
            }
            guard !allMenuBars.isEmpty else { return [] }

            let targetBars: [(Int, AXUIElement)]
            if isSystemHost {
                targetBars = Array(allMenuBars.enumerated())
            } else {
                targetBars = allMenuBars.enumerated().filter { _, bar in
                    if let mainAppMenuBar, CFEqual(bar, mainAppMenuBar) {
                        return false
                    }
                    return true
                }
            }

            for (barIdx, barElement) in targetBars {
                let children = collectCandidateElements(from: barElement, maxDepth: isSystemHost ? 4 : 2)
                for element in children {
                    if let item = buildItem(
                        element: element,
                        app: app,
                        isSystemHost: isSystemHost,
                        comesFromExtrasMenuBar: false,
                        menuBarIndex: barIdx,
                        totalMenuBars: allMenuBars.count,
                        itemIndex: slotCounter,
                        displayQuartzFrames: displayQuartzFrames,
                        primaryWidth: primaryWidth,
                        plistKey: slotCounter == 0 ? singleSafePlistKey : nil
                    ) {
                        if !isDuplicateFrame(item.frame, in: visitedFrames) {
                            visitedFrames.append(item.frame)
                            results.append((item, element))
                            slotCounter += 1
                        }
                    }
                }
            }
        }

        return results
    }

    private func buildItem(
        element: AXUIElement,
        app: RunningAppSnapshot,
        isSystemHost: Bool,
        comesFromExtrasMenuBar: Bool,
        menuBarIndex: Int,
        totalMenuBars: Int,
        itemIndex: Int,
        displayQuartzFrames: [CGRect],
        primaryWidth: CGFloat,
        plistKey: String?
    ) -> MenuBarItem? {
        AXUIElementSetMessagingTimeout(element, axTimeout)

        let role = copyStringAttribute(element, attribute: kAXRoleAttribute)
        let subrole = copyStringAttribute(element, attribute: kAXSubroleAttribute)
        let roleDesc = copyStringAttribute(element, attribute: kAXRoleDescriptionAttribute)
        let identifier = copyStringAttribute(element, attribute: kAXIdentifierAttribute)
        let title = copyStringAttribute(element, attribute: kAXTitleAttribute)
        let desc = copyStringAttribute(element, attribute: kAXDescriptionAttribute)
        let frame = copyFrame(element)

        let descriptor = AXCandidateDescriptor(
            bundleIdentifier: app.bundleIdentifier,
            appName: app.appName,
            isAccessoryOrBackgroundApp: app.isAccessory,
            comesFromExtrasMenuBar: comesFromExtrasMenuBar,
            menuBarIndex: menuBarIndex,
            totalMenuBars: totalMenuBars,
            axRole: role,
            axSubrole: subrole,
            axRoleDescription: roleDesc,
            axIdentifier: identifier,
            axTitle: title,
            axDescription: desc,
            frame: frame,
            screenWidth: primaryWidth
        )

        guard MenuBarItemClassifier.isStatusMenuItem(descriptor, displayQuartzFrames: displayQuartzFrames) else {
            return nil
        }

        let source: MenuBarItem.DiscoverySource
        if isSystemHost {
            source = .axSystemContainer
        } else if comesFromExtrasMenuBar {
            source = .axExtrasMenuBar
        } else {
            source = .axSecondaryMenuBar
        }

        let itemID = MenuBarItemClassifier.stableID(
            bundleIdentifier: app.bundleIdentifier,
            axIdentifier: identifier,
            plistKey: plistKey,
            itemIndex: itemIndex
        )

        let displayName = MenuBarItemClassifier.resolveDisplayName(
            appName: app.appName,
            bundleIdentifier: app.bundleIdentifier,
            axTitle: title,
            axDescription: desc,
            axIdentifier: identifier
        )

        return MenuBarItem(
            id: itemID,
            bundleIdentifier: app.bundleIdentifier,
            appName: app.appName,
            displayName: displayName,
            pid: app.pid,
            itemIndex: itemIndex,
            frame: frame,
            discoverySource: source,
            axRole: role,
            axSubrole: subrole,
            axRoleDescription: roleDesc,
            axIdentifier: identifier,
            axTitle: title,
            axDescription: desc,
            menuBarPlistKey: plistKey,
            isSystemItem: isSystemHost
        )
    }

    private func collectCandidateElements(from root: AXUIElement, maxDepth: Int) -> [AXUIElement] {
        var collected: [AXUIElement] = []
        let directChildren = copyChildren(root)

        for child in directChildren {
            let role = copyStringAttribute(child, attribute: kAXRoleAttribute)
            if role == "AXMenuBarItem" || role == "AXButton" || role == "AXPopUpButton" {
                collected.append(child)
            } else if maxDepth > 1 {
                let nested = findNestedStatusElements(in: child, remainingDepth: maxDepth - 1)
                if nested.isEmpty {
                    collected.append(child)
                } else {
                    collected.append(contentsOf: nested)
                }
            }
        }
        return collected
    }

    private func findNestedStatusElements(in container: AXUIElement, remainingDepth: Int) -> [AXUIElement] {
        guard remainingDepth > 0 else { return [] }
        var found: [AXUIElement] = []
        for child in copyChildren(container) {
            let role = copyStringAttribute(child, attribute: kAXRoleAttribute)
            if role == "AXMenuBarItem" || role == "AXButton" || role == "AXPopUpButton" {
                found.append(child)
            } else {
                found.append(contentsOf: findNestedStatusElements(in: child, remainingDepth: remainingDepth - 1))
            }
        }
        return found
    }

    private func copyChildren(_ element: AXUIElement) -> [AXUIElement] {
        for attr in [kAXChildrenAttribute, kAXVisibleChildrenAttribute] {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
            if err == .success, let array = value as? [AXUIElement], !array.isEmpty {
                return array
            }
        }
        return []
    }

    private func copyElementAttribute(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let raw = value, CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(raw as AnyObject, to: AXUIElement.self)
    }

    private func copyStringAttribute(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private func copyFrame(_ element: AXUIElement) -> CGRect {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        let posErr = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef)
        let sizeErr = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)

        var point = CGPoint.zero
        var size = CGSize.zero

        if posErr == .success, let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() {
            AXValueGetValue(posRef as! AXValue, .cgPoint, &point)
        }
        if sizeErr == .success, let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() {
            AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        }
        return CGRect(origin: point, size: size)
    }

    private func isDuplicateFrame(_ frame: CGRect, in existing: [CGRect]) -> Bool {
        guard frame.width > 0 && frame.height > 0 else { return false }
        return existing.contains { other in
            abs(other.minX - frame.minX) < 2
                && abs(other.minY - frame.minY) < 2
                && abs(other.width - frame.width) < 2
        }
    }

    private func makeUniqueID(_ candidate: String, usedIDs: inout Set<String>) -> String {
        if usedIDs.insert(candidate).inserted {
            return candidate
        }
        var suffix = 2
        while !usedIDs.insert("\(candidate)#\(suffix)").inserted {
            suffix += 1
        }
        return "\(candidate)#\(suffix)"
    }

    private static func groupPlistKeysByBundle(_ positions: [String: Double]) -> [String: [String]] {
        var grouped: [String: [String]] = [:]
        for key in positions.keys.sorted() {
            if let parsed = MenuBarPlistBridge.parseKey(key) {
                grouped[parsed.bundleIdentifier, default: []].append(key)
            }
        }
        return grouped
    }
}
