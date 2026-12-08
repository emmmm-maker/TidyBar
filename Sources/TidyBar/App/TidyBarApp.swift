import AppKit
import Foundation

@main
@MainActor
final class TidyBarMain {
    static let reopenNotificationName = Notification.Name("dev.tidybar.app.reopenSettings")
    /// 持有强引用，防止 Release `-O` 优化下 `NSApplication.delegate` 弱引用被提前释放。
    private static let appDelegate = AppDelegate()

    static func main() {
        // 单实例保护：已有运行实例时通过分布式通知唤起其设置窗口后退出
        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                DistributedNotificationCenter.default().postNotificationName(
                    reopenNotificationName,
                    object: bundleID,
                    userInfo: nil,
                    deliverImmediately: true
                )
                running.first(where: { $0 != .current })?.activate()
                return
            }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = appDelegate
        withExtendedLifetime(appDelegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appState = AppState()
    private var statusBarController: StatusBarController?
    private var floatingBarController: FloatingBarPanelController?
    private var quickSearchController: QuickSearchPanelController?
    private var settingsWindowController: SettingsWindowController?
    private var reopenObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusController = StatusBarController(appState: appState)
        self.statusBarController = statusController

        let floatingController = FloatingBarPanelController(
            appState: appState,
            statusBarFrameProvider: { [weak statusController] in
                statusController?.buttonScreenFrame
            },
            statusBarWindowProvider: { [weak statusController] in
                statusController?.statusWindow
            }
        )
        self.floatingBarController = floatingController

        let searchController = QuickSearchPanelController(appState: appState)
        self.quickSearchController = searchController

        let windowController = SettingsWindowController(appState: appState)
        self.settingsWindowController = windowController

        appState.onFloatingBarVisibilityChanged = { [weak floatingController] visible in
            if visible {
                floatingController?.show()
            } else {
                floatingController?.hide()
            }
        }

        appState.onQuickSearchVisibilityChanged = { [weak searchController] visible in
            if visible {
                searchController?.show()
            } else {
                searchController?.hide()
            }
        }

        appState.onOpenSettings = { [weak windowController] in
            windowController?.showSettings()
        }

        appState.onOpenOnboarding = { [weak windowController] in
            windowController?.showOnboarding()
        }

        appState.onControlIconStyleChanged = { [weak statusController] in
            statusController?.updateIcon()
        }

        appState.onEmptyBarClickSettingChanged = { [weak statusController] in
            statusController?.updateEmptyBarClickMonitor()
        }

        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: TidyBarMain.reopenNotificationName,
            object: Bundle.main.bundleIdentifier,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.settingsWindowController?.showSettings()
            }
        }

        appState.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindowController?.showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let reopenObserver {
            DistributedNotificationCenter.default().removeObserver(reopenObserver)
            self.reopenObserver = nil
        }
        appState.stop()
        statusBarController?.teardown()
    }
}
