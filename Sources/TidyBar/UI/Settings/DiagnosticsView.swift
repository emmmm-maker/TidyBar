import AppKit
import SwiftUI
import TidyBarCore

/// 诊断与排障面板：透明展示系统语言、扫描耗时与每个 App 的原始 AX 角色信息，方便验证多语言兼容性。
struct DiagnosticsView: View {
    let appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("诊断与排障")
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("复制脱敏诊断报告") {
                    copyDiagnosticSummary()
                }
                Button("重新扫描") {
                    appState.refreshMenuBarItems()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            Form {
                Section("运行环境") {
                    LabeledContent("系统版本", value: appState.diagnostics.osVersion)
                    LabeledContent("系统首选语言", value: appState.diagnostics.systemLanguage)
                    LabeledContent("隐藏引擎", value: appState.resolvedBackendTitle)
                    LabeledContent("最近扫描结果", value: "发现 \(appState.diagnostics.totalItemsDiscovered) 项 / 遍历 \(appState.diagnostics.totalRunningApps) 个进程（耗时 \(appState.diagnostics.durationMilliseconds) ms）")
                }

                Section("已识别菜单栏项目明细（\(appState.discoveredItems.count)）") {
                    if appState.discoveredItems.isEmpty {
                        Text("暂无数据，请确认已授予辅助功能权限后点击“重新扫描”。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.discoveredItems) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(item.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                    Spacer()
                                    Text(item.discoverySource.rawValue)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(item.bundleIdentifier) · role=\(item.axRole ?? "-") · roleDesc=\(item.axRoleDescription ?? "-") · x=\(Int(item.frame.minX)) w=\(Int(item.frame.width))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func copyDiagnosticSummary() {
        var lines: [String] = [
            "TidyBar Diagnostic Report",
            "OS: \(appState.diagnostics.osVersion)",
            "Language: \(appState.diagnostics.systemLanguage)",
            "Backend: \(appState.resolvedBackendTitle)",
            "Permissions: AX=\(appState.permissions.accessibilityGranted), Plist=\(appState.permissions.menuBarPlistAccessGranted), Screen=\(appState.permissions.screenRecordingGranted)",
            "Discovered: \(appState.discoveredItems.count) items (\(appState.diagnostics.durationMilliseconds) ms)",
            "---"
        ]
        for item in appState.discoveredItems {
            lines.append("[\(item.discoverySource.rawValue)] \(item.bundleIdentifier) | role=\(item.axRole ?? "-") | roleDesc=\(item.axRoleDescription ?? "-") | frame=(\(Int(item.frame.minX)),\(Int(item.frame.minY)),\(Int(item.frame.width))x\(Int(item.frame.height)))")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        appState.showTransientBanner("已复制诊断报告到剪贴板")
    }
}
