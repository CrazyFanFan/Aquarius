import XCTest
@testable import AquariusPerformance

final class TreePresentationTests: XCTestCase, @unchecked Sendable {
    private func node(_ depth: Int, _ name: String, children: [String] = [], parents: [String] = []) -> TreeNode {
        TreeNode(depth: depth, pod: Pod(name: name, versionInfo: nil, dependencies: children, dependents: parents))
    }

    func testSnapshot_expansionChangesContentWithoutReplacingIdentity() {
        let root = node(0, "Root", children: ["Leaf"])
        let before = DependencyTreeSnapshot(nodes: [root])
        root.isExpanded = true
        let after = DependencyTreeSnapshot(nodes: [root, node(1, "Leaf")])
        XCTAssertEqual(before.rows[0].id, after.rows[0].id)
        XCTAssertFalse(before.rows[0].isExpanded)
        XCTAssertTrue(after.rows[0].isExpanded)
        XCTAssertNotEqual(before.rows[0], after.rows[0])
        XCTAssertEqual(before.rootCount, after.rootCount)
    }

    func testSnapshot_duplicatePodOccurrencesHaveDistinctStableIdentities() {
        let pod = Pod(podValue: "Shared")
        let first = TreeNode(depth: 1, pod: pod)
        let second = TreeNode(depth: 1, pod: pod)
        let snapshot = DependencyTreeSnapshot(nodes: [first, second])
        XCTAssertNotEqual(snapshot.rows[0].id, snapshot.rows[1].id)
        XCTAssertEqual(snapshot, DependencyTreeSnapshot(nodes: [first, second]))
    }

    func testSnapshot_searchHighlightsAndDirectionParticipateInDiff() {
        let root = node(0, "Search", children: ["Child"], parents: ["One", "Two"])
        let before = DependencyTreeSnapshot(nodes: [root])
        root.matchIndices = [root.pod.name.startIndex]
        let highlighted = DependencyTreeSnapshot(nodes: [root])
        XCTAssertNotEqual(before, highlighted)
        XCTAssertEqual(before.rows[0].id, highlighted.rows[0].id)
        XCTAssertEqual(before.rows[0].relatedModuleCount, 1)
        XCTAssertEqual(DependencyTreeSnapshot(nodes: [root], isShowingDependents: true).rows[0].relatedModuleCount, 2)
    }

    func testSnapshot_guidesRetainAncestorBranchesAndEndAtLastSibling() {
        let nodes = [node(0, "Root"), node(1, "A"), node(2, "A1"), node(2, "A2"), node(1, "B"), node(0, "Other")]
        let result = DependencyTreeSnapshot(nodes: nodes)
        XCTAssertEqual(result.rootCount, 2)
        XCTAssertEqual(result.rows[0].guides, [])
        XCTAssertEqual(result.rows[1].guides, [.init(level: 0, extent: .tee, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[2].guides, [.init(level: 0, extent: .through), .init(level: 1, extent: .tee, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[3].guides, [.init(level: 0, extent: .through), .init(level: 1, extent: .elbow, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[4].guides, [.init(level: 0, extent: .elbow, branchesToLeaf: true)])
        XCTAssertEqual(result.rows[5].guides, [])
    }

    func testSnapshot_deepChainDoesNotCreateAncestorGuidesWithoutSiblings() {
        let nodes = (0 ..< 10000).map { node($0, "Chain") }
        let result = DependencyTreeSnapshot(nodes: nodes)
        XCTAssertEqual(result.rootCount, 1)
        XCTAssertEqual(result.rows.count, nodes.count)
        XCTAssertEqual(result.rows.dropFirst().reduce(0) { $0 + $1.guides.count }, nodes.count - 1)
    }
}
