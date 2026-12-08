import CoreGraphics
import Foundation
import TidyBarCore

/// 零外部依赖的测试运行器，在未安装完整 Xcode（仅有 Command Line Tools）的 macOS 上
/// 同样可以通过 `swift run TidyBarTestRunner` 执行完整核心单元测试。
@main
@MainActor
struct TidyBarTestRunner {
    static var passed = 0
    static var failed = 0

    static func expect(_ condition: Bool, _ message: String, file: String = #fileID, line: Int = #line) {
        if condition {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
        }
    }

    static func main() {
        runScannerClassifierTests()
        runProfileStoreTests()
        runTriggerEvaluationTests()
        runHotkeyFormattingTests()

        print("TidyBarTestRunner: \(passed) assertions passed, \(failed) failed.")
        if failed > 0 {
            exit(1)
        }
    }

    static func runScannerClassifierTests() {
        let wechat = AXCandidateDescriptor(
            bundleIdentifier: "com.tencent.xinWeChat",
            appName: "微信",
            isAccessoryOrBackgroundApp: false,
            comesFromExtrasMenuBar: true,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "状态菜单",
            axIdentifier: nil,
            axTitle: "微信",
            axDescription: "微信",
            frame: CGRect(x: 1120, y: 0, width: 28, height: 24),
            screenWidth: 1512
        )
        expect(MenuBarItemClassifier.isStatusMenuItem(wechat), "中文系统下 AXExtrasMenuBar 微信图标应被识别")

        let feishu = AXCandidateDescriptor(
            bundleIdentifier: "com.bytedance.macos.feishu.helper",
            appName: "飞书",
            isAccessoryOrBackgroundApp: true,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "附加菜单",
            axIdentifier: nil,
            axTitle: nil,
            axDescription: "飞书",
            frame: CGRect(x: 940, y: 0, width: 26, height: 24),
            screenWidth: 1512
        )
        expect(MenuBarItemClassifier.isStatusMenuItem(feishu), "中文后台 Accessory 应用飞书应被识别")

        let japanese = AXCandidateDescriptor(
            bundleIdentifier: "jp.example.tool",
            appName: "ツール",
            isAccessoryOrBackgroundApp: true,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "ステータスメニュー",
            axIdentifier: nil,
            axTitle: nil,
            axDescription: nil,
            frame: CGRect(x: 1020, y: 0, width: 24, height: 24),
            screenWidth: 1512
        )
        expect(MenuBarItemClassifier.isStatusMenuItem(japanese), "日文系统应用应被识别")

        let fileMenu = AXCandidateDescriptor(
            bundleIdentifier: "com.apple.Finder",
            appName: "访达",
            isAccessoryOrBackgroundApp: false,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "菜单栏项目",
            axIdentifier: nil,
            axTitle: "文件",
            axDescription: nil,
            frame: CGRect(x: 92, y: 0, width: 42, height: 24),
            screenWidth: 1512
        )
        expect(!MenuBarItemClassifier.isStatusMenuItem(fileMenu), "左侧“文件”应用主菜单应被排除")

        let rightSideMainMenu = AXCandidateDescriptor(
            bundleIdentifier: "com.apple.dt.Xcode",
            appName: "Xcode",
            isAccessoryOrBackgroundApp: false,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "菜单栏项目",
            axIdentifier: nil,
            axTitle: "帮助",
            axDescription: nil,
            frame: CGRect(x: 640, y: 0, width: 42, height: 24),
            screenWidth: 1512
        )
        expect(!MenuBarItemClassifier.isStatusMenuItem(rightSideMainMenu), "常规应用主菜单栏右半边（如“帮助”）不应误判为状态栏图标")

        let lowerDisplay = [
            CGRect(x: 0, y: 0, width: 1512, height: 982),
            CGRect(x: 0, y: 982, width: 1920, height: 1080)
        ]
        let lowerDisplayItem = AXCandidateDescriptor(
            bundleIdentifier: "com.tencent.xinWeChat",
            appName: "微信",
            isAccessoryOrBackgroundApp: false,
            comesFromExtrasMenuBar: true,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "状态菜单",
            axIdentifier: nil,
            axTitle: "微信",
            axDescription: nil,
            frame: CGRect(x: 1620, y: 982, width: 26, height: 24),
            screenWidth: 1512
        )
        expect(MenuBarItemClassifier.isStatusMenuItem(lowerDisplayItem, displayQuartzFrames: lowerDisplay), "多显示器下方副屏顶部菜单栏图标应被正确识别")

        let home = URL(fileURLWithPath: "/Users/tester")
        let validPlist = URL(fileURLWithPath: "/Users/tester/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")
        let validPrefsDir = URL(fileURLWithPath: "/Users/tester/Library/Group Containers/com.apple.MenuBar/Library/Preferences")
        let validContainerDir = URL(fileURLWithPath: "/Users/tester/Library/Group Containers/com.apple.MenuBar")
        let wrongPlist = URL(fileURLWithPath: "/Users/tester/Library/Preferences/com.apple.finder.plist")
        expect(PermissionManager.isExpectedMenuBarPlistURL(validPlist, homeDirectory: home), "合法 com.apple.MenuBar.plist 路径应通过校验")
        expect(PermissionManager.isExpectedMenuBarAuthorizationURL(validPrefsDir, homeDirectory: home), "合法 Preferences 目录应通过校验")
        expect(PermissionManager.isExpectedMenuBarAuthorizationURL(validContainerDir, homeDirectory: home), "合法 com.apple.MenuBar 容器目录应通过校验")
        expect(!PermissionManager.isExpectedMenuBarPlistURL(wrongPlist, homeDirectory: home), "其他系统 plist 路径必须被拒绝授权")

        let overflow = AXCandidateDescriptor(
            bundleIdentifier: "com.apple.MenuBarAgent",
            appName: "MenuBarAgent",
            isAccessoryOrBackgroundApp: true,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXButton",
            axSubrole: nil,
            axRoleDescription: "按钮",
            axIdentifier: "menu-bar-overflow-indicator",
            axTitle: nil,
            axDescription: "显示隐藏菜单栏项目",
            frame: CGRect(x: 1180, y: 0, width: 24, height: 24),
            screenWidth: 1512
        )
        expect(!MenuBarItemClassifier.isStatusMenuItem(overflow), "macOS 27 原生溢出按钮应被排除")

        let fullBar = AXCandidateDescriptor(
            bundleIdentifier: "com.apple.MenuBarAgent",
            appName: "MenuBarAgent",
            isAccessoryOrBackgroundApp: true,
            comesFromExtrasMenuBar: true,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXGroup",
            axSubrole: nil,
            axRoleDescription: nil,
            axIdentifier: nil,
            axTitle: nil,
            axDescription: nil,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 33),
            screenWidth: 1512
        )
        expect(!MenuBarItemClassifier.isStatusMenuItem(fullBar), "整条菜单栏容器应被排除")

        let statusParsed = MenuBarPlistBridge.parseKey("status:com.tencent.xinWeChat::Item-0")
        expect(statusParsed?.bundleIdentifier == "com.tencent.xinWeChat", "应正确解析 status plist 键")
        expect(statusParsed?.isSystemModule == false, "第三方应用不应标记为系统模块")

        let moduleParsed = MenuBarPlistBridge.parseKey("module:WiFi")
        expect(moduleParsed?.isSystemModule == true, "module 键应标记为系统模块")

        let id1 = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.tencent.xinWeChat",
            axIdentifier: nil,
            plistKey: nil,
            itemIndex: 0
        )
        expect(id1 == "app:com.tencent.xinWeChat", "单图标应用稳定 ID 应简洁稳定")

        let uuidID = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.example.app",
            axIdentifier: "550E8400-E29B-41D4-A716-446655440000",
            plistKey: nil,
            itemIndex: 1
        )
        expect(uuidID == "app:com.example.app::1", "瞬态 UUID 不应作为稳定 ID")

        // 后台进程 0×0 隐藏主菜单项必须被过滤
        let hiddenDaemonMenu = AXCandidateDescriptor(
            bundleIdentifier: "com.apple.notificationcenterui",
            appName: "通知中心",
            isAccessoryOrBackgroundApp: true,
            comesFromExtrasMenuBar: false,
            menuBarIndex: 0,
            totalMenuBars: 1,
            axRole: "AXMenuBarItem",
            axSubrole: nil,
            axRoleDescription: "菜单栏项目",
            axIdentifier: "_NS:435",
            axTitle: "编辑",
            axDescription: nil,
            frame: .zero,
            screenWidth: 1512
        )
        expect(!MenuBarItemClassifier.isStatusMenuItem(hiddenDaemonMenu), "后台进程 0×0 隐藏主菜单项不应被扫描为状态栏图标")

        // AX 与 plist 的系统模块与第三方应用必须产生完全一致的规范 ID，杜绝重复
        let wifiFromAX = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.apple.MenuBarAgent",
            axIdentifier: "com.apple.menuextra.wifi",
            plistKey: nil,
            itemIndex: 0
        )
        let wifiFromPlist = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.apple.controlcenter",
            axIdentifier: "WiFi",
            plistKey: "module:WiFi",
            itemIndex: 0
        )
        expect(wifiFromAX == "module:WiFi" && wifiFromAX == wifiFromPlist, "AX 与 plist 的 Wi-Fi 模块应统一为 module:WiFi")

        let wechatWithoutPlist = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.tencent.xinWeChat",
            axIdentifier: nil,
            plistKey: nil,
            itemIndex: 0
        )
        let wechatWithPlist = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.tencent.xinWeChat",
            axIdentifier: nil,
            plistKey: "status:com.tencent.xinWeChat::Item-0",
            itemIndex: 0
        )
        expect(wechatWithoutPlist == wechatWithPlist && wechatWithPlist == "app:com.tencent.xinWeChat", "同一第三方应用无论有无 plistKey 都应生成相同稳定 ID")
        expect(MenuBarItemClassifier.looksTransientIdentifier("_NS:135"), "_NS: 内部 nib 标识符应被识别为瞬态标识")

        // 系统核心固定项（时钟、控制中心、聚焦搜索、Siri、campo）应永久排除；可选系统模块（Wi-Fi、电池）不被锁死
        expect(MenuBarItemClassifier.isLockedSystemItem(bundleIdentifier: "com.apple.MenuBarAgent", axIdentifier: "com.apple.menuextra.clock", plistKey: "module:Clock"), "时钟应被判定为系统锁定项")
        expect(MenuBarItemClassifier.isLockedSystemItem(bundleIdentifier: "com.apple.controlcenter", axIdentifier: "BentoBox-0", plistKey: "module:BentoBox-0"), "控制中心应被判定为系统锁定项")
        expect(MenuBarItemClassifier.isLockedSystemItem(bundleIdentifier: "com.apple.campo", axIdentifier: nil, plistKey: nil), "campo 应被判定为系统锁定项")
        expect(!MenuBarItemClassifier.isLockedSystemItem(bundleIdentifier: "com.apple.MenuBarAgent", axIdentifier: "com.apple.menuextra.wifi", plistKey: "module:WiFi"), "Wi-Fi 属于可选系统模块，不应视为锁定项")

        // TidyBar 主图标自动置右偏移量应紧贴核心系统区左侧
        let samplePositions: [String: Double] = [
            "module:Clock": 0,
            "module:BentoBox-0": 125,
            "status:com.apple.campo::Item-0": 151,
            "module:Battery": 183,
            "module:WiFi": 209,
            "status:com.tencent.xinWeChat::Item-0": 418
        ]
        expect(VisibilityEngine.computeRightPinnedControlOffset(from: samplePositions) == 221.0, "主图标应排在 Wi-Fi(209) 紧邻左侧(221)")
        expect(VisibilityEngine.computeRightPinnedControlOffset(from: [:]) == 222.0, "空表时主图标默认置右偏移应为 222")
    }

    static func runProfileStoreTests() {
        var profile = LayoutProfile(name: "测试预设", newItemDefaultSection: .hidden)
        profile.registerDiscoveredItems(["app:a", "app:b"])
        expect(profile.section(for: "app:a") == .hidden, "新项目应按默认分区归类")

        profile.assign(itemID: "app:a", to: .shown)
        expect(profile.section(for: "app:a") == .shown, "移动后应更新为显示分区")
        expect(!profile.hiddenOrder.contains("app:a"), "移动后原分区不应残留重复项")

        profile.assign(itemID: "app:b", to: .alwaysHidden)
        profile.registerDiscoveredItems(["app:a", "app:b", "app:c"])
        expect(profile.section(for: "app:a") == .shown, "重新发现不应覆盖已有显示分区")
        expect(profile.section(for: "app:b") == .alwaysHidden, "重新发现不应覆盖已有始终隐藏分区")
        expect(profile.section(for: "app:c") == .hidden, "全新项目应落入默认隐藏分区")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tidybar-runner-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ProfileStore(fileURL: tempDir.appendingPathComponent("workspace.json"))
        var workspace = TidyBarWorkspaceData.makeInitial()
        workspace.profiles[0].assign(itemID: "app:com.tencent.xinWeChat", to: .hidden)
        workspace.settings.autoHideDelay = 9.0

        do {
            try store.save(workspace)
            let loaded = store.load()
            expect(loaded.settings.autoHideDelay == 9.0, "工作区 JSON 应持久化 autoHideDelay")
            expect(loaded.profiles[0].section(for: "app:com.tencent.xinWeChat") == .hidden, "工作区 JSON 应持久化隐藏项")

            let exported = try store.exportProfile(loaded.profiles[0])
            let imported = try store.importProfile(from: exported)
            expect(imported.id != loaded.profiles[0].id, "导入预设应分配新 UUID")
            expect(imported.hiddenOrder == loaded.profiles[0].hiddenOrder, "导入导出应保留分区顺序")

            // 含重复项与跨分区重复项的导入 JSON 应被自动归一化去重，绝不触发崩溃
            let dupProfile = LayoutProfile(
                name: "重复项测试",
                shownOrder: ["app:x", "app:x", "app:y"],
                hiddenOrder: ["app:y", "app:z", "app:z"],
                alwaysHiddenOrder: ["app:x"]
            )
            let isoEncoder = JSONEncoder()
            isoEncoder.dateEncodingStrategy = .iso8601
            let dupData = try isoEncoder.encode(dupProfile)
            let cleanImported = try store.importProfile(from: dupData)
            expect(cleanImported.alwaysHiddenOrder == ["app:x"], "alwaysHidden 应保留唯一 app:x")
            expect(cleanImported.hiddenOrder == ["app:y", "app:z"], "hidden 应去重 app:z")
            expect(cleanImported.shownOrder.isEmpty, "跨分区重复项不应残留在 shownOrder")

            // 损坏的 workspace.json 应保留现场备份而不是直接抹除
            let corruptDir = tempDir.appendingPathComponent("corrupt-case", isDirectory: true)
            try FileManager.default.createDirectory(at: corruptDir, withIntermediateDirectories: true)
            let corruptFile = corruptDir.appendingPathComponent("workspace.json")
            try Data("not-valid-json".utf8).write(to: corruptFile)
            let corruptStore = ProfileStore(fileURL: corruptFile)
            let loadRes = corruptStore.loadWithStatus()
            expect(loadRes.recoveredFromCorruption, "损坏文件应上报 recoveredFromCorruption")
            expect(loadRes.backupPath.map { FileManager.default.fileExists(atPath: $0) } == true, "损坏文件应被自动备份留存")

            // 旧版 AppearanceSettings JSON（缺少 Liquid Glass 新字段）应向下兼容默认启用跟随系统液态玻璃
            let legacyAppearanceJSON = """
            {"floatingBarEnabled":true,"anchor":"belowStatusItem","iconDisplayStyle":"automatic","controlIconStyle":"ellipsis","iconSize":24,"itemSpacing":8,"cornerRadius":14,"showItemLabels":false,"showShadow":true}
            """
            let decodedAppearance = try JSONDecoder().decode(AppearanceSettings.self, from: Data(legacyAppearanceJSON.utf8))
            expect(decodedAppearance.materialStyle == .systemLiquidGlass, "旧配置升级后应默认启用跟随系统液态玻璃")
            expect(decodedAppearance.themeMode == .system, "旧配置升级后应默认跟随系统明暗主题")
            expect(decodedAppearance.useCapsuleShape == true, "旧配置升级后应默认开启系统胶囊圆角")
            expect(decodedAppearance.iconSize == 24, "旧配置已有字段应原样保留")
        } catch {
            expect(false, "持久化读写异常：\(error)")
        }
    }

    static func runTriggerEvaluationTests() {
        let rules: [TriggerRule] = [
            TriggerRule(name: "低电量", isEnabled: true, condition: .batteryBelow(percent: 25), targetItemIDs: ["module:Battery"]),
            TriggerRule(name: "断网", isEnabled: true, condition: .networkDisconnected, targetItemIDs: ["module:WiFi"]),
            TriggerRule(name: "禁用", isEnabled: false, condition: .activeAppBundleID("com.apple.Safari"), targetItemIDs: ["app:disabled"]),
            TriggerRule(name: "编辑器", isEnabled: true, condition: .activeAppBundleID("dev.zed.Zed"), targetItemIDs: ["app:dev.tool"])
        ]

        let env = SystemEnvironmentSnapshot(batteryPercent: 18, isNetworkConnected: false, frontmostBundleIdentifier: "dev.zed.Zed")
        let triggered = TriggerEvaluator.triggeredItemIDs(rules: rules, environment: env)
        expect(triggered == ["module:Battery", "module:WiFi", "app:dev.tool"], "触发器应命中低电量、断网与前台应用规则")

        let normalEnv = SystemEnvironmentSnapshot(batteryPercent: 85, isNetworkConnected: true, frontmostBundleIdentifier: "com.apple.Safari")
        expect(TriggerEvaluator.triggeredItemIDs(rules: rules, environment: normalEnv).isEmpty, "常规环境下不应误触发规则")
    }

    static func runHotkeyFormattingTests() {
        expect(GlobalHotkeyManager.format(.defaultToggleBar) == "⌃⌥⌘B", "默认悬浮栏快捷键应为 ⌃⌥⌘B")
        expect(GlobalHotkeyManager.format(.defaultQuickSearch) == "⌃⌥⌘K", "默认搜索快捷键应为 ⌃⌥⌘K")
        expect(GlobalHotkeyManager.format(.defaultShowAll) == "未启用", "默认全部显示快捷键应为未启用")
    }
}
