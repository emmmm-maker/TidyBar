import Testing
@testable import TidyBarCore

@Suite("自动触发器规则评估测试")
struct TriggerEvaluationTests {
    @Test("按电池电量、断网与前台应用正确命中并忽略禁用规则")
    func evaluatesTriggerRulesAccurately() {
        let rules: [TriggerRule] = [
            TriggerRule(
                name: "低电量",
                isEnabled: true,
                condition: .batteryBelow(percent: 25),
                targetItemIDs: ["module:Battery"]
            ),
            TriggerRule(
                name: "断网",
                isEnabled: true,
                condition: .networkDisconnected,
                targetItemIDs: ["module:WiFi", "app:party.mihomo.app"]
            ),
            TriggerRule(
                name: "已禁用规则",
                isEnabled: false,
                condition: .activeAppBundleID("com.apple.Safari"),
                targetItemIDs: ["app:disabled"]
            ),
            TriggerRule(
                name: "代码编辑器激活",
                isEnabled: true,
                condition: .activeAppBundleID("dev.zed.Zed"),
                targetItemIDs: ["app:dev.tool"]
            )
        ]

        let env = SystemEnvironmentSnapshot(
            batteryPercent: 18,
            isNetworkConnected: false,
            frontmostBundleIdentifier: "dev.zed.Zed"
        )
        let triggered = TriggerEvaluator.triggeredItemIDs(rules: rules, environment: env)

        #expect(triggered == ["module:Battery", "module:WiFi", "app:party.mihomo.app", "app:dev.tool"])

        let normalEnv = SystemEnvironmentSnapshot(
            batteryPercent: 85,
            isNetworkConnected: true,
            frontmostBundleIdentifier: "com.apple.Safari"
        )
        let normalTriggered = TriggerEvaluator.triggeredItemIDs(rules: rules, environment: normalEnv)
        #expect(normalTriggered.isEmpty)
    }
}
