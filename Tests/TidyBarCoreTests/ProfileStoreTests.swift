import Foundation
import Testing
@testable import TidyBarCore

@Suite("配置持久化与布局分区测试")
struct ProfileStoreTests {
    @Test("分区分配与新项目默认归类逻辑正确")
    func assignsAndMovesItemsAcrossSections() {
        var profile = LayoutProfile(name: "测试预设", newItemDefaultSection: .hidden)
        profile.registerDiscoveredItems(["app:a", "app:b"])
        #expect(profile.section(for: "app:a") == .hidden)
        #expect(profile.section(for: "app:b") == .hidden)

        profile.assign(itemID: "app:a", to: .shown)
        #expect(profile.section(for: "app:a") == .shown)
        #expect(!profile.hiddenOrder.contains("app:a"))

        profile.assign(itemID: "app:b", to: .alwaysHidden)
        #expect(profile.section(for: "app:b") == .alwaysHidden)
        #expect(profile.hiddenOrder.isEmpty)

        // 再次注册已有项目不应覆盖其分区
        profile.registerDiscoveredItems(["app:a", "app:b", "app:c"])
        #expect(profile.section(for: "app:a") == .shown)
        #expect(profile.section(for: "app:b") == .alwaysHidden)
        #expect(profile.section(for: "app:c") == .hidden)
    }

    @Test("工作区 JSON 保存、读取及预设导入导出往返无损")
    func savesLoadsAndRoundTripsProfile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tidybar-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ProfileStore(fileURL: tempDir.appendingPathComponent("workspace.json"))
        var workspace = TidyBarWorkspaceData.makeInitial()
        workspace.profiles[0].assign(itemID: "app:com.tencent.xinWeChat", to: .hidden)
        workspace.settings.autoHideDelay = 9.0

        try store.save(workspace)
        let loaded = store.load()
        #expect(loaded.settings.autoHideDelay == 9.0)
        #expect(loaded.profiles[0].section(for: "app:com.tencent.xinWeChat") == .hidden)

        let exported = try store.exportProfile(loaded.profiles[0])
        let imported = try store.importProfile(from: exported)
        #expect(imported.id != loaded.profiles[0].id)
        #expect(imported.name == loaded.profiles[0].name)
        #expect(imported.hiddenOrder == loaded.profiles[0].hiddenOrder)
    }
}
