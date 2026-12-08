import AppKit
import Foundation
import IOKit.ps
import Network

/// 系统环境实时状态快照（纯值类型，便于离线单元测试触发规则）。
public struct SystemEnvironmentSnapshot: Equatable, Sendable {
    public let batteryPercent: Int?
    public let isNetworkConnected: Bool
    public let frontmostBundleIdentifier: String?

    public init(
        batteryPercent: Int? = nil,
        isNetworkConnected: Bool = true,
        frontmostBundleIdentifier: String? = nil
    ) {
        self.batteryPercent = batteryPercent
        self.isNetworkConnected = isNetworkConnected
        self.frontmostBundleIdentifier = frontmostBundleIdentifier
    }
}

/// 纯函数触发器评估器。
public enum TriggerEvaluator {
    public static func triggeredItemIDs(
        rules: [TriggerRule],
        environment: SystemEnvironmentSnapshot
    ) -> Set<String> {
        var matched = Set<String>()
        for rule in rules where rule.isEnabled {
            if matches(rule.condition, environment: environment) {
                matched.formUnion(rule.targetItemIDs)
            }
        }
        return matched
    }

    public static func matches(_ condition: TriggerRule.Condition, environment: SystemEnvironmentSnapshot) -> Bool {
        switch condition {
        case .batteryBelow(let threshold):
            guard let current = environment.batteryPercent else { return false }
            return current < threshold
        case .networkDisconnected:
            return !environment.isNetworkConnected
        case .activeAppBundleID(let bundleID):
            guard !bundleID.isEmpty else { return false }
            return environment.frontmostBundleIdentifier == bundleID
        }
    }
}

/// 实时监听电池电量、网络连通性与前台应用切换，支持安全重复启停。
@MainActor
public final class TriggerEngine {
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "dev.tidybar.network-monitor")
    private var batteryTimer: Timer?
    private var workspaceObserver: NSObjectProtocol?

    private var isNetworkConnected: Bool = true
    private var frontmostBundleID: String?
    private var batteryPercent: Int?

    public var onEnvironmentChanged: ((SystemEnvironmentSnapshot) -> Void)?

    public init() {}

    public func start() {
        stop()

        frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        batteryPercent = Self.readBatteryPercent()

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isNetworkConnected != connected {
                    self.isNetworkConnected = connected
                    self.emitSnapshot()
                }
            }
        }
        monitor.start(queue: monitorQueue)
        self.pathMonitor = monitor

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.frontmostBundleID = bundleID
                self.emitSnapshot()
            }
        }

        batteryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let nextBattery = Self.readBatteryPercent()
                if nextBattery != self.batteryPercent {
                    self.batteryPercent = nextBattery
                    self.emitSnapshot()
                }
            }
        }

        emitSnapshot()
    }

    public func stop() {
        pathMonitor?.cancel()
        pathMonitor = nil
        batteryTimer?.invalidate()
        batteryTimer = nil
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
    }

    public var currentSnapshot: SystemEnvironmentSnapshot {
        SystemEnvironmentSnapshot(
            batteryPercent: batteryPercent,
            isNetworkConnected: isNetworkConnected,
            frontmostBundleIdentifier: frontmostBundleID
        )
    }

    private func emitSnapshot() {
        onEnvironmentChanged?(currentSnapshot)
    }

    private static func readBatteryPercent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return nil
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                  let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                  maxCap > 0
            else {
                continue
            }
            return Int((Double(current) / Double(maxCap)) * 100.0)
        }
        return nil
    }
}
