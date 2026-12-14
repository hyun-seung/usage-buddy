import Foundation
import Combine
import Darwin

// Only the official CLI performs browser login and writes its own credentials in a fresh isolated home.
final class CodexLoginClient: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?
    func cancel() {
        lock.withLock {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }
    func login(configuration: CodexConfiguration) async throws -> ProfileCandidate {
        try await withTaskCancellationHandler {
            try await Task.detached(priority: .utility) { try self.run(configuration) }.value
        } onCancel: { self.cancel() }
    }
    private func run(_ configuration: CodexConfiguration) throws -> ProfileCandidate {
        guard FileManager.default.isExecutableFile(atPath: configuration.executable.path) else { throw CodexFailure.missingCLI }
        let child = Process()
        child.executableURL = configuration.executable
        child.arguments = ["login", "-c", "analytics.enabled=false", "-c", "cli_auth_credentials_store=\"file\""]
        let allowed = ["HOME", "TMPDIR", "LANG", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "SSL_CERT_FILE", "SSL_CERT_DIR", "CODEX_CA_CERTIFICATE"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        environment["CODEX_HOME"] = configuration.home.path
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        environment["RUST_LOG"] = "off"
        child.environment = environment
        child.currentDirectoryURL = FileManager.default.temporaryDirectory
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        defer {
            if child.isRunning { child.terminate() }
            let end = Date().addingTimeInterval(1)
            while child.isRunning && Date() < end { usleep(10_000) }
            if child.isRunning { _ = Darwin.kill(child.processIdentifier, SIGKILL) }
            if child.processIdentifier > 0 { child.waitUntilExit() }
            lock.withLock { process = nil }
        }
        try lock.withLock {
            guard !cancelled else { throw CodexFailure.cancelled }
            try child.run()
            process = child
        }
        let deadline = Date().addingTimeInterval(configuration.timeout)
        while child.isRunning {
            if lock.withLock({ cancelled }) { throw CodexFailure.cancelled }
            guard Date() < deadline else { throw CodexFailure.timeout }
            usleep(50_000)
        }
        if lock.withLock({ cancelled }) { throw CodexFailure.cancelled }
        guard child.terminationStatus == 0 else { throw CodexFailure.authentication }
        return try ProfileDiscovery.candidate(home: configuration.home, source: "UsageBuddy 로그인")
    }
}

@MainActor
final class AccountLoginController: ObservableObject {
    @Published private(set) var isWorking = false
    @Published private(set) var message: String?
    private let configuration: CodexConfiguration?
    private let root: URL
    private var task: Task<Void, Never>?
    var canStart: Bool { configuration != nil && !isWorking }
    init(configuration: CodexConfiguration?, root: URL? = nil) {
        self.configuration = configuration
        self.root = root ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/UsageBuddy/Profiles")
    }
    func start(store: UsageStore) {
        guard canStart, let configuration else { return }
        isWorking = true
        message = "브라우저에서 추가할 ChatGPT 계정으로 로그인해주세요. 완료되면 자동으로 연결됩니다."
        task = Task { [weak self] in
            guard let self else { return }
            let home = root.appendingPathComponent(UUID().uuidString)
            var keep = false
            var created = false
            defer {
                // The path is this attempt's newly created UUID directory, never an existing imported profile.
                if created && !keep { try? FileManager.default.removeItem(at: home) }
                isWorking = false
            }
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                created = true
                let isolated = CodexConfiguration(executable: configuration.executable, home: home, timeout: 300)
                let candidate = try await CodexLoginClient().login(configuration: isolated)
                try Task.checkCancellation()
                if store.addProfile(candidate) {
                    keep = true
                    store.refreshCandidates()
                    message = "계정을 추가했습니다. 연결된 계정에서 표시 여부를 선택하세요."
                } else { message = store.accountMessage ?? "계정을 추가하지 못했습니다." }
            } catch {
                if Task.isCancelled || (error as? CodexFailure) == .cancelled { message = "계정 추가를 취소했습니다." }
                else if (error as? CodexFailure) == .timeout { message = "로그인 대기 시간이 지났습니다. 새 계정 로그인을 다시 눌러주세요." }
                else if (error as? CodexFailure) == .missingCLI { message = "Codex CLI를 찾지 못했습니다. 설치 후 다시 시도해주세요." }
                else { message = "로그인을 완료하지 못했습니다. 다른 로그인 창이 열려 있다면 닫은 뒤 다시 시도해주세요." }
            }
        }
    }
    func clearMessage() { if !isWorking { message = nil } }
    func cancel() { task?.cancel() }
    func shutdown() async { task?.cancel(); await task?.value; task = nil }
}
