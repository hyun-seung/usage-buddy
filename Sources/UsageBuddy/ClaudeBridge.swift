import Foundation
import CryptoKit

// Only normalized fields cross the process boundary. Never cache the status line input.
struct ClaudeSample: Codable, Equatable {
    struct Window: Codable, Equatable {
        let used: Double
        let reset: Int?
        var valid: Bool {
            (0...100).contains(used) && (reset.map { (1...253402300799).contains($0) } ?? true)
        }
    }
    let sessionHash: String
    let observedAt: Date
    let fiveHour: Window?
    let sevenDay: Window?
    var hasUsage: Bool { fiveHour != nil || sevenDay != nil }

    private struct Input: Decodable {
        struct Rate: Decodable {
            let used_percentage: Double
            let resets_at: Int?
            var window: Window? {
                let value = Window(used: used_percentage, reset: resets_at)
                return value.valid ? value : nil
            }
        }
        struct Limits: Decodable {
            let five_hour: Rate?
            let seven_day: Rate?
        }
        let session_id: String
        let rate_limits: Limits?
    }

    static func parse(_ data: Data, now: Date = Date()) -> Self? {
        guard data.count <= 1_048_576, let input = try? JSONDecoder().decode(Input.self, from: data),
              !input.session_id.isEmpty else { return nil }
        let limits = input.rate_limits
        let short = limits?.five_hour?.window
        let week = limits?.seven_day?.window
        if short == nil && week == nil && (limits?.five_hour != nil || limits?.seven_day != nil) { return nil }
        let hash = SHA256.hash(data: Data(input.session_id.utf8)).map { String(format: "%02x", $0) }.joined()
        return Self(sessionHash: hash, observedAt: now, fiveHour: short, sevenDay: week)
    }

    var statusLine: String {
        let values = [("5h", fiveHour), ("7d", sevenDay)].compactMap { label, window -> String? in
            guard let window else { return nil }
            return "\(label) \(String(format: "%.1f", window.used))%"
        }
        return values.isEmpty ? "Claude Code" : "Claude · used " + values.joined(separator: " · ")
    }
}

struct ClaudeBridge {
    static let accountID = "claude:statusline"
    let settings: URL
    let directory: URL
    let helper: URL

    static var local: Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return Self(settings: home.appendingPathComponent(".claude/settings.json"),
                    directory: home.appendingPathComponent("Library/Application Support/UsageBuddy/Claude"),
                    helper: Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("UsageBuddyClaude"))
    }

    enum Issue: LocalizedError {
        case conflict, changed, unavailable
        var errorDescription: String? {
            switch self {
            case .conflict: "이미 다른 Claude 상태줄이 설정되어 있습니다. 기존 설정을 유지했습니다."
            case .changed: "Claude 설정 파일이 변경됐거나 안전하게 편집할 수 없습니다. 설정을 확인해주세요."
            case .unavailable: "Claude 상태줄을 연결하지 못했습니다. 앱 설치 위치와 파일 권한을 확인해주세요."
            }
        }
    }

    private var prefix: String { "'" + helper.path.replacingOccurrences(of: "'", with: "'\\''") + "' " }
    private func config() throws -> (Data?, [String: Any]) {
        guard FileManager.default.fileExists(atPath: settings.path) else { return (nil, [:]) }
        let attributes = try FileManager.default.attributesOfItem(atPath: settings.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size <= 1_048_576 else { throw Issue.changed }
        let data = try Data(contentsOf: settings)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Issue.changed }
        return (data, object)
    }
    private func registration(_ config: [String: Any]) -> UUID? {
        guard let line = config["statusLine"] as? [String: Any], line["type"] as? String == "command",
              let command = line["command"] as? String, command.hasPrefix(prefix),
              let id = UUID(uuidString: String(command.dropFirst(prefix.count))),
              command == prefix + id.uuidString else { return nil }
        return id
    }
    func currentID() -> UUID? {
        guard let (_, object) = try? config() else { return nil }
        return registration(object)
    }
    private func save(_ object: [String: Any], replacing original: Data?) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data([10])
        let parent = settings.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try config().0 == original else { throw Issue.changed }
        try data.write(to: settings, options: original == nil ? .withoutOverwriting : .atomic)
    }
    @discardableResult
    func connect(allowExisting: Bool) throws -> UUID {
        let (data, object) = try config()
        if let id = registration(object) { return id }
        guard object["statusLine"] == nil else { throw Issue.conflict }
        guard data == nil || allowExisting else { throw Issue.changed }
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw Issue.unavailable }
        let id = UUID()
        var updated = object
        updated["statusLine"] = ["type": "command", "command": prefix + id.uuidString]
        try save(updated, replacing: data)
        return id
    }
    func disconnect(_ id: UUID) throws {
        let (data, object) = try config()
        guard registration(object) == id, let line = object["statusLine"] as? [String: Any], line.count == 2 else { throw Issue.changed }
        var updated = object
        updated.removeValue(forKey: "statusLine")
        try save(updated, replacing: data)
        try? FileManager.default.removeItem(at: file(id))
    }
    func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }
    func write(_ sample: ClaudeSample, id: UUID) throws {
        guard currentID() == id else { throw Issue.changed }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(sample).write(to: file(id), options: .atomic)
    }
    func read(_ id: UUID, now: Date) -> ClaudeSample? {
        let url = file(id)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size < 4096,
              let data = try? Data(contentsOf: url),
              let sample = try? JSONDecoder().decode(ClaudeSample.self, from: data),
              sample.sessionHash.count == 64, sample.sessionHash.allSatisfy(\.isHexDigit),
              sample.fiveHour?.valid != false, sample.sevenDay?.valid != false,
              sample.observedAt <= now.addingTimeInterval(30), sample.observedAt.timeIntervalSince1970 > 0 else { return nil }
        return sample
    }
}
