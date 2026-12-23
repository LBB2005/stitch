import XCTest
@testable import Stitch

/// A CSV that isn't UTF-8 was always read as Windows Latin 1, so one saved in Mac Roman (Excel for Mac's plain
/// "Comma Separated Values") came out "RenŽe, MontrŽal, OÕBrien, ZŸrich".
final class CSVMacRomanTests: XCTestCase {
    private let text = "Name,City\nRenée,Montréal\nO’Brien,Zürich\n"

    func testAMacRomanFileReadsRight() throws {
        let data = try XCTUnwrap(text.data(using: .macOSRoman))
        XCTAssertEqual(CSVConverter.decode(data), text)
    }

    func testAWindowsFileStillReadsRight() throws {
        let windows = text + "“Quoted” – don’t\nSão Paulo,café — menu\n"
        let data = try XCTUnwrap(windows.data(using: .windowsCP1252))
        XCTAssertEqual(CSVConverter.decode(data), windows)
    }

    func testWindowsQuotesAloneStayWindows() throws {
        let quotes = "Note\nshe said “don’t” and left\n"
        let data = try XCTUnwrap(quotes.data(using: .windowsCP1252))
        XCTAssertEqual(CSVConverter.decode(data), quotes)
    }

    func testUTF8IsUnchanged() {
        XCTAssertEqual(CSVConverter.decode(Data(text.utf8)), text)
    }
}
