import XCTest
@testable import Stitch

/// The runner, against fake `claude` scripts: streams, errors, a tool that quits without reading the prompt,
/// cancelling, going quiet, and a missing tool.
final class AIRunnerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("AIRunner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func fake(_ body: String) throws -> URL {
        let url = dir.appendingPathComponent("claude-\(UUID().uuidString.prefix(6))")
        try ("#!/bin/sh\n" + body).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [AIAnalysis.Event] = []
        func add(_ e: AIAnalysis.Event) { lock.withLock { events.append(e) } }
        var all: [AIAnalysis.Event] { lock.withLock { events } }
    }

    private func run(_ cli: URL, prompt: String = "Summarize", timeout: TimeInterval = 20, idle: TimeInterval = 20,
                     into collected: Collected = Collected()) async throws -> String {
        try await Self.run(cli, in: dir, prompt: prompt, timeout: timeout, idle: idle, into: collected)
    }

    private static func run(_ cli: URL, in dir: URL, prompt: String = "Summarize", timeout: TimeInterval = 20,
                            idle: TimeInterval = 20, into collected: Collected = Collected()) async throws -> String {
        try await AIRunner.run(cli: cli, arguments: ["-p"], prompt: prompt, in: dir, timeout: timeout,
                               idleTimeout: idle) { collected.add($0) }
    }

    private static let delta1 = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Rent is "}}}"#
    private static let delta2 = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"$1,200 (p. 1)."}}}"#
    private static let result = #"{"type":"result","subtype":"success","is_error":false,"result":"Rent is $1,200 (p. 1)."}"#

    func testStreamsTheAnswerAndReturnsIt() async throws {
        let cli = try fake("""
        cat > "\(dir.path)/stdin.txt"
        echo '\(Self.delta1)'
        sleep 0.2
        echo '\(Self.delta2)'
        echo '\(Self.result)'
        """)
        let collected = Collected()
        let answer = try await run(cli, prompt: "What is the rent?", into: collected)
        XCTAssertEqual(answer, "Rent is $1,200 (p. 1).")
        XCTAssertEqual(collected.all, [.text("Rent is "), .text("$1,200 (p. 1)."), .finished("Rent is $1,200 (p. 1).")])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("stdin.txt"), encoding: .utf8), "What is the rent?",
                       "the prompt goes in on stdin, not on the command line")
    }

    func testAnErrorResultIsThrown() async throws {
        let cli = try fake(#"""
        cat > /dev/null
        echo '{"type":"result","subtype":"success","is_error":true,"result":"Invalid API key · Please run /login"}'
        """#)
        do {
            _ = try await run(cli)
            XCTFail("should throw")
        } catch let error as AIRunner.Failure {
            XCTAssertEqual(error, .failed("Invalid API key · Please run /login"))
        }
    }

    func testAToolThatDiesSaysWhyFromStderr() async throws {
        let cli = try fake("""
        echo 'error: unknown option --tools' >&2
        exit 2
        """)
        do {
            _ = try await run(cli, prompt: String(repeating: "A long document. ", count: 50_000))
            XCTFail("should throw")
        } catch let error as AIRunner.Failure {
            XCTAssertEqual(error, .failed("error: unknown option --tools"),
                           "a tool that quits without reading a long prompt doesn't hang or kill Stitch")
        }
    }

    func testCancellingStopsTheTool() async throws {
        let cli = try fake("""
        cat > /dev/null
        echo '\(Self.delta1)'
        sleep 30
        """)
        let started = Date()
        let folder: URL = dir
        let task = Task { try await Self.run(cli, in: folder) }
        try await Task.sleep(for: .milliseconds(500))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("should throw")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testAToolThatGoesQuietIsStopped() async throws {
        let cli = try fake("""
        cat > /dev/null
        sleep 30
        """)
        let started = Date()
        do {
            _ = try await run(cli, idle: 1)
            XCTFail("should throw")
        } catch let error as AIRunner.Failure {
            XCTAssertEqual(error, .timedOut)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testAMissingToolSaysSo() async throws {
        do {
            _ = try await run(dir.appendingPathComponent("no-such-claude"))
            XCTFail("should throw")
        } catch let error as AIRunner.Failure {
            guard case .couldNotStart = error else { return XCTFail("\(error)") }
        }
    }

    func testTheEnvironmentFindsTheToolsFolderAndDropsSessionVariables() {
        let env = AIRunner.environment(base: ["PATH": "/usr/bin:/bin", "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli",
                                              "HOME": "/Users/me"],
                                       cli: URL(fileURLWithPath: "/Users/me/.local/bin/claude"),
                                       home: URL(fileURLWithPath: "/Users/me"))
        let path = env["PATH"]?.split(separator: ":").map(String.init) ?? []
        XCTAssertEqual(path.first, "/Users/me/.local/bin")
        XCTAssertEqual(path.filter { $0 == "/usr/bin" }.count, 1, "no folder twice")
        XCTAssertNil(env["CLAUDECODE"])
        XCTAssertNil(env["CLAUDE_CODE_ENTRYPOINT"])
        XCTAssertEqual(env["HOME"], "/Users/me")
    }
}
