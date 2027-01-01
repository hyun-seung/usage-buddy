import Foundation
import Combine
import CryptoKit
import UserNotifications

enum UsageNotificationPermission {
    case unknown, allowed, denied
}

@MainActor
protocol UsageNotificationService: AnyObject {
    func permission() async -> UsageNotificationPermission
    func requestPermission() async throws
    func send(id: String, title: String, body: String) async throws
}

@MainActor
final class SystemUsageNotificationService: NSObject, UsageNotificationService, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    override init() {
        super.init()
        center.delegate = self
    }
    func permission() async -> UsageNotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .unknown
        }
    }
    func requestPermission() async throws {
        _ = try await center.requestAuthorization(options: [.alert])
    }
    func send(id: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

struct UsageNotificationRecord: Codable {
    let cycle: Int?
    let sentAt: Date
    var thresholdAtSend: Int? = nil
}

// Store opaque keys, timestamps and the alert threshold only.
struct UsageNotificationPolicy {
    var records: [String: UsageNotificationRecord] = [:]
    static func key(accountID: String, limit: UsageLimit) -> String {
        let fields = [accountID, limit.id, limit.windowDurationMins.map(String.init) ?? "unknown"]
        let data = (try? JSONEncoder().encode(fields)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    mutating func candidate(accountID: String, limit: UsageLimit, threshold: Int, fetchedAt: Date, now: Date) -> String? {
        guard now.timeIntervalSince(fetchedAt) >= -30, now.timeIntervalSince(fetchedAt) < 180,
              let used = limit.usedPercent, used.isFinite, (0...100).contains(used),
              limit.resetsAt.map({ $0 > now }) ?? true else { return nil }
        let key = Self.key(accountID: accountID, limit: limit)
        let remaining = 100 - used
        // A response fetched before the alert cannot establish a later recovery.
        if let previous = records[key], fetchedAt < previous.sentAt { return nil }
        // A lower setting cannot prove recovery. Older records have no threshold,
        // so require recovery above the highest originally selectable threshold.
        if let previous = records[key], previous.cycle == nil || limit.resetsAt == nil,
           previous.cycle.map({ fetchedAt.timeIntervalSince1970 >= Double($0) }) ?? true,
           remaining > Double(max(previous.thresholdAtSend ?? 30, threshold)) + 5 {
            records.removeValue(forKey: key)
        }
        guard remaining <= Double(threshold) else { return nil }
        let cycle = limit.resetsAt.flatMap { Int(exactly: $0.timeIntervalSince1970.rounded()) }
        if let previous = records[key] {
            // Missing reset metadata must not turn an already notified window into a new cycle.
            guard let cycle else { return nil }
            if let last = previous.cycle {
                // Corrected reset estimates during a live cycle are not new allowances.
                guard cycle > last, fetchedAt.timeIntervalSince1970 >= Double(last) else { return nil }
            } else {
                guard let duration = limit.windowDurationMins,
                      Double(cycle) - Double(duration) * 60 > previous.sentAt.timeIntervalSince1970 else { return nil }
            }
        }
        return key
    }
    mutating func markSent(key: String, limit: UsageLimit, now: Date, threshold: Int) {
        records[key] = UsageNotificationRecord(cycle: limit.resetsAt.flatMap { Int(exactly: $0.timeIntervalSince1970.rounded()) },
                                               sentAt: now, thresholdAtSend: threshold)
        if records.count > 512 {
            records = Dictionary(uniqueKeysWithValues: records.sorted { $0.value.sentAt > $1.value.sentAt }.prefix(512).map { ($0.key, $0.value) })
        }
    }
}

struct UsageResetObservation {
    let accountID: String
    let cycle: Int
    let usedPercent: Double
    let fetchedAt: Date
    let planType: String?
}

struct UsageResetNotificationPolicy {
    // Baselines and failed-delivery candidates live only for this app session.
    var observations: [String: UsageResetObservation] = [:]
    var pending: [String: UsageResetObservation] = [:]
    var records: [String: UsageNotificationRecord] = [:]

    mutating func observe(accountID: String, planType: String?, limit: UsageLimit, fetchedAt: Date, now: Date) -> String? {
        guard now.timeIntervalSince(fetchedAt) >= -30, now.timeIntervalSince(fetchedAt) < 180,
              let used = limit.usedPercent, used.isFinite, (0...100).contains(used),
              let reset = limit.resetsAt, reset > now,
              let cycle = Int(exactly: reset.timeIntervalSince1970.rounded()) else { return nil }
        let key = UsageNotificationPolicy.key(accountID: accountID, limit: limit)
        let previous = observations[key]
        if let previous, fetchedAt < previous.fetchedAt { return nil }
        let current = UsageResetObservation(accountID: accountID, cycle: cycle, usedPercent: used, fetchedAt: fetchedAt,
                                            planType: SubscriptionPlan.known(planType))
        if let candidate = pending[key], candidate.cycle == cycle, candidate.planType == current.planType {
            observations[key] = current
            return records[key]?.cycle == cycle ? nil : key
        }
        pending.removeValue(forKey: key)
        guard previous?.fetchedAt != fetchedAt else { return nil }
        observations[key] = current
        trimObservations()
        // A clock deadline alone or a sliding reset estimate is not enough to confirm recovery.
        guard let previous, previous.planType == current.planType,
              Double(previous.cycle) <= fetchedAt.timeIntervalSince1970,
              Double(cycle) > Double(previous.cycle) + 1,
              used < previous.usedPercent,
              records[key]?.cycle != cycle else { return nil }
        pending[key] = current
        return key
    }
    mutating func markSent(key: String, limit: UsageLimit, now: Date) {
        guard let cycle = limit.resetsAt.flatMap({ Int(exactly: $0.timeIntervalSince1970.rounded()) }) else { return }
        records[key] = UsageNotificationRecord(cycle: cycle, sentAt: now)
        if pending[key]?.cycle == cycle { pending.removeValue(forKey: key) }
        if records.count > 512 {
            records = Dictionary(uniqueKeysWithValues: records.sorted { $0.value.sentAt > $1.value.sentAt }.prefix(512).map { ($0.key, $0.value) })
        }
    }
    mutating func clearSession() {
        observations.removeAll()
        pending.removeAll()
    }
    mutating func clearSession(accountID: String) {
        observations = observations.filter { $0.value.accountID != accountID }
        pending = pending.filter { $0.value.accountID != accountID }
    }
    private mutating func trimObservations() {
        if observations.count > 512 {
            observations = Dictionary(uniqueKeysWithValues: observations.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(512).map { ($0.key, $0.value) })
            pending = pending.filter { observations[$0.key] != nil }
        }
    }
}

private enum NotificationWindowScope: Equatable {
    case all
    case selected(Set<LimitSelection>)
}

@MainActor
final class UsageNotificationController: ObservableObject {
    static let thresholds = [10, 20, 30]
    @Published private(set) var enabled: Bool
    @Published private(set) var resetEnabled: Bool
    @Published private(set) var threshold: Int
    @Published private(set) var permission: UsageNotificationPermission = .unknown
    @Published private(set) var busy = false
    @Published private(set) var feedback: String?
    private let defaults: UserDefaults
    private let service: (any UsageNotificationService)?
    private var policy: UsageNotificationPolicy
    private var resetPolicy: UsageResetNotificationPolicy
    private var inFlight: Set<String> = []
    private var claudeSession: String?
    private var scopesByAccount: [String: NotificationWindowScope] = [:]
    private var mutedAccounts: Set<String> = []
    private var muteObserver: AnyCancellable?
    private static let ledgerKey = "notifications.ledger.v1"
    private static let resetLedgerKey = "notifications.resetLedger.v1"
    var canChange: Bool { service != nil }
    var canTest: Bool { (enabled || resetEnabled) && permission == .allowed && !busy && service != nil }
    var message: String {
        if service == nil { return "미리보기에서는 시스템 알림을 보내지 않습니다." }
        if let feedback { return feedback }
        if !enabled && !resetEnabled { return "원하는 알림을 켜면 macOS 알림 권한을 요청합니다." }
        switch permission {
        case .allowed: return "알림 허용됨 · 계정 설정에서 선택한 구간을 확인합니다."
        case .denied: return "알림이 차단되어 있습니다. 시스템 설정 → 알림 → UsageBuddy에서 허용해주세요."
        case .unknown: return "알림 권한을 확인해주세요."
        }
    }
    init(defaults: UserDefaults, service: (any UsageNotificationService)?) {
        self.defaults = defaults
        self.service = service
        enabled = defaults.bool(forKey: "notifications.enabled")
        resetEnabled = defaults.bool(forKey: "notifications.resetEnabled")
        let stored = defaults.integer(forKey: "notifications.threshold")
        threshold = Self.thresholds.contains(stored) ? stored : 20
        policy = UsageNotificationPolicy(records: defaults.data(forKey: Self.ledgerKey).flatMap {
            try? JSONDecoder().decode([String: UsageNotificationRecord].self, from: $0)
        } ?? [:])
        resetPolicy = UsageResetNotificationPolicy(records: defaults.data(forKey: Self.resetLedgerKey).flatMap {
            try? JSONDecoder().decode([String: UsageNotificationRecord].self, from: $0)
        } ?? [:])
    }
    func observeAccountSettings(in store: UsageStore) {
        muteObserver = store.$preferences.map(\.mutedNotificationAccountIDs).removeDuplicates().sink { [weak self] muted in
            guard let self else { return }
            // Clear the comparison baseline even if no poll occurs while muted.
            for id in self.mutedAccounts.symmetricDifference(muted) {
                self.resetPolicy.clearSession(accountID: id)
                self.scopesByAccount.removeValue(forKey: id)
            }
            self.mutedAccounts = muted
        }
    }
    func refresh() async {
        guard let service else { return }
        let current = await service.permission()
        if permission != current {
            feedback = nil
            resetPolicy.clearSession()
        }
        permission = current
    }
    func setEnabled(_ value: Bool) async { await setNotification(value, reset: false) }
    func setResetEnabled(_ value: Bool) async { await setNotification(value, reset: true) }
    private func setNotification(_ value: Bool, reset: Bool) async {
        guard let service, !busy else { return }
        busy = true
        defer { busy = false }
        feedback = nil
        if reset {
            if value != resetEnabled { resetPolicy.clearSession() }
            resetEnabled = value
            defaults.set(value, forKey: "notifications.resetEnabled")
        } else {
            enabled = value
            defaults.set(value, forKey: "notifications.enabled")
        }
        if value {
            await refresh()
            if permission == .unknown {
                do { try await service.requestPermission() }
                catch { feedback = "알림 권한을 요청하지 못했습니다. 잠시 후 다시 시도해주세요." }
            }
            await refresh()
        }
    }
    func setThreshold(_ value: Int) {
        guard Self.thresholds.contains(value) else { return }
        threshold = value
        defaults.set(value, forKey: "notifications.threshold")
    }
    func test() async {
        guard canTest, let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.send(id: "usagebuddy-test", title: "UsageBuddy 테스트 알림", body: "잔여 한도 부족이나 초기화가 확인되면 이곳에서 알려드립니다.")
            feedback = "테스트 알림을 요청했습니다. 집중 모드·배너 설정에 따라 표시가 달라질 수 있습니다."
        } catch { feedback = "테스트 알림을 보내지 못했습니다. macOS 알림 설정을 확인해주세요." }
    }
    private struct WindowAlert {
        let key: String
        let limit: UsageLimit
        let remaining: Double
        let reset: Bool
        let low: Bool

        var detail: String {
            let label = limit.label.contains("@") ? "한도" : limit.label
            let event = reset ? (low ? "초기화 후 부족" : "초기화") : "부족"
            return "\(label) \(event) · 잔여 \(QuotaPercent.text(remaining))"
        }
    }

    func receive(_ account: UsageAccount, displayName: String, fetchedAt: Date, now: Date = Date(), allowedLimits: [LimitSelection]? = nil) async {
        guard enabled || resetEnabled, !mutedAccounts.contains(account.id), let service else { return }
        await refresh()
        guard (enabled || resetEnabled), !mutedAccounts.contains(account.id), permission == .allowed else { return }
        if account.isClaude && claudeSession != account.sessionHash {
            resetPolicy.clearSession(accountID: account.id)
            claudeSession = account.sessionHash
        }
        let alertThreshold = threshold
        let scope: NotificationWindowScope = allowedLimits.map { .selected(Set($0)) } ?? .all
        if let previous = scopesByAccount[account.id], previous != scope {
            // Changing one account's scope must not create retrospective reset alerts or erase other baselines.
            resetPolicy.clearSession(accountID: account.id)
        }
        scopesByAccount[account.id] = scope
        var alerts: [WindowAlert] = []
        for limit in account.limits {
            if let allowedLimits, !allowedLimits.contains(where: { $0.matches(limit) }) { continue }
            let resetKey = resetEnabled ? resetPolicy.observe(accountID: account.id, planType: account.planType,
                limit: limit, fetchedAt: fetchedAt, now: now) : nil
            let lowKey = enabled ? policy.candidate(accountID: account.id, limit: limit,
                threshold: alertThreshold, fetchedAt: fetchedAt, now: now) : nil
            // Reserve every eligible window before the first send can suspend.
            guard let key = resetKey ?? lowKey, let used = limit.usedPercent, inFlight.insert(key).inserted else { continue }
            alerts.append(WindowAlert(key: key, limit: limit, remaining: 100 - used,
                                      reset: resetKey != nil, low: lowKey != nil))
        }
        if let first = alerts.first {
            defer { for alert in alerts { inFlight.remove(alert.key) } }
            let safeName = displayName.contains("@") ? "Codex 계정" : displayName
            let hasReset = alerts.contains { $0.reset }
            let hasLow = alerts.contains { $0.low }
            let title = hasReset ? (hasLow ? "한도 초기화 및 잔여 부족" : "한도 초기화 확인") : "잔여 한도 부족"
            let singleID = (first.reset ? "usagebuddy-reset-" : "usagebuddy-low-") + first.key
            let id = alerts.count == 1 ? singleID : "usagebuddy-group-" + UUID().uuidString
            let details = alerts.sorted { $0.remaining < $1.remaining }.prefix(2).map(\.detail).joined(separator: "\n")
            let overflow = alerts.count > 2 ? " 외 \(alerts.count - 2)개" : ""
            do {
                try await service.send(id: id, title: "UsageBuddy · \(title)",
                    body: "\(safeName) · \(details)\(overflow)")
                for alert in alerts {
                    if alert.reset { resetPolicy.markSent(key: alert.key, limit: alert.limit, now: now) }
                    if alert.low { policy.markSent(key: alert.key, limit: alert.limit, now: now, threshold: alertThreshold) }
                }
            } catch { feedback = "알림을 보내지 못했습니다. macOS 알림 설정을 확인해주세요." }
        }
        if let data = try? JSONEncoder().encode(policy.records) { defaults.set(data, forKey: Self.ledgerKey) }
        if let data = try? JSONEncoder().encode(resetPolicy.records) { defaults.set(data, forKey: Self.resetLedgerKey) }
    }
}
