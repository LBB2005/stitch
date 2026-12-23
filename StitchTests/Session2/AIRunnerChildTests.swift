import XCTest
@testable import Stitch

/// Claude Code exits but something it started keeps its output open: the answer still arrives soon after the
/// exit, instead of "Writing…" waiting for the child (review finding 9).
final class AIRunnerChildTests: XCTestCase {
    func testAnAnswerArrivesWhenAChildKeepsTheOutputOpen() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AIRunnerChild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cli = dir.appendingPathComponent("claude")
        try """
            #!/bin/sh
            cat > /dev/null
            echo '{"type":"result","subtype":"success","is_error":false,"result":"Done."}'
            sleep 20 &
            exit 0
            """.write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let started = Date()
        let answer = try await AIRunner.run(cli: cli, arguments: ["-p"], prompt: "Summarize", in: dir,
                                            timeout: 60, idleTimeout: 60) { _ in }
        XCTAssertEqual(answer, "Done.")
        XCTAssertLessThan(Date().timeIntervalSince(started), 8, "waited for the child, not just the tool")
    }
}
