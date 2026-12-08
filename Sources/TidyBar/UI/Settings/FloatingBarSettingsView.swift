import SwiftUI
import TidyBarCore

/// 悬浮栏外观与主图标自定义（带实时视觉预览）。
struct FloatingBarSettingsView: View {
    let appState: AppState

    private var appearanceBinding: Binding<AppearanceSettings> {
        Binding(
            get: { appState.settings.appearance },
            set: { updated in
                var s = appState.settings
                s.appearance = updated
                appState.settings = s
            }
        )
    }

    var body: some View {
        Form {
            Section("实时预览") {
                previewCanvas
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section("悬浮栏行为与外观") {
                Toggle("启用悬浮栏展示隐藏项", isOn: appearanceBinding.floatingBarEnabled)

                Picker("弹出位置", selection: appearanceBinding.anchor) {
                    ForEach(FloatingBarAnchor.allCases) { anchor in
                        Text(anchor.displayTitle).tag(anchor)
                    }
                }

                Picker("图标来源", selection: appearanceBinding.iconDisplayStyle) {
                    ForEach(IconDisplayStyle.allCases) { style in
                        Text(style.displayTitle).tag(style)
                    }
                }

                Picker("菜单栏主图标", selection: appearanceBinding.controlIconStyle) {
                    ForEach(ControlIconStyle.allCases) { style in
                        Label(style.displayTitle, systemImage: style.symbolName).tag(style)
                    }
                }

                HStack {
                    Text("图标尺寸")
                    Slider(value: appearanceBinding.iconSize, in: 16...32, step: 1)
                    Text("\(Int(appState.settings.appearance.iconSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }

                HStack {
                    Text("图标间距")
                    Slider(value: appearanceBinding.itemSpacing, in: 4...18, step: 1)
                    Text("\(Int(appState.settings.appearance.itemSpacing)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }

                HStack {
                    Text("面板圆角")
                    Slider(value: appearanceBinding.cornerRadius, in: 6...22, step: 1)
                    Text("\(Int(appState.settings.appearance.cornerRadius)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }

                Toggle("同时显示应用名称", isOn: appearanceBinding.showItemLabels)
                Toggle("显示面板阴影", isOn: appearanceBinding.showShadow)
            }
        }
        .formStyle(.grouped)
    }

    private var previewCanvas: some View {
        let appearance = appState.settings.appearance
        let sampleSymbols = ["wifi", "battery.100", "message.fill", "music.note", "paperplane.fill"]

        return VStack(spacing: 10) {
            HStack(spacing: CGFloat(appearance.itemSpacing)) {
                ForEach(Array(sampleSymbols.enumerated()), id: \.offset) { idx, symbol in
                    HStack(spacing: 5) {
                        Image(systemName: symbol)
                            .font(.system(size: appearance.iconSize * 0.68, weight: .medium))
                            .frame(width: appearance.iconSize, height: appearance.iconSize)
                        if appearance.showItemLabels {
                            Text(["Wi-Fi", "电池", "微信", "音乐", "飞书"][idx])
                                .font(.system(size: 12))
                        }
                    }
                    .padding(.horizontal, appearance.showItemLabels ? 8 : 6)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(idx == 2 ? Color.primary.opacity(0.10) : Color.clear)
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(appearance.showShadow ? 0.22 : 0), radius: 10, y: 4)

            Button("立即弹出真实悬浮栏测试") {
                appState.showFloatingBar(includeAlwaysHidden: false)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.18), Color.purple.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
    }
}
