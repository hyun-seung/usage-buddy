import Foundation
import Darwin

@main
struct ConnectionDiagnosticsTests {
    @MainActor
    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("usagebuddy-diagnostics-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "dev.usagebuddy.diagnostics.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let executable = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Tests/FakeCodex.py")
        func prepare(_ scenario: String, identity: String = "default") throws -> CodexConfiguration {
            let home = root.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let claims = try JSONSerialization.data(withJSONObject: ["sub": identity, "email": "fixture@example.test"])
            let token = "header." + claims.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".signature"
            let auth = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": identity, "id_token": token]])
            try auth.write(to: home.appendingPathComponent("auth.json"))
            try scenario.write(to: home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            return CodexConfiguration(executable: executable, home: home, timeout: scenario == "timeout" ? 0.4 : 3)
        }
        func settle(_ store: UsageStore) async throws {
            let deadline = Date().addingTimeInterval(5)
            while store.isRefreshing && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            expect(!store.isRefreshing, "query finishes")
        }
        let configuration = try prepare("success")
        let store = UsageStore(defaults: defaults, configuration: configuration)
        defer { store.stop() }
        let waiting = store.connectionDiagnostics()[0]
        expect(waiting.phase == .waiting && waiting.lastAttemptAt == nil && waiting.canRetry, "unqueried profile visible")
        store.start()
        expect(store.connectionDiagnostics()[0].phase == .refreshing && !store.canRetryConnection("default"), "inflight cannot duplicate query")
        store.retryConnection("default")
        try await settle(store)
        let healthy = store.connectionDiagnostics()[0]
        expect(healthy.phase == .healthy && healthy.lastAttemptAt != nil && healthy.lastSuccessAt != nil, "success timestamps and health")
        expect(healthy.nextAttemptAt! > Date() && healthy.canRetry, "scheduled refresh and manual retry available")
        let account = store.accounts[0]
        _ = store.rename(account.id, to: "개인")
        store.setMenuBarVisible(false, for: account.id)
        expect(store.connectionDiagnostics()[0].name == "개인" && store.connectionDiagnostics().count == 1, "aliases and hidden account remain diagnosable")
        expect(store.connectionDiagnostics(now: Date().addingTimeInterval(181))[0].phase == .stale, "old snapshot is stale")
        expect(store.connectionDiagnostics(now: Date(timeIntervalSince1970: 2000000001))[0].phase == .stale, "expired reset is stale")
        try "broken".write(to: configuration.home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store.retryConnection("default")
        try await settle(store)
        let failed = store.connectionDiagnostics()[0]
        expect(failed.phase == .failed && failed.reason == CodexFailure.invalidResponse.message && failed.retainsSnapshot, "typed failure preserves safe last values")
        expect(failed.failureCount == 1 && failed.lastSuccessAt == healthy.lastSuccessAt, "last success survives failure")
        expect(!failed.canRetry && failed.nextAttemptAt! > Date(), "backoff disables manual retry")
        let lastAttempt = failed.lastAttemptAt
        store.retryConnection("default")
        expect(!store.isRefreshing && store.connectionDiagnostics()[0].lastAttemptAt == lastAttempt, "manual action cannot bypass backoff")
        expect(store.canRetryConnection("default", now: failed.nextAttemptAt!.addingTimeInterval(1)), "retry becomes eligible after wait")
        store.pause()
        expect(store.connectionDiagnostics()[0].phase == .paused && store.connectionDiagnostics()[0].nextAttemptAt == nil && !store.canRetryConnection("default"), "pause clears scheduled time and disables retry")
        store.resume()
        expect(store.connectionDiagnostics()[0].nextAttemptAt != nil && !store.isRefreshing, "wake retains failure backoff")
        await store.shutdown()
        for (scenario, expected) in [("rate-limit", CodexFailure.rateLimited(retryAfter: 90)), ("timeout", .timeout), ("changed", .identityChanged), ("auth", .authentication), ("missing", .missingCLI), ("pro-empty", nil)] {
            var config = try prepare(scenario)
            if scenario == "auth" { try FileManager.default.removeItem(at: config.home.appendingPathComponent("auth.json")) }
            if scenario == "missing" { config = CodexConfiguration(executable: root.appendingPathComponent("absent-codex"), home: config.home, timeout: 1) }
            let isolatedSuite = suite + "." + scenario
            let isolatedDefaults = UserDefaults(suiteName: isolatedSuite)!
            defer { isolatedDefaults.removePersistentDomain(forName: isolatedSuite) }
            let failedStore = UsageStore(defaults: isolatedDefaults, configuration: config)
            failedStore.start()
            try await settle(failedStore)
            let item = failedStore.connectionDiagnostics()[0]
            if let expected {
                expect(item.phase == .failed && item.reason == expected.message && item.guidance == expected.diagnosticGuidance, "failure classification \(scenario)")
                expect(item.lastSuccessAt == nil && !item.retainsSnapshot && failedStore.accounts.isEmpty, "failure without account stays visible \(scenario)")
                if scenario == "rate-limit" { expect(item.nextAttemptAt!.timeIntervalSinceNow >= 89, "server retry-after preserved") }
            } else {
                expect(item.phase == .healthy && item.guidance.contains("제공된 한도 구간이 없습니다"), "empty limits do not imply connection failure or unlimited")
            }
            await failedStore.shutdown()
        }
        let primary = try prepare("success", identity: "one")
        let other = try prepare("success", identity: "two")
        let multi = UsageStore(defaults: defaults, configuration: primary)
        let candidate = try ProfileDiscovery.candidate(home: other.home, source: "Fixture")
        expect(multi.addProfile(candidate), "second profile added")
        multi.start()
        try await settle(multi)
        expect(multi.menuBarSummaries.count == 2, "both connections initially distinct")
        expect(multi.rename(candidate.id, to: "Work"), "secondary has a user alias")
        // Simulate the default CLI switching to the same identity as the added profile.
        try Data(contentsOf: other.home.appendingPathComponent("auth.json")).write(to: primary.home.appendingPathComponent("auth.json"))
        multi.retryConnection("default")
        try await settle(multi)
        expect(multi.connectionDiagnostics().count == 2 && multi.connectionDiagnostics().contains(where: { $0.phase == .duplicate }), "duplicate identity still has its own diagnostic entry")
        for _ in 0..<2 {
            let summaries = multi.menuBarSummaries
            expect(summaries.count == 1 && summaries[0].id == candidate.id && summaries[0].percent == 75 &&
                   summaries[0].warning == nil && summaries[0].name == "Work", "duplicate placeholder cannot shadow healthy usage")
            expect(multi.orderedAccounts.count == 1 && multi.summaryPercent == summaries[0].percent,
                   "popover and menu agree after default switches to existing profile")
            multi.refresh()
            try await settle(multi)
        }
        let profileID = multi.registeredProfiles[0].id
        multi.removeProfile(profileID)
        expect(multi.connectionDiagnostics().count == 1 && !multi.canRetryConnection(profileID), "removed profile cannot be diagnosed or retried")
        multi.retryConnection("default")
        try await settle(multi)
        expect(multi.menuBarSummaries.first?.percent == 75 && multi.connectionDiagnostics()[0].phase == .healthy,
               "default profile resumes when duplicate removed")
        await multi.shutdown()
        expect(CodexFailure.unavailable.diagnosticGuidance.contains("특정할 수 없습니다"), "unknown cause not presented as network outage")
        print("PASS: \(count) connection diagnostic checks (synthetic CLI; real accounts untouched)")
    }
}
