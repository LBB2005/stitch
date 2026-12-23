import XCTest
@testable import Stitch

/// Quitting Stitch stops any `claude` still answering: it would otherwise run on after the app is gone, using
/// the person's Claude usage for an answer nobody will see.
final class AIQuitTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("AIQuit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func slowTool() throws -> (cli: URL, pidFile: URL) {
        let pidFile = dir.appendingPathComponent("pid")
        let cli = dir.appendingPathComponent("claude")
        try "#!/bin/sh\necho $$ > \"\(pidFile.path)\"\nexec sleep 30\n".write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        return (cli, pidFile)
    }

    private func pid(in file: URL) async -> pid_t? {
        for _ in 0..<100 {
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) { return pid }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    private func alive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    func testStopAllStopsARunningTool() async throws {
        let (cli, pidFile) = try slowTool()
        let folder = dir!
        let run = Task { try await AIRunner.run(cli: cli, arguments: ["-p"], prompt: "SLOW", in: folder) { _ in } }
        let started = await pid(in: pidFile)
        let pid = try XCTUnwrap(started, "the tool started")
        XCTAssertTrue(alive(pid))
        AIRunner.stopAll()
        var gone = false
        for _ in 0..<40 where !gone {
            try? await Task.sleep(for: .milliseconds(50))
            gone = !alive(pid)
        }
        XCTAssertTrue(gone, "the tool is still running after stopAll")
        do {
            _ = try await run.value
            XCTFail("a stopped run doesn't return an answer")
        } catch {}
        run.cancel()
    }

    func testAFinishedRunIsNotKept() async throws {
        let cli = dir.appendingPathComponent("claude-quick")
        try "#!/bin/sh\ncat > /dev/null\necho '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Done.\"}'\n"
            .write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let answer = try await AIRunner.run(cli: cli, arguments: ["-p"], prompt: "Hi", in: dir) { _ in }
        XCTAssertEqual(answer, "Done.")
        XCTAssertEqual(AIRunner.liveCount, 0)
    }
}
