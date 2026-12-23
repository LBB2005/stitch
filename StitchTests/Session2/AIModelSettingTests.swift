import XCTest
@testable import Stitch

/// Settings → General → Ask AI model: Claude Code's own default unless the person picks one; the choice is
/// saved and goes to `claude -p` as --model.
@MainActor
final class AIModelSettingTests: XCTestCase {
    private let suite = "StitchAIModelSettingTests"

    override func setUp() { UserDefaults().removePersistentDomain(forName: suite) }
    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testTheDefaultIsClaudeCodesOwn() {
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(prefs.aiModel, "")
        XCTAssertEqual(Preferences.aiModels.first?.alias, "")
        XCTAssertFalse(AIAnalysis.arguments(model: prefs.aiModel).contains("--model"))
    }

    func testAChoiceIsSavedAndSent() {
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.aiModel = "sonnet"
        let again = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(again.aiModel, "sonnet")
        let args = AIAnalysis.arguments(model: again.aiModel)
        let at = try? XCTUnwrap(args.firstIndex(of: "--model"))
        XCTAssertEqual(at.map { args[$0 + 1] }, "sonnet")
    }

    func testTheChoicesAreTheCLIsAliases() {
        XCTAssertEqual(Preferences.aiModels.map(\.alias), ["", "fable", "opus", "sonnet", "haiku"])
    }

    func testAnUnknownSavedChoiceFallsBackToTheDefault() {
        UserDefaults(suiteName: suite)!.set("--dangerously-skip-permissions", forKey: "aiModel")
        XCTAssertEqual(Preferences(defaults: UserDefaults(suiteName: suite)!).aiModel, "",
                       "only a listed alias is ever passed to the CLI")
    }
}
