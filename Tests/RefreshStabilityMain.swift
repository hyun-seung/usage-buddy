import AppKit
import Darwin

// A standalone soak test. Only the synthetic peer and temporary profile homes are used.
@main
struct RefreshStabilityChecks {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
    struct Metrics: Decodable {
        let overlap: Bool
        let max: Int
    }
    @MainActor
    final class SleepTrace {
        var beforeSleep: [Int]?
        var beforeWake: [Int]?
        var paused = false
        var wokeAt: ContinuousClock.Instant?
    }
    static func check(_ value: Bool, _ message: String) throws {
        if !value { throw Failure(message) }
    }
    static func descriptorCount() -> Int {
        (0..<getdtablesize()).reduce(0) { $0 + (fcntl($1, F_GETFD) == -1 ? 0 : 1) }
    }
    @MainActor
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        let mode = CommandLine.arguments.dropFirst().first
        if mode == "--watch-wake" || mode == "--app-notifications" {
            startWorkspaceApp()
        }
        await execute()
    }
    // Match the menu app's AppKit event loop without taking focus or opening windows.
    @MainActor
    final class ProbeDelegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            Task { @MainActor in
                await RefreshStabilityChecks.execute()
                exit(0)
            }
        }
    }
    @MainActor
    static func startWorkspaceApp() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let delegate = ProbeDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
        exit(1)
    }
    @MainActor
    static func execute() async {
        do { try await run() }
        catch { print("FAIL: \(error)"); exit(1) }
    }
    @MainActor
    static func run() async throws {
        let args = CommandLine.arguments
        let count: Int
        let notificationTest = args.count == 2 && ["--notifications", "--app-notifications", "--watch-wake"].contains(args[1])
        if notificationTest || (args.count == 2 && args[1] == "--recovery") {
            count = 1
        } else if args.count == 3, let n = Int(args[2]),
                  (args[1] == "--minutes" && (3...1440).contains(n)) ||
                  (args[1] == "--cycles" && (1...1000).contains(n)) {
            count = n
        } else {
            throw Failure("use --notifications, --app-notifications, --watch-wake, --recovery, --minutes 3...1440 or --cycles 1...1000")
        }
        let fm = FileManager.default
        let suite = "dev.usagebuddy.stability.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? fm.removeItem(at: root)
        }
        let executable = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Tests/FakeCodex.py")
        let metricsURL = root.appendingPathComponent("metrics.json")
        func metrics() throws -> Metrics { try JSONDecoder().decode(Metrics.self, from: Data(contentsOf: metricsURL)) }
        let homes = (0..<3).map { root.appendingPathComponent("profile-\($0)") }
        func scenario(_ index: Int, _ value: String) throws {
            try value.write(to: homes[index].appendingPathComponent("scenario"), atomically: true, encoding: .utf8)
        }
        for (i, home) in homes.enumerated() {
            try fm.createDirectory(at: home, withIntermediateDirectories: false)
            let claims = try JSONSerialization.data(withJSONObject: ["sub": "subject-\(i)", "email": "sample\(i)@example.test"])
            let jwt = "fixture." + claims.base64EncodedString().replacingOccurrences(of: "=", with: "") + ".fixture"
            let auth = try JSONSerialization.data(withJSONObject: ["tokens": ["account_id": "workspace-\(i)", "id_token": jwt]])
            try auth.write(to: home.appendingPathComponent("auth.json"))
            try metricsURL.path.write(to: home.appendingPathComponent("metrics-path"), atomically: true, encoding: .utf8)
            try scenario(i, "success")
        }
        let config = CodexConfiguration(executable: executable, home: homes[0], timeout: 6)
        let store = UsageStore(defaults: defaults, configuration: config, discoveryHome: root)
        let profiles = try homes.map { try ProfileDiscovery.candidate(home: $0, source: "Fixture") }
        for candidate in profiles.dropFirst() { try check(store.addProfile(candidate), "profile registration") }
        var snapshots = [String: [Date]]()
        store.onFreshSnapshot = { account, date in snapshots[account.id, default: []].append(date) }
        func totals() -> [Int] { profiles.map { snapshots[$0.id]?.count ?? 0 } }
        func settle() async throws {
            let deadline = ContinuousClock.now + .seconds(16)
            while store.isRefreshing && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            try check(!store.isRefreshing, "refresh stalled")
            let measured = try metrics()
            try check(!measured.overlap && (1...2).contains(measured.max), "concurrent profile or global limit")
            for home in homes {
                let fd = open(home.appendingPathComponent("running.lock").path, O_RDONLY)
                guard fd >= 0 else { throw Failure("missing profile lock") }
                defer { close(fd) }
                try check(flock(fd, LOCK_EX | LOCK_NB) == 0, "CLI still running")
            }
        }
        func checkPaused() throws {
            try check(!store.canRefresh && store.connectionDiagnostics().allSatisfy {
                $0.phase == .paused && !$0.canRetry && $0.nextAttemptAt == nil
            }, "suspension left a timer or retry enabled")
        }
        // Hold both RPC slots until the test explicitly suspends the store.
        func interruptInFlight(wakeImmediately: Bool) async throws {
            let before = totals()
            let markers = homes.prefix(2).map { $0.appendingPathComponent("started") }
            for i in 0..<2 {
                try scenario(i, "timeout")
                if fm.fileExists(atPath: markers[i].path) { try fm.removeItem(at: markers[i]) }
            }
            store.refreshManually()
            let deadline = ContinuousClock.now + .seconds(4)
            while !markers.allSatisfy({ fm.fileExists(atPath: $0.path) }) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try check(markers.allSatisfy { fm.fileExists(atPath: $0.path) }, "mock peers did not start")
            try check(store.connectionDiagnostics().map(\.phase) == [.refreshing, .refreshing, .queued], "expected two active, one queued")
            for i in 0..<2 { try scenario(i, "success") }
            store.pause()
            try checkPaused()
            try check(store.refreshActionResult?.interrupted == true, "cancelled refresh reported completion")
            if !wakeImmediately {
                try await settle()
                try check(totals() == before && store.accounts.count == 3, "cancelled response replaced snapshot")
            }
            store.resume()
            try await settle()
            try check(totals() == before.map { $0 + 1 }, "in-flight cancellation lost or duplicated a wake refresh")
            try check(store.connectionDiagnostics().allSatisfy { $0.phase == .healthy && $0.failureCount == 0 }, "cancelled request entered backoff")
        }
        let start = ContinuousClock.now
        do {
            store.start()
            try await settle()
            try check(totals() == [1,1,1], "initial refresh")
            // Establish the workspace connection before sampling process descriptors.
            let workspace = args[1] == "--watch-wake" ? NSWorkspace.shared.notificationCenter : nil
            let initialFD = descriptorCount()
            store.select(profiles[2].id)
            store.setMenuBarMode(.selected)
            if notificationTest {
                let live = workspace != nil
                let center = workspace ?? NotificationCenter()
                let trace = SleepTrace()
                let observer = WorkspaceSleepObserver(center: center, willSleep: {
                    trace.beforeSleep = totals()
                    store.pause()
                    trace.paused = (try? checkPaused()) != nil
                    print("willSleep received")
                }, didWake: {
                    trace.beforeWake = totals()
                    trace.wokeAt = .now
                    store.resume()
                    print("didWake received")
                })
                defer { observer.stop() }
                if live {
                    print("READY: waiting for system sleep and wake (up to 180 seconds awake)")
                    let deadline = SuspendingClock.now + .seconds(180)
                    while trace.wokeAt == nil && SuspendingClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                } else {
                    // Synthetic events stay on the private test center.
                    center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
                    try check(trace.beforeSleep == nil && store.canRefresh, "display sleep paused system refresh")
                    center.post(name: NSWorkspace.willSleepNotification, object: nil)
                    try checkPaused()
                    center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
                    try checkPaused()
                    center.post(name: NSWorkspace.didWakeNotification, object: nil)
                }
                guard let before = trace.beforeSleep, let wake = trace.wokeAt else {
                    throw Failure("incomplete notification pair: sleep=\(trace.beforeSleep != nil), wake=\(trace.beforeWake != nil)")
                }
                try check(trace.paused && trace.beforeWake == before, "refresh continued during sleep")
                try await settle()
                try check(totals() == before.map { $0 + 1 }, "expected one refresh per account on wake")
                try check(store.connectionDiagnostics().allSatisfy { $0.phase == .healthy && $0.nextAttemptAt != nil },
                          "wake did not restore scheduled refresh")
                print("PASS: wake refresh completed in \(wake.duration(to: .now))")
                observer.stop()
                store.pause()
                if !live {
                    center.post(name: NSWorkspace.didWakeNotification, object: nil)
                    try checkPaused()
                    try check(!store.isRefreshing, "late wake restarted shutdown")
                }
            } else if args[1] == "--minutes" {
                try scenario(2, "rate-limit")
                store.retryConnection(store.registeredProfiles[1].id)
                try await settle()
                let failure = store.connectionDiagnostics()[2]
                guard let retry = failure.nextAttemptAt, let attempted = failure.lastAttemptAt else { throw Failure("no retry deadline") }
                try check(failure.retainsSnapshot && retry.timeIntervalSince(attempted) >= 90, "Retry-After not honored")
                try scenario(2, "success")
                store.pause()
                try checkPaused()
                try await Task.sleep(for: .seconds(62))
                try check(totals() == [1,1,1] && !store.isRefreshing, "poll during pause")
                store.resume()
                try await settle()
                try check(totals() == [2,2,1] && store.connectionDiagnostics()[2].lastAttemptAt == attempted, "wake bypassed backoff")
                print("PASS: 62s pause crossed refresh deadline, wake retained Retry-After")
                let end = start + .seconds(count * 60)
                while ContinuousClock.now < end {
                    try await Task.sleep(for: .seconds(5))
                    let state = store.connectionDiagnostics()
                    for row in state {
                        if let next = row.nextAttemptAt { try check(next.timeIntervalSinceNow > -10, "missed retry or refresh") }
                        try check(row.phase != .stale, "stale profile")
                    }
                }
                try await settle()
                for (i, profile) in profiles.enumerated() {
                    let dates = snapshots[profile.id] ?? []
                    let gaps = zip(dates.dropFirst(), dates).map { $0.timeIntervalSince($1) }
                    // Each interval starts after the preceding response, so RPC time accumulates.
                    guard let last = dates.last, !gaps.isEmpty else { throw Failure("automatic timer never fired") }
                    try check(Date().timeIntervalSince(last) < 75 && gaps.allSatisfy { $0 >= 59 }, "missing or duplicate timer")
                    try check(gaps.dropFirst().allSatisfy { $0 < 75 }, "automatic cadence drift")
                    if i == 2 {
                        let drift = dates[1].timeIntervalSince(retry)
                        try check((-0.1...10).contains(drift), "retry outside expected time")
                    }
                    print("profile \(i+1): \(dates.count) snapshots, first gap \(Int(gaps[0]))s, subsequent max \(Int(gaps.dropFirst().max() ?? 0))s")
                }
            } else if args[1] == "--recovery" {
                // One account's cooldown ends during sleep. Another times out on wake.
                try scenario(0, "broken")
                store.retryConnection("default")
                try await settle()
                guard let retry = store.connectionDiagnostics()[0].nextAttemptAt,
                      store.connectionDiagnostics()[0].phase == .failed else { throw Failure("no cooldown") }
                store.pause()
                try scenario(0, "success")
                try scenario(2, "timeout")
                try await Task.sleep(for: .seconds(retry.timeIntervalSinceNow + 1))
                try checkPaused()
                try check(totals() == [1,1,1], "retry while suspended")
                store.resume()
                try await settle()
                let failed = store.connectionDiagnostics()[2]
                try check(totals() == [2,2,1] && failed.reason == CodexFailure.timeout.message,
                          "expired cooldown or timeout on wake")
                try check(failed.retainsSnapshot && failed.lastSuccessAt == snapshots[profiles[2].id]?.last &&
                          store.menuBarSummaries.map(\.id) == [profiles[2].id], "lost last value or selected account")
                guard let next = failed.nextAttemptAt else { throw Failure("no automatic retry") }
                try scenario(2, "success")
                let deadline = ContinuousClock.now + .seconds(45)
                while totals()[2] == 1 && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await settle()
                guard let recovered = store.connectionDiagnostics()[2].lastAttemptAt else { throw Failure("no retry") }
                try check(totals() == [2,2,2] && (-0.1...10).contains(recovered.timeIntervalSince(next)),
                          "early, missing or delayed automatic retry")
                try check(store.connectionDiagnostics().allSatisfy {
                    $0.phase == .healthy && $0.failureCount == 0 && $0.nextAttemptAt != nil
                }, "recovery did not reset failure state or rearm timer")
                print("PASS: expired cooldown, wake timeout, retained snapshot, automatic recovery")
            } else {
                try await interruptInFlight(wakeImmediately: false)
                try await interruptInFlight(wakeImmediately: true)
                print("PASS: running and queued work cancelled, immediate and delayed wake")
                for cycle in 1...count {
                    let before = totals()
                    store.pause()
                    try checkPaused()
                    store.refreshManually()
                    store.refresh()
                    try check(!store.isRefreshing, "manual bypassed pause")
                    store.resume()
                    store.refresh()
                    store.refreshManually()
                    try await settle()
                    try check(totals() == before.map { $0 + 1 }, "missing or duplicate request at cycle \(cycle)")
                    try check(store.menuBarSummaries.map(\.id) == [profiles[2].id], "selection changed")
                    try check(store.connectionDiagnostics().allSatisfy { $0.phase == .healthy && $0.nextAttemptAt != nil }, "timer not rearmed")
                    if cycle % 25 == 0 { print("cycles=\(cycle) snapshots=\(totals()) openFD=\(descriptorCount())") }
                }
            }
            let beforeShutdown = totals()
            if args[1] == "--cycles" {
                try scenario(0, "timeout")
                let marker = homes[0].appendingPathComponent("started")
                try fm.removeItem(at: marker)
                store.refresh()
                let deadline = ContinuousClock.now + .seconds(4)
                while !fm.fileExists(atPath: marker.path) && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(10))
                }
                try check(fm.fileExists(atPath: marker.path), "no active peer for shutdown")
            }
            await store.shutdown()
            try check(totals()[0] == beforeShutdown[0], "shutdown accepted a late response")
            let finalFD = descriptorCount()
            try check(finalFD <= initialFD + 4, "file descriptors increased: \(initialFD) -> \(finalFD)")
            try checkPaused()
            try await settle()
            let measured = try metrics()
            try check(!store.isRefreshing && !measured.overlap, "shutdown left active requests")
            print("PASS: \(totals()) snapshots maxActive=\(measured.max) openFD=\(initialFD)->\(finalFD) elapsed=\(start.duration(to: .now))")
        } catch {
            await store.shutdown()
            throw error
        }
    }
}
