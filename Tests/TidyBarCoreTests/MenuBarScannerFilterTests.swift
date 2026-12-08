import CoreGraphics
import Testing
@testable import TidyBarCore

@Suite("多语言菜单栏扫描分类器测试")
struct MenuBarScannerFilterTests {
    @Test("中文系统下通过 AXExtrasMenuBar 识别微信等第三方应用，不依赖英文 status menu")
    func acceptsChineseAppViaExtrasMenuBar() {
        let candidate = AXCandidateDescriptor(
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

        #expect(MenuBarItemClassifier.isStatusMenuItem(candidate))
    }

    @Test("中文/日文后台常驻应用（Accessory）即使 AXRoleDescription 非英文也能被识别")
    func acceptsLocalizedAccessoryApps() {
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

        let japaneseApp = AXCandidateDescriptor(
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

        #expect(MenuBarItemClassifier.isStatusMenuItem(feishu))
        #expect(MenuBarItemClassifier.isStatusMenuItem(japaneseApp))
    }

    @Test("排除常规应用左侧“文件/编辑”主菜单项")
    func rejectsLeftSideApplicationMenus() {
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

        #expect(!MenuBarItemClassifier.isStatusMenuItem(fileMenu))
    }

    @Test("排除 macOS 27 原生溢出指示器及整条菜单栏超大容器")
    func rejectsOverflowIndicatorAndFullWidthBar() {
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

        #expect(!MenuBarItemClassifier.isStatusMenuItem(overflow))
        #expect(!MenuBarItemClassifier.isStatusMenuItem(fullBar))
    }

    @Test("解析 com.apple.MenuBar.plist 键名与稳定 ID")
    func parsesPlistKeysAndStableIDs() {
        let statusParsed = MenuBarPlistBridge.parseKey("status:com.tencent.xinWeChat::Item-0")
        #expect(statusParsed?.bundleIdentifier == "com.tencent.xinWeChat")
        #expect(statusParsed?.itemName == "Item-0")
        #expect(statusParsed?.isSystemModule == false)

        let moduleParsed = MenuBarPlistBridge.parseKey("module:WiFi")
        #expect(moduleParsed?.bundleIdentifier == "com.apple.controlcenter")
        #expect(moduleParsed?.isSystemModule == true)

        let id1 = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.tencent.xinWeChat",
            axIdentifier: nil,
            plistKey: nil,
            itemIndex: 0
        )
        #expect(id1 == "app:com.tencent.xinWeChat")

        // 瞬态 UUID 不应作为稳定 ID
        let idWithUUID = MenuBarItemClassifier.stableID(
            bundleIdentifier: "com.example.app",
            axIdentifier: "550E8400-E29B-41D4-A716-446655440000",
            plistKey: nil,
            itemIndex: 1
        )
        #expect(idWithUUID == "app:com.example.app::1")
    }

    @Test("默认快捷键格式化符合预期")
    func formatsDefaultHotkeys() {
        #expect(GlobalHotkeyManager.format(.defaultToggleBar) == "⌃⌥⌘B")
        #expect(GlobalHotkeyManager.format(.defaultQuickSearch) == "⌃⌥⌘K")
        #expect(GlobalHotkeyManager.format(.defaultShowAll) == "未启用")
    }
}
