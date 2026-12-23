import XCTest
@testable import Stitch

/// Claude Code installed with npm under a node version manager (nvm, volta, asdf, mise, fnm, pnpm) is found,
/// and node is on the PATH it runs with, for installs that start with `#!/usr/bin/env node` (review finding 6).
final class AINodeInstallTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("StitchNode-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func tool(_ relative: String) throws {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    func testAnNvmInstallIsFoundNewestNodeFirst() throws {
        try tool(".nvm/versions/node/v9.11.2/bin/claude")
        try tool(".nvm/versions/node/v20.1.0/bin/claude")
        let found = AIAnalysis.findCLI(home: home) { $0.hasPrefix(self.home.path) && FileManager.default.isExecutableFile(atPath: $0) }
        XCTAssertEqual(found?.path, home.appendingPathComponent(".nvm/versions/node/v20.1.0/bin/claude").path)
    }

    func testOtherVersionManagersAreLookedIn() throws {
        let candidates = AIAnalysis.cliCandidates(home: home).map(\.path)
        for place in [".volta/bin/claude", ".asdf/shims/claude", ".local/share/mise/shims/claude", "Library/pnpm/claude"] {
            XCTAssertTrue(candidates.contains(home.appendingPathComponent(place).path), place)
        }
        try tool("Library/Application Support/fnm/node-versions/v22.3.0/installation/bin/claude")
        XCTAssertTrue(AIAnalysis.cliCandidates(home: home).map(\.path)
            .contains(home.appendingPathComponent("Library/Application Support/fnm/node-versions/v22.3.0/installation/bin/claude").path))
    }

    func testNodeFromAVersionManagerIsOnThePath() throws {
        try tool(".nvm/versions/node/v20.1.0/bin/node")
        let cli = home.appendingPathComponent(".claude/local/claude")
        let env = AIRunner.environment(base: ["PATH": "/usr/bin:/bin"], cli: cli, home: home)
        let path = env["PATH"]?.split(separator: ":").map(String.init) ?? []
        XCTAssertEqual(path.first, cli.deletingLastPathComponent().path)
        XCTAssertTrue(path.contains(home.appendingPathComponent(".nvm/versions/node/v20.1.0/bin").path), path.description)
        XCTAssertFalse(path.contains(home.appendingPathComponent(".volta/bin").path), "only folders that are there")
    }
}
