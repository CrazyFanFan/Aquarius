import XCTest
@testable import AquariusPerformance

final class DependencyGraphTests: XCTestCase, @unchecked Sendable {
    private func graph(_ edges: [(String, String)], nodes: [String] = [], start: String = "Root", end: String = "End") throws -> DependencyGraphSnapshot {
        try DependencyGraphSnapshot(subgraph: .init(levels: [nodes], edges: edges.map { .init(from: $0.0, to: $0.1) }), from: start, to: end)
    }

    func testSnapshot_preservesEveryNodeEdgeAndStableModuleIdentity() throws {
        let edges = [("Root", "A"), ("A", "Hub"), ("Root", "Hub"), ("Hub", "End")]
        let first = try graph(edges), second = try graph(edges)
        XCTAssertEqual(first.nodes.map(\.id), ["A", "End", "Hub", "Root"])
        XCTAssertEqual(first.nodes.map(\.id), second.nodes.map(\.id))
        XCTAssertEqual(first.edges.count, edges.count)
        XCTAssertEqual(first.nodes[first.startIndex].name, "Root")
        XCTAssertEqual(first.nodes[first.endIndex].name, "End")
        XCTAssertEqual(first.nodes[first.mostReferencedIndex].name, "Hub")
    }

    func testSnapshot_duplicateEdgesRemainButNeighborCountsAreUnique() throws {
        let value = try graph([("Root", "Hub"), ("Root", "Hub"), ("Hub", "End")])
        let hub = try XCTUnwrap(value.index(named: "Hub"))
        XCTAssertEqual(value.edges.count, 3)
        XCTAssertEqual(value.incoming[hub], [value.startIndex])
        XCTAssertEqual(value.outgoing[hub], [value.endIndex])
        XCTAssertEqual(value.neighborhood(of: hub), Set([value.startIndex, value.endIndex, hub]))
    }

    func testCycles_identifiesIndependentGroupsAndSelfLoop() throws {
        let value = try graph([("Root", "A"), ("A", "B"), ("B", "A"), ("B", "End"), ("C", "C")])
        XCTAssertEqual(value.cycleGroups.map { $0.map { value.nodes[$0].name } }, [["A", "B"], ["C"]])
        XCTAssertNil(value.cycleGroupByNode[value.startIndex])
        XCTAssertEqual(try value.cycleGroupByNode[XCTUnwrap(value.index(named: "A"))], try value.cycleGroupByNode[XCTUnwrap(value.index(named: "B"))])
    }

    func testCycles_acyclicAndDeepGraphsDoNotUseRecursiveStack() throws {
        let edges = (0 ..< 5000).map { ("N\($0)", "N\($0 + 1)") }
        let value = try graph(edges, start: "N0", end: "N5000")
        XCTAssertEqual(value.nodes.count, 5001)
        XCTAssertTrue(value.cycleGroups.isEmpty)
    }

    func testMatching_caseTrimAndUnicodeKeepGraphIntact() throws {
        let value = try graph([("Root", "RxSwift"), ("RxSwift", "End"), ("CAFÉ", "End")])
        XCTAssertEqual(value.matchingNodes(" \n RXSwiFT\t"), try [XCTUnwrap(value.index(named: "RxSwift"))])
        XCTAssertEqual(value.matchingNodes("café"), try [XCTUnwrap(value.index(named: "CAFÉ"))])
        XCTAssertEqual(value.matchingNodes("missing"), [])
        XCTAssertEqual(value.matchingNodes(" \n"), [])
        XCTAssertEqual(value.nodes.count, 4)
    }

    func testCopy_completeRelationshipTextKeepsOrderAndNoTrailingNewline() throws {
        let value = try graph([("Root", "Hub"), ("Root", "Hub"), ("Hub", "End")])
        XCTAssertEqual(value.relationshipText(), "Root → Hub\nRoot → Hub\nHub → End")
        XCTAssertEqual(value.moduleNamesText(), "End\nHub\nRoot")
        XCTAssertEqual(value.relationshipText(), value.relationshipText())
    }

    func testLayout_isDeterministicAndEveryCardFitsWithoutOverlap() throws {
        let edges = (0 ..< 36).flatMap { [("Root", "N\($0)"), ("N\($0)", "Hub")] } + [("Hub", "End")]
        let first = try DependencyGraphLayout.make(for: graph(edges))
        let second = try DependencyGraphLayout.make(for: graph(edges))
        XCTAssertEqual(first.centers, second.centers)
        XCTAssertEqual(first.size, second.size)
        let bounds = CGRect(origin: .zero, size: first.size)
        for a in first.centers.indices {
            XCTAssertTrue(bounds.contains(first.frame(at: a)))
            for b in 0 ..< a {
                XCTAssertFalse(first.frame(at: a).intersects(first.frame(at: b)))
            }
        }
    }

    func testLayout_largeGraphUsesBoundedPlacementAndRetainsAllNodes() throws {
        let edges = (0 ..< 450).flatMap { [("Root", "N\($0)"), ("N\($0)", "End")] }
        let value = try graph(edges)
        let layout = try DependencyGraphLayout.make(for: value)
        XCTAssertEqual(layout.centers.count, 452)
        XCTAssertEqual(Set(layout.centers.map { "\($0.x),\($0.y)" }).count, 452)
        for index in layout.centers.indices {
            XCTAssertTrue(CGRect(origin: .zero, size: layout.size).contains(layout.frame(at: index)))
        }
    }

    func testSnapshot_andLayoutHonorCancellation() async throws {
        let value = try graph([("Root", "End")])
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            XCTAssertThrowsError(try DependencyGraphLayout.make(for: value)) { XCTAssertTrue($0 is CancellationError) }
            XCTAssertThrowsError(try DependencyGraphSnapshot(subgraph: .init(levels: [], edges: []), from: "A", to: "B")) {
                XCTAssertTrue($0 is CancellationError)
            }
        }
        try await task.value
    }
}
