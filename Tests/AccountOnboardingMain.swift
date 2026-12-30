import Foundation
import Darwin

@main
struct AccountOnboardingTests {
    @MainActor
    static func main() async throws {
        var count = 0
        func expect(_ condition: @autoclosure () throws -> Bool, _ name: String) throws {
            count += 1
            guard try condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("usagebuddy-onboarding-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "dev.usagebuddy.onboarding.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func writeAuth(_ home: URL, identity: String) throws {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let claims = try JSONSerialization.data(withJSONObject: ["sub": identity, "email": identity + "@example.test"])
            let token = "header." + claims.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".signature"
            let data = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": identity, "id_token": token]])
            try data.write(to: home.appendingPathComponent("auth.json"))
        }
        let existing = root.appendingPathComponent("existing")
        try writeAuth(existing, identity: "existing")
        let authBefore = try Data(contentsOf: existing.appendingPathComponent("auth.json"))
        let fake = root.appendingPathComponent("login-success.py")
        let code = #"""
#!/usr/bin/python3
import os, sys, json, base64, signal, time
from pathlib import Path
home=Path(os.environ['CODEX_HOME'])
assert sys.argv[1]=='login'
assert 'cli_auth_credentials_store="file"' in sys.argv
assert 'OPENAI_API_KEY' not in os.environ
assert 'OPENAI_BASE_URL' not in os.environ
mode=Path(sys.argv[0]).stem
(home/'pid').write_text(str(os.getpid()))
if mode=='pending':
 signal.signal(signal.SIGTERM,signal.SIG_IGN)
 time.sleep(20)
if mode=='failed':sys.exit(3)
if mode=='invalid':sys.exit(0)
payload=base64.urlsafe_b64encode(json.dumps({'sub':'managed','email':'managed@example.test'}).encode()).decode().rstrip('=')
(home/'auth.json').write_text(json.dumps({'tokens':{'account_id':'managed','id_token':'header.'+payload+'.signature'}}))
print('synthetic-login-output-must-be-discarded')
"""#
        try code.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let base = CodexConfiguration(executable: fake, home: existing, timeout: 3)
        let store = UsageStore(defaults: defaults, configuration: base, discoveryHome: root)
        let candidate = try ProfileDiscovery.candidate(home: existing, source: "Fixture")
        try expect(store.connectedAccounts.count == 1 && store.connectedAccounts[0].email == "existing@example.test", "default identity shown before first fetch")
        store.setMenuBarVisible(false, for: candidate.id)
        try expect(!store.isMenuBarVisible(candidate.id) && store.menuBarSummaries.isEmpty, "display can be disabled before first snapshot")
        store.removeProfile("default")
        try expect(store.connectedAccounts.isEmpty && store.preferences.defaultProfileDisconnected, "default connection removable without logout")
        try expect(try Data(contentsOf: existing.appendingPathComponent("auth.json")) == authBefore, "disconnect never changes imported credentials")
        let restored = UsageStore(defaults: defaults, configuration: base, discoveryHome: root)
        try expect(restored.connectedAccounts.isEmpty && !restored.isRegistered(candidate), "default disconnect survives restart")
        try expect(restored.addProfile(candidate) && !restored.preferences.defaultProfileDisconnected && restored.connectedAccounts.count == 1, "discovered default can be reconnected")
        try expect(!restored.isMenuBarVisible(candidate.id), "reconnecting preserves menu visibility choice")
        let managedRoot = root.appendingPathComponent("managed")
        let login = AccountLoginController(configuration: base, root: managedRoot)
        try expect(!FileManager.default.fileExists(atPath: managedRoot.path), "opening controller never creates profile or starts login")
        func settle(_ controller: AccountLoginController) async throws {
            let end = Date().addingTimeInterval(5)
            while controller.isWorking && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
            try expect(!controller.isWorking, "login finishes")
        }
        setenv("OPENAI_API_KEY", "synthetic-fixture", 1)
        setenv("OPENAI_BASE_URL", "https://example.test", 1)
        login.start(store: restored)
        login.start(store: restored)
        try await settle(login)
        try expect(restored.registeredProfiles.count == 1 && restored.connectedAccounts.count == 2, "one isolated browser login becomes one registered account")
        let children = try FileManager.default.contentsOfDirectory(at: managedRoot, includingPropertiesForKeys: nil)
        try expect(children.count == 1 && children[0] != existing, "new login uses a fresh app-owned directory")
        let mode = try FileManager.default.attributesOfItem(atPath: children[0].path)[.posixPermissions] as! NSNumber
        try expect(mode.intValue & 0o777 == 0o700, "managed directory private to user")
        try expect(try Data(contentsOf: existing.appendingPathComponent("auth.json")) == authBefore, "new login preserves original CLI credentials")
        login.start(store: restored)
        try await settle(login)
        try expect(restored.registeredProfiles.count == 1 && (try FileManager.default.contentsOfDirectory(at: managedRoot, includingPropertiesForKeys: nil)).count == 1, "duplicate login attempt discarded without deleting existing profile")
        let previewRoot = root.appendingPathComponent("preview")
        let preview = AccountLoginController(configuration: nil, root: previewRoot)
        preview.start(store: restored)
        try expect(!preview.canStart && !FileManager.default.fileExists(atPath: previewRoot.path), "preview cannot launch login or create credentials")
        for scenario in ["pending", "failed", "invalid"] {
            let exe = root.appendingPathComponent(scenario + ".py")
            try code.write(to: exe, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
            let home = root.appendingPathComponent(scenario + "-home")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let config = CodexConfiguration(executable: exe, home: home, timeout: scenario == "pending" ? 1 : 3)
            do {
                _ = try await CodexLoginClient().login(configuration: config)
                try expect(false, "unsuccessful login rejected")
            } catch {
                try expect((error as? CodexFailure) == (scenario == "pending" ? .timeout : .authentication), "fixed failure classification")
            }
            let pid = Int32(try String(contentsOf: home.appendingPathComponent("pid"), encoding: .utf8))!
            try expect(Darwin.kill(pid, 0) != 0, "login child reaped before returning")
        }
        let pendingExe = root.appendingPathComponent("pending.py")
        let cancelRoot = root.appendingPathComponent("cancelled")
        let cancelConfig = CodexConfiguration(executable: pendingExe, home: existing, timeout: 3)
        let cancelling = AccountLoginController(configuration: cancelConfig, root: cancelRoot)
        cancelling.start(store: restored)
        try await Task.sleep(for: .milliseconds(100))
        await cancelling.shutdown()
        try expect(!cancelling.isWorking && (try FileManager.default.contentsOfDirectory(at: cancelRoot, includingPropertiesForKeys: nil)).isEmpty, "cancel reaps child and cleans only newly created directory")
        let importedProfile = restored.registeredProfiles[0]
        restored.removeProfile(importedProfile.id)
        try expect(FileManager.default.fileExists(atPath: children[0].appendingPathComponent("auth.json").path), "disconnect preserves managed credentials for easy re-add")
        let ownedHome = root.appendingPathComponent("discovery/Library/Application Support/UsageBuddy/Profiles/one")
        try writeAuth(ownedHome, identity: "owned")
        let discovered = ProfileDiscovery.discover(base: base, userHome: root.appendingPathComponent("discovery"))
        try expect(discovered.contains(where: { $0.home.path == ownedHome.resolvingSymlinksInPath().standardizedFileURL.path && $0.source == "UsageBuddy 로그인" }), "app-owned login rediscovered without folder picker")
        let discoveryHome = root.appendingPathComponent("discovery")
        let switched = UsageStore(defaults: defaults, configuration: base, discoveryHome: discoveryHome)
        let original = discovered.first { $0.source == "UsageBuddy 로그인" }!
        try expect(switched.addProfile(original), "connect original secondary account")
        let previous = switched.registeredProfiles[0]
        switched.setMenuBarVisible(false, for: original.id)
        try writeAuth(ownedHome, identity: "replacement")
        switched.refreshCandidates()
        let incoming = switched.candidates.first { $0.source == "UsageBuddy 로그인" }!
        try expect(switched.conflictingProfile(for: incoming) == previous, "rediscovery requests replacement")
        try expect(!switched.addProfile(incoming) && switched.registeredProfiles == [previous], "no implicit replacement")
        try writeAuth(ownedHome, identity: "changed-again")
        try expect(!switched.addProfile(incoming, replacing: previous), "login changed during confirmation")
        try writeAuth(ownedHome, identity: "replacement")
        let bytes = try Data(contentsOf: ownedHome.appendingPathComponent("auth.json"))
        let fromFolder = switched.candidateForFolder(ownedHome)!
        try expect(switched.conflictingProfile(for: fromFolder) == previous, "manual folder uses same confirmation")
        try expect(switched.addProfile(fromFolder, replacing: previous), "confirmed replacement succeeds")
        let replacement = switched.registeredProfiles[0]
        try expect(switched.registeredProfiles.count == 1 && replacement.expectedAccountID == incoming.id &&
                   replacement.id != previous.id && switched.connectedAccounts.count == 2, "one fresh connection per path")
        try expect(switched.isMenuBarVisible(incoming.id) && !switched.isMenuBarVisible(original.id), "no transfer of visibility")
        try expect(try Data(contentsOf: ownedHome.appendingPathComponent("auth.json")) == bytes, "replacing never changes credentials")
        let restarted = UsageStore(defaults: defaults, configuration: base, discoveryHome: discoveryHome)
        try expect(restarted.registeredProfiles == [replacement] && restarted.isRegistered(incoming), "replacement survives restart")
        var legacy = switched.preferences
        legacy.profiles = [previous, replacement]
        defaults.set(try JSONEncoder().encode(legacy), forKey: "preferences.v1")
        let recovered = UsageStore(defaults: defaults, configuration: base, discoveryHome: discoveryHome)
        try expect(recovered.registeredProfiles == [replacement], "legacy duplicate prefers registered current login")
        try writeAuth(ownedHome, identity: "unregistered")
        let unknown = UsageStore(defaults: defaults, configuration: base, discoveryHome: discoveryHome)
        try expect(unknown.registeredProfiles == [previous], "unknown login is never adopted on restart")
        print("PASS: \(count) account onboarding checks (synthetic login; no real browser/auth changes)")
    }
}
