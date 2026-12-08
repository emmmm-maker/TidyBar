import AppKit
import SwiftUI
import TidyBarCore
import UniformTypeIdentifiers

/// 多预设管理：新建、复制、切换、删除确认以及 JSON 导入导出。
struct PresetsSettingsView: View {
    let appState: AppState
    @State private var newPresetName: String = ""
    @State private var duplicateFromCurrent: Bool = true
    @State private var pendingDeleteProfile: LayoutProfile?

    var body: some View {
        Form {
            Section("已有预设") {
                ForEach(appState.workspace.profiles) { profile in
                    let isActive = profile.id == appState.workspace.activeProfileID
                    HStack(spacing: 12) {
                        Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isActive ? Color.accentColor : Color.secondary)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name)
                                .font(.system(size: 13, weight: .semibold))
                            Text("显示 \(profile.shownOrder.count) · 隐藏 \(profile.hiddenOrder.count) · 始终隐藏 \(profile.alwaysHiddenOrder.count)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !isActive {
                            Button("启用") {
                                appState.selectProfile(profile.id)
                            }
                            .controlSize(.small)
                        }

                        Button {
                            exportPreset(profile)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                        .help("导出为 JSON")
                        .accessibilityLabel("导出预设 \(profile.name)")

                        if appState.workspace.profiles.count > 1 {
                            Button(role: .destructive) {
                                pendingDeleteProfile = profile
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("删除预设")
                            .accessibilityLabel("删除预设 \(profile.name)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("新建预设") {
                HStack(spacing: 10) {
                    TextField("例如：外接显示器、会议录屏", text: $newPresetName)
                    Toggle("复制当前布局", isOn: $duplicateFromCurrent)
                        .toggleStyle(.checkbox)
                    Button("创建") {
                        appState.createProfile(name: newPresetName, duplicateCurrent: duplicateFromCurrent)
                        newPresetName = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("备份与分享") {
                HStack {
                    Button("从 JSON 导入预设...") {
                        importPreset()
                    }
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "确认删除预设「\(pendingDeleteProfile?.name ?? "")」？",
            isPresented: Binding(
                get: { pendingDeleteProfile != nil },
                set: { if !$0 { pendingDeleteProfile = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let profile = pendingDeleteProfile {
                    appState.deleteProfile(profile.id)
                }
                pendingDeleteProfile = nil
            }
            Button("取消", role: .cancel) {
                pendingDeleteProfile = nil
            }
        }
    }

    private func exportPreset(_ profile: LayoutProfile) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(profile.name).tidybar.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try appState.profileStore.exportProfile(profile)
            try data.write(to: url, options: [.atomic])
        } catch {
            appState.showTransientBanner("导出失败：\(error.localizedDescription)")
        }
    }

    private func importPreset() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try appState.profileStore.importProfile(from: data)
            appState.workspace.profiles.append(imported)
            appState.selectProfile(imported.id)
        } catch {
            appState.showTransientBanner("导入失败：JSON 格式无效")
        }
    }
}
