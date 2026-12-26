import AppKit
import XCTest
@testable import AquariusPerformance

final class VisibleNodesTextTests: XCTestCase, @unchecked Sendable {
    /// Copied from the committed Copy All action in 6bba95e, not from the new encoder.
    private func baseline(_ nodes: [TreeNode]) -> Data {
        Data(nodes.map { (0 ..< $0.depth).map { _ in "\t" }.joined() + $0.pod.name }.joined(separator: "\n").utf8)
    }

    private func encode(_ nodes: [TreeNode]) throws -> Data {
        try VisibleNodesText.data(for: nodes.map(VisibleNodesText.Line.init(node:)))
    }

    func testData_emptyAndSingleRow() throws {
        XCTAssertEqual(try encode([]), Data())
        let nodes = [TreeNode(depth: 0, pod: Pod(podValue: "Only"))]
        XCTAssertEqual(try encode(nodes), Data("Only".utf8))
    }

    func testData_unicodeIndentationDuplicatesAndLineEndings() throws {
        let nodes = [
            TreeNode(depth: 0, pod: Pod(podValue: "模块🧪")),
            TreeNode(depth: 2, pod: Pod(podValue: "Duplicate")),
            TreeNode(depth: 1, pod: Pod(podValue: "Duplicate")),
            TreeNode(depth: 0, pod: Pod(podValue: "Ends\n")),
            TreeNode(depth: 0, pod: Pod(podValue: ""))
        ]
        XCTAssertEqual(try encode(nodes), Data("模块🧪\n\t\tDuplicate\n\tDuplicate\nEnds\n\n".utf8))
        XCTAssertEqual(try encode(nodes), baseline(nodes))
        XCTAssertEqual(try encode(nodes), try encode(nodes))
    }

    func testData_tabChunkBoundary() throws {
        let nodes = [TreeNode(depth: 2049, pod: Pod(podValue: "Leaf"))]
        XCTAssertEqual(try encode(nodes), baseline(nodes))
    }

    func testData_memoryAndFileThresholdsMatchBaseline() throws {
        for size in [VisibleNodesText.memoryLimit - 1, VisibleNodesText.memoryLimit, VisibleNodesText.memoryLimit + 1] {
            let nodes = [TreeNode(depth: 0, pod: Pod(podValue: String(repeating: "x", count: size)))]
            XCTAssertEqual(try encode(nodes), baseline(nodes))
        }
    }

    func testData_largeMultiRowRepeatedCopyAndCleanup() throws {
        let pod = Pod(podValue: String(repeating: "字", count: 30))
        let nodes = (0 ..< 20000).map { TreeNode(depth: $0 % 5, pod: pod) }
        let expected = baseline(nodes)
        let directory = FileManager.default.temporaryDirectory
        let before = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("Aquarius-copy-") })
        for _ in 0 ..< 3 {
            XCTAssertEqual(try encode(nodes), expected)
        }
        let after = try Set(FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("Aquarius-copy-") })
        XCTAssertEqual(after, before)
    }

    func testByteCount_rejectsInvalidDepthAndOverflowBeforeAllocating() {
        XCTAssertThrowsError(try VisibleNodesText.byteCount(for: [.init(depth: -1, name: Data())]))
        XCTAssertThrowsError(try VisibleNodesText.byteCount(for: [.init(depth: Int.max, name: Data([65]))]))
    }
}

final class VisibleNodesCopierTests: XCTestCase, @unchecked Sendable {
    @MainActor func testCopy_repeatedRequestsWriteTheSameCompleteText() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        let nodes = [TreeNode(depth: 1, pod: Pod(podValue: "模块🧪"))]
        for _ in 0 ..< 3 {
            copier.copy(nodes: nodes)
            await copier.task?.value
            XCTAssertEqual(board.string(forType: .string), "\t模块🧪")
        }
    }

    @MainActor func testCopy_emptyOutputIsAnEmptyString() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        copier.copy(nodes: [])
        await copier.task?.value
        XCTAssertEqual(board.string(forType: .string), "")
    }

    @MainActor func testCopy_capturesIndentationBeforeBackgroundWork() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        let node = TreeNode(depth: 1, pod: Pod(podValue: "Captured"))
        copier.copy(nodes: [node])
        node.depth = 9
        await copier.task?.value
        XCTAssertEqual(board.string(forType: .string), "\tCaptured")
    }

    @MainActor func testCopy_latestRequestWins() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        let old = TreeNode(depth: 0, pod: Pod(podValue: String(repeating: "old", count: 400_000)))
        copier.copy(nodes: [old])
        copier.copy(nodes: [TreeNode(depth: 0, pod: Pod(podValue: "Latest"))])
        await copier.task?.value
        XCTAssertEqual(board.string(forType: .string), "Latest")
    }

    @MainActor func testCopy_doesNotOverwriteANewerPasteboardWrite() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        copier.copy(nodes: [TreeNode(depth: 0, pod: Pod(podValue: "Old"))])
        board.declareTypes([.string], owner: nil)
        board.setString("Newer clipboard interaction", forType: .string)
        await copier.task?.value
        XCTAssertEqual(board.string(forType: .string), "Newer clipboard interaction")
    }

    @MainActor func testCopy_mappedLargeTextRemainsPlainText() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copier = VisibleNodesCopier(pasteboard: board)
        let name = String(repeating: "文本🧪", count: 110_000)
        copier.copy(nodes: [TreeNode(depth: 0, pod: Pod(podValue: name))])
        await copier.task?.value
        XCTAssertEqual(board.string(forType: .string), name)
    }
}
