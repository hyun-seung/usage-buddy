import Foundation
import Darwin

@main
struct RefreshFeedbackTests {
    @MainActor
    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("usagebuddy-refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "dev.usagebuddy.refresh-feedback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let executable = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Tests/FakeCodex.py")
        func prepare(_ name: String, scenario: String) throws -> CodexConfiguration {
            let home = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let claims = try JSONSerialization.data(withJSONObject: ["sub": name, "email": name + "@example.test"])
            let token = "header." + claims.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".signature"
            let auth = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": name, "id_token": token]])
            try auth.write(to: home.appendingPathComponent("auth.json"))
            try scenario.write(to: home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
            return CodexConfiguration(executable: executable, home: home, timeout: 4)
        }
        func settle(_ store: UsageStore) async throws {
            let end = Date().addingTimeInterval(6)
            while store.isRefreshing && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
            expect(!store.isRefreshing, "refresh finishes")
        }
        let demo = UsageStore(defaults: defaults)
        demo.refreshManually()
        expect(demo.isRefreshing && demo.refreshPresentation().title == "갱신 중…" && demo.refreshActionResult == nil, "manual click immediately publishes loading")
        demo.refreshManually()
        try await settle(demo)
        expect(demo.refreshActionResult?.succeeded == 1 && demo.refreshPresentation().title == "갱신 완료", "demo refresh records success without fabricated quota")
        expect(demo.accounts[0].limits[0].usedPercent == 32, "demo refresh leaves sample quota unchanged")
        let finished = demo.refreshActionResult!.finishedAt
        expect(demo.refreshPresentation(now: finished.addingTimeInterval(11)).title.contains("갱신") && demo.refreshPresentation(now: finished.addingTimeInterval(11)).symbol == "checkmark.circle", "completed feedback gives way to last update time")
        demo.refreshManually()
        demo.pause()
        expect(demo.refreshActionResult?.interrupted == true && demo.refreshPresentation().title == "갱신 일시 정지", "sleep cancels manual operation without claiming success")
        await demo.shutdown()
        let base = try prepare("primary", scenario: "success")
        let other = try prepare("other", scenario: "success")
        let store = UsageStore(defaults: defaults, configuration: base, discoveryHome: root)
        defer { store.stop() }
        let candidate = try ProfileDiscovery.candidate(home: other.home, source: "Fixture")
        expect(store.addProfile(candidate), "second fixture connected")
        store.start()
        expect(store.refreshPresentation().title == "갱신 중…" && store.refreshHelp().contains("기다려"), "automatic work exposes progress and explains disabled action")
        store.refreshManually()
        try await settle(store)
        expect(store.refreshActionResult == nil, "click during existing automatic refresh does not invent new completion")
        store.refreshManually()
        expect(store.isRefreshing, "manual network refresh starts immediately")
        store.refreshManually()
        try await settle(store)
        expect(store.refreshActionResult?.succeeded == 2 && store.refreshActionResult?.failed == 0 && store.refreshActionResult?.skipped == 0, "all-account success and repeated click suppression")
        try "broken".write(to: other.home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store.refreshManually()
        try await settle(store)
        expect(store.refreshActionResult?.succeeded == 1 && store.refreshActionResult?.failed == 1 && store.refreshPresentation().needsAttention, "partial failure not reported as complete success")
        expect(store.accounts.count == 2 && store.accountWarning(for: store.accounts.first(where: { $0.email == "other@example.test" })!) != nil, "last normal data preserved with warning")
        store.refreshManually()
        try await settle(store)
        expect(store.refreshActionResult?.succeeded == 1 && store.refreshActionResult?.skipped == 1 && store.refreshActionResult?.needsAttention == true, "blocked profile reported as waiting and never bypassed")
        try "rate-limit".write(to: base.home.appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        store.refreshManually()
        try await settle(store)
        expect(store.refreshActionResult?.failed == 1 && store.refreshActionResult?.succeeded == 0, "full failure has failure feedback")
        expect(!store.canRefresh && store.refreshHelp().contains("초 후"), "cooldown explains why retry disabled")
        let result = store.refreshActionResult!.finishedAt
        expect(store.refreshPresentation(now: result.addingTimeInterval(11)).title.contains("초 후 재시도"), "cooldown countdown shown after result feedback")
        let previous = store.refreshActionResult!.finishedAt
        store.refreshManually()
        expect(!store.isRefreshing && store.refreshActionResult?.finishedAt == previous, "unavailable action does not erase result or start process")
        store.refreshCandidates()
        expect(store.accountMessage?.contains("계정 검색 완료") == true, "discovery action reports completion")
        for item in store.registeredProfiles { store.removeProfile(item.id) }
        store.removeProfile("default")
        expect(store.refreshHelp().contains("계정을 연결") && store.refreshPresentation().title == "갱신 실패 · 진단 확인", "recent result remains briefly after disconnect")
        expect(store.refreshPresentation(now: result.addingTimeInterval(11)).title == "계정 연결 필요", "empty connection guides to account setup")
        await store.shutdown()
        let cancelSuite = suite + ".cancel"
        let cancelDefaults = UserDefaults(suiteName: cancelSuite)!
        defer { cancelDefaults.removePersistentDomain(forName: cancelSuite) }
        let config = try prepare("cancel", scenario: "timeout")
        let cancelling = UsageStore(defaults: cancelDefaults, configuration: config, discoveryHome: root)
        cancelling.refreshManually()
        expect(cancelling.isRefreshing, "cancellable refresh running")
        cancelling.removeProfile("default")
        try await settle(cancelling)
        expect(cancelling.refreshActionResult?.succeeded == 0 && cancelling.refreshActionResult?.failed == 1, "removing in-flight connection cannot report successful refresh")
        await cancelling.shutdown()
        print("PASS: \(count) refresh feedback checks (synthetic CLI; no real accounts changed)")
    }
}
