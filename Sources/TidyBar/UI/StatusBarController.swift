import AppKit
import Foundation
import TidyBarCore

/// 顶部菜单栏常驻控制图标：左键展开/收起悬浮栏，Option+左键显示全部，右键弹出快捷菜单。
@MainActor
final class StatusBarController: NSObject {
    private let appState: AppState
    private let statusItem: NSStatusItem
    private var emptyBarClickMonitor: Any?

    init(appState: AppState) {
        self.appState = appState
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        statusItem.autosaveName = VisibilityEngine.mainControlAutosaveName
        configureButton()
        updateIcon()
        updateEmptyBarClickMonitor()
    }

    var statusWindow: NSWindow? {
        statusItem.button?.window
    }

    var buttonScreenFrame: CGRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func updateIcon() {
        guard let button = statusItem.button else { return }
        let style = appState.settings.appearance.controlIconStyle
        let image = NSImage(
            systemSymbolName: style.symbolName,
            accessibilityDescription: "TidyBar"
        )
        image?.isTemplate = true
        button.image = image
        button.toolTip = "TidyBar — 左键展开隐藏项，Option+左键显示全部，右键打开设置"
    }

    func updateEmptyBarClickMonitor() {
        if let emptyBarClickMonitor {
            NSEvent.removeMonitor(emptyBarClickMonitor)
            self.emptyBarClickMonitor = nil
        }
        guard appState.settings.clickEmptyMenuBarToToggle else { return }

        emptyBarClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let mouse = NSEvent.mouseLocation
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) else {
                    return
                }

                // 兼容刘海屏（菜单栏高 ~37-38pt）与常规屏，严格限定在当前鼠标所在屏幕的顶部菜单栏带内
                let barThickness = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
                let menuBarBottom = screen.frame.maxY - barThickness
                guard mouse.y >= menuBarBottom && mouse.y <= screen.frame.maxY else {
                    return
                }

                // 排除自身控制按钮区域
                if let selfFrame = self.buttonScreenFrame, selfFrame.contains(mouse) {
                    return
                }

                // Cocoa（左下原点）转 Quartz/AX（主显示器左上原点）
                let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
                let quartzPoint = CGPoint(x: mouse.x, y: primaryHeight - mouse.y)

                let hitsKnownItem = self.appState.discoveredItems.contains { item in
                    guard item.discoverySource != .menuBarPlist, item.frame.width >= 2, item.frame.height >= 2 else {
                        return false
                    }
                    return item.frame.insetBy(dx: -4, dy: -4).contains(quartzPoint)
                }

                let rightSideThreshold = screen.frame.minX + screen.frame.width * 0.35
                if !hitsKnownItem && mouse.x > rightSideThreshold {
                    self.appState.toggleFloatingBar(includeAlwaysHidden: false)
                }
            }
        }
    }

    func teardown() {
        if let emptyBarClickMonitor {
            NSEvent.removeMonitor(emptyBarClickMonitor)
            self.emptyBarClickMonitor = nil
        }
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            appState.toggleFloatingBar(includeAlwaysHidden: false)
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(from: sender)
            return
        }

        let showAll = event.modifierFlags.contains(.option)
        appState.toggleFloatingBar(includeAlwaysHidden: showAll)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let toggleTitle = appState.isHiddenRevealed ? "收起 TidyBar 悬浮栏" : "展开 TidyBar 悬浮栏"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleFloatingBar), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let showAllItem = NSMenuItem(title: "显示全部项目（含始终隐藏）", action: #selector(menuShowAll), keyEquivalent: "")
        showAllItem.target = self
        menu.addItem(showAllItem)

        let searchItem = NSMenuItem(title: "快速搜索菜单栏项目...", action: #selector(menuOpenQuickSearch), keyEquivalent: "")
        searchItem.target = self
        menu.addItem(searchItem)

        menu.addItem(.separator())

        let presetMenu = NSMenu()
        for profile in appState.workspace.profiles {
            let item = NSMenuItem(title: profile.name, action: #selector(menuSelectPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.id
            item.state = (profile.id == appState.workspace.activeProfileID) ? .on : .off
            presetMenu.addItem(item)
        }
        let presetRoot = NSMenuItem(title: "切换布局预设", action: nil, keyEquivalent: "")
        presetRoot.submenu = presetMenu
        menu.addItem(presetRoot)

        let refreshItem = NSMenuItem(title: "立即刷新菜单栏", action: #selector(menuRefreshItems), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "打开 TidyBar 设置...", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "退出 TidyBar", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggleFloatingBar() {
        appState.toggleFloatingBar(includeAlwaysHidden: false)
    }

    @objc private func menuShowAll() {
        appState.toggleFloatingBar(includeAlwaysHidden: true)
    }

    @objc private func menuOpenQuickSearch() {
        appState.toggleQuickSearch()
    }

    @objc private func menuSelectPreset(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID {
            appState.selectProfile(id)
        }
    }

    @objc private func menuRefreshItems() {
        appState.refreshMenuBarItems()
    }

    @objc private func menuOpenSettings() {
        appState.onOpenSettings?()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
