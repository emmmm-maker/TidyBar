import SwiftUI
import TidyBarCore

/// 首次启动权限引导页（权限轮询生命周期由 SettingsWindowController 随窗口显示/关闭显式控制）。
struct OnboardingView: View {
    let appState: AppState
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("授予权限")
                    .font(.system(size: 26, weight: .bold))
                Text("支持中英文及多语言 macOS 菜单栏管理")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                PermissionCard(
                    symbol: "hand.tap",
                    title: "辅助功能",
                    badge: "必需",
                    isGranted: appState.permissions.accessibilityGranted,
                    highlights: [
                        "全语言扫描菜单栏项目",
                        "从悬浮栏直接触发应用菜单",
                        "支持快捷键快速搜索"
                    ],
                    actionTitle: "允许访问"
                ) {
                    appState.permissionManager.requestAccessibilityPermission()
                }

                PermissionCard(
                    symbol: "menubar.rectangle",
                    title: "菜单栏配置",
                    badge: "推荐",
                    isGranted: appState.permissions.menuBarPlistAccessGranted,
                    highlights: [
                        "读取 macOS 27 溢出区项目",
                        "无需移动鼠标同步布局",
                        "仅访问单个 plist 并自动备份"
                    ],
                    actionTitle: "授予文件访问"
                ) {
                    appState.requestMenuBarPlistAuthorization()
                }

                PermissionCard(
                    symbol: "rectangle.dashed.badge.record",
                    title: "屏幕录制",
                    badge: "可选",
                    isGranted: appState.permissions.screenRecordingGranted,
                    highlights: [
                        "悬浮栏展示真实状态小图标",
                        "不开启时自动显示应用图标",
                        "按需本地缓存，不后台常驻"
                    ],
                    actionTitle: "允许访问"
                ) {
                    appState.permissionManager.requestScreenRecordingPermission()
                }
            }

            HStack {
                if !appState.permissions.accessibilityGranted {
                    Label("请先授予「辅助功能」权限以启用扫描", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("整理我的菜单栏") {
                    appState.completeOnboarding()
                    appState.refreshMenuBarItems()
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!appState.permissions.accessibilityGranted)
            }
        }
        .padding(28)
        .frame(width: 760, height: 470)
    }
}

private struct PermissionCard: View {
    let symbol: String
    let title: String
    let badge: String
    let isGranted: Bool
    let highlights: [String]
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isGranted ? Color.green.opacity(0.16) : Color.accentColor.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: isGranted ? "checkmark" : symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isGranted ? .green : .accentColor)
                }
                Spacer()
                Text(isGranted ? "已授权" : badge)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isGranted ? .green : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(isGranted ? Color.green.opacity(0.14) : Color.primary.opacity(0.07))
                    )
            }

            Text(title)
                .font(.system(size: 16, weight: .semibold))

            VStack(alignment: .leading, spacing: 6) {
                ForEach(highlights, id: \.self) { line in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        Text(line)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Spacer(minLength: 0)

            Button(isGranted ? "已完成授权" : actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .tint(isGranted ? .green : .accentColor)
                .frame(maxWidth: .infinity)
                .disabled(isGranted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isGranted ? Color.green.opacity(0.35) : Color.primary.opacity(0.09), lineWidth: 1)
        )
    }
}
