import PDFKit
import XCTest
@testable import Stitch

/// M8: OfficeConverter. Cancelling an Excel conversion killed the fit-to-width macro run, then `convert` fell
/// through to a second `--convert-to` run that started with the task already cancelled, so nothing stopped it
/// and it ran to the end. And every run shared one LibreOffice profile, so two conversions at once broke each other.
final class BugScanM8Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func rtf(_ name: String, _ text: String) throws -> URL {
        let url = fx.url(name)
        try Data(#"{\rtf1\ansi "#.utf8 + Data(text.utf8) + Data("}".utf8)).write(to: url)
        return url
    }

    /// A real .xlsx, made by LibreOffice with its own throwaway profile (not Stitch's).
    private func xlsx(_ name: String) throws -> URL {
        let csv = fx.url(name + ".csv")
        var text = (1...12).map { "Header \($0)" }.joined(separator: ",") + "\n"
        for r in 1...30 { text += (1...12).map { "R\(r)C\($0)" }.joined(separator: ",") + "\n" }
        try Data(text.utf8).write(to: csv)
        let process = Process()
        process.executableURL = try XCTUnwrap(OfficeConverter.sofficeURL, "LibreOffice must be installed for this test")
        let profile = fx.dir.appendingPathComponent("maker-profile", isDirectory: true)
        process.arguments = ["-env:UserInstallation=\(profile.absoluteString)", "--headless", "--norestore",
                             "--convert-to", "xlsx", "--outdir", fx.dir.path, csv.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let out = fx.url(name + ".xlsx")
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
        return out
    }

    private static func outcome(_ task: Task<URL, Error>) async -> String {
        do {
            let url = try await task.value
            return "converted \(url.lastPathComponent)"
        } catch is CancellationError {
            return "cancelled"
        } catch {
            return "failed: \(error.localizedDescription)"
        }
    }

    /// A job that is already cancelled when it reaches the Excel conversion must not run LibreOffice at all.
    func testCancelledExcelConversionDoesNotRun() async throws {
        let book = try xlsx("Book")
        let dir = fx.dir
        let gate = AsyncStream<Void>.makeStream()
        let task = Task<URL, Error> {
            for await _ in gate.stream { break }
            return try await OfficeConverter.convert(book, workDir: dir, fitSheetsToWidth: true)
        }
        task.cancel()
        gate.continuation.yield()
        let result = await Self.outcome(task)
        XCTAssertEqual(result, "cancelled", "a cancelled Excel conversion still ran LibreOffice to the end")
    }

    /// Cancelling while the fit-to-width macro runs ends the conversion as a cancellation, quickly, without
    /// starting the plain `--convert-to` fallback.
    func testCancelDuringExcelMacroStopsTheConversion() async throws {
        let book = try xlsx("Book")
        let dir = fx.dir
        let task = Task<URL, Error> {
            try await OfficeConverter.convert(book, workDir: dir, fitSheetsToWidth: true)
        }
        try await Task.sleep(for: .milliseconds(500))
        let start = Date()
        task.cancel()
        let result = await Self.outcome(task)
        XCTAssertEqual(result, "cancelled", "Cancel during the macro run fell through to a second conversion")
        XCTAssertLessThan(Date().timeIntervalSince(start), 10, "the conversion kept running after Cancel")
    }

    /// A Word conversion cancelled before it starts is a cancellation, not "LibreOffice couldn't convert it".
    func testCancelledWordConversionIsACancellation() async throws {
        let doc = try rtf("Essay.rtf", "Hello from Word")
        let dir = fx.dir
        let gate = AsyncStream<Void>.makeStream()
        let task = Task<URL, Error> {
            for await _ in gate.stream { break }
            return try await OfficeConverter.convert(doc, workDir: dir)
        }
        task.cancel()
        gate.continuation.yield()
        let result = await Self.outcome(task)
        XCTAssertEqual(result, "cancelled")
    }

    /// Two conversions at once (the menu bar panel and a window's Combine) both succeed.
    func testTwoConversionsAtOnceBothSucceed() async throws {
        let a = try rtf("First.rtf", "First document text")
        let b = try rtf("Second.rtf", "Second document text")
        let dir = fx.dir
        async let first = Self.outcome(Task { try await OfficeConverter.convert(a, workDir: dir) })
        async let second = Self.outcome(Task { try await OfficeConverter.convert(b, workDir: dir) })
        let results = await [first, second]
        XCTAssertEqual(results, ["converted First.pdf", "converted Second.pdf"])
    }
}
