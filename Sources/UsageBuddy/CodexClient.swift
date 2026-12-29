import Foundation
import CryptoKit
import Darwin
import OSLog

struct CodexConfiguration: Sendable {
    let executable: URL
    let home: URL
    let timeout: TimeInterval
    static func discover() -> Self {
        let env = ProcessInfo.processInfo.environment
        let home = env["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let paths = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        let executable = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? paths[0]
        return Self(executable: URL(fileURLWithPath: executable), home: home, timeout: 25)
    }
}

enum CodexFailure: Error, Equatable, Sendable {
    case missingCLI, authentication, unsupportedAuth, identityChanged, invalidResponse, timeout, unavailable, cancelled
    case rateLimited(retryAfter: TimeInterval?)
    var message: String {
        switch self {
        case .missingCLI: "Codex CLI를 찾지 못했습니다"
        case .authentication: "Codex CLI 로그인이 필요합니다"
        case .unsupportedAuth: "ChatGPT 구독 로그인이 필요합니다"
        case .identityChanged: "계정이 바뀌어 이전 데이터를 분리했습니다"
        case .invalidResponse: "조회 응답을 확인할 수 없습니다"
        case .timeout: "조회 시간이 초과됐습니다"
        case .unavailable: "사용량을 조회할 수 없습니다"
        case .cancelled: "조회가 취소됐습니다"
        case .rateLimited: "조회 제한 · 잠시 후 다시 시도합니다"
        }
    }
}

struct BoundFailure: Error, Sendable {
    let identity: String?
    let reason: CodexFailure
}

struct CredentialBinding: Equatable, Sendable {
    let workspace: String
    let subject: String
    let email: String?
    var accountID: String {
        let data = try! JSONEncoder().encode([workspace, subject])
        return "codex:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func read(home: URL) throws -> Self {
        // Native auth is only read. Tokens are never copied to app preferences, IPC or logs.
        let url = home.appendingPathComponent("auth.json")
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576,
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let token = tokens["id_token"] as? String else { throw CodexFailure.authentication }
        let pieces = token.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3 else { throw CodexFailure.authentication }
        var base64 = String(pieces[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let payload = Data(base64Encoded: base64),
              let claims = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else { throw CodexFailure.authentication }
        let auth = claims["https://api.openai.com/auth"] as? [String: Any] ?? [:]
        guard let workspace = tokens["account_id"] as? String ?? auth["chatgpt_account_id"] as? String,
              let subject = claims["sub"] as? String ?? auth["chatgpt_user_id"] as? String,
              !workspace.isEmpty, !subject.isEmpty else { throw CodexFailure.authentication }
        return Self(workspace: workspace, subject: subject, email: (claims["email"] as? String)?.lowercased())
    }
}

struct CodexSnapshot: Sendable {
    let email: String?
    let accountID: String
    let limits: [UsageLimit]
    let fetchedAt: Date
    let planType: String?
}

struct AccountResponse: Decodable, Equatable {
    struct Account: Decodable, Equatable {
        let type: String
        let email: String?
        let planType: String?
    }
    let account: Account?
    func validate(binding: CredentialBinding) throws {
        guard let account else { throw CodexFailure.authentication }
        guard account.type == "chatgpt" else { throw CodexFailure.unsupportedAuth }
        guard account.email?.lowercased() == binding.email else { throw CodexFailure.identityChanged }
    }
}

struct RateLimitsResponse: Decodable {
    struct Window: Decodable {
        let usedPercent: Double?
        let windowDurationMins: Int?
        let resetsAt: Double?
    }
    struct Bucket: Decodable {
        let limitName: String?
        let planType: String?
        let primary: Window?
        let secondary: Window?
    }
    let accountId: String?
    let rateLimits: Bucket?
    let rateLimitsByLimitId: [String: Bucket]?
    func resolvedPlan(accountPlan: String?) -> String? {
        if let plan = SubscriptionPlan.known(accountPlan) { return plan }
        if let buckets = rateLimitsByLimitId {
            if let plan = SubscriptionPlan.known(buckets["codex"]?.planType) { return plan }
            let plans = Set(buckets.values.compactMap { SubscriptionPlan.known($0.planType) })
            return plans.count == 1 ? plans.first : nil
        }
        return SubscriptionPlan.known(rateLimits?.planType)
    }
    func limits() -> [UsageLimit] {
        let buckets = rateLimitsByLimitId ?? rateLimits.map { ["codex": $0] } ?? [:]
        let keys = buckets.keys.sorted { a, b in a == "codex" ? b != "codex" : b == "codex" ? false : a < b }
        return keys.flatMap { key -> [UsageLimit] in
            guard let bucket = buckets[key] else { return [] }
            return [("primary", bucket.primary), ("secondary", bucket.secondary)].compactMap { slot, window in
                guard let window else { return nil }
                let duration = Self.duration(window.windowDurationMins)
                let label = key == "codex" ? duration : "\(String((bucket.limitName ?? key).prefix(40))) · \(duration)"
                return UsageLimit(id: key + ":" + slot, label: label, usedPercent: window.usedPercent,
                                  resetsAt: window.resetsAt.flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
                                  windowDurationMins: window.windowDurationMins.flatMap { $0 > 0 ? $0 : nil })
            }
        }
    }
    static func duration(_ minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "구간" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)일" }
        if minutes % 60 == 0 { return "\(minutes / 60)시간" }
        return "\(minutes)분"
    }
}

// One bounded child process per fetch, with no shared credential refresh implementation.
final class CodexClient: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?
    private func isCancelled() -> Bool { lock.withLock { cancelled } }
    func cancel() {
        lock.withLock {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }
    func fetch(configuration: CodexConfiguration) async throws -> CodexSnapshot {
        try await withTaskCancellationHandler {
            try await Task.detached(priority: .utility) { try self.fetchBlocking(configuration) }.value
        } onCancel: { self.cancel() }
    }
    private func fetchBlocking(_ config: CodexConfiguration) throws -> CodexSnapshot {
        var binding: CredentialBinding?
        let snapshot: CodexSnapshot
        var stage = "credentials"
        var rpcErrorCode = 0
        do {
            guard !isCancelled() else { throw CodexFailure.cancelled }
            let before = try CredentialBinding.read(home: config.home)
            binding = before
            guard FileManager.default.isExecutableFile(atPath: config.executable.path) else { throw CodexFailure.missingCLI }
            let child = Process()
            let input = Pipe(), output = Pipe()
            child.executableURL = config.executable
            child.arguments = ["app-server", "--stdio", "-c", "analytics.enabled=false", "-c", "cli_auth_credentials_store=\"file\""]
            let allowed = ["HOME", "TMPDIR", "LANG", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "SSL_CERT_FILE", "SSL_CERT_DIR", "CODEX_CA_CERTIFICATE"]
            var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
            environment["CODEX_HOME"] = config.home.path
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            environment["RUST_LOG"] = "off"
            child.environment = environment
            child.currentDirectoryURL = FileManager.default.temporaryDirectory
            child.standardInput = input
            child.standardOutput = output
            child.standardError = FileHandle.nullDevice
            defer {
                try? input.fileHandleForWriting.close()
                if child.isRunning { child.terminate() }
                let end = Date().addingTimeInterval(1)
                while child.isRunning && Date() < end { usleep(10_000) }
                if child.isRunning { _ = Darwin.kill(child.processIdentifier, SIGKILL) }
                if child.processIdentifier > 0 { child.waitUntilExit() }
                try? output.fileHandleForReading.close()
                lock.withLock { process = nil }
            }
            stage = "launch"
            try lock.withLock {
                guard !cancelled else { throw CodexFailure.cancelled }
                try child.run()
                process = child
            }
            let deadline = Date().addingTimeInterval(config.timeout)
            var buffer = Data(), total = 0, nextID = 0
            func send(_ message: [String: Any]) throws {
                var data = try JSONSerialization.data(withJSONObject: message)
                data.append(10)
                try input.fileHandleForWriting.write(contentsOf: data)
            }
            func rpc(_ method: String, _ params: [String: Any]? = nil) throws -> Data {
                stage = method
                nextID += 1
                let id = nextID
                var message: [String: Any] = ["id": id, "method": method]
                if let params { message["params"] = params }
                try send(message)
                while Date() < deadline {
                    if isCancelled() { throw CodexFailure.cancelled }
                    while let newline = buffer.firstIndex(of: 10) {
                        let line = buffer.prefix(upTo: newline)
                        buffer.removeSubrange(...newline)
                        if line.isEmpty { continue }
                        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { throw CodexFailure.invalidResponse }
                        if let method = json["method"] as? String {
                            if let requestID = json["id"] {
                                try send(["id": requestID, "error": ["code": -32601, "message": "Unsupported in usage client"]])
                            }
                            _ = method // Notifications never become request responses.
                            continue
                        }
                        guard (json["id"] as? Int) == id else { continue }
                        if let error = json["error"] as? [String: Any] {
                            rpcErrorCode = error["code"] as? Int ?? 0
                            throw Self.classify(error)
                        }
                        guard let result = json["result"] else { throw CodexFailure.invalidResponse }
                        return try JSONSerialization.data(withJSONObject: result)
                    }
                    var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
                    let ready = Darwin.poll(&descriptor, 1, 100)
                    if ready < 0 { if errno == EINTR { continue }; throw CodexFailure.unavailable }
                    if ready == 0 { continue }
                    var bytes = [UInt8](repeating: 0, count: 65536)
                    let count = Darwin.read(descriptor.fd, &bytes, bytes.count)
                    guard count > 0 else { throw CodexFailure.unavailable }
                    total += count
                    guard total <= 2_097_152 else { throw CodexFailure.invalidResponse }
                    buffer.append(contentsOf: bytes.prefix(count))
                }
                throw CodexFailure.timeout
            }
            _ = try rpc("initialize", ["clientInfo": ["name": "usagebuddy", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"], "capabilities": ["experimentalApi": false]])
            try send(["method": "initialized"])
            let first = try JSONDecoder().decode(AccountResponse.self, from: rpc("account/read", ["refreshToken": false]))
            try first.validate(binding: before)
            let rates = try JSONDecoder().decode(RateLimitsResponse.self, from: rpc("account/rateLimits/read"))
            let last = try JSONDecoder().decode(AccountResponse.self, from: rpc("account/read", ["refreshToken": false]))
            let after = try CredentialBinding.read(home: config.home)
            guard first.account?.type == last.account?.type, first.account?.email == last.account?.email, before == after,
                  rates.accountId == nil || rates.accountId == before.workspace else { throw CodexFailure.identityChanged }
            try last.validate(binding: after)
            snapshot = CodexSnapshot(email: last.account?.email, accountID: before.accountID, limits: rates.limits(), fetchedAt: Date(), planType: rates.resolvedPlan(accountPlan: last.account?.planType))
        } catch {
            let reason = isCancelled() ? CodexFailure.cancelled : (error as? CodexFailure ?? (error is DecodingError ? .invalidResponse : .unavailable))
            // Only fixed phase names and numeric codes; never native text, IDs or payloads.
            Logger(subsystem: "dev.usagebuddy.app", category: "collector").error("Fetch failed stage=\(stage, privacy: .public) rpc=\(rpcErrorCode) code=\((error as NSError).code)")
            // Do not retain stale values if credentials became unreadable or switched during an error.
            let current = try? CredentialBinding.read(home: config.home)
            if reason == .authentication, let binding, let current, current != binding {
                throw BoundFailure(identity: nil, reason: .identityChanged)
            }
            let identity = current == binding ? current?.accountID : nil
            throw BoundFailure(identity: identity, reason: reason)
        }
        // The child can replace its credentials while processing EOF. Recheck after
        // the deferred teardown has reaped it, comparing identity rather than tokens.
        guard !isCancelled() else { throw BoundFailure(identity: nil, reason: .cancelled) }
        guard let finalBinding = try? CredentialBinding.read(home: config.home) else {
            throw BoundFailure(identity: nil, reason: .authentication)
        }
        guard finalBinding == binding else { throw BoundFailure(identity: nil, reason: .identityChanged) }
        return snapshot
    }
    static func classify(_ error: [String: Any]) -> CodexFailure {
        let message = (error["message"] as? String ?? "").lowercased()
        let details = error["data"] as? [String: Any] ?? [:]
        if message.contains("429") || message.contains("rate limit") || message.contains("too many requests") {
            let hint = details["retryAfterSeconds"] as? Double
            return .rateLimited(retryAfter: hint.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
        }
        if message.contains("401") || message.contains("unauthorized") || message.contains("not logged") || message.contains("authentication") {
            return .authentication
        }
        return .unavailable
    }
}
