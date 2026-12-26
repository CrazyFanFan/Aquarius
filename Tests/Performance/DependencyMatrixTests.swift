import XCTest
@testable import AquariusPerformance

final class DependencyMatrixTests: XCTestCase {
    private func graph(_ edges: [(String, String)], nodes: [String] = []) throws -> DependencyGraphSnapshot {
        try DependencyGraphSnapshot(subgraph: .init(levels: [nodes], edges: edges.map { .init(from: $0.0, to: $0.1) }),
                                    from: "Root", to: "End")
    }

    func testReferenceOrder_usesUniqueIncomingCountsAndStableNameTies() throws {
        let value = try graph([("Root", "Hub"), ("Root", "Hub"), ("A", "Hub"), ("Root", "B"), ("Hub", "End")])
        let matrix = DependencyMatrixLayout(graph: value)
        XCTAssertEqual(matrix.nodes.map { value.nodes[$0].name }, ["Hub", "B", "End", "A", "Root"])
        XCTAssertEqual(matrix.nodes, DependencyMatrixLayout(graph: value).nodes)
        for (position, node) in matrix.nodes.enumerated() {
            XCTAssertEqual(matrix.positions[node], position)
        }
    }

    func testNameOrder_preservesSelectionIdentityAndCopyContent() throws {
        let value = try graph([("Root", "Hub"), ("A", "Hub"), ("Hub", "End")])
        let copy = value.relationshipText(), names = value.moduleNamesText()
        let references = DependencyMatrixLayout(graph: value)
        let alphabetic = DependencyMatrixLayout(graph: value, order: .name)
        let hub = try XCTUnwrap(value.index(named: "Hub"))
        XCTAssertEqual(alphabetic.nodes.map { value.nodes[$0].name }, ["A", "End", "Hub", "Root"])
        XCTAssertEqual(references.nodes[references.positions[hub]], alphabetic.nodes[alphabetic.positions[hub]])
        XCTAssertEqual(value.relationshipText(), copy)
        XCTAssertEqual(value.moduleNamesText(), names)
    }

    func testCells_rowsReferenceColumnsAndDuplicatesOnlyOccupyOneCell() throws {
        let value = try graph([("Root", "Hub"), ("Root", "Hub"), ("Hub", "End")])
        let matrix = DependencyMatrixLayout(graph: value)
        let root = matrix.positions[value.startIndex], hub = try matrix.positions[XCTUnwrap(value.index(named: "Hub"))]
        XCTAssertTrue(matrix.contains(row: root, column: hub))
        XCTAssertFalse(matrix.contains(row: hub, column: root))
        XCTAssertEqual(matrix.cellCount, 2)
        XCTAssertEqual(value.edges.count, 3)
        let cell = try XCTUnwrap(matrix.cell(at: CGPoint(x: matrix.frame(row: root, column: hub).midX,
                                                         y: matrix.frame(row: root, column: hub).midY)))
        XCTAssertEqual(cell.row, root)
        XCTAssertEqual(cell.column, hub)
        XCTAssertEqual(matrix.nodes[cell.column], value.index(named: "Hub"))
    }

    func testCycles_onlyMarksEdgesInsideCycleIncludingSelfDependency() throws {
        let value = try graph([("Root", "A"), ("A", "B"), ("B", "A"), ("B", "End"), ("C", "C")])
        let matrix = DependencyMatrixLayout(graph: value)
        let cycleCells = matrix.cellsByRow.flatMap { $0 }.filter(\.isCycle)
        XCTAssertEqual(cycleCells.count, 3)
        XCTAssertEqual(Set(cycleCells.map { value.nodes[matrix.nodes[$0.row]].name }), Set(["A", "B", "C"]))
        XCTAssertFalse(matrix.cellsByRow[matrix.positions[value.startIndex]][0].isCycle)
    }

    func testHitTesting_rejectsPaddingFarOutsideAndNonfiniteCoordinates() throws {
        let matrix = try DependencyMatrixLayout(graph: graph([("Root", "End")]))
        XCTAssertNil(matrix.position(at: 11.99))
        XCTAssertEqual(matrix.position(at: 12), 0)
        XCTAssertEqual(matrix.position(at: 36), 1)
        XCTAssertNil(matrix.position(at: 60))
        XCTAssertNil(matrix.position(at: -.infinity))
        XCTAssertNil(matrix.position(at: .nan))
        XCTAssertNil(matrix.position(at: .greatestFiniteMagnitude))
        XCTAssertNil(matrix.cell(at: .zero))
        XCTAssertNotNil(matrix.cell(at: CGPoint(x: 24, y: 24))) // Empty cells still identify an endpoint pair.
        XCTAssertFalse(matrix.contains(row: 0, column: 0))
    }

    func testVisiblePositions_clampsCenteredAndScrolledViewports() throws {
        let matrix = try DependencyMatrixLayout(graph: graph([("Root", "End")]))
        XCTAssertEqual(matrix.visiblePositions(from: -1000, to: 1000), 0 ..< 2)
        XCTAssertEqual(matrix.visiblePositions(from: 12, to: 36), 0 ..< 1)
        XCTAssertEqual(matrix.visiblePositions(from: 36, to: 60), 1 ..< 2)
        XCTAssertTrue(matrix.visiblePositions(from: -20, to: 0).isEmpty)
        XCTAssertTrue(matrix.visiblePositions(from: 60, to: 100).isEmpty)
        XCTAssertTrue(matrix.visiblePositions(from: .nan, to: 100).isEmpty)
        XCTAssertEqual(matrix.visiblePositions(from: -.greatestFiniteMagnitude, to: .greatestFiniteMagnitude), 0 ..< 2)
    }

    func testSparseLargeGraph_storageFollowsNodesAndEdgesAndFocusFollowsSortedPosition() throws {
        let value = try graph([("Root", "End")], nodes: (0 ..< 5000).map { "Isolated\($0)" })
        let matrix = DependencyMatrixLayout(graph: value)
        XCTAssertEqual(matrix.nodes.count, 5002)
        XCTAssertEqual(matrix.cellsByRow.count, 5002)
        XCTAssertEqual(matrix.cellCount, 1)
        XCTAssertEqual(matrix.cellsByRow.reduce(0) { $0 + $1.count }, 1)
        XCTAssertEqual(matrix.viewport.centers.count, 5002)
        XCTAssertEqual(matrix.viewport.size.width, 5002 * 24 + 24)
        for node in [value.startIndex, value.endIndex, 100, 4000] {
            let point = matrix.viewport.centers[node]
            let cell = try XCTUnwrap(matrix.cell(at: point))
            XCTAssertEqual(matrix.nodes[cell.row], node)
            XCTAssertEqual(matrix.nodes[cell.column], node)
        }
    }
}
