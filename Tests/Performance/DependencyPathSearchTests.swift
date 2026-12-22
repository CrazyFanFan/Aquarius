import XCTest
@testable import AquariusPerformance

final class DependencyPathSearchTests: XCTestCase, @unchecked Sendable {
    private let graph = ["A": ["B", "C", "Z"], "B": ["D", "Z"], "C": ["Z"], "D": ["Z"]]

    func testShortestPaths_preservesBreadthAndAdjacencyOrder() throws {
        let result = try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20)
        XCTAssertEqual(result.paths, [["A", "Z"], ["A", "B", "Z"], ["A", "C", "Z"], ["A", "B", "D", "Z"]])
        XCTAssertFalse(result.isLimited)
    }

    func testShortestPaths_preservesFirstTwentyAndExactLimitFlag() throws {
        let children = (0 ..< 25).map { "N\($0)" }
        var graph = Dictionary(uniqueKeysWithValues: children.map { ($0, ["Z"]) })
        graph["A"] = children
        let result = try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20)
        XCTAssertEqual(result.paths, children.prefix(20).map { ["A", $0, "Z"] })
        XCTAssertTrue(result.isLimited)
        graph["A"] = Array(children.prefix(20))
        XCTAssertTrue(try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20).isLimited)
    }

    func testAllPaths_preservesDepthFirstOrderAndRepeatedResults() throws {
        let expected = [["A", "B", "D", "Z"], ["A", "B", "Z"], ["A", "C", "Z"], ["A", "Z"]]
        for _ in 0 ..< 3 {
            XCTAssertEqual(try DependencyPathSearch.allPaths(from: "A", to: "Z", graph: graph), expected)
        }
    }

    func testPaths_cyclesAreFiniteAndNeverRepeatANode() throws {
        let cyclic = ["A": ["A", "B", "Z"], "B": ["A", "C", "Z"], "C": ["B", "Z"]]
        XCTAssertEqual(try DependencyPathSearch.allPaths(from: "A", to: "Z", graph: cyclic),
                       [["A", "B", "C", "Z"], ["A", "B", "Z"], ["A", "Z"]])
        XCTAssertEqual(try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: cyclic, limit: 20).paths,
                       [["A", "Z"], ["A", "B", "Z"], ["A", "B", "C", "Z"]])
    }

    func testPaths_duplicateEdgesRetainDuplicatePaths() throws {
        let graph = ["A": ["B", "B"], "B": ["Z", "Z"]]
        let expected = Array(repeating: ["A", "B", "Z"], count: 4)
        XCTAssertEqual(try DependencyPathSearch.allPaths(from: "A", to: "Z", graph: graph), expected)
        XCTAssertEqual(try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20).paths, expected)
    }

    func testPaths_sameEndpointAndUnreachableLeaf() throws {
        XCTAssertEqual(try DependencyPathSearch.allPaths(from: "A", to: "A", graph: [:]), [["A"]])
        XCTAssertEqual(try DependencyPathSearch.shortestPaths(from: "A", to: "A", graph: [:], limit: 20).paths, [["A"]])
        XCTAssertEqual(try DependencyPathSearch.allPaths(from: "A", to: "Z", graph: ["A": ["B"]]), [])
        XCTAssertEqual(try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: [:], limit: 20).paths, [])
    }

    func testAllPaths_deepChainUsesNoRecursiveStack() throws {
        let nodes = (0 ... 10000).map(String.init)
        let graph = Dictionary(uniqueKeysWithValues: zip(nodes, nodes.dropFirst()).map { ($0, [$1]) })
        XCTAssertEqual(try DependencyPathSearch.allPaths(from: "0", to: "10000", graph: graph), [nodes])
    }

    func testFiltering_preservesTrimCaseUnicodeAndOriginalIndices() throws {
        let paths = [["Root", "RxSwift"], ["Root", "其他"], ["ROOT", "rxswift/Sub"], ["CAFÉ", "Leaf"]]
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: paths, query: " \n RXSwiFT\t"), [0, 2])
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: paths, query: "其他"), [1])
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: paths, query: "café"), [3])
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: paths, query: " \n"), [0, 1, 2, 3])
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: paths, query: "missing"), [])
        XCTAssertEqual(try DependencyPathSearch.matchingIndices(in: [], query: "Root"), [])
    }

    func testShortestPaths_workLimitKeepsFoundPrefixAndStopsQueueGrowth() throws {
        let graph = ["A": ["Z", "B"], "B": ["C", "D"]]
        do {
            _ = try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20, frameLimit: 3)
            XCTFail("Expected the explicit work budget to stop expansion")
        } catch let DependencyPathSearch.SearchError.explorationLimitReached(paths) {
            XCTAssertEqual(paths, [["A", "Z"]])
        }
    }

    func testSearch_preCancelledTasksThrowForEveryOperation() async {
        let task = Task.detached { [graph] in
            withUnsafeCurrentTask { $0?.cancel() }
            for action in [
                { _ = try DependencyPathSearch.allPaths(from: "A", to: "Z", graph: graph) },
                { _ = try DependencyPathSearch.shortestPaths(from: "A", to: "Z", graph: graph, limit: 20) },
                { _ = try DependencyPathSearch.matchingIndices(in: [["A", "Z"]], query: "A") }
            ] {
                do {
                    try action(); XCTFail("Expected cancellation")
                } catch {
                    XCTAssertTrue(error is CancellationError)
                }
            }
        }
        await task.value
    }

    func testAllPaths_cancelsLargeEnumerationPromptly() async {
        var graph: [String: [String]] = [:]
        for index in 0 ..< 30 {
            graph["N\(index)"] = ["N\(index + 1)", "N\(index + 1)"]
        }
        let input = graph
        let started = expectation(description: "Started")
        let stopped = expectation(description: "Stopped")
        let task = Task.detached {
            started.fulfill()
            defer { stopped.fulfill() }
            do {
                _ = try DependencyPathSearch.allPaths(from: "N0", to: "N30", graph: input)
                XCTFail("Expected cancellation before enumerating a billion paths")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
        }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        await fulfillment(of: [stopped], timeout: 2)
        await task.value
    }
}
