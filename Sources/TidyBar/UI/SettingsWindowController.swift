import AppKit
import SwiftUI

/// 管理设置主窗口与首次权限引导窗口的生命周期：关闭时显式清理轮询、快捷键录制与可见态标志。
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var onboardingPollTask: Task<Void, Never>?

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func showSettings() {
        appState.isSettingsWindowVisible = true
        if appState.permissions.accessibilityGranted {
            appState.refreshMenuBarItems(silent: true, captureSnapshots: true)
        }

        if let window = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: SettingsRootView(appState: appState))
        let window = NSWindow(contentViewController: hosting)
        window.delegate = self
        window.title = "TidyBar"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = false
        window.setContentSize(NSSize(width: 860, height: 600))
        window.minSize = NSSize(width: 740, height: 500)
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        startOnboardingPermissionPoll()

        if let window = onboardingWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = OnboardingView(appState: appState) { [weak self] in
            self?.onboardingWindow?.close()
            self?.showSettings()
        }
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.delegate = self
        window.title = "TidyBar 权限设置"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.setContentSize(NSSize(width: 760, height: 470))
        window.center()
        window.isReleasedWhenClosed = false
        self.onboardingWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === onboardingWindow {
            stopOnboardingPermissionPoll()
            onboardingWindow = nil
        } else if closing === settingsWindow {
            appState.isSettingsWindowVisible = false
            appState.onCancelActiveHotkeyRecording?()
        }
    }

    private func startOnboardingPermissionPoll() {
        onboardingPollTask?.cancel()
        onboardingPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.appState.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func stopOnboardingPermissionPoll() {
        onboardingPollTask?.cancel()
        onboardingPollTask = nil
    }
}
