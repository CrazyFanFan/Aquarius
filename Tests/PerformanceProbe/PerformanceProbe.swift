import AppKit
import Darwin
import Foundation
@testable import AquariusPerformance

@main enum PerformanceProbe {
    static func peakBytes() -> Int64 {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Int64(usage.ru_maxrss)
    }

    static func allocatedBytes() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    static func digest(_ bytes: some Sequence<UInt8>) -> String {
        var value: UInt64 = 14_695_981_039_346_656_037
        for byte in bytes {
            value = (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return String(value, radix: 16)
    }

    @MainActor static func main() throws {
        let mode = CommandLine.arguments.dropFirst().first ?? "new"
        let count = Int(CommandLine.arguments.last ?? "") ?? 100_000
        if mode.hasPrefix("snapshot") {
            let depths = mode == "snapshot-control" ? Array(repeating: 0, count: 32) : [0] + Array(1 ... 16) + Array((1 ... 15).reversed())
            let pod = Pod(podValue: "Node")
            let nodes = depths.map { TreeNode(depth: $0, pod: pod) }
            _ = DependencyTreeSnapshot()
            let before = allocatedBytes()
            let snapshot = DependencyTreeSnapshot(nodes: nodes)
            let allocated = max(0, allocatedBytes() - before)
            let guides = snapshot.rows.reduce(0) { $0 + $1.guides.count }
            let bound = nodes.count * MemoryLayout<DependencyTreeRow>.stride * 2
                + guides * MemoryLayout<DependencyTreeGuide>.stride * 2 + 64 * 1024
            precondition(allocated <= bound)
            try print(String(data: JSONSerialization.data(withJSONObject: [
                "demand": nodes.count + guides, "sizing": nodes.count,
                "observed": allocated, "bound": bound, "guides": guides
            ]), encoding: .utf8)!)
            return
        }
        let pod = Pod(podValue: "Dependency_" + String(repeating: "x", count: 85))
        let nodes = (0 ..< count).map { TreeNode(depth: $0 % 40, pod: pod) }
        let lines = nodes.map(VisibleNodesText.Line.init(node:))
        let byteCount = try VisibleNodesText.byteCount(for: lines)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let beforePeak = peakBytes()
        let beforeAllocated = allocatedBytes()
        let start = ContinuousClock.now
        var resultDigest: String
        var encoderPeak: Int64
        var encoderAllocated: Int
        var afterPeak: Int64
        var duration: Double

        if mode == "old" {
            // Exact serializer and pasteboard call from 6bba95e's Copy All action.
            let text = nodes.map { (0 ..< $0.depth).map { _ in "\t" }.joined() + $0.pod.name }.joined(separator: "\n")
            encoderPeak = peakBytes()
            encoderAllocated = allocatedBytes()
            board.declareTypes([.string], owner: nil)
            board.setString(text, forType: .string)
            afterPeak = peakBytes()
            duration = seconds(start.duration(to: .now))
            resultDigest = digest(text.utf8)
        } else {
            let data = try VisibleNodesText.data(for: lines)
            encoderPeak = peakBytes()
            encoderAllocated = allocatedBytes()
            _ = Pasteboard.write(data, to: board)
            afterPeak = peakBytes()
            duration = seconds(start.duration(to: .now))
            resultDigest = digest(data)
        }
        let result: [String: Any] = [
            "mode": mode, "rows": count, "output_bytes": byteCount, "digest": resultDigest,
            "seconds": duration, "peak_bytes": afterPeak,
            "peak_delta_bytes": max(0, afterPeak - beforePeak),
            "encoder_peak_delta_bytes": max(0, encoderPeak - beforePeak),
            "encoder_live_allocated_bytes": max(0, encoderAllocated - beforeAllocated)
        ]
        try print(String(data: JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), encoding: .utf8)!)
    }

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}
