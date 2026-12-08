import Foundation

/// 解析后的 macOS 27 `com.apple.MenuBar.plist` 键信息。
public struct ParsedMenuBarPlistKey: Equatable, Sendable {
    public let rawKey: String
    public let bundleIdentifier: String
    public let itemName: String
    public let fallbackName: String
    public let isSystemModule: Bool
}

/// 安全读写用户显式授权的菜单栏配置 `.plist`（`TrailingItemPreferredPositions`）。
/// 支持单文件或父目录安全书签；首次写入前强制保存原始整份 plist 备份，若备份失败则中止写入。
@MainActor
public final class MenuBarPlistBridge {
    public nonisolated static let positionsKey = "TrailingItemPreferredPositions"

    private let permissionManager: PermissionManager
    private let backupURL: URL
    public var onBookmarkRefreshed: ((Data) -> Void)?

    public init(permissionManager: PermissionManager, backupURL: URL? = nil) {
        self.permissionManager = permissionManager
        if let backupURL {
            self.backupURL = backupURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.homeDirectoryForCurrentUser
            self.backupURL = appSupport
                .appendingPathComponent("TidyBar", isDirectory: true)
                .appendingPathComponent("com.apple.MenuBar.original.plist")
        }
    }

    public nonisolated static func parseKey(_ key: String) -> ParsedMenuBarPlistKey? {
        if key.hasPrefix("status:") {
            let body = String(key.dropFirst("status:".count))
            let parts = body.components(separatedBy: "::")
            guard let bundleID = parts.first, !bundleID.isEmpty else { return nil }
            let itemName = parts.count > 1 ? parts[1] : "Item-0"
            let fallback = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            let isSystem = bundleID.hasPrefix("com.apple.")
            return ParsedMenuBarPlistKey(
                rawKey: key,
                bundleIdentifier: bundleID,
                itemName: itemName,
                fallbackName: fallback,
                isSystemModule: isSystem
            )
        }
        if key.hasPrefix("module:") {
            let moduleName = String(key.dropFirst("module:".count))
            guard !moduleName.isEmpty else { return nil }
            return ParsedMenuBarPlistKey(
                rawKey: key,
                bundleIdentifier: "com.apple.controlcenter",
                itemName: moduleName,
                fallbackName: moduleName,
                isSystemModule: true
            )
        }
        return nil
    }

    /// 读取当前的 `TrailingItemPreferredPositions` 字典（仅当存在有效安全书签时读取）。
    public func readPositions(bookmarkData: Data?) -> [String: Double] {
        guard let scopeURL = resolveAuthorizedScopeURL(bookmarkData: bookmarkData) else {
            return [:]
        }
        let started = scopeURL.startAccessingSecurityScopedResource()
        defer { if started { scopeURL.stopAccessingSecurityScopedResource() } }

        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let plistURL = PermissionManager.locatePlistFile(within: scopeURL, homeDirectory: home),
              let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let rawPositions = plist[Self.positionsKey] as? [String: Any]
        else {
            return [:]
        }

        var result: [String: Double] = [:]
        for (key, value) in rawPositions {
            if let num = value as? NSNumber {
                result[key] = num.doubleValue
            }
        }
        return result
    }

    /// 安全更新指定键的期望位置：首次写入前强制保存原始整份 plist 备份，若备份失败则拒绝写盘。
    @discardableResult
    public func updatePositions(_ updates: [String: Double], bookmarkData: Data?) -> Bool {
        guard !updates.isEmpty, let scopeURL = resolveAuthorizedScopeURL(bookmarkData: bookmarkData) else {
            return false
        }
        let started = scopeURL.startAccessingSecurityScopedResource()
        defer { if started { scopeURL.stopAccessingSecurityScopedResource() } }

        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let plistURL = PermissionManager.locatePlistFile(within: scopeURL, homeDirectory: home),
              let originalData = try? Data(contentsOf: plistURL),
              var plist = try? PropertyListSerialization.propertyList(
                  from: originalData,
                  options: .mutableContainersAndLeaves,
                  format: nil
              ) as? [String: Any]
        else {
            return false
        }

        var currentPositions = (plist[Self.positionsKey] as? [String: Any]) ?? [:]
        var hasDiff = false
        for (key, value) in updates {
            if let existing = (currentPositions[key] as? NSNumber)?.doubleValue, abs(existing - value) < 0.5 {
                continue
            }
            hasDiff = true
            currentPositions[key] = value
        }
        guard hasDiff else { return true }

        do {
            try saveOriginalPlistBackupIfNeeded(originalData)
        } catch {
            return false
        }

        plist[Self.positionsKey] = currentPositions

        do {
            let encoded = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            try encoded.write(to: plistURL, options: [])
            return true
        } catch {
            return false
        }
    }

    /// 完整恢复首次写入前备份的整份原始 plist。
    @discardableResult
    public func restoreInitialBackup(bookmarkData: Data?) -> Bool {
        guard let scopeURL = resolveAuthorizedScopeURL(bookmarkData: bookmarkData),
              let backupData = try? Data(contentsOf: backupURL),
              (try? PropertyListSerialization.propertyList(from: backupData, options: [], format: nil)) != nil
        else {
            return false
        }
        let started = scopeURL.startAccessingSecurityScopedResource()
        defer { if started { scopeURL.stopAccessingSecurityScopedResource() } }

        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let plistURL = PermissionManager.locatePlistFile(within: scopeURL, homeDirectory: home) else {
            return false
        }

        do {
            try backupData.write(to: plistURL, options: [])
            return true
        } catch {
            return false
        }
    }

    public var hasBackup: Bool {
        FileManager.default.fileExists(atPath: backupURL.path)
    }

    private func saveOriginalPlistBackupIfNeeded(_ rawPlistData: Data) throws {
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { return }
        try FileManager.default.createDirectory(
            at: backupURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try rawPlistData.write(to: backupURL, options: [.atomic])
    }

    private func resolveAuthorizedScopeURL(bookmarkData: Data?) -> URL? {
        guard let bookmarkData, let resolved = permissionManager.resolveBookmark(bookmarkData) else {
            return nil
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard PermissionManager.isExpectedMenuBarAuthorizationURL(resolved.url, homeDirectory: home) else {
            return nil
        }
        if let refreshed = resolved.refreshedBookmarkData {
            onBookmarkRefreshed?(refreshed)
        }
        return resolved.url
    }
}
