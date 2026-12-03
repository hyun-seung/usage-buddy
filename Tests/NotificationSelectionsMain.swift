import Foundation

@MainActor
final class FakeSelectionNotificationService: UsageNotificationService {
    var sends: [(String, String)] = []
    func permission() async -> UsageNotificationPermission { .allowed }
    func requestPermission() async throws { fatalError("Already authorized fixture must never prompt") }
    func send(id: String, title: String, body: String) async throws { sends.append((id, body)) }
}

@main
struct NotificationSelectionTests {
    @MainActor
    static func main() async throws {
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let suite = "dev.usagebuddy.notification-selections.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsageStore(defaults: defaults)
        let personal = store.accounts[0], work = store.accounts[1]
        let short = personal.limits[0], weekly = personal.limits[1]
        expect(store.preferences.notificationLimitSelections.isEmpty && store.isNotificationLimitEnabled(short, for: personal.id), "legacy default watches all windows")
        _ = store.selectLimit(weekly.id, for: personal.id)
        store.setAllNotificationLimits(false, for: personal.id)
        expect(store.isNotificationLimitEnabled(short, for: personal.id) && store.isNotificationLimitEnabled(weekly, for: personal.id), "custom mode starts with currently provided windows")
        store.setNotificationLimit(short, enabled: false, for: personal.id)
        expect(!store.isNotificationLimitEnabled(short, for: personal.id) && store.isNotificationLimitEnabled(weekly, for: personal.id), "one window can be excluded")
        expect(store.preferences.limitSelections[personal.id]?.matches(weekly) == true, "notification choice does not change menu bar window")
        expect(store.preferences.notificationLimitSelections[work.id] == nil, "other account unaffected")
        let restored = UsageStore(defaults: defaults)
        expect(!restored.isNotificationLimitEnabled(short, for: personal.id) && restored.isNotificationLimitEnabled(weekly, for: personal.id), "scope survives reload")
        store.setNotificationLimit(weekly, enabled: false, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id] == [], "explicit empty selection mutes account")
        expect(UsageStore(defaults: defaults).preferences.notificationLimitSelections[personal.id] == [], "mute survives reload without widening to all")
        store.setNotificationLimit(short, enabled: true, for: personal.id)
        store.setNotificationLimit(short, enabled: true, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id]?.count == 1, "repeated enable does not duplicate selection")
        let changedDuration = UsageLimit(id: short.id, label: "changed", usedPercent: 90, resetsAt: nil, windowDurationMins: 60)
        expect(!store.isNotificationLimitEnabled(changedDuration, for: personal.id), "same id with different duration is not silently selected")
        let newWindow = UsageLimit(id: "new", label: "new", usedPercent: 90, resetsAt: nil, windowDurationMins: 15)
        expect(!store.isNotificationLimitEnabled(newWindow, for: personal.id), "new window excluded in explicit mode")
        let beforeInvalid = store.preferences
        store.setNotificationLimit(newWindow, enabled: true, for: personal.id)
        store.setAllNotificationLimits(false, for: "missing")
        expect(store.preferences == beforeInvalid, "unavailable window and unknown account edits rejected")
        store.setAllNotificationLimits(true, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id] == nil && store.isNotificationLimitEnabled(newWindow, for: personal.id), "all mode opts into newly provided windows")
        var object = try JSONSerialization.jsonObject(with: defaults.data(forKey: "preferences.v1")!) as! [String: Any]
        object.removeValue(forKey: "notificationLimitSelections")
        let oldPreferences = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object))
        expect(oldPreferences.notificationLimitSelections.isEmpty && oldPreferences.limitSelections[personal.id]?.matches(weekly) == true, "old preferences decode with all notifications and preserve menu selection")
        object["notificationLimitSelections"] = [personal.id: [["id": "", "windowDurationMins": -1], ["id": "short", "windowDurationMins": 300], ["id": "short", "windowDurationMins": 300]], "unknown": []]
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: "preferences.v1")
        let sanitized = UsageStore(defaults: defaults)
        expect(sanitized.preferences.notificationLimitSelections[personal.id]?.count == 1 && sanitized.preferences.notificationLimitSelections["unknown"] == nil, "invalid and duplicate saved selectors sanitized")

        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        func limit(_ id: String, used: Double, end: TimeInterval, duration: Int = 5) -> UsageLimit {
            UsageLimit(id: id, label: id, usedPercent: used, resetsAt: now.addingTimeInterval(end), windowDurationMins: duration)
        }
        func account(_ id: String = "codex:a", used: Double = 90, end: TimeInterval = 30, duration: Int = 5) -> UsageAccount {
            UsageAccount(id: id, defaultName: "fixture@example.test", symbol: "person",
                limits: [limit("short", used: used, end: end, duration: duration), limit("weekly", used: used, end: end, duration: duration)], planType: "pro")
        }
        let weeklyOnly = [LimitSelection(id: "weekly", windowDurationMins: 5)]
        let shortOnly = [LimitSelection(id: "short", windowDurationMins: 5)]
        let service = FakeSelectionNotificationService()
        let controller = UsageNotificationController(defaults: defaults, service: service)
        await controller.setEnabled(true)
        await controller.setResetEnabled(true)
        await controller.receive(account(), displayName: "개인", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 1 && service.sends[0].1.contains("weekly"), "low notification applies explicit whitelist")
        await controller.receive(account(used: 10, end: 330), displayName: "개인", fetchedAt: now.addingTimeInterval(31), now: now.addingTimeInterval(31), allowedLimits: weeklyOnly)
        expect(service.sends.count == 2 && service.sends.last!.0.hasPrefix("usagebuddy-reset-") && service.sends.last!.1.contains("weekly"), "reset notification uses same whitelist")
        await controller.receive(account(used: 95, end: 330), displayName: "개인", fetchedAt: now.addingTimeInterval(32), now: now.addingTimeInterval(32), allowedLimits: [])
        expect(service.sends.count == 2, "empty whitelist prevents all notification types")
        await controller.receive(account(used: 1, end: 630), displayName: "개인", fetchedAt: now.addingTimeInterval(331), now: now.addingTimeInterval(331), allowedLimits: shortOnly)
        expect(service.sends.count == 2, "newly selected window starts baseline without retrospective reset")
        await controller.receive(account(used: 50, end: 630), displayName: "개인", fetchedAt: now.addingTimeInterval(332), now: now.addingTimeInterval(332), allowedLimits: shortOnly)
        await controller.receive(account(used: 1, end: 930), displayName: "개인", fetchedAt: now.addingTimeInterval(631), now: now.addingTimeInterval(631), allowedLimits: shortOnly)
        expect(service.sends.count == 3 && service.sends.last!.1.contains("short"), "new selection can notify on later confirmed reset")
        await controller.receive(account("codex:b"), displayName: "업무", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 4, "other account keeps separate low notifications")
        await controller.receive(account(used: 1, end: 930), displayName: "개인", fetchedAt: now.addingTimeInterval(632), now: now.addingTimeInterval(632), allowedLimits: [])
        await controller.receive(account("codex:b", used: 10, end: 330), displayName: "업무", fetchedAt: now.addingTimeInterval(31), now: now.addingTimeInterval(31), allowedLimits: weeklyOnly)
        expect(service.sends.count == 5 && service.sends.last!.0.hasPrefix("usagebuddy-reset-"), "changing one account scope preserves other account reset baseline")
        await controller.receive(account("codex:changed", duration: 60), displayName: "변경", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 5, "changed period does not fall back to another interval")
        await controller.receive(account("codex:all"), displayName: "전체", fetchedAt: now, now: now)
        expect(service.sends.count == 7, "default all behavior preserved for older callers")
        print("PASS: \(count) account notification window checks (synthetic data and fake service only)")
    }
}
