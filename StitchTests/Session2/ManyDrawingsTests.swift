import XCTest
@testable import Stitch

/// Edit PDF grouped a page's pieces by comparing every pair, on the main thread: 8,000 small drawings took about
/// 5 s and 20,000 about 30 s, with the window frozen.
final class ManyDrawingsTests: XCTestCase {
    private let page = CGSize(width: 612, height: 792)

    private func drawing(_ r: CGRect) -> MuPDFDocument.PageObject { .init(kind: .drawing, box: r) }

    func testEightThousandSmallDrawingsAreQuick() {
        var objects: [MuPDFDocument.PageObject] = []
        for row in 0..<80 { for col in 0..<100 {
            objects.append(drawing(CGRect(x: 6 + CGFloat(col) * 6, y: 20 + CGFloat(row) * 6, width: 2, height: 2)))
        } }
        let start = Date()
        let items = PageItems.items(chars: [], objects: objects, page: 0, pageSize: page)
        let seconds = Date().timeIntervalSince(start)
        XCTAssertEqual(items.count, 8000, "none of them touch")
        XCTAssertLessThan(seconds, 1.5, "took \(seconds) s")
    }

    func testGroupsAreTheSameAsComparingEveryPair() {
        var seed: UInt64 = 42
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) % 10_000) / 10_000
        }
        let rects = (0..<400).map { _ in
            CGRect(x: next() * 560, y: next() * 740, width: 1 + next() * 30, height: 1 + next() * 30)
        }
        let items = PageItems.items(chars: [], objects: rects.map(drawing), page: 0, pageSize: page)

        // Every pair, by hand: the groups are the connected sets of overlapping (slightly grown) boxes.
        var parent = Array(rects.indices)
        func find(_ i: Int) -> Int { var i = i; while parent[i] != i { i = parent[i] }; return i }
        let probes = rects.map { $0.insetBy(dx: -0.5, dy: -0.5) }
        for i in rects.indices { for j in rects.indices where j > i && probes[i].intersects(probes[j]) {
            let a = find(i), b = find(j)
            if a != b { parent[b] = a }
        } }
        var groups: [Int: CGRect] = [:]
        for i in rects.indices { groups[find(i), default: .null] = groups[find(i), default: .null].union(rects[i]) }
        let expected = Set(groups.values.map { "\($0)" })
        XCTAssertEqual(items.count, groups.count)
        XCTAssertEqual(Set(items.map { "\($0.rect)" }), expected)
    }
}
