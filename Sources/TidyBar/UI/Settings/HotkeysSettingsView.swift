import AppKit
import SwiftUI
import TidyBarCore

/// 全局快捷键录制与管理界面：单一录制态、临时解绑避免旧热键拦截、冲突检测与窗口关闭安全清理。
struct HotkeysSettingsView: View {
    let appState: AppState
    @State private var recordingAction: HotkeyAction?
    @State private var keyMonitor: Any?

    var body: some View {
        Form {
            Section("全局快捷键") {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    let binding = hotkeyBinding(for: action)
                    HStack {
                        Toggle(action.displayTitle, isOn: Binding(
                            get: { binding.isEnabled },
                            set: { enabled in
                                if !enabled && recordingAction == action {
                                    stopRecording()
                                }
                                var updated = binding
                                updated.isEnabled = enabled
                                applyBinding(updated, for: action)
                            }
                        ))
                        Spacer()
                        Button(recordingAction == action ? "请按下组合键..." : GlobalHotkeyManager.format(binding)) {
                            if recordingAction == action {
                                stopRecording()
                            } else {
                                startRecording(for: action)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(recordingAction == action ? .accentColor : .secondary)
                        .disabled(!binding.isEnabled && recordingAction != action)
                        .frame(minWidth: 124)
                    }
                }
            }

            Section {
                Button("恢复默认快捷键") {
                    stopRecording()
                    var s = appState.settings
                    s.toggleBarHotkey = .defaultToggleBar
                    s.quickSearchHotkey = .defaultQuickSearch
                    s.showAllHotkey = .defaultShowAll
                    appState.settings = s
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            appState.onCancelActiveHotkeyRecording = {
                stopRecording()
            }
        }
        .onDisappear {
            stopRecording()
            appState.onCancelActiveHotkeyRecording = nil
        }
    }

    private func hotkeyBinding(for action: HotkeyAction) -> HotkeyBinding {
        switch action {
        case .toggleFloatingBar: return appState.settings.toggleBarHotkey
        case .openQuickSearch: return appState.settings.quickSearchHotkey
        case .toggleShowAll: return appState.settings.showAllHotkey
        }
    }

    private func applyBinding(_ newBinding: HotkeyBinding, for action: HotkeyAction) {
        if newBinding.isEnabled {
            for other in HotkeyAction.allCases where other != action {
                let otherBinding = hotkeyBinding(for: other)
                if otherBinding.isEnabled
                    && otherBinding.keyCode == newBinding.keyCode
                    && otherBinding.modifiers == newBinding.modifiers {
                    appState.showTransientBanner("该组合键与「\(other.displayTitle)」冲突，请更换组合键")
                    return
                }
            }
        }

        var s = appState.settings
        switch action {
        case .toggleFloatingBar: s.toggleBarHotkey = newBinding
        case .openQuickSearch: s.quickSearchHotkey = newBinding
        case .toggleShowAll: s.showAllHotkey = newBinding
        }
        appState.settings = s
    }

    private func startRecording(for action: HotkeyAction) {
        stopRecording()
        recordingAction = action
        // 录制期间暂时注销全部全局热键，避免按下已有热键被 Carbon 截走
        appState.hotkeyManager.unregisterAll()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc 取消录制
                stopRecording()
                return nil
            }
            let modifiers = GlobalHotkeyManager.carbonModifiers(from: event.modifierFlags)
            guard modifiers != 0 else { return nil }

            let candidate = HotkeyBinding(
                keyCode: UInt32(event.keyCode),
                modifiers: modifiers,
                isEnabled: true
            )
            stopRecording()
            applyBinding(candidate, for: action)
            return nil
        }
    }

    private func stopRecording() {
        let wasRecording = recordingAction != nil || keyMonitor != nil
        recordingAction = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if wasRecording {
            _ = appState.hotkeyManager.registerAll(settings: appState.settings)
        }
    }
}
