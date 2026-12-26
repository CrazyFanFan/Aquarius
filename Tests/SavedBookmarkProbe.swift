import Darwin
import Foundation
import SwiftData
@testable import Aquarius

@main enum SavedBookmarkProbe {
    @MainActor static func persistence() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LockBookmark.self, configurations: configuration)
        let context = ModelContext(container)
        let old = Data([1, 2, 3]), fresh = Data([4, 5, 6])
        let url = URL(fileURLWithPath: "/tmp/SavedBookmarkProbe/Podfile.lock")
        let item = LockBookmark(bookmark: old, name: "fixture/Podfile.lock")
        context.insert(item)
        try context.save()
        let originalID = item.id, originalDate = item.timestamp
        var events: [String] = []
        let operations = SecurityScopedBookmarks.Operations(resolve: { data in
            events.append("resolve")
            return (url, data == old)
        }, startAccess: { _ in events.append("start"); return true },
                                                            stopAccess: { _ in events.append("stop") }, create: { _ in events.append("create"); return fresh })
        for _ in 0 ..< 6 {
            precondition(item.resolvedURL(operations: operations) == url)
        }
        precondition(events == Array(repeating: "resolve", count: 6) && item.bookmark == old)
        events.removeAll()
        precondition(item.refreshBookmarkIfNeeded(operations: operations) == url)
        precondition(events == ["resolve", "start", "create", "stop"])
        precondition(item.bookmark == fresh)
        try context.save()
        let nextContext = ModelContext(container)
        let saved = try nextContext.fetch(FetchDescriptor<LockBookmark>())
        precondition(saved.count == 1 && saved[0].bookmark == fresh && saved[0].id == originalID)
        precondition(saved[0].timestamp == originalDate && saved[0].name == "fixture/Podfile.lock")
        events.removeAll()
        for _ in 0 ..< 3 {
            precondition(saved[0].refreshBookmarkIfNeeded(operations: operations) == url)
        }
        precondition(events == ["resolve", "resolve", "resolve"] && saved[0].bookmark == fresh)
        let denied = LockBookmark(bookmark: old)
        var deniedEvents: [String] = []
        let deniedOperations = SecurityScopedBookmarks.Operations(resolve: { _ in (url, true) },
                                                                  startAccess: { _ in deniedEvents.append("start"); return true },
                                                                  stopAccess: { _ in deniedEvents.append("stop") }, create: { _ in
                deniedEvents.append("create")
                throw CocoaError(.fileReadNoPermission)
            })
        precondition(denied.refreshBookmarkIfNeeded(operations: deniedOperations) == url)
        precondition(denied.bookmark == old && deniedEvents == ["start", "create", "stop"])
        print("PASS savedBookmarkPersistence: six readonly accesses, scoped refresh, saved fresh data, stable record identity, repeated refresh and failed-refresh preservation")
    }

    static func allocatedBytes() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
    }

    static func allocation(_ id: String) throws {
        let url = URL(fileURLWithPath: "/tmp/BookmarkAllocation/Podfile.lock"), fresh = Data([4, 5, 6])
        let operations = SecurityScopedBookmarks.Operations(resolve: { _ in (url, true) },
                                                            startAccess: { _ in true }, stopAccess: { _ in }, create: { _ in fresh })
        _ = SecurityScopedBookmarks.resolve(Data([1]), refreshingStaleBookmark: true, operations: operations)
        for (variant, count) in [("control", 32), ("stress", 256 * 1024)] {
            let input = Data(repeating: 1, count: count)
            let before = allocatedBytes()
            let result = SecurityScopedBookmarks.resolve(input, refreshingStaleBookmark: true, operations: operations)
            let observed = max(0, allocatedBytes() - before)
            precondition(result?.refreshedBookmark == fresh && result?.url == url)
            // The resolver passes the existing Data through; unrelated input size must not be copied.
            precondition(observed <= 16 * 1024)
            let event: [String: Any] = ["id": id, "variant": variant, "test": "Tests/SavedBookmarkProbe.swift/bookmarkAllocation",
                                        "demand": fresh.count, "sizing": input.count, "metric": "bytes", "observed": observed, "status": "completed"]
            try print("UT_ALLOCATION " + String(data: JSONSerialization.data(withJSONObject: event), encoding: .utf8)!)
            withExtendedLifetime((input, result)) {}
        }
    }

    @MainActor static func main() throws {
        if let id = CommandLine.arguments.dropFirst().first {
            try allocation(id)
        } else {
            try persistence()
        }
    }
}
