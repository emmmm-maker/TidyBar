import Foundation

/// 加载工作区的结果，区分正常读取与损坏回滚以便在 UI 提示用户。
public struct WorkspaceLoadResult: Sendable {
    public let workspace: TidyBarWorkspaceData
    public let recoveredFromCorruption: Bool
    public let backupPath: String?
}

/// 管理 TidyBar 工作区数据（布局预设、触发器与设置）的 JSON 持久化及导入导出。
public final class ProfileStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.homeDirectoryForCurrentUser
            self.fileURL = appSupport
                .appendingPathComponent("TidyBar", isDirectory: true)
                .appendingPathComponent("workspace.json")
        }
    }

    public func load() -> TidyBarWorkspaceData {
        loadWithStatus().workspace
    }

    public func loadWithStatus() -> WorkspaceLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return WorkspaceLoadResult(workspace: .makeInitial(), recoveredFromCorruption: false, backupPath: nil)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var workspace = try decoder.decode(TidyBarWorkspaceData.self, from: data)
            if workspace.profiles.isEmpty {
                let fallback = LayoutProfile.makeDefault()
                workspace.profiles = [fallback]
                workspace.activeProfileID = fallback.id
            } else {
                for idx in workspace.profiles.indices {
                    workspace.profiles[idx].normalize()
                }
                if !workspace.profiles.contains(where: { $0.id == workspace.activeProfileID }) {
                    workspace.activeProfileID = workspace.profiles[0].id
                }
            }
            return WorkspaceLoadResult(workspace: workspace, recoveredFromCorruption: false, backupPath: nil)
        } catch {
            // 保留损坏文件现场，绝不静默抹掉用户原有配置
            let timestamp = Int(Date().timeIntervalSince1970)
            let corruptedURL = fileURL.deletingLastPathComponent()
                .appendingPathComponent("workspace.corrupted-\(timestamp).json")
            try? FileManager.default.copyItem(at: fileURL, to: corruptedURL)
            return WorkspaceLoadResult(
                workspace: .makeInitial(),
                recoveredFromCorruption: true,
                backupPath: corruptedURL.path
            )
        }
    }

    public func save(_ workspace: TidyBarWorkspaceData) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var sanitized = workspace
        for idx in sanitized.profiles.indices {
            sanitized.profiles[idx].normalize()
        }

        // 写入新配置前保留上一份有效配置备份
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let bakURL = fileURL.appendingPathExtension("bak")
            if let existingData = try? Data(contentsOf: fileURL) {
                try? existingData.write(to: bakURL, options: [.atomic])
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(sanitized)
        try data.write(to: fileURL, options: [.atomic])
    }

    public func exportProfile(_ profile: LayoutProfile) throws -> Data {
        var sanitized = profile
        sanitized.normalize()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(sanitized)
    }

    public func importProfile(from data: Data) throws -> LayoutProfile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var profile = try decoder.decode(LayoutProfile.self, from: data)
        profile.id = UUID()
        profile.normalize()
        profile.updatedAt = Date()
        return profile
    }
}
