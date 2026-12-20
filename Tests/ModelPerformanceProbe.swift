import AppKit
import CoreFoundation
import Darwin
import Observation
@testable import Aquarius

@main enum ModelPerformanceProbe {
    @MainActor static func change(_ model: TreeData, _ action: () -> Void) throws {
        let signal = DispatchSemaphore(value: 0)
        withObservationTracking { _ = model.visibleSnapshot } onChange: {
            signal.signal()
            CFRunLoopStop(CFRunLoopGetMain())
        }
        action()
        let deadline = Date(timeIntervalSinceNow: 5)
        while signal.wait(timeout: .now()) != .success {
            guard Date() < deadline else { throw CocoaError(.coderInvalidValue) }
            CFRunLoopRunInMode(CFRunLoopMode.defaultMode, deadline.timeIntervalSinceNow, false)
        }
    }

    static func allocatedBytes() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        let mode = CommandLine.arguments.last ?? "search"
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let settings = AppSettings.shared
        let old = settings.isSubspeciesShow
        settings.isSubspeciesShow = false
        defer { settings.isSubspeciesShow = old }
        let model = TreeData(lockFile: .init(url: root.appendingPathComponent("Aquarius/Resources/TestData/Podfile.lock")))
        try change(model) { model.detailMode = .successors }
        precondition(!model.nodes.isEmpty && !model.isLockLoadFailed)
        let original = model.visibleSnapshot
        let expandable = model.nodes.first { $0.hasMore(isImpact: false) }!
        let identity = expandable.id
        model.onSelected(node: expandable)
        precondition(model.visibleSnapshot.rows.first { $0.id == identity }!.isExpanded)
        model.onSelected(node: expandable)
        precondition(original == model.visibleSnapshot)

        var results: [[String: Any]] = []
        for variant in ["control", "stress"] {
            if variant == "stress" {
                for node in model.nodes where node.hasMore(isImpact: false) { model.onSelected(node: node) }
            }
            let before = allocatedBytes()
            if mode == "sort" {
                try change(model) { model.orderRule = variant == "control" ? .alphabeticalDescending : .alphabeticalAscending }
            } else {
                try change(model) { model.searchKey = variant == "control" ? "CTest" : "Test" }
            }
            let allocated = max(0, allocatedBytes() - before)
            let rows = model.visibleSnapshot.rows
            let roots = model.visibleSnapshot.rootCount
            let bound = 512 * 1024 + rows.count * MemoryLayout<NodeTreeRow>.stride * 4 + roots * 1024
            precondition(allocated <= bound)
            precondition(rows.count == model.showNodes.count)
            precondition(roots == model.showNodes.filter { $0.deep == 0 }.count)
            let expected = model.showNodes.map { String(repeating: "\t", count: $0.deep) + $0.pod.name }.joined(separator: "\n")
            let data = try VisibleNodesText.data(for: model.showNodes.map(VisibleNodesText.Line.init(node:)))
            precondition(data == Data(expected.utf8))
            let repeated = try VisibleNodesText.data(for: model.showNodes.map(VisibleNodesText.Line.init(node:)))
            precondition(data == repeated)
            results.append(["variant": variant, "demand": rows.count, "sizing": roots, "observed": allocated, "bound": bound])
        }
        precondition((results[1]["demand"] as! Int) > (results[1]["sizing"] as! Int))
        print(String(data: try JSONSerialization.data(withJSONObject: results), encoding: .utf8)!)
    }
}
