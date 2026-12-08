import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 系统权限实时状态快照。
public struct PermissionStatus: Equatable, Sendable {
    public var accessibilityGranted: Bool
    public var screenRecordingGranted: Bool
    public var menuBarPlistAccessGranted: Bool

    public init(
        accessibilityGranted: Bool = false,
        screenRecordingGranted: Bool = false,
        menuBarPlistAccessGranted: Bool = false
    ) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.menuBarPlistAccessGranted = menuBarPlistAccessGranted
    }
}

/// 菜单栏配置文件/目录授权结果。
public enum MenuBarPlistAuthorizationResult: Sendable {
    case authorized(Data)
    case cancelled
    case invalidSelection(String)
}

/// 解析安全书签的结果，支持检测并通知调用方刷新 stale 书签。
public struct ResolvedBookmark: Sendable {
    public let url: URL
    public let refreshedBookmarkData: Data?
}

/// 管理辅助功能、屏幕录制与用户手动授权的菜单栏偏好访问。
/// 严格只使用系统公开授权流程，不绕过任何 TCC 检查；
/// 支持直接选中 `com.apple.MenuBar` 容器目录、`Library`、`Preferences` 目录或其中的 `.plist` 文件，
/// 避免访达分栏视图下需要反复向右滚动才能点亮“授予访问权限”按钮。
@MainActor
public final class PermissionManager {
    public nonisolated static let menuBarContainerRelativePath = "Library/Group Containers/com.apple.MenuBar"
    public nonisolated static let menuBarPreferencesRelativePath = "Library/Group Containers/com.apple.MenuBar/Library/Preferences"
    public nonisolated static let candidatePlistFileNames: [String] = [
        "com.apple.MenuBar.plist",
        "com.apple.MenuBarAgent.plist"
    ]
    public nonisolated static let menuBarPlistRelativePath = "Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist"

    private var hasPromptedScreenRecording = false

    public init() {}

    public func currentStatus(bookmarkData: Data?) -> PermissionStatus {
        PermissionStatus(
            accessibilityGranted: isAccessibilityTrusted(prompt: false),
            screenRecordingGranted: CGPreflightScreenCaptureAccess(),
            menuBarPlistAccessGranted: canAccessMenuBarPlist(bookmarkData: bookmarkData)
        )
    }

    @discardableResult
    public func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let options: NSDictionary = ["AXTrustedCheckOptionPrompt": prompt]
        return AXIsProcessTrustedWithOptions(options)
    }

    public func requestAccessibilityPermission() {
        // 仅触发系统原生授权提示框，由用户在弹窗中点击「打开系统设置」，避免同时弹出两个窗口叠在一起
        _ = isAccessibilityTrusted(prompt: true)
    }

    public func requestScreenRecordingPermission() {
        if !hasPromptedScreenRecording {
            hasPromptedScreenRecording = true
            _ = CGRequestScreenCaptureAccess()
        } else {
            // macOS 仅首次展示屏幕录制原生弹窗；若用户再次点击仍未授权，再直接跳转系统设置页
            openSystemSettings(anchor: "Privacy_ScreenCapture")
        }
    }

    public func openMenuBarSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.MenuBar-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openSystemSettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 通过标准 NSOpenPanel 让用户显式授权访问 `com.apple.MenuBar` 配置目录或其 `.plist` 文件。
    public func requestMenuBarPlistAccess() -> MenuBarPlistAuthorizationResult {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let containerDir = home.appendingPathComponent(Self.menuBarContainerRelativePath).standardizedFileURL
        let prefsDir = home.appendingPathComponent(Self.menuBarPreferencesRelativePath).standardizedFileURL

        let panel = NSOpenPanel()
        panel.title = "授权菜单栏配置访问"
        panel.message = "直接点击右下角「授予访问权限」即可（支持授权 Preferences / com.apple.MenuBar 文件夹或其中的 .plist 文件）。TidyBar 不会访问其他文件。"
        panel.prompt = "授予访问权限"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true

        if FileManager.default.fileExists(atPath: prefsDir.path) {
            panel.directoryURL = prefsDir
        } else if FileManager.default.fileExists(atPath: containerDir.path) {
            panel.directoryURL = containerDir
        } else {
            panel.directoryURL = home
        }

        guard panel.runModal() == .OK, let selectedURL = panel.url?.standardizedFileURL else {
            return .cancelled
        }

        guard Self.isExpectedMenuBarAuthorizationURL(selectedURL, homeDirectory: home) else {
            return .invalidSelection("请选择 com.apple.MenuBar 目录或其 Preferences 中的菜单栏 .plist 文件")
        }

        guard let bookmark = try? selectedURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            return .invalidSelection("无法为该路径创建持久化安全书签，请重试")
        }

        return .authorized(bookmark)
    }

    public func canAccessMenuBarPlist(bookmarkData: Data?) -> Bool {
        guard let bookmarkData, let resolved = resolveBookmark(bookmarkData) else {
            return false
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard Self.isExpectedMenuBarAuthorizationURL(resolved.url, homeDirectory: home) else {
            return false
        }
        let started = resolved.url.startAccessingSecurityScopedResource()
        defer { if started { resolved.url.stopAccessingSecurityScopedResource() } }

        guard let plistURL = Self.locatePlistFile(within: resolved.url, homeDirectory: home),
              let data = try? Data(contentsOf: plistURL),
              (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]) != nil
        else {
            return false
        }
        return true
    }

    public func resolveBookmark(_ data: Data) -> ResolvedBookmark? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }

        var refreshed: Data?
        if isStale {
            let started = url.startAccessingSecurityScopedResource()
            defer { if started { url.stopAccessingSecurityScopedResource() } }
            refreshed = try? url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        return ResolvedBookmark(url: url, refreshedBookmarkData: refreshed)
    }

    /// 严格白名单校验：仅允许 `com.apple.MenuBar` 容器、`Library`、`Preferences` 目录，或 `Preferences` 下的候选菜单栏 `.plist` 文件。
    public nonisolated static func isExpectedMenuBarAuthorizationURL(_ url: URL, homeDirectory: URL) -> Bool {
        let targetPath = url.standardizedFileURL.path
        let containerPath = homeDirectory.appendingPathComponent(menuBarContainerRelativePath).standardizedFileURL.path
        let libraryPath = homeDirectory.appendingPathComponent("\(menuBarContainerRelativePath)/Library").standardizedFileURL.path
        let prefsPath = homeDirectory.appendingPathComponent(menuBarPreferencesRelativePath).standardizedFileURL.path

        if targetPath == containerPath || targetPath == libraryPath || targetPath == prefsPath {
            return true
        }
        for name in candidatePlistFileNames {
            let filePath = homeDirectory.appendingPathComponent("\(menuBarPreferencesRelativePath)/\(name)").standardizedFileURL.path
            if targetPath == filePath {
                return true
            }
        }
        return false
    }

    /// 保留原有便捷方法名供测试与调用方兼容。
    public nonisolated static func isExpectedMenuBarPlistURL(_ url: URL, homeDirectory: URL) -> Bool {
        isExpectedMenuBarAuthorizationURL(url, homeDirectory: homeDirectory)
    }

    /// 在已授权的目录或文件 URL 下定位实际菜单栏 `.plist` 文件（仅限安全白名单目录内）。
    public nonisolated static func locatePlistFile(within authorizedURL: URL, homeDirectory: URL) -> URL? {
        let std = authorizedURL.standardizedFileURL
        guard isExpectedMenuBarAuthorizationURL(std, homeDirectory: homeDirectory) else {
            return nil
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: std.path, isDirectory: &isDir) else {
            return nil
        }
        if !isDir.boolValue {
            return std
        }

        let prefsDir = homeDirectory.appendingPathComponent(menuBarPreferencesRelativePath).standardizedFileURL
        for name in candidatePlistFileNames {
            let candidate = prefsDir.appendingPathComponent(name)
            if FileManager.default.isReadableFile(atPath: candidate.path) {
                return candidate
            }
        }

        // 若文件名在特定 macOS 27 小版本有差异，仅在白名单 Preferences 目录内查找包含 TrailingItemPreferredPositions 的 plist
        if let contents = try? FileManager.default.contentsOfDirectory(
            at: prefsDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for file in contents where file.pathExtension == "plist" {
                if let data = try? Data(contentsOf: file),
                   let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                   dict[MenuBarPlistBridge.positionsKey] != nil {
                    return file
                }
            }
        }
        return nil
    }
}
