import SwiftUI
import TidyBarCore

/// 悬浮栏外观与主图标自定义：原生支持 macOS 26/27 Liquid Glass 跟随系统外观与胶囊圆角。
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

            Section("系统外观与材质") {
                Picker("材质风格", selection: appearanceBinding.materialStyle) {
                    ForEach(FloatingBarMaterialStyle.allCases) { style in
                        Text(style.displayTitle).tag(style)
                    }
                }

                Picker("明暗主题", selection: appearanceBinding.themeMode) {
                    ForEach(AppearanceThemeMode.allCases) { theme in
                        Text(theme.displayTitle).tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("跟随系统胶囊圆角", isOn: appearanceBinding.useCapsuleShape)

                if !appState.settings.appearance.useCapsuleShape {
                    HStack {
                        Text("自定义圆角")
                        Slider(value: appearanceBinding.cornerRadius, in: 6...24, step: 1)
                        Text("\(Int(appState.settings.appearance.cornerRadius)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                    }
                }

                LabeledContent("原生液态玻璃支持") {
                    Text(NativeSurfaceBuilder.supportsLiquidGlass ? "已启用（macOS 26/27 Liquid Glass）" : "兼容磨砂模式（macOS 14–15）")
                        .foregroundStyle(.secondary)
                }
            }

            Section("悬浮栏行为与图标") {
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

                Toggle("同时显示应用名称", isOn: appearanceBinding.showItemLabels)
                Toggle("显示面板阴影", isOn: appearanceBinding.showShadow)
            }
        }
        .formStyle(.grouped)
    }

    private var previewCanvas: some View {
        let appearance = appState.settings.appearance
        let sampleSymbols = ["wifi", "battery.100", "message.fill", "music.note", "paperplane.fill"]

        return VStack(spacing: 12) {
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
                    .padding(.horizontal, appearance.showItemLabels ? 9 : 6)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(idx == 2 ? Color.primary.opacity(0.12) : Color.clear)
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .modifier(
                LiquidGlassPreviewSurface(
                    style: appearance.materialStyle,
                    cornerRadius: CGFloat(appearance.cornerRadius),
                    useCapsule: appearance.useCapsuleShape
                )
            )
            .shadow(color: .black.opacity(appearance.showShadow ? 0.18 : 0), radius: 12, y: 5)

            Button("立即弹出真实悬浮栏测试") {
                appState.showFloatingBar(includeAlwaysHidden: false)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.18, green: 0.42, blue: 0.88).opacity(0.55),
                        Color(red: 0.56, green: 0.30, blue: 0.82).opacity(0.45),
                        Color(red: 0.12, green: 0.66, blue: 0.68).opacity(0.45)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 90, height: 90)
                    .offset(x: -110, y: -12)
                    .blur(radius: 16)
                Circle()
                    .fill(Color.cyan.opacity(0.32))
                    .frame(width: 110, height: 110)
                    .offset(x: 115, y: 14)
                    .blur(radius: 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        )
    }
}
