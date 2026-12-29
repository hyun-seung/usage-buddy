import Foundation
import Darwin

@main
struct CredentialRotationChecks {
    @MainActor
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        do { try await run() }
        catch { print("FAIL: credential rotation checks"); exit(1) }
    }
    @MainActor
    static func run() async throws {
        let fm = FileManager.default
        let suite = "dev.usagebuddy.rotation.\(UUID().uuidString)"
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        let defaults = UserDefaults(suiteName: suite)!
        let executable = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Tests/FakeCodex.py")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? fm.removeItem(at: root)
        }
        var failures = 0
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures += 1; print("FAIL: \(label)") }
        }
        func credentials(_ subject: String, revision: Int) throws -> Data {
            // Keep email and workspace identical even when the subject changes.
            let claims = try JSONSerialization.data(withJSONObject: [
                "sub": subject, "email": "same@example.test", "iat": revision
            ])
            let token = "fixture." + claims.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".fixture"
            return try JSONSerialization.data(withJSONObject: ["tokens": [
                "account_id": "sample-team", "id_token": token,
                "access_token": "fixture-only-access-\(revision)", "refresh_token": "fixture-only-refresh-\(revision)"
            ]])
        }
        func prepare(_ name: String) throws -> CodexConfiguration {
            let home = root.appendingPathComponent(name)
            try fm.createDirectory(at: home, withIntermediateDirectories: false)
            try credentials(name, revision: 1).write(to: home.appendingPathComponent("auth.json"))
            try "success".write(to: home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            return CodexConfiguration(executable: executable, home: home, timeout: 5)
        }
        func stage(_ config: CodexConfiguration, _ scenario: String, replacement: Data? = nil) throws {
            try replacement?.write(to: config.home.appendingPathComponent("next-auth"), options: .atomic)
            try scenario.write(to: config.home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        }
        func settle(_ store: UsageStore) async throws {
            let deadline = ContinuousClock.now + .seconds(8)
            while store.isRefreshing && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            guard !store.isRefreshing else { throw CodexFailure.timeout }
        }

        let changed = try credentials("different-subject", revision: 2)
        for (scenario, replacement, reason) in [
            ("rotate", changed, CodexFailure.identityChanged),
            ("switch-on-error", changed, .identityChanged),
            ("switch-at-exit", changed, .identityChanged),
            ("rotate", Data("{".utf8), .authentication)
        ] {
            let config = try prepare(UUID().uuidString)
            try stage(config, scenario, replacement: replacement)
            do {
                _ = try await CodexClient().fetch(configuration: config)
                expect(false, "\(scenario) published an unbound snapshot")
            } catch let failure as BoundFailure {
                expect(failure.identity == nil && failure.reason == reason, "\(scenario) did not isolate changed credentials")
            }
            let disk = try Data(contentsOf: config.home.appendingPathComponent("auth.json"))
            expect(disk == replacement, "\(scenario) staged file did not survive cleanup")
        }

        let primary = try prepare("primary")
        let other = try prepare("other")
        let store = UsageStore(defaults: defaults, configuration: primary, discoveryHome: root)
        let primaryID = try CredentialBinding.read(home: primary.home).accountID
        let candidate = try ProfileDiscovery.candidate(home: other.home, source: "Fixture")
        guard store.addProfile(candidate) else { throw CodexFailure.invalidResponse }
        var counts = [String: Int]()
        store.onFreshSnapshot = { account, _ in counts[account.id, default: 0] += 1 }
        store.start()
        try await settle(store)
        guard counts == [primaryID: 1, candidate.id: 1] else { throw CodexFailure.invalidResponse }
        let initial = store.accountUpdatedAt(primaryID)
        let next = try credentials("other", revision: 2)
        try stage(primary, "expired")
        try stage(other, "rotate", replacement: next)
        store.refreshManually()
        try await settle(store)
        let rows = store.connectionDiagnostics()
        expect(rows[0].reason == CodexFailure.authentication.message && rows[0].retainsSnapshot &&
               rows[0].lastSuccessAt == initial && !rows[0].canRetry, "401 should preserve known last good usage and back off")
        expect(rows[1].phase == .healthy && counts == [primaryID: 1, candidate.id: 2],
               "same-account rotation should succeed independently without an alert from stale data")
        let disk = try Data(contentsOf: other.home.appendingPathComponent("auth.json"))
        expect(disk == next, "rotation was overwritten")
        let attempt = rows[0].lastAttemptAt
        store.retryConnection("default")
        expect(!store.isRefreshing && store.connectionDiagnostics()[0].lastAttemptAt == attempt, "manual retry bypassed backoff")
        try stage(primary, "success")
        try credentials("primary", revision: 2).write(to: primary.home.appendingPathComponent("auth.json"), options: .atomic)
        try stage(other, "switch-at-exit", replacement: changed)
        store.refreshManually()
        try await settle(store)
        let switched = store.connectionDiagnostics()[1]
        expect(switched.reason == CodexFailure.identityChanged.message && !switched.retainsSnapshot &&
               switched.email == nil && store.accounts.map(\.id) == [primaryID], "previous account still visible after switch")
        expect(counts[candidate.id] == 2 && store.menuBarSummaries.first(where: { $0.id == candidate.id })?.percent == nil,
               "late result reached menu or fresh snapshot callback")
        let placeholder = store.menuBarSummaries.first(where: { $0.id == candidate.id })
        expect(placeholder?.warning == CodexFailure.identityChanged.message && placeholder?.limitLabel != "구간 미제공",
               "account change presented as missing quota")
        expect(store.connectedAccounts.last?.email == nil, "mismatched email displayed for pinned profile")
        let persisted = String(decoding: defaults.data(forKey: "preferences.v1") ?? Data(), as: UTF8.self)
        expect(!persisted.contains("fixture-only") && !persisted.contains("@example.test"), "credential data persisted")
        if CommandLine.arguments.contains("--wait-for-retry") {
            try stage(other, "success")
            guard let primaryRetry = rows[0].nextAttemptAt, let otherRetry = switched.nextAttemptAt else {
                throw CodexFailure.invalidResponse
            }
            let deadline = ContinuousClock.now + .seconds(45)
            while ContinuousClock.now < deadline {
                let state = store.connectionDiagnostics()
                if state[0].lastAttemptAt != attempt && state[1].lastAttemptAt != switched.lastAttemptAt { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await settle(store)
            let recovered = store.connectionDiagnostics()[0]
            let rejected = store.connectionDiagnostics()[1]
            expect(recovered.phase == .healthy && recovered.failureCount == 0 && counts[primaryID] == 2 &&
                   (recovered.lastAttemptAt ?? .distantPast) >= primaryRetry, "automatic recovery after rotation")
            expect(rejected.reason == CodexFailure.identityChanged.message && rejected.failureCount == 2 &&
                   (rejected.lastAttemptAt ?? .distantPast) >= otherRetry && counts == [primaryID: 2, candidate.id: 2],
                   "changed profile bypassed its identity pin")
        }
        await store.shutdown()
        // With no previous snapshot, a login failure is distinct from a successful
        // response that offers no quota windows.
        try stage(primary, "expired")
        try stage(other, "pro-empty")
        try next.write(to: other.home.appendingPathComponent("auth.json"), options: .atomic)
        let cold = UsageStore(defaults: defaults, configuration: primary, discoveryHome: root)
        cold.start()
        try await settle(cold)
        let coldSummaries = cold.menuBarSummaries
        expect(coldSummaries.first(where: { $0.id == primaryID })?.warning == CodexFailure.authentication.message,
               "first login failure presented as missing quota")
        expect(coldSummaries.first(where: { $0.id == candidate.id })?.warning == "제공된 한도 구간 없음",
               "valid empty quota response presented as a login failure")
        await cold.shutdown()
        if failures > 0 { throw CodexFailure.invalidResponse }
        print("PASS: credential rotation, expiration, account isolation and process exit")
    }
}
