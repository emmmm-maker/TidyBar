import Foundation

/// 一套可切换的菜单栏布局预设（例如：默认、笔记本刘海屏、外接大屏、录屏演示）。
public struct LayoutProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var shownOrder: [String]
    public var hiddenOrder: [String]
    public var alwaysHiddenOrder: [String]
    public var newItemDefaultSection: MenuBarSection
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        shownOrder: [String] = [],
        hiddenOrder: [String] = [],
        alwaysHiddenOrder: [String] = [],
        newItemDefaultSection: MenuBarSection = .shown,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.shownOrder = shownOrder
        self.hiddenOrder = hiddenOrder
        self.alwaysHiddenOrder = alwaysHiddenOrder
        self.newItemDefaultSection = newItemDefaultSection
        self.updatedAt = updatedAt
    }

    public static func makeDefault() -> LayoutProfile {
        LayoutProfile(name: "默认布局", newItemDefaultSection: .shown)
    }

    public func section(for itemID: String) -> MenuBarSection {
        if alwaysHiddenOrder.contains(itemID) {
            return .alwaysHidden
        }
        if hiddenOrder.contains(itemID) {
            return .hidden
        }
        if shownOrder.contains(itemID) {
            return .shown
        }
        return newItemDefaultSection
    }

    public mutating func assign(itemID: String, to target: MenuBarSection, at index: Int? = nil) {
        shownOrder.removeAll { $0 == itemID }
        hiddenOrder.removeAll { $0 == itemID }
        alwaysHiddenOrder.removeAll { $0 == itemID }

        switch target {
        case .shown:
            Self.insert(itemID, into: &shownOrder, at: index)
        case .hidden:
            Self.insert(itemID, into: &hiddenOrder, at: index)
        case .alwaysHidden:
            Self.insert(itemID, into: &alwaysHiddenOrder, at: index)
        }
        updatedAt = Date()
    }

    public mutating func registerDiscoveredItems(_ itemIDs: [String]) {
        for itemID in itemIDs {
            let exists = shownOrder.contains(itemID)
                || hiddenOrder.contains(itemID)
                || alwaysHiddenOrder.contains(itemID)
            if !exists {
                assign(itemID: itemID, to: newItemDefaultSection)
            }
        }
    }

    /// 归一化：保序去重，且保证同一个 itemID 不会同时出现在多个分区中。
    public mutating func normalize() {
        var seen = Set<String>()
        alwaysHiddenOrder = alwaysHiddenOrder.filter { seen.insert($0).inserted }
        hiddenOrder = hiddenOrder.filter { seen.insert($0).inserted }
        shownOrder = shownOrder.filter { seen.insert($0).inserted }
    }

    private static func insert(_ itemID: String, into list: inout [String], at index: Int?) {
        if let index, index >= 0, index <= list.count {
            list.insert(itemID, at: index)
        } else {
            list.append(itemID)
        }
    }
}

/// 悬浮栏外观设置（支持向下兼容旧版 workspace.json 解码）。
public struct AppearanceSettings: Codable, Equatable, Sendable {
    public var floatingBarEnabled: Bool = true
    public var anchor: FloatingBarAnchor = .belowStatusItem
    public var materialStyle: FloatingBarMaterialStyle = .systemLiquidGlass
    public var themeMode: AppearanceThemeMode = .system
    /// 开启后悬浮栏自动采用 macOS 26/27 原生胶囊圆角（高度的一半）；关闭时使用下方自定义圆角。
    public var useCapsuleShape: Bool = true
    public var iconDisplayStyle: IconDisplayStyle = .automatic
    public var controlIconStyle: ControlIconStyle = .ellipsis
    public var iconSize: Double = 22
    public var itemSpacing: Double = 8
    public var cornerRadius: Double = 16
    public var showItemLabels: Bool = false
    public var showShadow: Bool = true

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case floatingBarEnabled
        case anchor
        case materialStyle
        case themeMode
        case useCapsuleShape
        case iconDisplayStyle
        case controlIconStyle
        case iconSize
        case itemSpacing
        case cornerRadius
        case showItemLabels
        case showShadow
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        floatingBarEnabled = try c.decodeIfPresent(Bool.self, forKey: .floatingBarEnabled) ?? true
        anchor = try c.decodeIfPresent(FloatingBarAnchor.self, forKey: .anchor) ?? .belowStatusItem
        materialStyle = try c.decodeIfPresent(FloatingBarMaterialStyle.self, forKey: .materialStyle) ?? .systemLiquidGlass
        themeMode = try c.decodeIfPresent(AppearanceThemeMode.self, forKey: .themeMode) ?? .system
        useCapsuleShape = try c.decodeIfPresent(Bool.self, forKey: .useCapsuleShape) ?? true
        iconDisplayStyle = try c.decodeIfPresent(IconDisplayStyle.self, forKey: .iconDisplayStyle) ?? .automatic
        controlIconStyle = try c.decodeIfPresent(ControlIconStyle.self, forKey: .controlIconStyle) ?? .ellipsis
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? 22
        itemSpacing = try c.decodeIfPresent(Double.self, forKey: .itemSpacing) ?? 8
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 16
        showItemLabels = try c.decodeIfPresent(Bool.self, forKey: .showItemLabels) ?? false
        showShadow = try c.decodeIfPresent(Bool.self, forKey: .showShadow) ?? true
    }
}

/// 快捷键绑定（Carbon virtual keyCode + Carbon modifier flags，如 `cmdKey | optionKey | controlKey`）。
public struct HotkeyBinding: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var isEnabled: Bool

    public init(keyCode: UInt32, modifiers: UInt32, isEnabled: Bool = true) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isEnabled = isEnabled
    }

    /// 默认：`⌃⌥⌘B` 切换悬浮栏
    public static let defaultToggleBar = HotkeyBinding(keyCode: 11, modifiers: 0x1900, isEnabled: true)
    /// 默认：`⌃⌥⌘K` 快速搜索菜单栏项目
    public static let defaultQuickSearch = HotkeyBinding(keyCode: 40, modifiers: 0x1900, isEnabled: true)
    /// 默认：`⌃⌥⌘A` 显示全部项目（含始终隐藏）
    public static let defaultShowAll = HotkeyBinding(keyCode: 0, modifiers: 0x1900, isEnabled: false)
}

/// 自动触发显示规则。
public struct TriggerRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var condition: Condition
    public var targetItemIDs: [String]

    public enum Condition: Codable, Equatable, Sendable {
        case batteryBelow(percent: Int)
        case networkDisconnected
        case activeAppBundleID(String)

        public var summaryText: String {
            switch self {
            case .batteryBelow(let percent):
                return "电量低于 \(percent)%"
            case .networkDisconnected:
                return "网络断开时"
            case .activeAppBundleID(let bundleID):
                return "应用激活：\(bundleID)"
            }
        }
    }

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        condition: Condition,
        targetItemIDs: [String] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.condition = condition
        self.targetItemIDs = targetItemIDs
    }
}

/// 应用全局设置（支持向后兼容旧版 workspace.json 解码）。
public struct AppSettings: Codable, Equatable, Sendable {
    public var launchAtLogin: Bool = false
    public var autoHideEnabled: Bool = true
    public var autoHideDelay: Double = 6.0
    public var clickEmptyMenuBarToToggle: Bool = false
    /// 默认仅管理第三方应用图标；开启后额外包含可选系统模块（Wi-Fi、电池、时间机器等），系统核心固定项始终排除。
    public var includeOptionalSystemItems: Bool = false
    /// 已授权 com.apple.MenuBar.plist 时，自动将 TidyBar 主图标权重置右，防止被 macOS 27 原生箭头折叠。
    public var keepControlIconPinnedRight: Bool = true
    public var hideBackendMode: HidingBackendMode = .automatic
    public var appearance: AppearanceSettings = AppearanceSettings()
    public var toggleBarHotkey: HotkeyBinding = .defaultToggleBar
    public var quickSearchHotkey: HotkeyBinding = .defaultQuickSearch
    public var showAllHotkey: HotkeyBinding = .defaultShowAll
    public var hasCompletedOnboarding: Bool = false
    /// 用户主动通过 NSOpenPanel 授权的 `com.apple.MenuBar.plist` 安全书签。
    public var menuBarPlistBookmark: Data?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin
        case autoHideEnabled
        case autoHideDelay
        case clickEmptyMenuBarToToggle
        case includeOptionalSystemItems
        case keepControlIconPinnedRight
        case hideBackendMode
        case appearance
        case toggleBarHotkey
        case quickSearchHotkey
        case showAllHotkey
        case hasCompletedOnboarding
        case menuBarPlistBookmark
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        autoHideEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoHideEnabled) ?? true
        autoHideDelay = try c.decodeIfPresent(Double.self, forKey: .autoHideDelay) ?? 6.0
        clickEmptyMenuBarToToggle = try c.decodeIfPresent(Bool.self, forKey: .clickEmptyMenuBarToToggle) ?? false
        includeOptionalSystemItems = try c.decodeIfPresent(Bool.self, forKey: .includeOptionalSystemItems) ?? false
        keepControlIconPinnedRight = try c.decodeIfPresent(Bool.self, forKey: .keepControlIconPinnedRight) ?? true
        hideBackendMode = try c.decodeIfPresent(HidingBackendMode.self, forKey: .hideBackendMode) ?? .automatic
        appearance = try c.decodeIfPresent(AppearanceSettings.self, forKey: .appearance) ?? AppearanceSettings()
        toggleBarHotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .toggleBarHotkey) ?? .defaultToggleBar
        quickSearchHotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .quickSearchHotkey) ?? .defaultQuickSearch
        showAllHotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .showAllHotkey) ?? .defaultShowAll
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        menuBarPlistBookmark = try c.decodeIfPresent(Data.self, forKey: .menuBarPlistBookmark)
    }
}

/// 完整持久化容器（支持预设导入/导出）。
public struct TidyBarWorkspaceData: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var activeProfileID: UUID
    public var profiles: [LayoutProfile]
    public var triggers: [TriggerRule]
    public var settings: AppSettings

    public init(
        schemaVersion: Int = 1,
        activeProfileID: UUID,
        profiles: [LayoutProfile],
        triggers: [TriggerRule] = [],
        settings: AppSettings = AppSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.activeProfileID = activeProfileID
        self.profiles = profiles
        self.triggers = triggers
        self.settings = settings
    }

    public static func makeInitial() -> TidyBarWorkspaceData {
        let defaultProfile = LayoutProfile.makeDefault()
        let presentationProfile = LayoutProfile(
            name: "录屏演示",
            newItemDefaultSection: .hidden
        )
        return TidyBarWorkspaceData(
            activeProfileID: defaultProfile.id,
            profiles: [defaultProfile, presentationProfile],
            triggers: [
                TriggerRule(
                    name: "低电量提醒",
                    isEnabled: false,
                    condition: .batteryBelow(percent: 20)
                ),
                TriggerRule(
                    name: "断网提醒",
                    isEnabled: false,
                    condition: .networkDisconnected
                )
            ],
            settings: AppSettings()
        )
    }
}
