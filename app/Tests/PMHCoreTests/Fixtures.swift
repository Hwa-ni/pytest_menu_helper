import Foundation
@testable import PMHCore

func tempDir() -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pmh-test-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func t(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

func pluginMissingCheck() -> EnvCheck {
    EnvCheck(status: .actionNeeded, report: nil,
             issues: [PMHCore.Issue(code: .pluginMissing, severity: .actionNeeded, message: "플러그인이 없습니다", fixCommand: "uv pip ...")])
}
