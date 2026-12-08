import AppKit
import Carbon
import Foundation

/// 全局快捷键动作标识。
public enum HotkeyAction: UInt32, CaseIterable, Sendable {
    case toggleFloatingBar = 1
    case openQuickSearch = 2
    case toggleShowAll = 3

    public var displayTitle: String {
        switch self {
        case .toggleFloatingBar: return "展开 / 收起悬浮栏"
        case .openQuickSearch: return "快速搜索菜单栏项目"
        case .toggleShowAll: return "显示全部项目（含始终隐藏）"
        }
    }
}

/// 基于 Carbon `RegisterEventHotKey` 的原生全局快捷键管理器（含签名校验、冲突反馈与安全析构）。
@MainActor
public final class GlobalHotkeyManager {
    private static let signature: OSType = 0x5442_4152 // 'TBAR'

    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private nonisolated(unsafe) var hotKeyRefs: [HotkeyAction: EventHotKeyRef] = [:]
    public var onAction: ((HotkeyAction) -> Void)?

    public init() {
        installHandler()
    }

    deinit {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    /// 注册全部启用中的快捷键，返回注册失败的动作列表（便于向用户提示系统快捷键冲突）。
    @discardableResult
    public func registerAll(settings: AppSettings) -> [HotkeyAction] {
        unregisterAll()
        var failed: [HotkeyAction] = []
        if !register(action: .toggleFloatingBar, binding: settings.toggleBarHotkey) {
            failed.append(.toggleFloatingBar)
        }
        if !register(action: .openQuickSearch, binding: settings.quickSearchHotkey) {
            failed.append(.openQuickSearch)
        }
        if !register(action: .toggleShowAll, binding: settings.showAllHotkey) {
            failed.append(.toggleShowAll)
        }
        return failed
    }

    @discardableResult
    public func register(action: HotkeyAction, binding: HotkeyBinding) -> Bool {
        if let existing = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(existing)
        }
        guard binding.isEnabled else { return true }

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.modifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[action] = ref
            return true
        }
        return false
    }

    public func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    public func teardown() {
        unregisterAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr,
                      hotKeyID.signature == GlobalHotkeyManager.signature,
                      let action = HotkeyAction(rawValue: hotKeyID.id)
                else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.onAction?(action)
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPointer,
            &eventHandlerRef
        )
    }

    public nonisolated static func format(_ binding: HotkeyBinding) -> String {
        guard binding.isEnabled else { return "未启用" }
        var parts = ""
        if (binding.modifiers & UInt32(controlKey)) != 0 { parts += "⌃" }
        if (binding.modifiers & UInt32(optionKey)) != 0 { parts += "⌥" }
        if (binding.modifiers & UInt32(shiftKey)) != 0 { parts += "⇧" }
        if (binding.modifiers & UInt32(cmdKey)) != 0 { parts += "⌘" }
        parts += keyLabel(for: binding.keyCode)
        return parts
    }

    public nonisolated static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    private nonisolated static func keyLabel(for keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
            45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "Esc",
            96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
            109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
            123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        return map[keyCode] ?? "Key(\(keyCode))"
    }
}
