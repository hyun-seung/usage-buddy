import Foundation
import Darwin

// No AppKit launch, auth lookups, network calls or CLI subprocesses on the status line path.
umask(0o077)
let bridge = ClaudeBridge.local
let args = CommandLine.arguments
guard args.count == 2 else { exit(2) }
if args[1] == "--connect-if-new" {
    do {
        try bridge.connect(allowExisting: false)
        print("claude-statusline=registered")
    } catch {
        print("claude-statusline=unchanged")
        exit(1)
    }
    exit(0)
}
guard let id = UUID(uuidString: args[1]) else { exit(2) }
var data = Data()
while let chunk = try? FileHandle.standardInput.read(upToCount: 65536), !chunk.isEmpty {
    data.append(chunk)
    guard data.count <= 1_048_576 else { exit(0) }
}
guard let sample = ClaudeSample.parse(data) else { exit(0) }
do {
    try bridge.write(sample, id: id)
    print(sample.statusLine)
} catch { exit(0) }
