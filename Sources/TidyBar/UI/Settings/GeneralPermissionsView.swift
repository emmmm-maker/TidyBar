import SwiftUI
import TidyBarCore

/// 通用行为、隐藏引擎模式与三项系统权限集中管理页。
struct GeneralPermissionsView: View {
    let appState: AppState
    @State private var showingRestoreConfirmation = false

    var body: some View {
        Form {
            Section("常规") {
                Toggle("开机时自动启动 TidyBar", isOn: Binding(
                    get: { appState.settings.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))

                Toggle("自动收起悬浮栏", isOn: Binding(
                    get: { appState.settings.autoHideEnabled },
                    set: { enabled in
                        var s = appState.settings
                        s.autoHideEnabled = enabled
                        appState.settings = s
                    }
                ))

                if appState.settings.autoHideEnabled {
                    HStack {
                        Text("自动收起延迟")
                        Slider(
                            value: Binding(
                                get: { appState.settings.autoHideDelay },
                                set: { delay in
                                    var s = appState.settings
                                    s.autoHideDelay = delay
                                    appState.settings = s
                                }
                            ),
                            in: 2...20,
                            step: 1
                        )
                        Text("\(Int(appState.settings.autoHideDelay)) 秒")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                Toggle("点击顶部菜单栏空白处切换悬浮栏", isOn: Binding(
                    get: { appState.settings.clickEmptyMenuBarToToggle },
                    set: { enabled in
                        var s = appState.settings
                        s.clickEmptyMenuBarToToggle = enabled
                        appState.settings = s
                    }
                ))

                Toggle("在布局中包含可选系统模块（Wi-Fi、电池、时间机器等）", isOn: Binding(
                    get: { appState.settings.includeOptionalSystemItems },
                    set: { enabled in
                        var s = appState.settings
                        s.includeOptionalSystemItems = enabled
                        appState.settings = s
                    }
                ))

                Toggle("自动将 TidyBar 主图标置右（避免折叠进系统原生箭头）", isOn: Binding(
                    get: { appState.settings.keepControlIconPinnedRight },
                    set: { enabled in
                        var s = appState.settings
                        s.keepControlIconPinnedRight = enabled
                        appState.settings = s
                    }
                ))
            }

            Section("隐藏引擎") {
                Picker("工作模式", selection: Binding(
                    get: { appState.settings.hideBackendMode },
                    set: { mode in
                        var s = appState.settings
                        s.hideBackendMode = mode
                        appState.settings = s
                    }
                )) {
                    ForEach(HidingBackendMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }

                LabeledContent("当前实际生效") {
                    Text(appState.resolvedBackendTitle)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("打开系统菜单栏设置") {
                        appState.permissionManager.openMenuBarSystemSettings()
                    }
                    if appState.plistBridge.hasBackup {
                        Button("恢复原始菜单栏位置备份") {
                            showingRestoreConfirmation = true
                        }
                    }
                }
            }

            Section("系统权限") {
                permissionRow(
                    title: "辅助功能（必需）",
                    granted: appState.permissions.accessibilityGranted,
                    actionTitle: "前往授权"
                ) {
                    appState.permissionManager.requestAccessibilityPermission()
                }

                permissionRow(
                    title: "菜单栏配置文件访问（推荐）",
                    granted: appState.permissions.menuBarPlistAccessGranted,
                    actionTitle: "选择 plist 授权"
                ) {
                    appState.requestMenuBarPlistAuthorization()
                }

                permissionRow(
                    title: "屏幕录制（可选，用于显示实时小图标）",
                    granted: appState.permissions.screenRecordingGranted,
                    actionTitle: "前往授权"
                ) {
                    appState.permissionManager.requestScreenRecordingPermission()
                }

                HStack {
                    Button("刷新权限状态") {
                        appState.refreshPermissions()
                        appState.refreshMenuBarItems()
                    }
                    Button("重新打开权限引导") {
                        appState.onOpenOnboarding?()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            appState.refreshPermissions()
        }
        .confirmationDialog(
            "确认恢复原始菜单栏布局？",
            isPresented: $showingRestoreConfirmation,
            titleVisibility: .visible
        ) {
            Button("恢复原始备份", role: .destructive) {
                appState.restoreOriginalMenuBarPositions()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这将把 com.apple.MenuBar.plist 还原为 TidyBar 首次写入前的原始备份内容。")
        }
    }

    private func permissionRow(
        title: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
            Text(title)
            Spacer()
            if granted {
                Text("已授权")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .controlSize(.small)
            }
        }
    }
}
