import Foundation
import CryptoKit
import Darwin

@main
struct LiveCheck {
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        let config = CodexConfiguration.discover()
        let authURL = config.home.appendingPathComponent("auth.json")
        let before = (try? Data(contentsOf: authURL)).map { SHA256.hash(data: $0) }
        do {
            let snapshot = try await CodexClient().fetch(configuration: config)
            let after = (try? Data(contentsOf: authURL)).map { SHA256.hash(data: $0) }
            let valid = snapshot.limits.allSatisfy { DisplayMode.used.percent(used: $0.usedPercent) != nil }
            print("live-fetch=PASS windows=\(snapshot.limits.count) valid-values=\(valid) auth-file-unchanged=\(before == after)")
            guard !snapshot.limits.isEmpty && valid else { exit(EXIT_FAILURE) }
        } catch let failure as BoundFailure {
            print("live-fetch=FAIL category=\(failure.reason.message)")
            exit(EXIT_FAILURE)
        } catch {
            print("live-fetch=FAIL details-suppressed")
            exit(EXIT_FAILURE)
        }
    }
}
