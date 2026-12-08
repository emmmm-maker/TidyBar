import SwiftUI
import TidyBarCore

enum SettingsTab: String, CaseIterable, Identifiable {
    case layout
    case floatingBar
    case presets
    case triggers
    case hotkeys
    case general
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layout: return "菜单栏布局"
        case .floatingBar: return "悬浮栏与外观"
        case .presets: return "布局预设"
        case .triggers: return "自动触发器"
        case .hotkeys: return "快捷键"
        case .general: return "通用与权限"
        case .diagnostics: return "诊断与排障"
        }
    }

    var symbolName: String {
        switch self {
        case .layout: return "menubar.rectangle"
        case .floatingBar: return "dock.rectangle"
        case .presets: return "square.stack.3d.up"
        case .triggers: return "bolt.badge.automatic"
        case .hotkeys: return "keyboard"
        case .general: return "gearshape"
        case .diagnostics: return "stethoscope"
        }
    }
}

struct SettingsRootView: View {
    let appState: AppState
    @State private var selectedTab: SettingsTab = .layout

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $selectedTab) { tab in
                Label(tab.title, systemImage: tab.symbolName)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 175, ideal: 190, max: 220)
        } detail: {
            ZStack(alignment: .bottom) {
                Group {
                    switch selectedTab {
                    case .layout:
                        LayoutEditorView(appState: appState)
                    case .floatingBar:
                        FloatingBarSettingsView(appState: appState)
                    case .presets:
                        PresetsSettingsView(appState: appState)
                    case .triggers:
                        TriggersSettingsView(appState: appState)
                    case .hotkeys:
                        HotkeysSettingsView(appState: appState)
                    case .general:
                        GeneralPermissionsView(appState: appState)
                    case .diagnostics:
                        DiagnosticsView(appState: appState)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let banner = appState.statusBanner {
                    Text(banner)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                        .shadow(radius: 6, y: 2)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: appState.statusBanner)
        }
    }
}
