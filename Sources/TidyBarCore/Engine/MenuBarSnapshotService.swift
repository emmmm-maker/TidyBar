import AppKit
import Foundation
@preconcurrency import ScreenCaptureKit

/// 图标解析与可选按需实时截图服务。
/// 多显示器按各屏实际 `SCDisplay` 与 `backingScaleFactor` 精确裁剪；无权限时自动降级为应用图标。
@MainActor
public final class MenuBarSnapshotService {
    private var appIconCache: [String: NSImage] = [:]
    private var liveSnapshotCache: [String: NSImage] = [:]

    public init() {}

    public func image(for item: MenuBarItem, style: IconDisplayStyle) -> NSImage {
        if style == .automatic, let cachedLive = liveSnapshotCache[item.id] {
            return cachedLive
        }
        return appIcon(for: item)
    }

    public func appIcon(for item: MenuBarItem) -> NSImage {
        if let cached = appIconCache[item.bundleIdentifier] {
            return cached
        }

        if item.isSystemItem, let symbol = systemSymbolImage(for: item) {
            return symbol
        }

        if item.pid > 0, let runningApp = NSRunningApplication(processIdentifier: item.pid), let icon = runningApp.icon {
            appIconCache[item.bundleIdentifier] = icon
            return icon
        }

        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleIdentifier) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            appIconCache[item.bundleIdentifier] = icon
            return icon
        }

        return systemSymbolImage(for: item)
            ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.displayName)
            ?? NSImage()
    }

    /// 按需刷新真实菜单栏小图标（仅对具备真实 AX 坐标的项目截图，返回是否有缓存更新）。
    @discardableResult
    public func refreshLiveSnapshots(for items: [MenuBarItem], style: IconDisplayStyle) async -> Bool {
        guard style == .automatic, CGPreflightScreenCaptureAccess() else {
            return false
        }

        let eligible = items.filter {
            $0.discoverySource != .menuBarPlist
                && $0.frame.width >= 6
                && $0.frame.height >= 6
        }
        guard !eligible.isEmpty else { return false }

        var updated = false
        do {
            let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let screenByDisplayID = Self.screenScaleByDisplayID()

            for display in shareable.displays {
                let displayFrame = display.frame
                let menuBarHeight: CGFloat = 40
                let itemsOnDisplay = eligible.filter { item in
                    item.frame.midX >= displayFrame.minX
                        && item.frame.midX <= displayFrame.maxX
                        && item.frame.minY >= displayFrame.minY - 4
                        && item.frame.maxY <= displayFrame.minY + menuBarHeight + 8
                }
                guard !itemsOnDisplay.isEmpty else { continue }

                let scale = screenByDisplayID[display.displayID] ?? 2.0
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = CGRect(x: 0, y: 0, width: displayFrame.width, height: menuBarHeight)
                config.width = Int(displayFrame.width * scale)
                config.height = Int(menuBarHeight * scale)
                config.showsCursor = false

                let fullBarImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )

                for item in itemsOnDisplay {
                    let localX = (item.frame.minX - displayFrame.minX) * scale
                    let localY = (item.frame.minY - displayFrame.minY) * scale
                    let cropW = item.frame.width * scale
                    let cropH = item.frame.height * scale

                    let clampedX = max(0, localX)
                    let clampedY = max(0, localY)
                    let maxW = CGFloat(fullBarImage.width) - clampedX
                    let maxH = CGFloat(fullBarImage.height) - clampedY
                    let cropRect = CGRect(
                        x: clampedX,
                        y: clampedY,
                        width: min(maxW, cropW),
                        height: min(maxH, cropH)
                    )
                    guard cropRect.width >= 4, cropRect.height >= 4,
                          let cropped = fullBarImage.cropping(to: cropRect)
                    else { continue }
                    liveSnapshotCache[item.id] = NSImage(cgImage: cropped, size: item.frame.size)
                    updated = true
                }
            }
        } catch {
            // 截图失败时静默保持应用图标降级
        }
        return updated
    }

    public func clearCache() {
        liveSnapshotCache.removeAll()
        appIconCache.removeAll()
    }

    private static func screenScaleByDisplayID() -> [CGDirectDisplayID: CGFloat] {
        var map: [CGDirectDisplayID: CGFloat] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                map[CGDirectDisplayID(num.uint32Value)] = screen.backingScaleFactor
            }
        }
        return map
    }

    private func systemSymbolImage(for item: MenuBarItem) -> NSImage? {
        let key = "\(item.displayName) \(item.axIdentifier ?? "") \(item.menuBarPlistKey ?? "")".lowercased()
        let symbolName: String
        if key.contains("wi-fi") || key.contains("wifi") {
            symbolName = "wifi"
        } else if key.contains("电池") || key.contains("battery") {
            symbolName = "battery.100"
        } else if key.contains("时钟") || key.contains("clock") {
            symbolName = "clock"
        } else if key.contains("控制中心") || key.contains("bentobox") || key.contains("control") {
            symbolName = "switch.2"
        } else if key.contains("蓝牙") || key.contains("bluetooth") {
            symbolName = "dot.radiowaves.left.and.right"
        } else if key.contains("声音") || key.contains("sound") || key.contains("volume") {
            symbolName = "speaker.wave.2"
        } else if key.contains("聚焦") || key.contains("spotlight") {
            symbolName = "magnifyingglass"
        } else if key.contains("时间机器") || key.contains("timemachine") {
            symbolName = "clock.arrow.circlepath"
        } else if key.contains("输入法") || key.contains("textinput") {
            symbolName = "globe"
        } else if key.contains("专注") || key.contains("focus") {
            symbolName = "moon.fill"
        } else {
            return nil
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: item.displayName)
        image?.isTemplate = true
        return image
    }
}
