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
/// 核心原则：
/// 1. 绝不硬编码英文 `AXRoleDescription == "status menu"`（彻底兼容中文/日文等任意语言 macOS）；
/// 2. 要求真实的菜单栏可视矩形几何（排除所有后台进程 `0×0` 隐藏应用主菜单）；
/// 3. 统一 AX 与 `com.apple.MenuBar.plist` 的规范 ID，杜绝同一应用或系统模块重复出现。
public enum MenuBarItemClassifier {
    public static let systemMenuBarHosts: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.TextInputMenuAgent",
        "com.apple.campo",
        "com.apple.Spotlight",
        "com.apple.Siri"
    ]

    /// macOS 27 系统锁定核心项（时钟、控制中心、聚焦搜索、Siri、音视频隐私指示），
    /// 第三方工具无法隐藏它们，因此无论是否开启“包含可选系统模块”都永久排除。
    public static let lockedSystemModuleKeys: Set<String> = [
        "module:Clock",
        "module:BentoBox-0",
        "module:Spotlight",
        "module:Siri",
        "module:AudioVideoModule"
    ]

    public static func isLockedSystemItem(
        bundleIdentifier: String,
        axIdentifier: String?,
        plistKey: String?,
        axTitle: String? = nil,
        axDescription: String? = nil
    ) -> Bool {
        if bundleIdentifier == "com.apple.campo"
            || bundleIdentifier == "com.apple.Spotlight"
            || bundleIdentifier == "com.apple.Siri" {
            return true
        }
        if let moduleKey = canonicalSystemModuleKey(
            bundleIdentifier: bundleIdentifier,
            axIdentifier: axIdentifier,
            plistKey: plistKey,
            axTitle: axTitle,
            axDescription: axDescription
        ) {
            return lockedSystemModuleKeys.contains(moduleKey)
        }
        return false
    }

    private static let ignoredAXIdentifiers: Set<String> = [
        "menu-bar-overflow-indicator",
        "menu-bar-overflow-indicator-expanded"
    ]

    /// 左侧应用主菜单常见标题（中/英/日），用于对非 AXExtrasMenuBar 回退路径做兜底拦截。
    private static let standardAppMenuTitles: Set<String> = [
        "apple", "file", "edit", "view", "window", "help", "format", "history", "bookmarks",
        "文件", "编辑", "显示", "查看", "窗口", "帮助", "格式", "前往", "书签", "历史记录",
        "ファイル", "編集", "表示", "ウインドウ", "ヘルプ"
    ]

    /// 兼容多显示器的状态栏判定（支持传入所有显示器的 Quartz 坐标系 frame）。
    public static func isStatusMenuItem(
        _ candidate: AXCandidateDescriptor,
        displayQuartzFrames: [CGRect] = []
    ) -> Bool {
        if let axID = candidate.axIdentifier, ignoredAXIdentifiers.contains(axID) {
            return false
        }

        // 严格要求有效的菜单栏可视尺寸：排除后台守护进程隐藏的 (0, 0, 0, 0) 应用主菜单
        guard candidate.frame.width >= 4,
              candidate.frame.height >= 4,
              candidate.frame.width <= 420,
              candidate.frame.height <= 80
        else {
            return false
        }

        // 多屏菜单栏垂直带检查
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

        // 1. 来自标准 `AXExtrasMenuBar`：100% 语言无关且专用于右侧状态菜单栏
        if candidate.comesFromExtrasMenuBar {
            return true
        }

        // 2. 带有标准 `AXMenuExtra` 子角色
        if candidate.axSubrole == "AXMenuExtra" {
            return true
        }

        // 非 AXExtrasMenuBar 路径下，显式拦截标准左侧应用菜单标题（防止异常进程把主菜单暴露为普通栏）
        if let title = candidate.axTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           standardAppMenuTitles.contains(title) {
            return false
        }

        // 3. 系统菜单栏宿主（macOS 27 MenuBarAgent / ControlCenter / SystemUIServer 等）
        if systemMenuBarHosts.contains(candidate.bundleIdentifier) {
            if candidate.axRole == "AXMenuBar" || candidate.axRole == "AXApplication" {
                return false
            }
            return true
        }

        // 4. 拥有多条 AXMenuBar 的常规应用：index >= 1 为状态栏扩展条（主应用菜单栏已在扫描层通过 CFEqual 排除）
        if candidate.totalMenuBars > 1 && candidate.menuBarIndex >= 1 {
            return isElementRoleEligible(candidate)
        }

        // 5. Accessory/UIElement 应用（其主应用菜单栏 kAXMenuBarAttribute 已在扫描层排除）
        if candidate.isAccessoryOrBackgroundApp {
            return isElementRoleEligible(candidate)
        }

        return false
    }

    /// 将系统模块的 AX 标识与 plist 键统一为规范模块键（例如 `module:WiFi`），避免同一系统图标出现两次。
    public static func canonicalSystemModuleKey(
        bundleIdentifier: String,
        axIdentifier: String?,
        plistKey: String?,
        axTitle: String? = nil,
        axDescription: String? = nil
    ) -> String? {
        if let plistKey, plistKey.hasPrefix("module:") {
            return normalizeSystemModuleName(String(plistKey.dropFirst("module:".count)))
        }
        guard systemMenuBarHosts.contains(bundleIdentifier) else { return nil }
        let combined = "\(axIdentifier ?? "") \(axTitle ?? "") \(axDescription ?? "")".lowercased()
        if combined.contains("wifi") || combined.contains("wi-fi") { return "module:WiFi" }
        if combined.contains("battery") || combined.contains("电池") { return "module:Battery" }
        if combined.contains("clock") || combined.contains("时钟") { return "module:Clock" }
        if combined.contains("bentobox") || combined.contains("controlcenter") || combined.contains("control center") || combined.contains("控制中心") {
            return "module:BentoBox-0"
        }
        if combined.contains("bluetooth") || combined.contains("蓝牙") { return "module:Bluetooth" }
        if combined.contains("sound") || combined.contains("volume") || combined.contains("声音") { return "module:Sound" }
        if combined.contains("focus") || combined.contains("专注") { return "module:FocusModes" }
        if combined.contains("timemachine") || combined.contains("时间机器") { return "module:TimeMachine" }
        if combined.contains("audiovideo") { return "module:AudioVideoModule" }
        if combined.contains("spotlight") || combined.contains("聚焦") { return "module:Spotlight" }
        if combined.contains("siri") { return "module:Siri" }
        if bundleIdentifier == "com.apple.TextInputMenuAgent" { return "module:TextInput" }
        return nil
    }

    /// 生成跨重启、跨语言、跨授权状态（有无 plist 权限一致）的稳定唯一标识。
    public static func stableID(
        bundleIdentifier: String,
        axIdentifier: String?,
        plistKey: String?,
        itemIndex: Int,
        axTitle: String? = nil,
        axDescription: String? = nil
    ) -> String {
        if let moduleKey = canonicalSystemModuleKey(
            bundleIdentifier: bundleIdentifier,
            axIdentifier: axIdentifier,
            plistKey: plistKey,
            axTitle: axTitle,
            axDescription: axDescription
        ) {
            return moduleKey
        }

        // 第三方应用统一使用 bundleID 为主键，确保授予/撤销 plist 权限时 ID 恒定不变，不产生重复项
        if !systemMenuBarHosts.contains(bundleIdentifier) {
            return itemIndex == 0 ? "app:\(bundleIdentifier)" : "app:\(bundleIdentifier)::\(itemIndex)"
        }

        if let axIdentifier, !axIdentifier.isEmpty, !looksTransientIdentifier(axIdentifier) {
            return "ax:\(bundleIdentifier)::\(axIdentifier)"
        }
        if let plistKey, !plistKey.isEmpty {
            return "plist:\(plistKey)"
        }
        return itemIndex == 0 ? "app:\(bundleIdentifier)" : "app:\(bundleIdentifier)::\(itemIndex)"
    }

    /// 解析清晰简洁的显示名称（避免给普通单图标应用拼上冗长括号后缀）。
    public static func resolveDisplayName(
        appName: String,
        bundleIdentifier: String,
        axTitle: String?,
        axDescription: String?,
        axIdentifier: String?,
        totalItemsInApp: Int = 1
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
            // 仅当同一应用确实有多个菜单栏图标且子标题简短有区分度时才追加括号说明
            if totalItemsInApp > 1,
               !trimmedTitle.isEmpty,
               trimmedTitle != appName,
               trimmedTitle.count <= 14,
               !standardAppMenuTitles.contains(trimmedTitle.lowercased()) {
                return "\(appName) · \(trimmedTitle)"
            }
            return appName
        }

        if !trimmedDesc.isEmpty { return trimmedDesc }
        if !trimmedTitle.isEmpty { return trimmedTitle }
        return bundleIdentifier
    }

    public static func looksTransientIdentifier(_ value: String) -> Bool {
        if UUID(uuidString: value) != nil {
            return true
        }
        // AppKit/IB 自动生成的 nib 内部标识符（如 `_NS:135`）跨版本不稳定
        if value.hasPrefix("_NS:") {
            return true
        }
        return false
    }

    private static func isElementRoleEligible(_ candidate: AXCandidateDescriptor) -> Bool {
        guard let role = candidate.axRole else { return true }
        return role == "AXMenuBarItem" || role == "AXButton" || role == "AXGroup" || role == "AXPopUpButton"
    }

    private static func normalizeSystemModuleName(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("wifi") { return "module:WiFi" }
        if lower.contains("battery") { return "module:Battery" }
        if lower.contains("clock") { return "module:Clock" }
        if lower.contains("bentobox") || lower.contains("controlcenter") { return "module:BentoBox-0" }
        if lower.contains("bluetooth") { return "module:Bluetooth" }
        if lower.contains("sound") { return "module:Sound" }
        if lower.contains("focus") { return "module:FocusModes" }
        if lower.contains("audiovideo") { return "module:AudioVideoModule" }
        return "module:\(raw)"
    }

    private static func friendlySystemName(identifier: String?, title: String, desc: String) -> String? {
        let combined = "\(identifier ?? "") \(title) \(desc)".lowercased()
        if combined.contains("wifi") || combined.contains("wi-fi") { return "Wi-Fi" }
        if combined.contains("battery") || combined.contains("电池") { return "电池" }
        if combined.contains("clock") || combined.contains("时钟") { return "时钟" }
        if combined.contains("bentobox") || combined.contains("controlcenter") || combined.contains("control center") || combined.contains("控制中心") {
            return "控制中心"
        }
        if combined.contains("bluetooth") || combined.contains("蓝牙") { return "蓝牙" }
        if combined.contains("sound") || combined.contains("volume") || combined.contains("声音") { return "声音" }
        if combined.contains("focus") || combined.contains("专注") { return "专注模式" }
        if combined.contains("timemachine") || combined.contains("时间机器") { return "时间机器" }
        if combined.contains("audiovideo") { return "音视频控制" }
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
    /// 不可能拥有真实菜单栏图标的纯后台/渲染器辅助进程，跳过可加速扫描并避免噪声。
    private static let ignoredBundlePrefixes: [String] = [
        "com.apple.WebKit.",
        "com.apple.Safari.WebContent",
        "com.apple.quicklook.",
        "com.apple.appkit.xpc.",
        "com.apple.MTLCompilerService",
        "com.apple.accessibility.",
        "com.apple.Accessibility",
        "com.apple.WorkflowKit.",
        "com.apple.CoreLocationAgent",
        "com.apple.AppSSOAgent",
        "com.apple.storeuid",
        "com.apple.SoftwareUpdateNotificationManager",
        "com.apple.UserNotificationCenter",
        "com.apple.notificationcenterui",
        "com.apple.coreservices.uiagent"
    ]

    private static let ignoredBundleSuffixes: [String] = [
        ".helper.renderer",
        ".Helper.Renderer",
        ".WebContent",
        ".GPU",
        ".Networking"
    ]

    private let selfBundleID: String
    private let axTimeout: Float = 0.2
    private let workerQueue = DispatchQueue(label: "dev.tidybar.ax-scanner", qos: .userInitiated)

    public init(selfBundleID: String = Bundle.main.bundleIdentifier ?? "dev.tidybar.app") {
        self.selfBundleID = selfBundleID
    }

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
        var axDiscoveredBundles = Set<String>()

        let plistKeysByBundle = Self.groupPlistKeysByBundle(plistPositions)

        for app in runningApps {
            let bundleID = app.bundleIdentifier
            if bundleID == selfBundleID { continue }
            if Self.ignoredBundlePrefixes.contains(where: { bundleID.hasPrefix($0) }) { continue }
            if Self.ignoredBundleSuffixes.contains(where: { bundleID.hasSuffix($0) }) { continue }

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
                axDiscoveredBundles.insert(bundleID)

                for (rawItem, element) in scanned {
                    if MenuBarItemClassifier.isLockedSystemItem(
                        bundleIdentifier: rawItem.bundleIdentifier,
                        axIdentifier: rawItem.axIdentifier,
                        plistKey: rawItem.menuBarPlistKey,
                        axTitle: rawItem.axTitle,
                        axDescription: rawItem.axDescription
                    ) {
                        continue
                    }
                    // 同一规范 ID（如两个宿主都暴露了同一个系统模块）直接去重，不生成 #2
                    guard usedIDs.insert(rawItem.id).inserted else { continue }
                    if let key = rawItem.menuBarPlistKey {
                        matchedPlistKeys.insert(key)
                    }
                    discoveredItems.append(rawItem)
                    liveElements[rawItem.id] = element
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

        // 若用户授权了 com.apple.MenuBar.plist，仅补充尚未通过 AX 发现的运行中溢出项
        if !plistPositions.isEmpty {
            let runningByBundle = Dictionary(
                runningApps.map { ($0.bundleIdentifier, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for (plistKey, positionOffset) in plistPositions.sorted(by: { $0.value > $1.value }) {
                guard !matchedPlistKeys.contains(plistKey) else { continue }
                guard let parsed = MenuBarPlistBridge.parseKey(plistKey) else { continue }
                guard parsed.bundleIdentifier != selfBundleID else { continue }
                if MenuBarItemClassifier.isLockedSystemItem(
                    bundleIdentifier: parsed.bundleIdentifier,
                    axIdentifier: parsed.itemName,
                    plistKey: plistKey
                ) {
                    continue
                }
                if parsed.isSystemModule && !includeSystemItems { continue }
                if !parsed.isSystemModule && axDiscoveredBundles.contains(parsed.bundleIdentifier) { continue }
                if !parsed.isSystemModule && runningByBundle[parsed.bundleIdentifier] == nil { continue }

                let runningApp = runningByBundle[parsed.bundleIdentifier]
                let appName = runningApp?.appName ?? parsed.fallbackName
                let canonicalID = MenuBarItemClassifier.stableID(
                    bundleIdentifier: parsed.bundleIdentifier,
                    axIdentifier: parsed.itemName,
                    plistKey: plistKey,
                    itemIndex: 0
                )

                // 如果 AX 已经以相同规范 ID 扫到该系统模块或应用，不重复添加
                guard usedIDs.insert(canonicalID).inserted else { continue }

                let estimatedX = max(0, primaryWidth - CGFloat(positionOffset))
                let item = MenuBarItem(
                    id: canonicalID,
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

        var rawCandidates: [(AXUIElement, Bool, Int, Int)] = []

        // 路径 1（首选，完全语言无关）：直接读取标准 kAXExtrasMenuBarAttribute
        if let extrasBar = copyElementAttribute(appElement, attribute: kAXExtrasMenuBarAttribute) {
            let elements = collectTopLevelStatusElements(from: extrasBar, isSystemHost: isSystemHost)
            for elem in elements {
                rawCandidates.append((elem, true, 0, 1))
            }
        }

        // 路径 2：回退扫描 AXMenuBar 子树，但对【所有】进程显式排除主应用菜单栏 kAXMenuBarAttribute！
        if rawCandidates.isEmpty {
            let mainAppMenuBar = copyElementAttribute(appElement, attribute: kAXMenuBarAttribute)
            let allMenuBars = copyChildren(appElement).filter {
                copyStringAttribute($0, attribute: kAXRoleAttribute) == "AXMenuBar"
            }
            guard !allMenuBars.isEmpty else { return [] }

            let targetBars = allMenuBars.enumerated().filter { _, bar in
                if let mainAppMenuBar, CFEqual(bar, mainAppMenuBar) {
                    return false
                }
                return true
            }

            for (barIdx, barElement) in targetBars {
                let elements = collectTopLevelStatusElements(from: barElement, isSystemHost: isSystemHost)
                for elem in elements {
                    rawCandidates.append((elem, false, barIdx, allMenuBars.count))
                }
            }
        }

        // 先按可视矩形去重并过滤合法状态栏项，再统计该 App 真实图标总数以决定简洁显示名
        var accepted: [(AXUIElement, AXCandidateDescriptor, MenuBarItem.DiscoverySource)] = []
        var visitedFrames: [CGRect] = []

        for (element, comesFromExtras, barIdx, totalBars) in rawCandidates {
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
                comesFromExtrasMenuBar: comesFromExtras,
                menuBarIndex: barIdx,
                totalMenuBars: totalBars,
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
                continue
            }
            guard !isOverlappingExistingFrame(frame, in: visitedFrames) else {
                continue
            }
            visitedFrames.append(frame)

            let source: MenuBarItem.DiscoverySource = isSystemHost
                ? .axSystemContainer
                : (comesFromExtras ? .axExtrasMenuBar : .axSecondaryMenuBar)
            accepted.append((element, descriptor, source))
        }

        let singleSafePlistKey = plistKeys.count == 1 ? plistKeys.first : nil
        let totalInApp = accepted.count

        return accepted.enumerated().map { slotIdx, tuple in
            let (element, d, source) = tuple
            let plistKey = slotIdx == 0 ? singleSafePlistKey : nil
            let itemID = MenuBarItemClassifier.stableID(
                bundleIdentifier: app.bundleIdentifier,
                axIdentifier: d.axIdentifier,
                plistKey: plistKey,
                itemIndex: slotIdx,
                axTitle: d.axTitle,
                axDescription: d.axDescription
            )
            let displayName = MenuBarItemClassifier.resolveDisplayName(
                appName: app.appName,
                bundleIdentifier: app.bundleIdentifier,
                axTitle: d.axTitle,
                axDescription: d.axDescription,
                axIdentifier: d.axIdentifier,
                totalItemsInApp: totalInApp
            )
            let item = MenuBarItem(
                id: itemID,
                bundleIdentifier: app.bundleIdentifier,
                appName: app.appName,
                displayName: displayName,
                pid: app.pid,
                itemIndex: slotIdx,
                frame: d.frame,
                discoverySource: source,
                axRole: d.axRole,
                axSubrole: d.axSubrole,
                axRoleDescription: d.axRoleDescription,
                axIdentifier: d.axIdentifier,
                axTitle: d.axTitle,
                axDescription: d.axDescription,
                menuBarPlistKey: plistKey,
                isSystemItem: isSystemHost
            )
            return (item, element)
        }
    }

    /// 采集状态栏顶层图标项：每个顶层子节点至多产出 1 个状态栏项（不把自定义视图内部的多个 AXButton 拆散成多个图标）。
    private func collectTopLevelStatusElements(from bar: AXUIElement, isSystemHost: Bool) -> [AXUIElement] {
        var collected: [AXUIElement] = []
        let directChildren = copyChildren(bar)

        for child in directChildren {
            let role = copyStringAttribute(child, attribute: kAXRoleAttribute)
            if role == "AXMenuBarItem" {
                collected.append(child)
            } else if isSystemHost {
                // MenuBarAgent 等系统宿主可能将多个系统模块包在一层 AXGroup 中，最多向下找 AXMenuBarItem / AXButton
                let nested = findNestedStatusItems(in: child, remainingDepth: 3)
                if nested.isEmpty {
                    collected.append(child)
                } else {
                    collected.append(contentsOf: nested)
                }
            } else {
                // 第三方应用的顶层槽位：若是包装组，仅取其本身（或内部首个 AXMenuBarItem），绝不把内部多个子按钮炸成多个条目
                if let singleMenuItem = findFirstMenuBarItem(in: child, remainingDepth: 2) {
                    collected.append(singleMenuItem)
                } else {
                    collected.append(child)
                }
            }
        }
        return collected
    }

    private func findFirstMenuBarItem(in container: AXUIElement, remainingDepth: Int) -> AXUIElement? {
        guard remainingDepth > 0 else { return nil }
        for child in copyChildren(container) {
            if copyStringAttribute(child, attribute: kAXRoleAttribute) == "AXMenuBarItem" {
                return child
            }
            if let nested = findFirstMenuBarItem(in: child, remainingDepth: remainingDepth - 1) {
                return nested
            }
        }
        return nil
    }

    private func findNestedStatusItems(in container: AXUIElement, remainingDepth: Int) -> [AXUIElement] {
        guard remainingDepth > 0 else { return [] }
        var found: [AXUIElement] = []
        for child in copyChildren(container) {
            let role = copyStringAttribute(child, attribute: kAXRoleAttribute)
            if role == "AXMenuBarItem" || role == "AXButton" || role == "AXPopUpButton" {
                found.append(child)
            } else {
                found.append(contentsOf: findNestedStatusItems(in: child, remainingDepth: remainingDepth - 1))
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

    /// 若同一应用的两个候选框面积高度重叠（>50%），判定为同一图标的内部子视图并去重。
    private func isOverlappingExistingFrame(_ frame: CGRect, in existing: [CGRect]) -> Bool {
        guard frame.width > 0 && frame.height > 0 else { return false }
        let area = frame.width * frame.height
        return existing.contains { other in
            let inter = other.intersection(frame)
            guard !inter.isNull, !inter.isEmpty else { return false }
            let interArea = inter.width * inter.height
            let minArea = min(area, other.width * other.height)
            return minArea > 0 && (interArea / minArea) > 0.5
        }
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
