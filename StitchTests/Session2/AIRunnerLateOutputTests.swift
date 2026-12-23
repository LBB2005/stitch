import XCTest
@testable import Stitch

/// Output a child writes after Stitch stopped waiting for it (2 s after Claude Code exits) is dropped: nothing
/// reaches the panel after the answer is in, where it would run into the next answer. (After a result line the
/// parser ignores everything anyway; this is a streamed answer with no result line.)
final class AIRunnerLateOutputTests: XCTestCase {
    private final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var times: [Date] = []
        func add() { lock.withLock { times.append(Date()) } }
        func after(_ date: Date) -> Int { lock.withLock { times.filter { $0 > date }.count } }
    }

    func testOutputAfterTheAnswerIsInIsDropped() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AIRunnerLate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cli = dir.appendingPathComponent("claude")
        try """
            #!/bin/sh
            cat > /dev/null
            echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Done."}}}'
            (sleep 4; echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"late"}}}') &
            exit 0
            """.write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let events = Events()
        let answer = try await AIRunner.run(cli: cli, arguments: ["-p"], prompt: "Summarize", in: dir,
                                            timeout: 60, idleTimeout: 60) { _ in events.add() }
        let returned = Date()
        XCTAssertEqual(answer, "Done.")
        try await Task.sleep(for: .seconds(4))
        XCTAssertEqual(events.after(returned), 0, "an event arrived after the answer was in")
    }
}
