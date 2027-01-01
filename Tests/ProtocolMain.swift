import Foundation
import Darwin

@main
struct ProtocolChecks {
    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("usagebuddy-protocol-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Tests/FakeCodex.py")
        func prepare(_ scenario: String) throws -> CodexConfiguration {
            let home = root.appendingPathComponent(scenario)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let claims = try JSONSerialization.data(withJSONObject: ["sub": "fixture-subject", "email": "fixture@example.test"])
            let token = "header." + claims.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") + ".signature"
            let auth = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": "fixture-workspace", "id_token": token]])
            try auth.write(to: home.appendingPathComponent("auth.json"))
            try scenario.write(to: home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            return CodexConfiguration(executable: executable, home: home, timeout: scenario == "timeout" ? 0.6 : 3)
        }
        func require(_ value: Bool, _ label: String) {
            guard value else { print("FAIL: \(label)"); exit(EXIT_FAILURE) }
        }
        for (scenario, plan, count) in [("pro-empty", "pro", 0), ("pro-one", "pro", 1), ("plus-two", "plus", 2)] {
            let result = try await CodexClient().fetch(configuration: prepare(scenario))
            require(result.planType == plan && result.limits.count == count, "plan and provided windows preserved")
            if scenario == "pro-one" { require(result.limits.first?.label == "1시간", "Pro does not imply short/week") }
        }
        let fallback = try JSONDecoder().decode(RateLimitsResponse.self, from: Data(#"{"rateLimits":{"planType":"plus"},"rateLimitsByLimitId":{"codex":{"planType":"pro"}}}"#.utf8))
        require(fallback.resolvedPlan(accountPlan: nil) == "pro", "bucket plan fallback")
        require(fallback.resolvedPlan(accountPlan: "plus") == "plus", "current account plan authoritative")
        let unknown = try JSONDecoder().decode(RateLimitsResponse.self, from: Data(#"{"rateLimits":{}}"#.utf8))
        require(unknown.resolvedPlan(accountPlan: "unknown") == nil, "missing plan not inferred")
        let success = try prepare("success")
        let snapshot = try await CodexClient().fetch(configuration: success)
        require(snapshot.limits.count == 2, "multi-bucket windows preserved")
        require(snapshot.limits[0].label == "15분" && snapshot.limits[0].usedPercent == 25, "actual window duration")
        require(snapshot.limits[0].windowDurationMins == 15, "duration metadata retained for selection")
        require(snapshot.limits[1].usedPercent == 0 && snapshot.limits[1].resetsAt == nil, "zero and absent reset")
        require(snapshot.accountID.hasPrefix("codex:") && !snapshot.accountID.contains("fixture"), "opaque identity")
        for (scenario, expected) in [("timeout", CodexFailure.timeout), ("broken", .invalidResponse), ("rate-limit", .rateLimited(retryAfter: 90)), ("changed", .identityChanged)] {
            let config = try prepare(scenario)
            do { _ = try await CodexClient().fetch(configuration: config); require(false, scenario) }
            catch let failure as BoundFailure { require(failure.reason == expected, scenario + " classified") }
        }
        let client = CodexClient()
        let config = try prepare("timeout")
        let task = Task { try await client.fetch(configuration: config) }
        task.cancel()
        do { _ = try await task.value; require(false, "cancel") }
        catch let failure as BoundFailure { require(failure.reason == .cancelled, "cancel") }
        let running = CodexClient()
        let inFlight = Task { try await running.fetch(configuration: config) }
        try await Task.sleep(for: .milliseconds(100))
        inFlight.cancel()
        do { _ = try await inFlight.value; require(false, "in-flight cancel") }
        catch let failure as BoundFailure { require(failure.reason == .cancelled, "in-flight cancel") }
        let empty = try JSONDecoder().decode(RateLimitsResponse.self, from: Data(#"{"rateLimits":{"primary":{"usedPercent":50}},"rateLimitsByLimitId":{}}"#.utf8))
        require(empty.limits().isEmpty, "authoritative empty buckets")
        let legacy = try JSONDecoder().decode(RateLimitsResponse.self, from: Data(#"{"rateLimits":{"primary":{"usedPercent":100}}}"#.utf8))
        require(legacy.limits().count == 1 && legacy.limits()[0].label == "구간", "legacy unknown duration")
        try await storeChecks(configuration: prepare("success"))
        try await multiStoreChecks(root: root, executable: executable)
        print("PASS: protocol framing, mapping, timeout, malformed output, rate limit, identity change, cancellation, cleanup")
    }
    @MainActor
    static func storeChecks(configuration: CodexConfiguration) async throws {
        let suite = "dev.usagebuddy.live-store-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsageStore(defaults: defaults, configuration: configuration)
        var freshSnapshotCount = 0
        store.onFreshSnapshot = { _, _ in freshSnapshotCount += 1 }
        defer { store.stop() }
        func waitForResult() async throws {
            let deadline = Date().addingTimeInterval(5)
            while store.isRefreshing && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            guard !store.isRefreshing else { throw CodexFailure.timeout }
        }
        store.start()
        try await waitForResult()
        guard store.accounts.count == 1, store.accounts[0].planType == "pro", store.lastUpdated != nil else { throw CodexFailure.invalidResponse }
        guard freshSnapshotCount == 1 else { throw CodexFailure.invalidResponse }
        let first = store.accounts[0]
        let fetchedAt = store.lastUpdated
        try "broken".write(to: configuration.home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store.refresh()
        try await waitForResult()
        guard store.accounts.first?.id == first.id, store.lastUpdated == fetchedAt,
              store.accounts.first?.limits.first?.usedPercent == first.limits.first?.usedPercent,
              store.statusMessage.contains("마지막 정상값") else { throw CodexFailure.invalidResponse }
        guard store.menuBarSummaries.first?.warning?.contains("조회 실패") == true,
              freshSnapshotCount == 1 else { throw CodexFailure.invalidResponse }
        guard let fetchedAt,
              store.menuBarSummaries(now: fetchedAt.addingTimeInterval(181)).first?.percent == store.menuBarSummaries.first?.percent else { throw CodexFailure.invalidResponse }
        store.refresh()
        guard !store.isRefreshing else { throw CodexFailure.invalidResponse }
        print("PASS: live store stale preservation and manual backoff")
    }
    @MainActor
    static func multiStoreChecks(root: URL, executable: URL) async throws {
        let suite = "dev.usagebuddy.multi-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let metrics = root.appendingPathComponent("metrics.json")
        var configs: [CodexConfiguration] = []
        for index in 0..<3 {
            let home = root.appendingPathComponent("multi-\(index)")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let payload = try JSONSerialization.data(withJSONObject: ["sub": "fixture-user-\(index)", "email": "fixture\(index)@example.test"])
            let jwt = "header." + payload.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".sig"
            let auth = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": "fixture-workspace-\(index)", "id_token": jwt]])
            try auth.write(to: home.appendingPathComponent("auth.json"))
            try "success".write(to: home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            try metrics.path.write(to: home.appendingPathComponent("metrics-path"), atomically: true, encoding: .utf8)
            configs.append(CodexConfiguration(executable: executable, home: home, timeout: 3))
        }
        var store = UsageStore(defaults: defaults, configuration: configs[0])
        defer { store.stop() }
        let candidates = try configs.map { try ProfileDiscovery.candidate(home: $0.home, source: "Fixture") }
        guard !store.addProfile(candidates[0]), store.addProfile(candidates[1]), store.addProfile(candidates[2]),
              !store.addProfile(candidates[1]) else { throw CodexFailure.invalidResponse }
        func settle() async throws {
            let end = Date().addingTimeInterval(5)
            while store.isRefreshing && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
            guard !store.isRefreshing else { throw CodexFailure.timeout }
        }
        store.start()
        guard store.menuBarSummaries.count == 3, store.menuBarSummaries.allSatisfy({ $0.percent == nil }) else { throw CodexFailure.invalidResponse }
        try await settle()
        guard store.accounts.count == 3, Set(store.accounts.map(\.id)).count == 3,
              store.accounts.allSatisfy({ store.name(for: $0) == $0.email }) else { throw CodexFailure.invalidResponse }
        let state = try JSONSerialization.jsonObject(with: Data(contentsOf: metrics)) as! [String: Any]
        // The contract is an upper bound, not guaranteed overlap under OS scheduling load.
        guard let peak = state["max"] as? Int, (1...2).contains(peak) else { throw CodexFailure.invalidResponse }
        guard let stored = defaults.data(forKey: "preferences.v1"),
              !String(decoding: stored, as: UTF8.self).contains("example.test") else { throw CodexFailure.invalidResponse }
        // With two RPC slots, the third account cannot finish first on relaunch.
        let selectedID = candidates[2].id
        store.setMenuBarMode(.selected)
        store.select(selectedID)
        await store.shutdown()
        store = UsageStore(defaults: defaults, configuration: configs[0])
        store.start()
        try await settle()
        guard store.accounts.count == 3, store.preferences.selectedAccountID == selectedID,
              store.menuBarSummaries.map(\.id) == [selectedID] else {
            print("FAIL: restart replaced the queued selection")
            throw CodexFailure.invalidResponse
        }
        store.setMenuBarMode(.all)
        let account = store.accounts.first(where: { $0.id == candidates[1].id })!
        guard store.rename(account.id, to: "팀 계정"), store.accounts.first(where: { $0.id == account.id })?.email == account.email else { throw CodexFailure.invalidResponse }
        let named = store.menuBarDescription(for: store.menuBarSummaries)
        guard named.contains("팀 계정"), named.contains("fixture0@example.test"), !named.contains("fixture1@example.test") else {
            throw CodexFailure.invalidResponse
        }
        store.setShowMenuBarNames(false)
        let privateSummaries = store.menuBarSummaries
        let privateDetails = store.menuBarDescription(for: privateSummaries)
        guard privateSummaries.map(\.name) == ["계정 1", "계정 2", "계정 3"],
              !privateDetails.contains("fixture"), !privateDetails.contains("@"), !privateDetails.contains("팀 계정"),
              privateDetails.contains("계정 3"), privateDetails.contains("▸ 15분 · 잔여 75%"),
              privateDetails.contains("Additional · 1시간 · 잔여 100% · 초기화 시간 미제공"),
              store.name(for: account) == "팀 계정", account.email == "fixture1@example.test" else {
            throw CodexFailure.invalidResponse
        }
        store.setShowMenuBarNames(true)
        print("PASS: menu bar hides emails and aliases while preserving account details")
        let previous = store.accounts.map(\.id)
        store.setMenuBarVisible(false, for: account.id)
        guard !store.menuBarDescription(for: store.menuBarSummaries).contains("팀 계정") else {
            throw CodexFailure.invalidResponse
        }
        try "broken".write(to: configs[1].home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store.refresh()
        try await settle()
        guard store.accounts.map(\.id) == previous,
              store.accountStatus(account.id)?.contains("마지막 정상값") == true,
              store.accountStatus(candidates[0].id) == "조회 완료" else { throw CodexFailure.invalidResponse }
        guard store.menuBarSummaries.count == 2, store.accounts.count == 3 else { throw CodexFailure.invalidResponse }
        store.setMenuBarVisible(true, for: account.id)
        try "timeout".write(to: configs[2].home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        let retainedColors = Dictionary(uniqueKeysWithValues: store.accounts.map { ($0.id, store.color(for: $0.id)) })
        store.toggleAppearance(for: candidates[2].id)
        store.refresh()
        try await Task.sleep(for: .milliseconds(100))
        let remove = store.registeredProfiles.first(where: { $0.expectedAccountID == candidates[2].id })!
        store.removeProfile(remove.id)
        try await settle()
        guard !store.accounts.contains(where: { $0.id == candidates[2].id }), store.registeredProfiles.count == 1 else { throw CodexFailure.invalidResponse }
        guard store.preferences.selectedAccountID == candidates[0].id else { throw CodexFailure.invalidResponse }
        guard store.appearanceAccountID == nil,
              store.accounts.allSatisfy({ store.color(for: $0.id) == retainedColors[$0.id] }) else { throw CodexFailure.invalidResponse }
        await store.shutdown()
        let restored = UsageStore(defaults: defaults, configuration: configs[0])
        guard restored.registeredProfiles.count == 1, restored.preferences.aliases[account.id] == "팀 계정" else { throw CodexFailure.invalidResponse }
        guard restored.color(for: account.id) == retainedColors[account.id] else { throw CodexFailure.invalidResponse }
        // A failed first lookup must not switch the selection to the healthy account.
        try "success".write(to: configs[1].home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store = restored
        store.setMenuBarMode(.selected)
        for index in [0, 1] {
            let target = candidates[index].id
            if index == 1 { store.select(target) }
            guard store.preferences.selectedAccountID == target else { throw CodexFailure.invalidResponse }
            await store.shutdown()
            try "broken".write(to: configs[index].home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            store = UsageStore(defaults: defaults, configuration: configs[0])
            store.start()
            try await settle()
            guard store.accounts.count == 1, store.preferences.selectedAccountID == target,
                  store.menuBarSummaries.map(\.id) == [target], store.menuBarSummaries.first?.percent == nil else {
                print("FAIL: unavailable selection replaced by another account")
                throw CodexFailure.invalidResponse
            }
            try "success".write(to: configs[index].home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        }
        print("PASS: selected account survives queued startup and failed default or additional lookup")
        print("PASS: three profiles, max concurrency 2, duplicate rejection, email defaults, alias/email separation, failure isolation, in-flight removal, registry reload")
    }

}
