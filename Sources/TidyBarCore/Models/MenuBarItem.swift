import CoreGraphics
import Foundation

/// 扫描得到的单个菜单栏项目模型（跨语言稳定标识，不依赖英文 AXRoleDescription）。
public struct MenuBarItem: Identifiable, Hashable, Sendable {
    /// 跨重启稳定标识：优先使用 `bundleID::axIdentifier` 或 `bundleID::slotIndex`。
    public let id: String
    public let bundleIdentifier: String
    public let appName: String
    /// 菜单栏项可读名称（结合本地化 App 名称与 AX 标题/描述解析）。
    public let displayName: String
    public let pid: pid_t
    public let itemIndex: Int
    /// 屏幕全局坐标系下的矩形位置（原点左上角，供精确点击与排序使用）。
    public let frame: CGRect
    /// 来源标记，用于诊断面板排查语言与系统差异。
    public let discoverySource: DiscoverySource
    public let axRole: String?
    public let axSubrole: String?
    public let axRoleDescription: String?
    public let axIdentifier: String?
    public let axTitle: String?
    public let axDescription: String?
    /// 若来自 macOS 27 `com.apple.MenuBar.plist`，记录对应的键名（如 `status:bundle::Item-0`）。
    public let menuBarPlistKey: String?
    public let isSystemItem: Bool

    public init(
        id: String,
        bundleIdentifier: String,
        appName: String,
        displayName: String,
        pid: pid_t,
        itemIndex: Int,
        frame: CGRect,
        discoverySource: DiscoverySource,
        axRole: String? = nil,
        axSubrole: String? = nil,
        axRoleDescription: String? = nil,
        axIdentifier: String? = nil,
        axTitle: String? = nil,
        axDescription: String? = nil,
        menuBarPlistKey: String? = nil,
        isSystemItem: Bool = false
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.displayName = displayName
        self.pid = pid
        self.itemIndex = itemIndex
        self.frame = frame
        self.discoverySource = discoverySource
        self.axRole = axRole
        self.axSubrole = axSubrole
        self.axRoleDescription = axRoleDescription
        self.axIdentifier = axIdentifier
        self.axTitle = axTitle
        self.axDescription = axDescription
        self.menuBarPlistKey = menuBarPlistKey
        self.isSystemItem = isSystemItem
    }

    public enum DiscoverySource: String, Codable, Sendable {
        /// 通过 `AXExtrasMenuBar` 直接发现（最可靠，完全语言无关）。
        case axExtrasMenuBar
        /// 通过非主菜单栏（次级 `AXMenuBar` 或 Accessory 应用菜单栏）发现。
        case axSecondaryMenuBar
        /// 通过系统进程（如 MenuBarAgent / ControlCenter / SystemUIServer）子元素发现。
        case axSystemContainer
        /// 通过用户授权的 `com.apple.MenuBar.plist` 位置表补充发现（如已折叠进系统溢出区的项目）。
        case menuBarPlist
    }
}

/// 扫描器判定单个候选 AX 元素前提取的纯数据快照（便于离线单元测试中/英/日文场景）。
public struct AXCandidateDescriptor: Sendable, Equatable {
    public let bundleIdentifier: String
    public let appName: String
    public let isAccessoryOrBackgroundApp: Bool
    public let comesFromExtrasMenuBar: Bool
    public let menuBarIndex: Int
    public let totalMenuBars: Int
    public let axRole: String?
    public let axSubrole: String?
    public let axRoleDescription: String?
    public let axIdentifier: String?
    public let axTitle: String?
    public let axDescription: String?
    public let frame: CGRect
    public let screenWidth: CGFloat

    public init(
        bundleIdentifier: String,
        appName: String,
        isAccessoryOrBackgroundApp: Bool,
        comesFromExtrasMenuBar: Bool,
        menuBarIndex: Int,
        totalMenuBars: Int,
        axRole: String?,
        axSubrole: String?,
        axRoleDescription: String?,
        axIdentifier: String?,
        axTitle: String?,
        axDescription: String?,
        frame: CGRect,
        screenWidth: CGFloat
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.isAccessoryOrBackgroundApp = isAccessoryOrBackgroundApp
        self.comesFromExtrasMenuBar = comesFromExtrasMenuBar
        self.menuBarIndex = menuBarIndex
        self.totalMenuBars = totalMenuBars
        self.axRole = axRole
        self.axSubrole = axSubrole
        self.axRoleDescription = axRoleDescription
        self.axIdentifier = axIdentifier
        self.axTitle = axTitle
        self.axDescription = axDescription
        self.frame = frame
        self.screenWidth = screenWidth
    }
}
