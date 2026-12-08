import SwiftUI
import TidyBarCore

/// 自动触发器配置：支持新增、编辑、启停与删除触发规则。
struct TriggersSettingsView: View {
    let appState: AppState
    @State private var showingAddSheet = false
    @State private var editingRule: TriggerRule?

    var body: some View {
        Form {
            Section {
                if appState.workspace.triggers.isEmpty {
                    Text("暂无触发规则")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.workspace.triggers) { rule in
                        triggerRow(rule)
                    }
                }
            } header: {
                HStack {
                    Text("触发规则")
                    Spacer()
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("新增规则", systemImage: "plus")
                    }
                    .controlSize(.small)
                }
            }

            Section("当前实时环境") {
                LabeledContent("电池电量") {
                    Text(appState.environment.batteryPercent.map { "\($0)%" } ?? "桌面电源 / 未检测到电池")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("网络状态") {
                    Text(appState.environment.isNetworkConnected ? "已连接" : "已断开")
                        .foregroundStyle(appState.environment.isNetworkConnected ? .green : .orange)
                }
                LabeledContent("已触发临时显示") {
                    Text("\(appState.temporarilyRevealedIDs.count) 项")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAddSheet) {
            TriggerEditorSheet(appState: appState, existingRule: nil) { newRule in
                var list = appState.workspace.triggers
                list.append(newRule)
                appState.updateTriggers(list)
            }
        }
        .sheet(item: $editingRule) { rule in
            TriggerEditorSheet(appState: appState, existingRule: rule) { updated in
                var list = appState.workspace.triggers
                if let idx = list.firstIndex(where: { $0.id == updated.id }) {
                    list[idx] = updated
                    appState.updateTriggers(list)
                }
            }
        }
    }

    private func triggerRow(_ rule: TriggerRule) -> some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { enabled in
                    var list = appState.workspace.triggers
                    if let idx = list.firstIndex(where: { $0.id == rule.id }) {
                        list[idx].isEnabled = enabled
                        appState.updateTriggers(list)
                    }
                }
            ))
            .labelsHidden()
            .disabled(rule.targetItemIDs.isEmpty)

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name)
                    .font(.system(size: 13, weight: .semibold))
                Text(rule.targetItemIDs.isEmpty
                    ? "\(rule.condition.summaryText) · 未关联项目（点击编辑）"
                    : "\(rule.condition.summaryText) · 关联 \(rule.targetItemIDs.count) 个项目")
                    .font(.system(size: 11))
                    .foregroundStyle(rule.targetItemIDs.isEmpty ? .orange : .secondary)
            }

            Spacer()

            Button("编辑") {
                editingRule = rule
            }
            .controlSize(.small)

            Button(role: .destructive) {
                var list = appState.workspace.triggers
                list.removeAll { $0.id == rule.id }
                appState.updateTriggers(list)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("删除规则 \(rule.name)")
        }
    }
}

private struct TriggerEditorSheet: View {
    enum ConditionKind: String, CaseIterable, Identifiable {
        case battery = "低电量"
        case network = "网络断开"
        case activeApp = "前台应用"
        var id: String { rawValue }
    }

    let appState: AppState
    let existingRule: TriggerRule?
    let onSave: (TriggerRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var kind: ConditionKind
    @State private var batteryThreshold: Int
    @State private var activeAppBundleID: String
    @State private var selectedItemIDs: Set<String>

    init(appState: AppState, existingRule: TriggerRule?, onSave: @escaping (TriggerRule) -> Void) {
        self.appState = appState
        self.existingRule = existingRule
        self.onSave = onSave

        _name = State(initialValue: existingRule?.name ?? "")
        _selectedItemIDs = State(initialValue: Set(existingRule?.targetItemIDs ?? []))

        switch existingRule?.condition {
        case .batteryBelow(let pct):
            _kind = State(initialValue: .battery)
            _batteryThreshold = State(initialValue: pct)
            _activeAppBundleID = State(initialValue: "")
        case .networkDisconnected:
            _kind = State(initialValue: .network)
            _batteryThreshold = State(initialValue: 20)
            _activeAppBundleID = State(initialValue: "")
        case .activeAppBundleID(let bid):
            _kind = State(initialValue: .activeApp)
            _batteryThreshold = State(initialValue: 20)
            _activeAppBundleID = State(initialValue: bid)
        case nil:
            _kind = State(initialValue: .battery)
            _batteryThreshold = State(initialValue: 20)
            _activeAppBundleID = State(initialValue: "")
        }
    }

    private var canSave: Bool {
        guard !selectedItemIDs.isEmpty else { return false }
        if kind == .activeApp {
            return !activeAppBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existingRule == nil ? "新增触发规则" : "编辑触发规则")
                .font(.system(size: 17, weight: .semibold))

            Form {
                TextField("规则名称", text: $name)
                Picker("触发条件", selection: $kind) {
                    ForEach(ConditionKind.allCases) { k in
                        Text(k.rawValue).tag(k)
                    }
                }

                switch kind {
                case .battery:
                    Stepper("电量低于 \(batteryThreshold)%", value: $batteryThreshold, in: 5...80, step: 5)
                case .network:
                    LabeledContent("条件", value: "网络断开时自动显示所选项目")
                case .activeApp:
                    TextField("应用 Bundle ID（如 com.apple.Safari）", text: $activeAppBundleID)
                }

                Section("满足条件时临时显示（至少选 1 项）") {
                    if appState.discoveredItems.isEmpty {
                        Text("暂无已扫描项目")
                            .foregroundStyle(.secondary)
                    } else {
                        List(appState.discoveredItems) { item in
                            Toggle(item.displayName, isOn: Binding(
                                get: { selectedItemIDs.contains(item.id) },
                                set: { checked in
                                    if checked {
                                        selectedItemIDs.insert(item.id)
                                    } else {
                                        selectedItemIDs.remove(item.id)
                                    }
                                }
                            ))
                        }
                        .frame(height: 150)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let condition: TriggerRule.Condition
                    switch kind {
                    case .battery:
                        condition = .batteryBelow(percent: batteryThreshold)
                    case .network:
                        condition = .networkDisconnected
                    case .activeApp:
                        condition = .activeAppBundleID(activeAppBundleID.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    let rule = TriggerRule(
                        id: existingRule?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.rawValue : name,
                        isEnabled: existingRule?.isEnabled ?? true,
                        condition: condition,
                        targetItemIDs: Array(selectedItemIDs)
                    )
                    onSave(rule)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 440, height: 430)
    }
}
