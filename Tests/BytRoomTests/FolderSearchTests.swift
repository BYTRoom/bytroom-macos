import Foundation
import XCTest
@testable import BytRoom

final class FolderSearchTests: XCTestCase {
    private var temporary: URL!

    override func setUpWithError() throws {
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent("bytroom-search-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temporary)
    }

    func testSearchStaysInsideSelectedFolderAndSkipsSymbolicLinks() throws {
        let manager = FileManager.default
        let root = temporary.appendingPathComponent("root", isDirectory: true)
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        let outside = temporary.appendingPathComponent("outside", isDirectory: true)
        try manager.createDirectory(at: nested, withIntermediateDirectories: true)
        try manager.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data().write(to: nested.appendingPathComponent("report.txt"))
        try Data().write(to: root.appendingPathComponent(".report-hidden"))
        try Data().write(to: outside.appendingPathComponent("report-outside.txt"))
        try manager.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: outside)

        let (items, limited, unreadable) = FolderSearchEngine.search(root: root, term: "report", isCancelled: { false })
        XCTAssertEqual(Set(items.map(\.relativePath)), Set(["nested/report.txt", ".report-hidden"]))
        XCTAssertFalse(limited)
        XCTAssertFalse(unreadable)
    }

    func testSearchStopsAtResultLimit() throws {
        for index in 0..<501 {
            try Data().write(to: temporary.appendingPathComponent("match-\(index).txt"))
        }
        let (items, limited, _) = FolderSearchEngine.search(root: temporary, term: "match", isCancelled: { false })
        XCTAssertEqual(items.count, 500)
        XCTAssertTrue(limited)
    }

    func testSearchCanBeCancelled() throws {
        try Data().write(to: temporary.appendingPathComponent("match.txt"))
        let (items, _, _) = FolderSearchEngine.search(root: temporary, term: "match", isCancelled: { true })
        XCTAssertTrue(items.isEmpty)
    }
}
