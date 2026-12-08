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

/// 菜单栏 plist 文件授权结果。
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

/// 管理辅助功能、屏幕录制与用户手动授权的菜单栏偏好文件访问。
/// 严格只使用系统公开授权流程，不绕过任何 TCC 检查，不静默回退探测受保护目录。
@MainActor
public final class PermissionManager {
    public nonisolated static let menuBarPlistFileName = "com.apple.MenuBar.plist"
    public nonisolated static let menuBarPlistRelativePath = "Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist"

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
        _ = isAccessibilityTrusted(prompt: true)
        openSystemSettings(anchor: "Privacy_Accessibility")
    }

    public func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
        openSystemSettings(anchor: "Privacy_ScreenCapture")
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

    /// 通过标准 NSOpenPanel 让用户显式授权访问 `com.apple.MenuBar.plist`，并严格校验所选路径，防止误改其他 plist。
    public func requestMenuBarPlistAccess() -> MenuBarPlistAuthorizationResult {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let expectedURL = home.appendingPathComponent(Self.menuBarPlistRelativePath).standardizedFileURL
        let defaultDir = expectedURL.deletingLastPathComponent()

        let panel = NSOpenPanel()
        panel.title = "授权菜单栏配置文件访问"
        panel.message = "请选择 ~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist。TidyBar 不会访问其他文件。"
        panel.prompt = "授予访问权限"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.fileExists(atPath: defaultDir.path) ? defaultDir : home

        guard panel.runModal() == .OK, let selectedURL = panel.url?.standardizedFileURL else {
            return .cancelled
        }

        guard Self.isExpectedMenuBarPlistURL(selectedURL, homeDirectory: home) else {
            return .invalidSelection("所选文件不是 com.apple.MenuBar.plist，已取消授权以保护其他系统文件")
        }

        guard let bookmark = try? selectedURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            return .invalidSelection("无法为该文件创建持久化安全书签，请重试")
        }

        return .authorized(bookmark)
    }

    /// 严格仅校验已保存的安全书签是否有效且指向真实可读的 `com.apple.MenuBar.plist`。
    public func canAccessMenuBarPlist(bookmarkData: Data?) -> Bool {
        guard let bookmarkData, let resolved = resolveBookmark(bookmarkData) else {
            return false
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard Self.isExpectedMenuBarPlistURL(resolved.url.standardizedFileURL, homeDirectory: home) else {
            return false
        }
        let started = resolved.url.startAccessingSecurityScopedResource()
        defer { if started { resolved.url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: resolved.url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        else {
            return false
        }
        return !plist.isEmpty || data.count > 0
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

    public nonisolated static func isExpectedMenuBarPlistURL(_ url: URL, homeDirectory: URL) -> Bool {
        let expected = homeDirectory.appendingPathComponent(menuBarPlistRelativePath).standardizedFileURL
        return url.standardizedFileURL.path == expected.path
    }
}
