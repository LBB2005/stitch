import XCTest
@testable import Stitch

/// Not signed in: the panel offers "Sign In in Terminal…", which opens Terminal running the person's own
/// `claude` (the path Stitch found), in an empty folder, where Claude Code walks them through signing in.
final class AISignInTests: XCTestCase {
    func testNotSignedInIsKnownByItsMessage() {
        XCTAssertEqual(AIAnalysis.plainFailure("Not logged in · Please run /login"), AIAnalysis.notSignedIn)
        var state = AIState()
        state.phase = .failed(AIAnalysis.notSignedIn)
        XCTAssertTrue(state.needsSignIn)
        state.phase = .failed("Claude is busy right now. Try again in a minute.")
        XCTAssertFalse(state.needsSignIn)
        state.phase = .done
        XCTAssertFalse(state.needsSignIn)
    }

    func testTheScriptRunsTheirOwnClaudeQuoted() {
        let script = AIAnalysis.signInScript(cli: URL(fileURLWithPath: "/Users/o'neil/my tools/claude"),
                                             folder: URL(fileURLWithPath: "/tmp/Stitch/1/job"))
        XCTAssertTrue(script.hasPrefix("#!/bin/zsh\n"), script)
        XCTAssertTrue(script.contains("cd '/tmp/Stitch/1/job' || exit 1\n"), script)
        XCTAssertTrue(script.contains("exec '/Users/o'\\''neil/my tools/claude'\n"), script)
        XCTAssertTrue(script.contains("ask again"), "says what to do after")
        XCTAssertFalse(script.contains("--bare"))
    }

    /// The script really runs: zsh starts the stand-in claude, in the folder, even with a quote and a space in
    /// its path.
    func testTheScriptRunsInZsh() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AISignIn-\(UUID().uuidString)")
        let tools = root.appendingPathComponent("o'neil tools", isDirectory: true)
        let folder = root.appendingPathComponent("job", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cli = tools.appendingPathComponent("claude")
        try "#!/bin/zsh\necho \"ran in $PWD\"\n".write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let script = root.appendingPathComponent("Sign in.command")
        try AIAnalysis.signInScript(cli: cli, folder: folder).write(to: script, atomically: true, encoding: .utf8)

        let zsh = Process()
        zsh.executableURL = URL(fileURLWithPath: "/bin/zsh")
        zsh.arguments = [script.path]
        zsh.environment = ["TERM": "dumb", "PATH": "/usr/bin:/bin"]
        let out = Pipe()
        zsh.standardOutput = out
        zsh.standardError = out
        try zsh.run()
        zsh.waitUntilExit()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(zsh.terminationStatus, 0, said)
        XCTAssertTrue(said.contains("ran in \(folder.resolvingSymlinksInPath().path)") || said.contains("ran in \(folder.path)"), said)
    }
}
