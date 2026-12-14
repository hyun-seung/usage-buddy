import Foundation

struct CodexProfile: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let homePath: String
    let expectedAccountID: String
    func configuration(using base: CodexConfiguration) -> CodexConfiguration {
        CodexConfiguration(executable: base.executable, home: URL(fileURLWithPath: homePath), timeout: base.timeout)
    }
}

struct ConnectedAccount: Identifiable {
    let id: String
    let accountID: String?
    let name: String
    let email: String?
    let source: String
    let status: String
}

struct ProfileCandidate: Identifiable, Sendable {
    let id: String
    let home: URL
    let email: String?
    let source: String
}

enum ProfileDiscovery {
    static func candidate(home: URL, source: String) throws -> ProfileCandidate {
        let canonical = home.resolvingSymlinksInPath().standardizedFileURL
        let binding = try CredentialBinding.read(home: canonical)
        return ProfileCandidate(id: binding.accountID, home: canonical, email: binding.email, source: source)
    }
    static func discover(base: CodexConfiguration, userHome: URL = FileManager.default.homeDirectoryForCurrentUser) -> [ProfileCandidate] {
        let home = userHome
        let roots: [(URL, String, String)] = [
            (home.appendingPathComponent("Library/Application Support/UsageBuddy/Profiles"), "", "UsageBuddy 로그인"),
            (home.appendingPathComponent("Library/Application Support/orca/codex-accounts"), "home", "Orca 로그인"),
            (home.appendingPathComponent(".paseo/account-switcher/accounts"), "codex", "Paseo 로그인")
        ]
        var found: [ProfileCandidate] = []
        if let current = try? candidate(home: base.home, source: "기본 Codex CLI") { found.append(current) }
        for (root, leaf, source) in roots {
            let directories = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for directory in directories.sorted(by: { $0.path < $1.path }).prefix(64) {
                if let item = try? candidate(home: leaf.isEmpty ? directory : directory.appendingPathComponent(leaf), source: source),
                   !found.contains(where: { $0.id == item.id }) { found.append(item) }
            }
        }
        return found
    }
}

@MainActor
final class ProfileRuntime {
    let id: String
    let configuration: CodexConfiguration
    let expectedID: String?
    var account: UsageAccount?
    var status = "조회 대기"
    var updatedAt: Date?
    var failures = 0
    var lastFailure: CodexFailure?
    var duplicateAccount = false
    var lastAttemptAt: Date?
    var lastSuccessAt: Date?
    var nextAttemptAt: Date?
    var blockedUntil: Date?
    var generation = 0
    var automatic: Task<Void, Never>?
    init(id: String, configuration: CodexConfiguration, expectedID: String?) {
        self.id = id
        self.configuration = configuration
        self.expectedID = expectedID
    }
}
