import Foundation

/// 菜单栏项目的可见性分区。
public enum MenuBarSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case shown
    case hidden
    case alwaysHidden

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .shown:
            return "显示"
        case .hidden:
            return "隐藏"
        case .alwaysHidden:
            return "始终隐藏"
        }
    }

    public var symbolName: String {
        switch self {
        case .shown:
            return "eye"
        case .hidden:
            return "eye.slash"
        case .alwaysHidden:
            return "nosign"
        }
    }
}

/// 隐藏引擎工作模式。
public enum HidingBackendMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 自动根据当前 macOS 版本与授权状态选择最佳策略。
    case automatic
    /// macOS 27+ 优先：结合菜单栏配置与悬浮栏代理（不依赖超宽 Spacer 推挤）。
    case menuBarAgentAssisted
    /// macOS 14–26 经典模式：使用分隔符 NSStatusItem 扩展宽度收起左侧项目。
    case spacerSeparator

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .automatic:
            return "自动适配"
        case .menuBarAgentAssisted:
            return "macOS 27 协同模式"
        case .spacerSeparator:
            return "经典分隔符模式"
        }
    }
}

/// 悬浮栏弹出位置。
public enum FloatingBarAnchor: String, Codable, CaseIterable, Identifiable, Sendable {
    case belowStatusItem
    case atMouseLocation
    case centeredUnderMenuBar

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .belowStatusItem:
            return "主图标下方"
        case .atMouseLocation:
            return "鼠标位置"
        case .centeredUnderMenuBar:
            return "屏幕顶部居中"
        }
    }
}

/// 悬浮栏图标显示方式。
public enum IconDisplayStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 有屏幕录制权限时展示真实菜单栏小图标，否则自动降级为应用图标。
    case automatic
    /// 始终显示清晰的应用图标（无需屏幕录制权限）。
    case alwaysAppIcons

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .automatic:
            return "实时图标优先"
        case .alwaysAppIcons:
            return "始终应用图标"
        }
    }
}

/// 菜单栏主图标样式。
public enum ControlIconStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case ellipsis
    case chevron
    case sliders
    case sparkles

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .ellipsis:
            return "ellipsis"
        case .chevron:
            return "chevron.down.circle"
        case .sliders:
            return "slider.horizontal.3"
        case .sparkles:
            return "sparkle"
        }
    }

    public var displayTitle: String {
        switch self {
        case .ellipsis:
            return "三点"
        case .chevron:
            return "下拉箭头"
        case .sliders:
            return "滑块"
        case .sparkles:
            return "星芒"
        }
    }
}
