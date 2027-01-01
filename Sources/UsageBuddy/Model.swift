import Foundation
import Combine

enum DisplayMode: String, Codable, CaseIterable {
    case remaining, used
    var title: String { self == .remaining ? "잔여 기준" : "사용량 기준" }
    var shortTitle: String { self == .remaining ? "잔여" : "사용" }
    func percent(used: Double?) -> Double? {
        guard let used, used.isFinite, (0...100).contains(used) else { return nil }
        return self == .remaining ? 100 - used : used
    }
}

enum QuotaPercent {
    static func text(_ value: Double?, spoken: Bool = false) -> String {
        guard let value, (0...100).contains(value) else { return spoken ? "미제공" : "—" }
        if value > 0 && value < 1 { return spoken ? "1퍼센트 미만" : "<1%" }
        if value > 99 && value < 100 { return spoken ? "99퍼센트 초과" : ">99%" }
        return String(Int(value.rounded())) + (spoken ? "퍼센트" : "%")
    }
}

enum MenuBarStyle: String, Codable, CaseIterable {
    case automatic, regular, compact, rings, characters
    var title: String {
        switch self {
        case .automatic: "자동"
        case .regular: "일반"
        case .compact: "컴팩트"
        case .rings: "원형 게이지"
        case .characters: "캐릭터"
        }
    }
    func resolved(builtIn: Bool, width: Double) -> Self {
        guard self == .automatic else { return self }
        return builtIn || width <= 1440 ? .compact : .regular
    }
}

enum SummaryShortcut: String, Codable, CaseIterable {
    case optionU, controlOptionU, off
    var title: String {
        switch self {
        case .optionU: "⌥ U"
        case .controlOptionU: "⌃ ⌥ U"
        case .off: "끔"
        }
    }
}

enum MenuBarMode: String, Codable, CaseIterable {
    case all, selected
    var title: String { self == .all ? "계정별 표시 설정" : "선택한 계정만" }
}

struct MenuBarSummary: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let percent: Double?
    let color: AccountColor
    let limitLabel: String
    let warning: String?
    var character: BuddyCharacter = .duck
    var valueText: String { QuotaPercent.text(percent) }

    static func lowestRemaining(in summaries: [Self], mode: DisplayMode) -> (row: Self, value: Double)? {
        summaries.compactMap { row -> (row: Self, value: Double)? in
            guard row.warning == nil, let percent = row.percent, percent.isFinite,
                  (0...100).contains(percent) else { return nil }
            return (row, mode == .remaining ? percent : 100 - percent)
        }.min { $0.value < $1.value }
    }
}

struct UsageLimit: Identifiable, Sendable {
    let id: String
    let label: String
    let usedPercent: Double?
    let resetsAt: Date?
    var windowDurationMins: Int? = nil
    var selection: LimitSelection { LimitSelection(id: id, windowDurationMins: windowDurationMins) }
    func resetHelp(now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        guard let reset = resetsAt else { return "초기화 시간 미제공" }
        let day: String
        if calendar.isDate(reset, inSameDayAs: now) {
            day = "오늘"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
                  calendar.isDate(reset, inSameDayAs: tomorrow) {
            day = "내일"
        } else {
            day = reset.formatted(date: .abbreviated, time: .omitted)
        }
        let time = reset.formatted(date: .omitted, time: .shortened)
        return "초기화 예정 · \(day) \(time)" + (reset <= now ? " · 재조회 필요" : "")
    }
    var selectionTitle: String {
        switch windowDurationMins {
        case 300: "\(label) · 단기"
        case 10080: "\(label) · 주간"
        default: label
        }
    }
}

struct LimitSelection: Codable, Hashable {
    let id: String
    let windowDurationMins: Int?
    func matches(_ limit: UsageLimit) -> Bool { id == limit.id && windowDurationMins == limit.windowDurationMins }
}

enum MenuLimitChoice: Hashable {
    case automatic, lowestRemaining, fixed(LimitSelection)
}

enum SnapshotHealth {
    static func warning(failed: Bool, updatedAt: Date?, resetsAt: Date?, now: Date) -> String? {
        if failed { return "조회 실패 · 마지막 정상값" }
        guard let updatedAt else { return "아직 조회된 값이 없습니다" }
        if now.timeIntervalSince(updatedAt) >= 180 { return "3분 이상 갱신되지 않은 값" }
        if let resetsAt, now >= resetsAt { return "초기화 예정 시각 지남 · 재조회 필요" }
        return nil
    }
}

struct UsageAccount: Identifiable, Sendable {
    let id: String
    let defaultName: String
    let symbol: String
    let limits: [UsageLimit]
    var email: String? = nil
    var planType: String? = nil
    var sessionHash: String? = nil
    var isClaude: Bool { id == ClaudeBridge.accountID }
    var planTitle: String { isClaude ? "Claude Code" : SubscriptionPlan.title(planType) }
}

enum SubscriptionPlan {
    static func known(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty, value != "unknown" else { return nil }
        return value
    }
    static func title(_ raw: String?) -> String {
        guard let raw = known(raw) else { return "플랜 미확인" }
        switch raw {
        case "free": return "Free"
        case "go": return "Go"
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "prolite": return "Pro Lite"
        case "promax": return "Pro Max"
        case "team": return "Team"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        case "edu": return "Edu"
        default: return "기타 플랜"
        }
    }
}

enum AccountIcon: String, CaseIterable {
    case person, briefcase, laptopcomputer, house, star, bolt, leaf, heart
    var title: String {
        switch self {
        case .person: "사람"
        case .briefcase: "업무"
        case .laptopcomputer: "컴퓨터"
        case .house: "집"
        case .star: "별"
        case .bolt: "번개"
        case .leaf: "나뭇잎"
        case .heart: "하트"
        }
    }
}

enum AccountColor: String, CaseIterable {
    case blue, purple, teal, green, orange, red, pink, graphite
    var title: String {
        switch self {
        case .blue: "파랑"
        case .purple: "보라"
        case .teal: "청록"
        case .green: "초록"
        case .orange: "주황"
        case .red: "빨강"
        case .pink: "분홍"
        case .graphite: "회색"
        }
    }
}

struct Preferences: Codable, Equatable {
    var mode: DisplayMode = .remaining
    var selectedAccountID = "demo-personal"
    var aliases: [String: String] = [:]
    var icons: [String: String] = [:]
    var characters: [String: String] = [:]
    var profiles: [CodexProfile] = []
    var menuBarMode: MenuBarMode = .all
    var menuBarStyle: MenuBarStyle = .automatic
    var summaryShortcut: SummaryShortcut = .optionU
    var showMenuBarNames = true
    var iconColors: [String: String] = [:]
    var limitSelections: [String: LimitSelection] = [:]
    var lowestRemainingAccountIDs: Set<String> = []
    var accountOrder: [String] = []
    var hiddenAccountIDs: Set<String> = []
    // Missing account entry means all windows; an explicit empty list mutes this account.
    var notificationLimitSelections: [String: [LimitSelection]] = [:]
    var mutedNotificationAccountIDs: Set<String> = []
    var defaultProfileDisconnected = false

    private enum CodingKeys: String, CodingKey {
        case mode, selectedAccountID, aliases, icons, characters, profiles, menuBarMode, showMenuBarNames, iconColors
        case menuBarStyle, summaryShortcut
        case limitSelections, lowestRemainingAccountIDs, accountOrder, hiddenAccountIDs
        case notificationLimitSelections, mutedNotificationAccountIDs, defaultProfileDisconnected
    }
    init() {}
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decode(DisplayMode.self, forKey: .mode)
        selectedAccountID = try container.decode(String.self, forKey: .selectedAccountID)
        aliases = try container.decode([String: String].self, forKey: .aliases)
        // Keep preferences from versions before account icons were introduced.
        icons = try container.decodeIfPresent([String: String].self, forKey: .icons) ?? [:]
        characters = try container.decodeIfPresent([String: String].self, forKey: .characters) ?? [:]
        profiles = try container.decodeIfPresent([CodexProfile].self, forKey: .profiles) ?? []
        menuBarMode = try container.decodeIfPresent(MenuBarMode.self, forKey: .menuBarMode) ?? .all
        menuBarStyle = try container.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle) ?? .automatic
        summaryShortcut = try container.decodeIfPresent(SummaryShortcut.self, forKey: .summaryShortcut) ?? .optionU
        showMenuBarNames = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarNames) ?? true
        iconColors = try container.decodeIfPresent([String: String].self, forKey: .iconColors) ?? [:]
        limitSelections = try container.decodeIfPresent([String: LimitSelection].self, forKey: .limitSelections) ?? [:]
        lowestRemainingAccountIDs = try container.decodeIfPresent(Set<String>.self, forKey: .lowestRemainingAccountIDs) ?? []
        accountOrder = try container.decodeIfPresent([String].self, forKey: .accountOrder) ?? []
        hiddenAccountIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenAccountIDs) ?? []
        notificationLimitSelections = try container.decodeIfPresent([String: [LimitSelection]].self, forKey: .notificationLimitSelections) ?? [:]
        mutedNotificationAccountIDs = try container.decodeIfPresent(Set<String>.self, forKey: .mutedNotificationAccountIDs) ?? []
        defaultProfileDisconnected = try container.decodeIfPresent(Bool.self, forKey: .defaultProfileDisconnected) ?? false
    }
}

enum ConnectionPhase {
    case waiting, queued, refreshing, healthy, stale, failed, duplicate, paused
    var title: String {
        switch self {
        case .waiting: "연결 대기"
        case .queued: "조회 대기열"
        case .refreshing: "조회 중"
        case .healthy: "정상 연결"
        case .stale: "최신 값 확인 필요"
        case .failed: "조회 실패"
        case .duplicate: "중복 연결"
        case .paused: "갱신 일시 정지"
        }
    }
    var symbol: String {
        switch self {
        case .healthy: "checkmark.circle.fill"
        case .waiting, .queued: "clock"
        case .refreshing: "arrow.triangle.2.circlepath"
        case .paused: "pause.circle"
        case .failed, .stale, .duplicate: "exclamationmark.triangle.fill"
        }
    }
}

struct ConnectionDiagnostic: Identifiable {
    let id: String
    let name: String
    let email: String?
    let phase: ConnectionPhase
    let reason: String?
    let guidance: String
    let lastAttemptAt: Date?
    let lastSuccessAt: Date?
    let nextAttemptAt: Date?
    let failureCount: Int
    let retainsSnapshot: Bool
    let canRetry: Bool
}

extension CodexFailure {
    var diagnosticGuidance: String {
        switch self {
        case .missingCLI: "Codex CLI 설치와 실행 가능 여부를 확인한 뒤 다시 확인해주세요."
        case .authentication: "기존 Codex CLI에서 로그인 상태를 확인해주세요."
        case .unsupportedAuth: "API 키 방식 대신 ChatGPT 구독으로 로그인한 Codex 프로필을 연결해주세요."
        case .identityChanged: "프로필의 로그인 계정이 바뀌었습니다. 계정 관리에서 연결할 계정을 다시 확인해주세요."
        case .invalidResponse: "응답 형식을 읽지 못했습니다. 반복되면 Codex CLI 버전과 동작을 확인해주세요."
        case .timeout: "정해진 시간 안에 조회가 끝나지 않았습니다. 네트워크와 Codex CLI 동작을 확인해주세요."
        case .unavailable: "현재 정보로 원인을 특정할 수 없습니다. 네트워크와 Codex CLI 동작을 확인해주세요."
        case .cancelled: "조회가 취소됐습니다. 갱신이 재개된 뒤 다시 확인해주세요."
        case .rateLimited: "조회 제한을 받았습니다. 다음 재시도 시점까지 기다려주세요."
        }
    }
}

struct RefreshActionResult {
    let succeeded: Int
    let failed: Int
    let skipped: Int
    let interrupted: Bool
    let finishedAt: Date
    var needsAttention: Bool { failed > 0 || skipped > 0 || interrupted }
    var message: String {
        if interrupted { return "갱신 중단됨" }
        if failed > 0 { return succeeded > 0 ? "\(succeeded)개 완료 · \(failed)개 실패" : "갱신 실패 · 진단 확인" }
        if skipped > 0 { return "\(succeeded)개 완료 · \(skipped)개 대기" }
        return "갱신 완료"
    }
}

struct RefreshPresentation {
    let title: String
    let symbol: String
    let needsAttention: Bool
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var preferences: Preferences {
        didSet { persist() }
    }
    @Published private(set) var isRefreshing = false
    @Published private(set) var refreshActionResult: RefreshActionResult?
    private var manualRefreshPending: Set<String> = []
    private var manualRefreshSucceeded = 0
    private var manualRefreshFailed = 0
    private var manualRefreshSkipped = 0
    @Published private(set) var lastDemoRefresh: Date?
    @Published private(set) var accounts: [UsageAccount]
    @Published private(set) var statusMessage = "샘플 데이터 · 실제 계정 미연결"
    @Published private(set) var lastUpdated: Date?
    private let configuration: CodexConfiguration?
    private let discoveryHome: URL
    @Published private(set) var candidates: [ProfileCandidate] = []
    @Published private(set) var accountMessage: String?
    @Published private(set) var appearanceAccountID: String?
    var onFreshSnapshot: ((UsageAccount, Date) -> Void)?
    private let claude: ClaudeBridge?
    private var claudeID: UUID?
    private var claudeSample: ClaudeSample?
    private var claudeAccount: UsageAccount?
    var claudeConnected: Bool { claudeID != nil }
    private var runtimes: [String: ProfileRuntime] = [:]
    private var profileOrder: [String] = []
    private var active: [String: Task<Void, Never>] = [:]
    private var queue: [String] = []
    private var suspended = false
    private var started = false
    private var demoGeneration = 0
    var isDemo: Bool { configuration == nil }
    var canRefresh: Bool {
        if isDemo { return !isRefreshing && !suspended }
        return !suspended && profileOrder.contains { id in
            guard let runtime = runtimes[id] else { return false }
            return active[id] == nil && !queue.contains(id) && (runtime.blockedUntil.map { Date() >= $0 } ?? true)
        }
    }
    private let defaults: UserDefaults
    private var refreshTask: Task<Void, Never>?
    private static let preferencesKey = "preferences.v1"

    init(defaults: UserDefaults, now: Date = Date(), configuration: CodexConfiguration? = nil, discoveryHome: URL = FileManager.default.homeDirectoryForCurrentUser, claude: ClaudeBridge? = nil) {
        self.claude = configuration == nil ? nil : claude
        self.discoveryHome = discoveryHome
        self.defaults = defaults
        self.configuration = configuration
        let demoAccounts = [
            UsageAccount(id: "demo-personal", defaultName: "개인 계정", symbol: "person", limits: [
                UsageLimit(id: "short", label: "5시간", usedPercent: 32, resetsAt: now.addingTimeInterval(8280), windowDurationMins: 300),
                UsageLimit(id: "weekly", label: "7일", usedPercent: 58, resetsAt: now.addingTimeInterval(190800), windowDurationMins: 10080)
            ]),
            UsageAccount(id: "demo-work", defaultName: "업무 계정", symbol: "briefcase", limits: [
                UsageLimit(id: "short", label: "5시간", usedPercent: 76, resetsAt: now.addingTimeInterval(2880), windowDurationMins: 300),
                UsageLimit(id: "weekly", label: "7일", usedPercent: 44, resetsAt: now.addingTimeInterval(321600), windowDurationMins: 10080)
            ])
        ]
        let initialAccounts = configuration == nil ? demoAccounts : []
        accounts = initialAccounts
        if configuration != nil { statusMessage = "Codex CLI · 연결 대기" }
        let stored = defaults.data(forKey: Self.preferencesKey)
        var restored = stored.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        if !initialAccounts.isEmpty && !initialAccounts.contains(where: { $0.id == restored.selectedAccountID }) {
            restored.selectedAccountID = initialAccounts[0].id
        }
        let validIDs = Set(demoAccounts.map(\.id))
        let isValidID: (String) -> Bool = { validIDs.contains($0) || $0.hasPrefix("codex:") || $0 == ClaudeBridge.accountID }
        var orderedIDs = Set<String>()
        restored.accountOrder = restored.accountOrder.filter { isValidID($0) && orderedIDs.insert($0).inserted }
        restored.hiddenAccountIDs = restored.hiddenAccountIDs.filter(isValidID)
        restored.mutedNotificationAccountIDs = restored.mutedNotificationAccountIDs.filter(isValidID)
        restored.characters = restored.characters.filter { isValidID($0.key) && BuddyCharacter(rawValue: $0.value) != nil }
        restored.icons = restored.icons.filter { isValidID($0.key) && AccountIcon(rawValue: $0.value) != nil }
        restored.iconColors = restored.iconColors.filter { isValidID($0.key) && AccountColor(rawValue: $0.value) != nil }
        restored.limitSelections = restored.limitSelections.filter {
            isValidID($0.key) && !$0.value.id.isEmpty && ($0.value.windowDurationMins.map { $0 > 0 } ?? true)
        }
        restored.lowestRemainingAccountIDs = restored.lowestRemainingAccountIDs.filter {
            isValidID($0) && restored.limitSelections[$0] == nil
        }
        restored.notificationLimitSelections = restored.notificationLimitSelections.filter { isValidID($0.key) }.mapValues { selections in
            var seen = Set<LimitSelection>()
            return selections.filter { !$0.id.isEmpty && ($0.windowDurationMins.map { $0 > 0 } ?? true) && seen.insert($0).inserted }
        }
        restored.aliases = restored.aliases.reduce(into: [:]) { result, entry in
            let clean = entry.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if isValidID(entry.key), !clean.isEmpty {
                result[entry.key] = String(clean.prefix(24))
            }
        }
        var paths = Set<String>()
        var identities = Set<String>()
        var profileIDs = Set<String>()
        // Older versions could save two pins for one folder. Only recover an explicitly
        // registered identity that still matches the folder, never a new login by inference.
        let groups = Dictionary(grouping: restored.profiles, by: \.homePath)
        let recovered = groups.compactMapValues { profiles -> String? in
            guard profiles.count > 1, let path = profiles.first?.homePath, path.hasPrefix("/"),
                  let binding = try? CredentialBinding.read(home: URL(fileURLWithPath: path)),
                  profiles.contains(where: { $0.expectedAccountID == binding.accountID }) else { return nil }
            return binding.accountID
        }
        restored.profiles = restored.profiles.filter { profile in
            !profile.id.isEmpty && profile.id != "default" && profile.homePath.hasPrefix("/") && profile.expectedAccountID.hasPrefix("codex:")
                && (recovered[profile.homePath] ?? profile.expectedAccountID) == profile.expectedAccountID
                && profileIDs.insert(profile.id).inserted
                && paths.insert(profile.homePath).inserted && identities.insert(profile.expectedAccountID).inserted
        }
        preferences = restored
        if let configuration {
            if !restored.defaultProfileDisconnected {
                let primary = ProfileRuntime(id: "default", configuration: configuration, expectedID: nil)
                runtimes[primary.id] = primary
                profileOrder = [primary.id]
            }
            for profile in restored.profiles {
                guard profile.id != "default", runtimes[profile.id] == nil else { continue }
                runtimes[profile.id] = ProfileRuntime(id: profile.id, configuration: profile.configuration(using: configuration), expectedID: profile.expectedAccountID)
                profileOrder.append(profile.id)
            }
        }
    }

    func connectClaude() {
        guard let claude else { return }
        do {
            try claude.connect(allowExisting: true)
            syncClaude()
            accountMessage = "상태줄을 연결했습니다. 터미널에서 claude를 새로 실행해주세요."
        } catch {
            accountMessage = (error as? ClaudeBridge.Issue ?? .changed).localizedDescription
        }
    }
    private func disconnectClaude() {
        guard let claude, let claudeID else { return }
        do {
            try claude.disconnect(claudeID)
            accountMessage = "Claude 상태줄 연결을 해제했습니다. 로그인은 유지됩니다."
        } catch {
            accountMessage = ClaudeBridge.Issue.changed.localizedDescription
        }
        syncClaude()
    }
    func syncClaude(now: Date = Date(), notify: Bool = true) {
        guard let claude, !suspended else { return }
        let id = claude.currentID()
        let sample = id.flatMap { claude.read($0, now: now) }
        guard id != claudeID || sample != claudeSample else { return }
        claudeID = id
        claudeSample = sample
        var limits = [UsageLimit]()
        for (window, minutes, label) in [(sample?.fiveHour, 300, "5시간"), (sample?.sevenDay, 10080, "7일")] {
            guard let window else { continue }
            limits.append(UsageLimit(id: "claude:\(minutes)", label: label, usedPercent: window.used,
                resetsAt: window.reset.map { Date(timeIntervalSince1970: Double($0)) }, windowDurationMins: minutes))
        }
        claudeAccount = id == nil ? nil : UsageAccount(id: ClaudeBridge.accountID, defaultName: "Claude Code",
            symbol: "star", limits: limits, sessionHash: sample?.sessionHash)
        publish()
        if notify, let sample, sample.hasUsage, let claudeAccount, now.timeIntervalSince(sample.observedAt) < 180 {
            onFreshSnapshot?(claudeAccount, sample.observedAt)
        }
    }
    private var claudeStatus: String {
        guard let sample = claudeSample else { return "첫 응답 대기" }
        return sample.hasUsage ? "상태줄 수신" : "구독 한도 대기"
    }
    private func claudeWarning(now: Date) -> String? {
        guard let sample = claudeSample, sample.hasUsage, let claudeAccount else { return claudeStatus }
        if let reset = menuBarLimit(for: claudeAccount)?.resetsAt, reset <= now { return "초기화 이후 응답 대기" }
        if now.timeIntervalSince(sample.observedAt) >= 180 {
            return "최근 수신 · " + sample.observedAt.formatted(date: .abbreviated, time: .shortened)
        }
        return nil
    }

    var selectedAccount: UsageAccount {
        accounts.first(where: { $0.id == preferences.selectedAccountID }) ?? accounts.first
            ?? UsageAccount(id: "codex-unconnected", defaultName: "Codex 계정", symbol: "person", limits: [])
    }
    var summaryPercent: Double? { preferences.mode.percent(used: menuBarLimit(for: selectedAccount)?.usedPercent) }
    var summaryText: String { QuotaPercent.text(summaryPercent) }
    private var displayAccounts: [UsageAccount] {
        var visible = accounts
        if !isDemo {
            // The default CLI can switch to an identity already served by another
            // profile. Its placeholder must never shadow that profile's snapshot.
            let snapshots = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
            var seen = Set<String>()
            visible = profileOrder.enumerated().compactMap { index, profileID in
                guard let runtime = runtimes[profileID] else { return nil }
                let id = runtime.account?.id ?? runtime.expectedID
                    ?? (try? CredentialBinding.read(home: runtime.configuration.home))?.accountID ?? "pending:\(profileID)"
                guard seen.insert(id).inserted else { return nil }
                return snapshots[id] ?? UsageAccount(id: id, defaultName: "계정 \(index + 1)", symbol: "person", limits: [])
            }
            if let claudeAccount { visible.append(claudeAccount) }
        }
        let ranks = Dictionary(uniqueKeysWithValues: preferences.accountOrder.enumerated().map { ($0.element, $0.offset) })
        return visible.enumerated().sorted {
            let lhs = ranks[$0.element.id] ?? Int.max
            let rhs = ranks[$1.element.id] ?? Int.max
            return lhs == rhs ? $0.offset < $1.offset : lhs < rhs
        }.map(\.element)
    }
    var orderedAccounts: [UsageAccount] {
        let ranks = Dictionary(uniqueKeysWithValues: displayAccounts.enumerated().map { ($0.element.id, $0.offset) })
        return accounts.sorted { (ranks[$0.id] ?? Int.max) < (ranks[$1.id] ?? Int.max) }
    }
    func isMenuBarVisible(_ id: String) -> Bool { !preferences.hiddenAccountIDs.contains(id) }
    func setMenuBarVisible(_ visible: Bool, for id: String) {
        guard connectedAccounts.contains(where: { $0.accountID == id }), id.hasPrefix("codex:") || id.hasPrefix("demo-") || id == ClaudeBridge.accountID else { return }
        if visible { preferences.hiddenAccountIDs.remove(id) }
        else { preferences.hiddenAccountIDs.insert(id) }
    }
    func accountNotificationsEnabled(_ id: String) -> Bool {
        !preferences.mutedNotificationAccountIDs.contains(id)
    }
    func setAccountNotifications(_ enabled: Bool, for id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        if enabled { preferences.mutedNotificationAccountIDs.remove(id) }
        else { preferences.mutedNotificationAccountIDs.insert(id) }
    }
    func isNotificationLimitEnabled(_ limit: UsageLimit, for accountID: String) -> Bool {
        preferences.notificationLimitSelections[accountID].map { selections in selections.contains { $0.matches(limit) } } ?? true
    }
    func setAllNotificationLimits(_ all: Bool, for accountID: String) {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return }
        if all { preferences.notificationLimitSelections.removeValue(forKey: accountID) }
        else if preferences.notificationLimitSelections[accountID] == nil {
            preferences.notificationLimitSelections[accountID] = account.limits.map { LimitSelection(id: $0.id, windowDurationMins: $0.windowDurationMins) }
        }
    }
    func setNotificationLimit(_ limit: UsageLimit, enabled: Bool, for accountID: String) {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.limits.contains(where: { $0.id == limit.id && $0.windowDurationMins == limit.windowDurationMins }) else { return }
        var selected = preferences.notificationLimitSelections[accountID]
            ?? account.limits.map { LimitSelection(id: $0.id, windowDurationMins: $0.windowDurationMins) }
        selected.removeAll { $0.matches(limit) }
        if enabled { selected.append(LimitSelection(id: limit.id, windowDurationMins: limit.windowDurationMins)) }
        preferences.notificationLimitSelections[accountID] = selected
    }
    func canMoveAccount(_ id: String, by offset: Int) -> Bool {
        guard offset == -1 || offset == 1,
              let index = orderedAccounts.firstIndex(where: { $0.id == id }) else { return false }
        return orderedAccounts.indices.contains(index + offset)
    }
    func moveAccount(_ id: String, by offset: Int) {
        guard canMoveAccount(id, by: offset), let index = orderedAccounts.firstIndex(where: { $0.id == id }) else { return }
        // Keep automatic colors tied to the account when changing display order.
        let colors = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, color(for: $0.id).rawValue) })
        var ids = orderedAccounts.map(\.id)
        ids.swapAt(index, index + offset)
        let dormant = preferences.accountOrder.filter { !ids.contains($0) }
        var updated = preferences
        updated.accountOrder = ids + dormant
        for (id, color) in colors where updated.iconColors[id] == nil { updated.iconColors[id] = color }
        preferences = updated
    }
    var menuBarSummaries: [MenuBarSummary] { menuBarSummaries(now: Date()) }
    func menuBarSummaries(now: Date) -> [MenuBarSummary] {
        var visible = displayAccounts.filter { isMenuBarVisible($0.id) }
        if preferences.menuBarMode == .selected {
            visible = visible.first(where: { $0.id == preferences.selectedAccountID }).map { [$0] } ?? []
        }
        let labels = visible.enumerated().map { index, account -> String in
            if !preferences.showMenuBarNames { return "계정 \(index + 1)" }
            let full = name(for: account)
            let label = preferences.aliases[account.id] == nil && account.email != nil
                ? String(full.split(separator: "@", maxSplits: 1).first ?? Substring(full)) : full
            let clean = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if clean.isEmpty { return "계정" }
            let maximum = visible.count > 1 ? 4 : 8
            return clean.count > maximum ? String(clean.prefix(maximum - 1)) + "…" : clean
        }
        return visible.enumerated().map { index, account in
            let label = labels[index]
            let unique = labels.filter { $0 == label }.count > 1 ? "\(label) \(index + 1)" : label
            let limit = menuBarLimit(for: account)
            // Only the default profile can have a file-derived placeholder ID with no pinned identity.
            let connections = profileOrder.compactMap { runtimes[$0] }
            let runtime = connections.first { $0.account?.id == account.id }
                ?? connections.first { $0.expectedID == account.id || "pending:\($0.id)" == account.id }
                ?? runtimes["default"].flatMap { $0.account == nil ? $0 : nil }
            let failureWithoutSnapshot = !account.isClaude && runtime?.account == nil ? runtime?.lastFailure : nil
            var warning: String?
            if !isDemo {
                warning = SnapshotHealth.warning(failed: (runtime?.failures ?? 0) > 0,
                    updatedAt: runtime?.updatedAt, resetsAt: limit?.resetsAt, now: now)
            }
            if account.isClaude { warning = claudeWarning(now: now) }
            if let failureWithoutSnapshot {
                warning = failureWithoutSnapshot.message
            } else if limit == nil && !(account.isClaude && account.limits.isEmpty) {
                warning = preferences.limitSelections[account.id] == nil ? "제공된 한도 구간 없음" : "선택한 구간이 현재 제공되지 않습니다"
            } else if limit != nil && preferences.mode.percent(used: limit?.usedPercent) == nil {
                warning = "선택한 구간의 사용률 미제공"
            }
            return MenuBarSummary(id: account.id, name: unique, symbol: icon(for: account),
                                  percent: preferences.mode.percent(used: limit?.usedPercent), color: color(for: account.id),
                                  limitLabel: limit?.selectionTitle ?? (failureWithoutSnapshot == nil ? "구간 미제공" : "한도 미확인"), warning: warning,
                                  character: character(for: account.id))
        }
    }
    func menuBarDescription(for summaries: [MenuBarSummary], now: Date = Date()) -> String {
        guard !summaries.isEmpty else { return "메뉴바 표시 계정 없음 · 클릭해 설정에서 다시 표시" }
        return summaries.map { summary in
            let account = accounts.first(where: { $0.id == summary.id })
            let label: String
            if preferences.showMenuBarNames {
                label = account.map { name(for: $0) } ?? summary.name
            } else {
                let icon = preferences.menuBarStyle == .characters ? summary.character.title
                    : AccountIcon(rawValue: summary.symbol)?.title ?? "아이콘"
                label = "\(summary.name) · \(icon)"
            }
            let plan = isDemo ? "" : " · \(account?.planTitle ?? "플랜 미확인")"
            let health = summary.warning.map { " · ⚠ " + $0 } ?? ""
            let header = "\(label)\(plan) · \(summary.color.title)\(health)"
            guard let account, !account.limits.isEmpty else { return header }
            let selected = menuBarLimit(for: account)?.selection
            let lines = account.limits.map { limit in
                let marker = selected == limit.selection ? "▸" : "·"
                let title = limit.label.contains("@") ? "한도 구간" : limit.label
                let remaining = QuotaPercent.text(DisplayMode.remaining.percent(used: limit.usedPercent))
                let used = preferences.mode == .used ? "사용 \(QuotaPercent.text(DisplayMode.used.percent(used: limit.usedPercent))) · " : ""
                return "  \(marker) \(title) · \(used)잔여 \(remaining) · \(limit.resetHelp(now: now))"
            }
            return ([header] + lines).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
    func menuLimitChoice(for id: String) -> MenuLimitChoice {
        if let fixed = preferences.limitSelections[id] { return .fixed(fixed) }
        return preferences.lowestRemainingAccountIDs.contains(id) ? .lowestRemaining : .automatic
    }
    func menuBarLimit(for account: UsageAccount) -> UsageLimit? {
        switch menuLimitChoice(for: account.id) {
        case .fixed(let selected): return account.limits.first(where: selected.matches)
        case .lowestRemaining:
            // Compare unrounded values, independently of the displayed mode. Keep response order on ties.
            return account.limits.compactMap { limit -> (UsageLimit, Double)? in
                guard let remaining = DisplayMode.remaining.percent(used: limit.usedPercent) else { return nil }
                return (limit, remaining)
            }.min { $0.1 < $1.1 }?.0 ?? account.limits.first
        case .automatic: break
        }
        // Prefer the main Codex bucket; never fabricate a 5h/7d window from the plan.
        let main = account.limits.filter { $0.id.hasPrefix("codex:") }
        let choices = main.isEmpty ? account.limits : main
        return choices.first(where: { $0.windowDurationMins == 300 })
            ?? choices.first(where: { $0.windowDurationMins == 10080 }) ?? choices.first
    }
    @discardableResult
    func selectLimit(_ limitID: String?, for accountID: String) -> Bool {
        guard let limitID else { return setMenuLimit(.automatic, for: accountID) }
        guard let limit = accounts.first(where: { $0.id == accountID })?.limits.first(where: { $0.id == limitID }) else { return false }
        return setMenuLimit(.fixed(limit.selection), for: accountID)
    }
    @discardableResult
    func setMenuLimit(_ choice: MenuLimitChoice, for accountID: String) -> Bool {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return false }
        var updated = preferences
        updated.limitSelections.removeValue(forKey: accountID)
        updated.lowestRemainingAccountIDs.remove(accountID)
        switch choice {
        case .automatic: break
        case .lowestRemaining: updated.lowestRemainingAccountIDs.insert(accountID)
        case .fixed(let selected):
            guard account.limits.contains(where: selected.matches) else { return false }
            updated.limitSelections[accountID] = selected
        }
        preferences = updated
        return true
    }
    func name(for account: UsageAccount) -> String { preferences.aliases[account.id] ?? account.defaultName }
    func icon(for account: UsageAccount) -> String { preferences.icons[account.id] ?? account.symbol }
    func character(for id: String) -> BuddyCharacter {
        if let raw = preferences.characters[id], let choice = BuddyCharacter(rawValue: raw) { return choice }
        return .duck
    }
    @discardableResult
    func setCharacter(_ character: BuddyCharacter, for id: String) -> Bool {
        guard accounts.contains(where: { $0.id == id }) else { return false }
        preferences.characters[id] = character.rawValue
        return true
    }
    func color(for id: String) -> AccountColor {
        if let stored = preferences.iconColors[id], let color = AccountColor(rawValue: stored) { return color }
        let index = displayAccounts.firstIndex(where: { $0.id == id }) ?? 0
        return AccountColor.allCases[index % AccountColor.allCases.count]
    }
    @discardableResult
    func setColor(_ color: AccountColor, for id: String) -> Bool {
        guard accounts.contains(where: { $0.id == id }) else { return false }
        preferences.iconColors[id] = color.rawValue
        return true
    }
    func resetColor(for id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        if id == ClaudeBridge.accountID { preferences.iconColors[id] = AccountColor.orange.rawValue; return }
        let used = Set(accounts.filter { $0.id != id }.map { color(for: $0.id) })
        let automatic = AccountColor.allCases.first(where: { !used.contains($0) }) ?? .blue
        preferences.iconColors[id] = automatic.rawValue
    }
    func toggleAppearance(for id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        appearanceAccountID = appearanceAccountID == id ? nil : id
    }
    func closeAppearance() { appearanceAccountID = nil }
    @discardableResult
    func setIcon(_ icon: AccountIcon, for id: String) -> Bool {
        guard accounts.contains(where: { $0.id == id }) else { return false }
        preferences.icons[id] = icon.rawValue
        return true
    }
    func setMode(_ mode: DisplayMode) { preferences.mode = mode }
    func setMenuBarMode(_ mode: MenuBarMode) { preferences.menuBarMode = mode }
    func setMenuBarStyle(_ style: MenuBarStyle) { preferences.menuBarStyle = style }
    func setSummaryShortcut(_ shortcut: SummaryShortcut) { preferences.summaryShortcut = shortcut }
    func setShowMenuBarNames(_ show: Bool) { preferences.showMenuBarNames = show }
    func select(_ id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        preferences.selectedAccountID = id
    }
    @discardableResult
    func rename(_ id: String, to text: String) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accounts.contains(where: { $0.id == id }), !clean.isEmpty, clean.count <= 24 else { return false }
        preferences.aliases[id] = clean
        return true
    }
    func start() {
        started = true
        syncClaude(notify: false)
        if !isDemo { refresh() }
    }
    func refresh() {
        guard !suspended else { return }
        if isDemo {
            guard !isRefreshing else { return }
            isRefreshing = true
            demoGeneration += 1
            let generation = demoGeneration
            refreshTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard let self, generation == demoGeneration else { return }
                lastDemoRefresh = Date()
                isRefreshing = false
                finishManualAttempt("demo", succeeded: true)
            }
            return
        }
        syncClaude()
        for id in profileOrder { enqueue(id) }
        pump()
    }
    func refreshManually() {
        guard !isRefreshing, canRefresh else { return }
        refreshActionResult = nil
        manualRefreshSucceeded = 0
        manualRefreshFailed = 0
        if isDemo {
            manualRefreshSkipped = 0
            manualRefreshPending = ["demo"]
        } else {
            manualRefreshPending = Set(profileOrder.filter { canRetryConnection($0) })
            manualRefreshSkipped = profileOrder.count - manualRefreshPending.count
        }
        refresh()
    }
    private func finishManualAttempt(_ id: String, succeeded: Bool) {
        guard manualRefreshPending.remove(id) != nil else { return }
        if succeeded { manualRefreshSucceeded += 1 } else { manualRefreshFailed += 1 }
        guard manualRefreshPending.isEmpty else { return }
        refreshActionResult = RefreshActionResult(succeeded: manualRefreshSucceeded, failed: manualRefreshFailed,
            skipped: manualRefreshSkipped, interrupted: false, finishedAt: Date())
    }
    func refreshHelp(now: Date = Date()) -> String {
        if suspended { return "갱신 일시 정지 중입니다. Mac이 깨어나면 다시 확인합니다." }
        if isRefreshing { return "갱신 중입니다. 완료될 때까지 기다려주세요." }
        if isDemo { return "샘플 데이터를 다시 읽습니다. 실제 계정은 조회하지 않습니다." }
        if claudeConnected && (profileOrder.isEmpty || canRefresh) {
            return "Codex는 직접 조회합니다. Claude는 새 응답이 오면 상태줄에서 갱신됩니다."
        }
        if profileOrder.isEmpty { return "먼저 계정 관리에서 계정을 연결해주세요." }
        if canRefresh { return "연결된 계정의 사용량을 지금 확인합니다. 조회 제한을 받은 계정은 기다립니다." }
        if let retry = profileOrder.compactMap({ runtimes[$0]?.blockedUntil }).filter({ $0 > now }).min() {
            return "조회 제한 대기 중 · 약 \(max(1, Int(ceil(retry.timeIntervalSince(now)))))초 후 다시 시도할 수 있습니다."
        }
        return "지금은 갱신할 수 없습니다. 연결 상태 진단을 확인해주세요."
    }
    func refreshPresentation(now: Date = Date()) -> RefreshPresentation {
        if suspended { return RefreshPresentation(title: "갱신 일시 정지", symbol: "pause.circle", needsAttention: false) }
        if isRefreshing { return RefreshPresentation(title: "갱신 중…", symbol: "arrow.triangle.2.circlepath", needsAttention: false) }
        if let result = refreshActionResult, now.timeIntervalSince(result.finishedAt) < 10 {
            return RefreshPresentation(title: result.message, symbol: result.needsAttention ? "exclamationmark.circle" : "checkmark.circle.fill", needsAttention: result.needsAttention)
        }
        if profileOrder.isEmpty && claudeConnected {
            return RefreshPresentation(title: claudeStatus, symbol: "clock", needsAttention: false)
        }
        if !isDemo && profileOrder.isEmpty { return RefreshPresentation(title: "계정 연결 필요", symbol: "person.badge.plus", needsAttention: true) }
        if !canRefresh, let retry = profileOrder.compactMap({ runtimes[$0]?.blockedUntil }).filter({ $0 > now }).min() {
            return RefreshPresentation(title: "\(max(1, Int(ceil(retry.timeIntervalSince(now)))))초 후 재시도", symbol: "clock", needsAttention: true)
        }
        if !isDemo && connectionDiagnostics(now: now).contains(where: { $0.id != ClaudeBridge.accountID && ($0.phase == .failed || $0.phase == .duplicate || $0.phase == .stale) }) {
            return RefreshPresentation(title: "연결 확인 필요", symbol: "exclamationmark.triangle", needsAttention: true)
        }
        if let updated = isDemo ? lastDemoRefresh : lastUpdated {
            return RefreshPresentation(title: "\(updated.formatted(date: .omitted, time: .shortened)) 갱신", symbol: "checkmark.circle", needsAttention: false)
        }
        return RefreshPresentation(title: isDemo ? "예시" : "조회 대기", symbol: isDemo ? "flask" : "clock", needsAttention: false)
    }
    private func enqueue(_ id: String) {
        guard !suspended, let runtime = runtimes[id], active[id] == nil, !queue.contains(id),
              runtime.blockedUntil.map({ Date() >= $0 }) ?? true else { return }
        runtime.automatic?.cancel()
        runtime.nextAttemptAt = nil
        runtime.status = "조회 대기"
        queue.append(id)
    }
    private func pump() {
        guard !suspended else { return }
        while active.count < 2, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let runtime = runtimes[id] else { continue }
            runtime.generation += 1
            let generation = runtime.generation
            runtime.status = "조회 중…"
            runtime.lastAttemptAt = Date()
            active[id] = Task { [weak self] in
                let result: Result<CodexSnapshot, BoundFailure>
                do { result = .success(try await CodexClient().fetch(configuration: runtime.configuration)) }
                catch { result = .failure(error as? BoundFailure ?? BoundFailure(identity: nil, reason: .unavailable)) }
                self?.complete(id: id, generation: generation, result: result)
            }
        }
        publish()
    }
    private func complete(id: String, generation: Int, result: Result<CodexSnapshot, BoundFailure>) {
        // CodexClient has already reaped its child before releasing this global slot.
        active[id] = nil
        guard let runtime = runtimes[id] else { finishManualAttempt(id, succeeded: false); pump(); return }
        guard runtime.generation == generation, !suspended else {
            if !suspended { enqueue(id); pump() }
            else { publish() }
            return
        }
        switch result {
        case .success(let snapshot):
            if let expected = runtime.expectedID, expected != snapshot.accountID {
                fail(runtime, BoundFailure(identity: nil, reason: .identityChanged))
            } else if profileOrder.contains(where: { other in other != id && runtimes[other]?.account?.id == snapshot.accountID }) {
                runtime.account = nil
                runtime.updatedAt = nil
                runtime.lastFailure = nil
                runtime.duplicateAccount = true
                runtime.status = "같은 계정이 이미 연결되어 있습니다"
                schedule(runtime, after: 60)
            } else {
                runtime.account = UsageAccount(id: snapshot.accountID, defaultName: snapshot.email ?? "Codex 계정", symbol: "person", limits: snapshot.limits, email: snapshot.email, planType: snapshot.planType)
                runtime.updatedAt = snapshot.fetchedAt
                runtime.lastSuccessAt = snapshot.fetchedAt
                runtime.lastFailure = nil
                runtime.duplicateAccount = false
                runtime.failures = 0
                runtime.blockedUntil = nil
                runtime.status = snapshot.limits.isEmpty ? "제공된 한도 없음" : "조회 완료"
                schedule(runtime, after: 60)
                if let account = runtime.account { onFreshSnapshot?(account, snapshot.fetchedAt) }
            }
        case .failure(let failure): fail(runtime, failure)
        }
        finishManualAttempt(id, succeeded: runtime.lastFailure == nil && !runtime.duplicateAccount)
        publish()
        pump()
    }
    private func fail(_ runtime: ProfileRuntime, _ failure: BoundFailure) {
        runtime.lastFailure = failure.reason
        runtime.duplicateAccount = false
        if failure.identity == nil || failure.identity != runtime.account?.id || failure.reason == .identityChanged || failure.reason == .unsupportedAuth {
            runtime.account = nil
            runtime.updatedAt = nil
        }
        runtime.failures = min(runtime.failures + 1, 6)
        var delay = min(900, 30 * pow(2, Double(runtime.failures - 1)))
        if case .rateLimited(let hint) = failure.reason, let hint, hint <= 86_400 { delay = max(delay, hint) }
        delay += Double.random(in: 0...delay * 0.15)
        runtime.blockedUntil = Date().addingTimeInterval(delay)
        runtime.status = failure.reason.message + (runtime.account == nil ? "" : " · 마지막 정상값")
        schedule(runtime, after: delay)
    }
    private func schedule(_ runtime: ProfileRuntime, after delay: TimeInterval) {
        runtime.automatic?.cancel()
        runtime.nextAttemptAt = nil
        guard started, !suspended else { return }
        runtime.nextAttemptAt = Date().addingTimeInterval(delay)
        let id = runtime.id
        runtime.automatic = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            enqueue(id)
            pump()
        }
    }
    private func publish() {
        guard !isDemo else { return }
        var seen = Set<String>()
        accounts = profileOrder.compactMap { runtimes[$0]?.account }.filter { seen.insert($0.id).inserted }
        let codexCount = accounts.count
        if let claudeAccount { accounts.append(claudeAccount) }
        reconcileSelectedAccount()
        if let appearanceAccountID, !accounts.contains(where: { $0.id == appearanceAccountID }) { self.appearanceAccountID = nil }
        // Remember automatic colors by identity so removing another profile does not change them.
        for account in accounts where preferences.iconColors[account.id] == nil { resetColor(for: account.id) }
        isRefreshing = !active.isEmpty || !queue.isEmpty
        lastUpdated = profileOrder.compactMap { runtimes[$0]?.updatedAt }.max()
        let errors = profileOrder.compactMap { runtimes[$0] }.filter { $0.failures > 0 || $0.status.contains("이미 연결") }
        if isRefreshing { statusMessage = "Codex CLI · 계정별 갱신 중…" }
        else if let error = errors.first { statusMessage = error.status }
        else if claudeConnected { statusMessage = (codexCount > 0 ? "Codex \(codexCount)개 · " : "") + "Claude " + claudeStatus }
        else { statusMessage = accounts.isEmpty ? "연결된 Codex 계정 없음" : "Codex CLI · \(accounts.count)개 계정 조회 완료" }
    }
    private func reconcileSelectedAccount() {
        let selected = preferences.selectedAccountID
        guard let first = accounts.first, !accounts.contains(where: { $0.id == selected }) else { return }
        // A connected profile can be queued or unavailable without a snapshot.
        if selected.hasPrefix("codex:") {
            if preferences.profiles.contains(where: { $0.expectedAccountID == selected }) { return }
            // The default CLI profile has no stored identity. Wait until it is known.
            if let primary = runtimes["default"], primary.account == nil, !primary.duplicateAccount {
                guard let binding = try? CredentialBinding.read(home: primary.configuration.home),
                      binding.accountID != selected else { return }
            }
        }
        preferences.selectedAccountID = first.id
    }
    func accountStatus(_ id: String) -> String? {
        if id == ClaudeBridge.accountID { return claudeStatus }
        guard !isDemo else { return nil }
        return profileOrder.compactMap { runtimes[$0] }.first(where: { $0.account?.id == id })?.status
    }
    func accountUpdatedAt(_ id: String) -> Date? {
        if id == ClaudeBridge.accountID { return claudeSample?.observedAt }
        return profileOrder.compactMap { runtimes[$0] }.first(where: { $0.account?.id == id })?.updatedAt
    }
    func canRetryConnection(_ id: String, now: Date = Date()) -> Bool {
        guard !isDemo, !suspended, let runtime = runtimes[id] else { return false }
        return active[id] == nil && !queue.contains(id) && (runtime.blockedUntil.map { now >= $0 } ?? true)
    }
    func retryConnection(_ id: String) {
        guard canRetryConnection(id) else { return }
        enqueue(id)
        pump()
    }
    func connectionDiagnostics(now: Date = Date()) -> [ConnectionDiagnostic] {
        if isDemo {
            return [
                ConnectionDiagnostic(id: "demo-personal", name: "개인 계정", email: nil, phase: .healthy,
                    reason: nil, guidance: "현재 정상 조회된 값입니다.", lastAttemptAt: now.addingTimeInterval(-20),
                    lastSuccessAt: now.addingTimeInterval(-18), nextAttemptAt: now.addingTimeInterval(42),
                    failureCount: 0, retainsSnapshot: false, canRetry: false),
                ConnectionDiagnostic(id: "demo-work", name: "업무 계정", email: nil, phase: .failed,
                    reason: CodexFailure.timeout.message, guidance: CodexFailure.timeout.diagnosticGuidance,
                    lastAttemptAt: now.addingTimeInterval(-45), lastSuccessAt: now.addingTimeInterval(-180),
                    nextAttemptAt: now.addingTimeInterval(30), failureCount: 2, retainsSnapshot: true, canRetry: false),
                ConnectionDiagnostic(id: "demo-login", name: "추가 계정", email: nil, phase: .failed,
                    reason: CodexFailure.authentication.message, guidance: CodexFailure.authentication.diagnosticGuidance,
                    lastAttemptAt: now.addingTimeInterval(-10), lastSuccessAt: nil,
                    nextAttemptAt: now.addingTimeInterval(25), failureCount: 1, retainsSnapshot: false, canRetry: false)
            ]
        }
        var results: [ConnectionDiagnostic] = profileOrder.enumerated().compactMap { index, id in
            guard let runtime = runtimes[id] else { return nil }
            let identity = runtime.account?.id ?? runtime.expectedID
            let name = runtime.account.map { self.name(for: $0) }
                ?? identity.flatMap { preferences.aliases[$0] }
                ?? (id == "default" ? "기본 Codex CLI" : "추가 계정 \(index + 1)")
            let phase: ConnectionPhase
            if suspended { phase = .paused }
            else if active[id] != nil { phase = .refreshing }
            else if queue.contains(id) { phase = .queued }
            else if runtime.duplicateAccount { phase = .duplicate }
            else if runtime.lastFailure != nil { phase = .failed }
            else if let account = runtime.account, let updated = runtime.updatedAt {
                let expired = account.limits.contains { $0.resetsAt.map { now >= $0 } ?? false }
                phase = now.timeIntervalSince(updated) >= 180 || expired ? .stale : .healthy
            } else { phase = .waiting }
            let guidance: String
            if suspended { guidance = "앱이 절전 등으로 갱신을 쉬고 있습니다. 복귀하면 다시 확인합니다." }
            else if phase == .refreshing || phase == .queued { guidance = "조회가 끝나면 상태가 자동으로 갱신됩니다." }
            else if runtime.duplicateAccount { guidance = "다른 연결에서 같은 계정을 조회하고 있습니다. 계정 관리에서 중복 연결을 확인해주세요." }
            else if let failure = runtime.lastFailure { guidance = failure.diagnosticGuidance }
            else if phase == .stale { guidance = "최근 값 또는 초기화 이후 값을 확인해야 합니다. 다시 확인을 눌러주세요." }
            else if phase == .healthy { guidance = runtime.account?.limits.isEmpty == true ? "연결은 정상이며 제공된 한도 구간이 없습니다. 무제한을 뜻하지는 않습니다." : "현재 정상 조회된 값입니다." }
            else { guidance = "아직 정상 조회가 완료되지 않았습니다." }
            return ConnectionDiagnostic(id: id, name: name, email: runtime.account?.email, phase: phase,
                reason: runtime.duplicateAccount ? "같은 계정이 이미 연결되어 있습니다" : runtime.lastFailure?.message,
                guidance: guidance, lastAttemptAt: runtime.lastAttemptAt, lastSuccessAt: runtime.lastSuccessAt,
                nextAttemptAt: runtime.nextAttemptAt, failureCount: runtime.failures,
                retainsSnapshot: runtime.lastFailure != nil && runtime.account != nil,
                canRetry: canRetryConnection(id, now: now))
        }
        if let account = claudeAccount {
            let received = claudeSample?.observedAt
            let phase: ConnectionPhase = suspended ? .paused : account.limits.isEmpty ? .waiting : claudeWarning(now: now) == nil ? .healthy : .stale
            results.append(ConnectionDiagnostic(id: account.id, name: name(for: account), email: nil, phase: phase,
                reason: claudeWarning(now: now), guidance: "Claude Code를 새로 실행하고 구독 계정으로 질문하세요. 응답에 포함된 한도만 표시합니다.",
                lastAttemptAt: received, lastSuccessAt: account.limits.isEmpty ? nil : received, nextAttemptAt: nil,
                failureCount: 0, retainsSnapshot: phase == .stale, canRetry: false))
        }
        return results
    }
    func accountWarning(for account: UsageAccount, now: Date = Date()) -> String? {
        guard !isDemo else { return nil }
        if account.isClaude { return claudeWarning(now: now) }
        let runtime = profileOrder.compactMap { runtimes[$0] }.first { $0.account?.id == account.id }
        return SnapshotHealth.warning(failed: (runtime?.failures ?? 0) > 0, updatedAt: runtime?.updatedAt,
            resetsAt: menuBarLimit(for: account)?.resetsAt, now: now)
    }
    func refreshCandidates() {
        guard let configuration else { return }
        candidates = ProfileDiscovery.discover(base: configuration, userHome: discoveryHome)
        let available = candidates.filter { !isRegistered($0) }.count
        accountMessage = available == 0 ? "계정 검색 완료 · 추가할 로그인 계정이 없습니다." : "계정 검색 완료 · \(available)개 계정을 추가할 수 있습니다."
    }
    func isRegistered(_ candidate: ProfileCandidate) -> Bool {
        if runtimes["default"] != nil, let configuration, candidate.home.resolvingSymlinksInPath().path == configuration.home.resolvingSymlinksInPath().path { return true }
        if runtimes["default"] != nil, let configuration, let primary = try? CredentialBinding.read(home: configuration.home), primary.accountID == candidate.id { return true }
        return preferences.profiles.contains { $0.expectedAccountID == candidate.id }
    }
    func conflictingProfile(for candidate: ProfileCandidate) -> CodexProfile? {
        preferences.profiles.first {
            $0.expectedAccountID != candidate.id &&
            URL(fileURLWithPath: $0.homePath).resolvingSymlinksInPath().standardizedFileURL.path == candidate.home.path
        }
    }
    @discardableResult
    func addProfile(_ candidate: ProfileCandidate, replacing confirmed: CodexProfile? = nil) -> Bool {
        guard let configuration else { return false }
        guard let current = try? ProfileDiscovery.candidate(home: candidate.home, source: candidate.source), current.id == candidate.id else {
            accountMessage = "프로필 계정이 바뀌었습니다. 목록을 다시 확인해주세요."
            return false
        }
        guard !isRegistered(current) else { accountMessage = "이미 연결된 계정입니다"; return false }
        let conflict = conflictingProfile(for: current)
        guard conflict == confirmed else {
            accountMessage = "이 폴더의 연결이 바뀌었습니다. 목록에서 다시 확인해주세요."
            return false
        }
        if current.home.resolvingSymlinksInPath().path == configuration.home.resolvingSymlinksInPath().path {
            preferences.defaultProfileDisconnected = false
            runtimes["default"] = ProfileRuntime(id: "default", configuration: configuration, expectedID: nil)
            profileOrder.insert("default", at: 0)
            accountMessage = "기본 계정을 다시 연결했습니다"
            if started { enqueue("default"); pump() } else { publish() }
            return true
        }
        let profile = CodexProfile(id: UUID().uuidString, homePath: current.home.path, expectedAccountID: current.id)
        if let previous = conflict {
            guard let index = preferences.profiles.firstIndex(of: previous),
                  let position = profileOrder.firstIndex(of: previous.id) else { return false }
            guard active[previous.id] == nil else {
                accountMessage = "이전 계정을 조회 중입니다. 갱신이 끝나면 다시 연결해주세요."
                return false
            }
            runtimes.removeValue(forKey: previous.id)?.automatic?.cancel()
            queue.removeAll { $0 == previous.id }
            finishManualAttempt(previous.id, succeeded: false)
            preferences.profiles[index] = profile
            profileOrder[position] = profile.id
        } else {
            preferences.profiles.append(profile)
            profileOrder.append(profile.id)
        }
        runtimes[profile.id] = ProfileRuntime(id: profile.id, configuration: profile.configuration(using: configuration), expectedID: profile.expectedAccountID)
        accountMessage = conflict == nil ? "계정을 추가했습니다" : "새 계정으로 연결을 변경했습니다."
        if started { enqueue(profile.id); pump() } else { publish() }
        return true
    }
    func candidateForFolder(_ home: URL) -> ProfileCandidate? {
        guard let candidate = try? ProfileDiscovery.candidate(home: home, source: "선택한 프로필") else {
            accountMessage = "이 폴더에서 Codex ChatGPT 로그인을 확인할 수 없습니다"
            return nil
        }
        candidates.removeAll { $0.home.path == candidate.home.path || $0.id == candidate.id }
        candidates.append(candidate)
        return candidate
    }
    var connectionConfiguration: CodexConfiguration? { configuration }
    var connectedAccounts: [ConnectedAccount] {
        if isDemo {
            return orderedAccounts.map { ConnectedAccount(id: $0.id, accountID: $0.id, name: name(for: $0), email: nil, source: "샘플 계정", status: "연결됨") }
        }
        var results: [ConnectedAccount] = profileOrder.compactMap { id in
            guard let runtime = runtimes[id] else { return nil }
            let binding = try? CredentialBinding.read(home: runtime.configuration.home)
            let validBinding = binding.flatMap { runtime.expectedID == nil || runtime.expectedID == $0.accountID ? $0 : nil }
            let identity = runtime.account?.id ?? runtime.expectedID ?? validBinding?.accountID
            let email = runtime.account?.email ?? validBinding?.email
            let label = runtime.account.map { name(for: $0) } ?? identity.flatMap { preferences.aliases[$0] } ?? email ?? (id == "default" ? "기본 Codex 계정" : "계정 확인 필요")
            return ConnectedAccount(id: id, accountID: identity, name: label, email: email,
                source: id == "default" ? "기본 Codex CLI" : "추가 연결", status: runtime.status)
        }
        if let account = claudeAccount {
            results.append(ConnectedAccount(id: account.id, accountID: account.id, name: name(for: account),
                email: nil, source: "Claude Code 상태줄", status: claudeStatus))
        }
        return results
    }
    var registeredProfiles: [CodexProfile] { preferences.profiles }
    func profileStatus(_ id: String) -> String { runtimes[id]?.status ?? "연결 대기" }
    func removeProfile(_ id: String) {
        if id == ClaudeBridge.accountID { disconnectClaude(); return }
        guard let runtime = runtimes.removeValue(forKey: id) else { return }
        if id == "default" { preferences.defaultProfileDisconnected = true }
        runtime.generation += 1
        runtime.automatic?.cancel()
        finishManualAttempt(id, succeeded: false)
        active[id]?.cancel()
        queue.removeAll { $0 == id }
        profileOrder.removeAll { $0 == id }
        preferences.profiles.removeAll { $0.id == id }
        accountMessage = "연결을 해제했습니다. 로그인 정보는 유지됩니다."
        publish()
        pump()
    }
    func pause() {
        if !manualRefreshPending.isEmpty {
            manualRefreshPending.removeAll()
            refreshActionResult = RefreshActionResult(succeeded: manualRefreshSucceeded, failed: manualRefreshFailed,
                skipped: manualRefreshSkipped, interrupted: true, finishedAt: Date())
        }
        suspended = true
        demoGeneration += 1
        refreshTask?.cancel()
        queue.removeAll()
        for runtime in runtimes.values { runtime.generation += 1; runtime.automatic?.cancel(); runtime.nextAttemptAt = nil }
        for task in active.values { task.cancel() }
        if isDemo { isRefreshing = false } else { publish() }
    }
    func resume() {
        suspended = false
        syncClaude()
        for runtime in runtimes.values {
            if let blocked = runtime.blockedUntil, blocked > Date() { schedule(runtime, after: blocked.timeIntervalSinceNow) }
            else { enqueue(runtime.id) }
        }
        pump()
    }
    func stop() { pause(); refreshTask = nil }
    func shutdown() async {
        let demo = refreshTask
        pause()
        let jobs = Array(active.values)
        await demo?.value
        for job in jobs { await job.value }
        active.removeAll()
        refreshTask = nil
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: Self.preferencesKey) }
    }
}
