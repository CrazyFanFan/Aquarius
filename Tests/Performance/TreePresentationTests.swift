import XCTest
@testable import AquariusPerformance

final class TreePresentationTests: XCTestCase, @unchecked Sendable {
    private func node(_ depth: Int, _ name: String, children: [String] = [], parents: [String] = []) -> TreeNode {
        TreeNode(deep: depth, pod: Pod(name: name, info: nil, successors: children, predecessors: parents))
    }

    func testSnapshot_expansionChangesContentWithoutReplacingIdentity() {
        let root = node(0, "Root", children: ["Leaf"])
        let before = NodeTreeSnapshot(nodes: [root])
        root.isExpanded = true
        let after = NodeTreeSnapshot(nodes: [root, node(1, "Leaf")])
        XCTAssertEqual(before.rows[0].id, after.rows[0].id)
        XCTAssertFalse(before.rows[0].isExpanded)
        XCTAssertTrue(after.rows[0].isExpanded)
        XCTAssertNotEqual(before.rows[0], after.rows[0])
        XCTAssertEqual(before.rootCount, after.rootCount)
    }

    func testSnapshot_duplicatePodOccurrencesHaveDistinctStableIdentities() {
        let pod = Pod(podValue: "Shared")
        let first = TreeNode(deep: 1, pod: pod)
        let second = TreeNode(deep: 1, pod: pod)
        let snapshot = NodeTreeSnapshot(nodes: [first, second])
        XCTAssertNotEqual(snapshot.rows[0].id, snapshot.rows[1].id)
        XCTAssertEqual(snapshot, NodeTreeSnapshot(nodes: [first, second]))
    }

    func testSnapshot_searchHighlightsAndDirectionParticipateInDiff() {
        let root = node(0, "Search", children: ["Child"], parents: ["One", "Two"])
        let before = NodeTreeSnapshot(nodes: [root])
        root.indices = [root.pod.name.startIndex]
        let highlighted = NodeTreeSnapshot(nodes: [root])
        XCTAssertNotEqual(before, highlighted)
        XCTAssertEqual(before.rows[0].id, highlighted.rows[0].id)
        XCTAssertEqual(before.rows[0].count, 1)
        XCTAssertEqual(NodeTreeSnapshot(nodes: [root], isImpactMode: true).rows[0].count, 2)
    }

    func testSnapshot_guidesRetainAncestorBranchesAndEndAtLastSibling() {
        let nodes = [node(0, "Root"), node(1, "A"), node(2, "A1"), node(2, "A2"), node(1, "B"), node(0, "Other")]
        let result = NodeTreeSnapshot(nodes: nodes)
        XCTAssertEqual(result.rootCount, 2)
        XCTAssertEqual(result.rows[0].guides, [])
        XCTAssertEqual(result.rows[1].guides, [.init(level: 0, extent: .tee, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[2].guides, [.init(level: 0, extent: .through), .init(level: 1, extent: .tee, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[3].guides, [.init(level: 0, extent: .through), .init(level: 1, extent: .elbow, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[4].guides, [.init(level: 0, extent: .elbow, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[5].guides, [])
    }

    func testSnapshot_deepChainDoesNotCreateAncestorGuidesWithoutSiblings() {
        let nodes = (0..<10_000).map { node($0, "Chain") }
        let result = NodeTreeSnapshot(nodes: nodes)
        XCTAssertEqual(result.rootCount, 1)
        XCTAssertEqual(result.rows.count, nodes.count)
        XCTAssertEqual(result.rows.dropFirst().reduce(0) { $0 + $1.guides.count }, nodes.count - 1)
    }
}
