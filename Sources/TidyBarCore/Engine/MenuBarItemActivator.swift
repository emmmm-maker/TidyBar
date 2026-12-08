import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 点击代理引擎：从悬浮栏或快速搜索中点击某个项目时，触发原菜单栏图标打开其下拉菜单。
/// 优先使用无光标移动的 `AXPress`；若目标 App 未响应 `AXPress` 且具备真实 AX 坐标则精准点击并归位光标；
/// 绝不对无真实坐标的 `.menuBarPlist` 估算项盲点，避免误触其他无关应用图标。
@MainActor
public final class MenuBarItemActivator {
    public enum ActivationOutcome: Sendable {
        case axPressSucceeded
        case synthesizedClickSucceeded
        case activatedFallbackApp
        case failed(String)
    }

    public init() {}

    public func activate(
        item: MenuBarItem,
        liveElement: AXUIElement?,
        rightClick: Bool = false
    ) -> ActivationOutcome {
        // 1. 优先尝试无感 AXPress（左键且存在实时 AX 引用）
        if !rightClick, let liveElement {
            AXUIElementSetMessagingTimeout(liveElement, 0.35)
            let err = AXUIElementPerformAction(liveElement, kAXPressAction as CFString)
            if err == .success {
                return .axPressSucceeded
            }
        }

        // 2. 禁止对无实时 AX 引用的 `.menuBarPlist` 估算位置执行盲点
        if item.discoverySource == .menuBarPlist && liveElement == nil {
            if item.pid > 0, let app = NSRunningApplication(processIdentifier: item.pid) {
                app.activate()
                return .activatedFallbackApp
            }
            return .failed("「\(item.displayName)」目前在系统溢出区且无实时坐标，请先展开菜单栏后再点击")
        }

        // 3. 回退：优先读取实时 AXPosition，其次使用扫描到的有效 AX frame
        let targetFrame = liveElement.flatMap(readCurrentFrame) ?? item.frame
        guard targetFrame.width >= 2, targetFrame.height >= 2 else {
            if item.pid > 0, let app = NSRunningApplication(processIdentifier: item.pid) {
                app.activate()
                return .activatedFallbackApp
            }
            return .failed("无法获取 \(item.displayName) 的有效菜单栏位置")
        }

        let clickPoint = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        return synthesizeClick(at: clickPoint, rightClick: rightClick)
    }

    private func synthesizeClick(at point: CGPoint, rightClick: Bool) -> ActivationOutcome {
        let originalLocation = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)

        let downType: CGEventType = rightClick ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightClick ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightClick ? .right : .left

        guard let moveEvent = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
              let downEvent = CGEvent(mouseEventSource: source, mouseType: downType, mouseCursorPosition: point, mouseButton: button),
              let upEvent = CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: point, mouseButton: button)
        else {
            return .failed("创建鼠标事件失败，请检查辅助功能权限")
        }

        moveEvent.post(tap: .cghidEventTap)
        downEvent.post(tap: .cghidEventTap)
        upEvent.post(tap: .cghidEventTap)

        if let originalLocation {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                if let restore = CGEvent(
                    mouseEventSource: source,
                    mouseType: .mouseMoved,
                    mouseCursorPosition: originalLocation,
                    mouseButton: .left
                ) {
                    restore.post(tap: .cghidEventTap)
                }
            }
        }

        return .synthesizedClickSucceeded
    }

    private func readCurrentFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pt)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz)
        let rect = CGRect(origin: pt, size: sz)
        return rect.width >= 2 && rect.height >= 2 ? rect : nil
    }
}
