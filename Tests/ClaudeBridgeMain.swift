import Foundation
import Darwin

@main
struct ClaudeBridgeTests {
    @MainActor
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "dev.usagebuddy.claude." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        var count = 0
        func expect(_ value: Bool, _ name: String) {
            count += 1
            guard value else { print("FAIL: \(name)"); exit(1) }
        }
        let helper = URL(fileURLWithPath: "/usr/bin/true")
        let bridge = ClaudeBridge(settings: root.appendingPathComponent("config/settings.json"),
            directory: root.appendingPathComponent("cache"), helper: helper)
        let config = CodexConfiguration(executable: helper, home: root, timeout: 1)
        let store = UsageStore(defaults: defaults, configuration: config, claude: bridge)
        let id = try bridge.connect(allowExisting: false)
        expect(bridge.currentID() == id, "new settings registered")
        expect(try bridge.connect(allowExisting: false) == id, "registration idempotent")
        let now = Date(timeIntervalSince1970: 1800000000)
        var deliveries = 0
        store.onFreshSnapshot = { _, _ in deliveries += 1 }
        store.syncClaude(now: now)
        let key = ClaudeBridge.accountID
        expect(store.menuBarSummaries(now: now).last?.warning == "첫 응답 대기", "no Codex error leaks to Claude")
        expect(store.connectionDiagnostics(now: now).last?.phase == .waiting, "waiting until first response")
        func parse(_ input: String) -> ClaudeSample? { ClaudeSample.parse(Data(input.utf8), now: now) }
        expect(parse("{}") == nil && parse("invalid") == nil, "invalid events ignored")
        expect(parse(#"{"session_id":"x","rate_limits":{"five_hour":{"used_percentage":101}}}"#) == nil, "invalid percent")
        expect(parse(#"{"session_id":"x","rate_limits":{"five_hour":{"used_percentage":8,"resets_at":999999999999}}}"#) == nil, "invalid timestamp")
        expect(parse(#"{"session_id":"x","spend_limit":{"used_percentage":85}}"#)?.hasUsage == false, "gateway spend ignored")
        let sample = parse(#"{"session_id":"private-session","transcript_path":"private-path","email":"private-email","rate_limits":{"five_hour":{"used_percentage":8.5,"resets_at":1800000010},"seven_day":{"used_percentage":70}}}"#)!
        try bridge.write(sample, id: id)
        expect(try !String(contentsOf: bridge.file(id), encoding: .utf8).contains("private"), "no raw fields")
        expect(!sample.statusLine.contains("private"), "terminal privacy")
        store.syncClaude(now: now)
        store.syncClaude(now: now)
        expect(deliveries == 1 && store.accounts.last?.limits.count == 2, "deduplicate polls")
        expect(store.menuBarSummaries(now: now).last?.percent == 91.5, "remaining")
        expect(store.menuBarSummaries(now: now.addingTimeInterval(10)).last?.warning != nil, "expired reset does not imply recovery")
        expect(store.connectionDiagnostics(now: now.addingTimeInterval(185)).last?.phase == .stale, "idle")
        expect(store.selectLimit("claude:10080", for: key), "select weekly")
        expect(store.menuBarSummaries(now: now).last?.percent == 30, "weekly visible")
        store.setMenuBarVisible(false, for: key)
        expect(!store.menuBarSummaries.contains { $0.id == key }, "hidden")
        store.setMenuBarVisible(true, for: key)
        expect(store.rename(key, to: "Claude test"), "rename")
        let restored = UsageStore(defaults: defaults, configuration: config, claude: bridge)
        restored.syncClaude(now: now, notify: false)
        expect(restored.preferences.aliases[key] == "Claude test" && restored.menuBarSummaries(now: now).last?.percent == 30, "restore")
        try bridge.write(parse(#"{"session_id":"new","rate_limits":{"five_hour":{"used_percentage":44}}}"#)!, id: id)
        store.syncClaude(now: now)
        expect(store.accounts.last?.limits.count == 1 && store.menuBarSummaries.last?.percent == nil, "never mix sessions or substitute a fixed window")
        try bridge.write(parse(#"{"session_id":"next"}"#)!, id: id)
        store.syncClaude(now: now)
        expect(store.accounts.last?.limits.isEmpty == true && deliveries == 2, "new session without limits")
        store.removeProfile(key)
        expect(!store.claudeConnected && !FileManager.default.fileExists(atPath: bridge.file(id).path), "disconnect removes sample")
        expect((try? bridge.write(sample, id: id)) == nil, "old session cannot reconnect")
        let other = Data(#"{"statusLine":{"type":"command","command":"existing"}}"#.utf8)
        try other.write(to: bridge.settings)
        expect((try? bridge.connect(allowExisting: true)) == nil, "existing status line protected")
        expect(try Data(contentsOf: bridge.settings) == other, "existing bytes preserved")
        try Data(#"{"theme":"dark"}"#.utf8).write(to: bridge.settings)
        expect((try? bridge.connect(allowExisting: false)) == nil, "explicit opt-in required for existing settings")
        let newID = try bridge.connect(allowExisting: true)
        try bridge.disconnect(newID)
        expect(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: bridge.settings)) == ["theme": "dark"], "other keys retained")
        print("PASS: \(count) Claude status line checks (isolated fixtures)")
    }
}
