import Foundation
import CryptoKit
import Darwin

@main
struct MultiLiveCheck {
    @MainActor
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        let base = CodexConfiguration.discover()
        let found = ProfileDiscovery.discover(base: base)
        guard let current = try? CredentialBinding.read(home: base.home) else { print("multi-live=FAIL current-auth"); exit(1) }
        let others = found.filter { $0.id != current.accountID }
        guard others.count == 1 else { print("multi-live=SELECTION_REQUIRED additional=\(others.count)"); exit(2) }
        let selected = others[0]
        let homes = [base.home, selected.home]
        let hashes = homes.map { (try? Data(contentsOf: $0.appendingPathComponent("auth.json"))).map { SHA256.hash(data: $0) } }
        do {
            let snapshots = try await withThrowingTaskGroup(of: CodexSnapshot.self) { group in
                for home in homes {
                    let config = CodexConfiguration(executable: base.executable, home: home, timeout: base.timeout)
                    group.addTask { try await CodexClient().fetch(configuration: config) }
                }
                var result: [CodexSnapshot] = []
                for try await snapshot in group { result.append(snapshot) }
                return result
            }
            let distinct = Set(snapshots.map(\.accountID)).count == 2
            let available = snapshots.allSatisfy { !$0.limits.isEmpty && $0.email != nil }
            let unchanged = zip(homes, hashes).allSatisfy { home, before in
                (try? Data(contentsOf: home.appendingPathComponent("auth.json"))).map { SHA256.hash(data: $0) } == before
            }
            guard distinct && available else { print("multi-live=FAIL binding-or-windows"); exit(1) }
            if CommandLine.arguments.contains("--register-existing") {
                // Explicit one-time user-requested registration. No token or email is persisted.
                let defaults = UserDefaults(suiteName: "dev.usagebuddy.app")!
                let store = UsageStore(defaults: defaults, configuration: base)
                guard store.isRegistered(selected) || store.addProfile(selected) else { print("multi-live=FAIL register"); exit(1) }
                defaults.synchronize()
                await store.shutdown()
            }
            let fiveHour = snapshots.filter { $0.limits.contains(where: { $0.windowDurationMins == 300 }) }.count
            let sevenDay = snapshots.filter { $0.limits.contains(where: { $0.windowDurationMins == 10080 }) }.count
            print("provided-windows accounts-with-5h=\(fiveHour) accounts-with-7d=\(sevenDay)")
            let plans = snapshots.allSatisfy { SubscriptionPlan.known($0.planType) != nil }
            print("multi-live=PASS accounts=2 distinct=true emails-available=true windows-available=true plans-available=\(plans) auth-files-unchanged=\(unchanged)")
        } catch let failure as BoundFailure {
            print("multi-live=FAIL category=\(failure.reason.message)")
            exit(1)
        } catch {
            print("multi-live=FAIL details-suppressed")
            exit(1)
        }
    }
}
