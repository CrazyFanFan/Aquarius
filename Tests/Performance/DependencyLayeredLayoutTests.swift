import XCTest
@testable import AquariusPerformance

final class DependencyLayeredLayoutTests: XCTestCase, @unchecked Sendable {
    private func graph(_ edges: [(String, String)], nodes: [String] = [], start: String = "Root", end: String = "End") throws -> DependencyGraphSnapshot {
        try DependencyGraphSnapshot(subgraph: .init(levels: [nodes], edges: edges.map { .init(from: $0.0, to: $0.1) }), from: start, to: end)
    }

    func testShortestDistance_placesShortcutNodesInEarliestLayerAndTargetLast() throws {
        let value = try graph([("Root", "A"), ("A", "B"), ("Root", "B"), ("B", "C"), ("C", "End"), ("Root", "End")])
        let layout = try DependencyLayeredLayout.make(for: value)
        XCTAssertEqual(layout.bands.map(\.role), [.start, .layer(1), .layer(2), .target])
        XCTAssertEqual(layout.bands.map(\.count), [1, 2, 1, 1])
        let a = try XCTUnwrap(value.index(named: "A")), b = try XCTUnwrap(value.index(named: "B")), c = try XCTUnwrap(value.index(named: "C"))
        XCTAssertEqual(layout.centers[a].x, layout.centers[b].x)
        XCTAssertLessThan(layout.centers[b].x, layout.centers[c].x)
        XCTAssertLessThan(layout.centers[c].x, layout.centers[value.endIndex].x)
        XCTAssertEqual(layout.centers.count, value.nodes.count)
    }

    func testWideLayer_folds94ModulesIntoFourColumnsWithoutOverlap() throws {
        let edges = (0 ..< 94).flatMap { [("Root", "N\($0)"), ("N\($0)", "End")] }
        let value = try graph(edges)
        let layout = try DependencyLayeredLayout.make(for: value)
        let nodes = value.nodes.indices.filter { value.nodes[$0].name.hasPrefix("N") }
        let columns = Dictionary(grouping: nodes, by: { layout.centers[$0].x })
        XCTAssertEqual(columns.count, 4)
        XCTAssertEqual(layout.bands[1].role, .layer(1))
        XCTAssertEqual(layout.bands[1].count, 94)
        XCTAssertTrue(columns.values.allSatisfy { $0.count <= 28 })
        let bounds = CGRect(origin: .zero, size: layout.size)
        for a in layout.centers.indices {
            XCTAssertTrue(bounds.contains(layout.frame(at: a)))
            for b in 0 ..< a {
                XCTAssertFalse(layout.frame(at: a).intersects(layout.frame(at: b)))
            }
        }
    }

    func testCyclesDuplicatesAndIsolatedNodes_preservesEveryNodeAndCopyOrder() throws {
        let value = try graph([("Root", "A"), ("Root", "A"), ("A", "B"), ("B", "A"), ("B", "End"), ("Isolated", "Isolated")])
        let text = value.relationshipText()
        let layout = try DependencyLayeredLayout.make(for: value)
        XCTAssertEqual(layout.bands.map(\.count).reduce(0, +), value.nodes.count)
        XCTAssertEqual(layout.bands.map(\.role), [.start, .layer(1), .layer(2), .other, .target])
        XCTAssertEqual(value.edges.count, 6)
        XCTAssertEqual(value.cycleGroups.count, 2)
        XCTAssertEqual(value.relationshipText(), text)
        XCTAssertEqual(Set(layout.centers.map { "\($0.x),\($0.y)" }).count, value.nodes.count)
    }

    func testOrdering_isDeterministicAcrossReversedInputEdges() throws {
        let edges = (0 ..< 60).flatMap { [("Root", "N\($0)"), ("N\($0)", "Hub\($0 % 3)")] } + (0 ..< 3).map { ("Hub\($0)", "End") }
        let first = try DependencyLayeredLayout.make(for: graph(edges))
        let second = try DependencyLayeredLayout.make(for: graph(Array(edges.reversed())))
        XCTAssertEqual(first.centers, second.centers)
        XCTAssertEqual(first.size, second.size)
        XCTAssertEqual(first.bands, second.bands)
    }

    func testSingleNode_doesNotDuplicateIdenticalEndpoints() throws {
        let value = try graph([], start: "Only", end: "Only")
        let layout = try DependencyLayeredLayout.make(for: value)
        XCTAssertEqual(layout.centers.count, 1)
        XCTAssertEqual(layout.bands.map(\.role), [.start])
        XCTAssertEqual(layout.bands[0].count, 1)
        XCTAssertTrue(CGRect(origin: .zero, size: layout.size).contains(layout.frame(at: 0)))
    }

    func testDeepChain_usesIterativeTraversalAndLinearStorage() throws {
        let value = try graph((0 ..< 5000).map { ("N\($0)", "N\($0 + 1)") }, start: "N0", end: "N5000")
        let layout = try DependencyLayeredLayout.make(for: value)
        XCTAssertEqual(layout.centers.count, 5001)
        XCTAssertEqual(layout.bands.count, 5001)
        XCTAssertEqual(layout.bands.map(\.count).reduce(0, +), 5001)
        XCTAssertLessThan(layout.centers[value.startIndex].x, layout.centers[value.endIndex].x)
    }

    func testLayout_honorsCancellation() async throws {
        let value = try graph([("Root", "End")])
        let worker = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            XCTAssertThrowsError(try DependencyLayeredLayout.make(for: value)) { XCTAssertTrue($0 is CancellationError) }
        }
        try await worker.value
    }
}
