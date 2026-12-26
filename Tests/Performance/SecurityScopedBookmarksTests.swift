import XCTest
@testable import AquariusPerformance

final class SecurityScopedBookmarksTests: XCTestCase {
    private final class SystemCalls {
        let old = Data([1, 2, 3]), fresh = Data([4, 5, 6])
        let url = URL(fileURLWithPath: "/tmp/SavedBookmarkFixture/Podfile.lock")
        var events: [String] = []
        var isStale = true
        var startsScope = true
        var failsCreation = false
        var failsResolution = false
        var active = false

        var operations: SecurityScopedBookmarks.Operations {
            .init(resolve: { data in
                self.events.append("resolve")
                if self.failsResolution {
                    throw CocoaError(.fileReadCorruptFile)
                }
                return (self.url, data == self.old && self.isStale)
            }, startAccess: { url in
                XCTAssertEqual(url, self.url)
                self.events.append("start")
                self.active = self.startsScope
                return self.startsScope
            }, stopAccess: { url in
                XCTAssertEqual(url, self.url)
                XCTAssertTrue(self.active)
                self.events.append("stop")
                self.active = false
            }, create: { url in
                XCTAssertEqual(url, self.url)
                self.events.append("create")
                if self.startsScope {
                    XCTAssertTrue(self.active, "Bookmark creation must run inside the security scope")
                }
                if self.failsCreation {
                    throw CocoaError(.fileReadNoPermission)
                }
                return self.fresh
            })
        }
    }

    func testReadOnlyResolution_neverRefreshesEvenWhenRepeatedAndStale() throws {
        let calls = SystemCalls()
        for _ in 0 ..< 6 {
            let result = try XCTUnwrap(SecurityScopedBookmarks.resolve(calls.old, operations: calls.operations))
            XCTAssertEqual(result.url, calls.url)
            XCTAssertTrue(result.isStale)
            XCTAssertNil(result.refreshedBookmark)
        }
        XCTAssertEqual(calls.events, Array(repeating: "resolve", count: 6))
    }

    func testExplicitStaleRefresh_balancesScopeAndReturnsNewData() throws {
        let calls = SystemCalls()
        let result = try XCTUnwrap(SecurityScopedBookmarks.resolve(calls.old, refreshingStaleBookmark: true, operations: calls.operations))
        XCTAssertEqual(result.refreshedBookmark, calls.fresh)
        XCTAssertEqual(result.url, calls.url)
        XCTAssertEqual(calls.events, ["resolve", "start", "create", "stop"])
        XCTAssertFalse(calls.active)
    }

    func testHealthyBookmark_doesNotStartScopeOrRegenerate() throws {
        let calls = SystemCalls()
        let result = try XCTUnwrap(SecurityScopedBookmarks.resolve(calls.fresh, refreshingStaleBookmark: true, operations: calls.operations))
        XCTAssertFalse(result.isStale)
        XCTAssertNil(result.refreshedBookmark)
        XCTAssertEqual(calls.events, ["resolve"])
    }

    func testDeniedRefresh_keepsResolvedURLAndBalancesScope() throws {
        let calls = SystemCalls()
        calls.failsCreation = true
        let result = try XCTUnwrap(SecurityScopedBookmarks.resolve(calls.old, refreshingStaleBookmark: true, operations: calls.operations))
        XCTAssertNil(result.refreshedBookmark)
        XCTAssertEqual(result.url, calls.url)
        XCTAssertTrue(result.isStale)
        XCTAssertEqual(calls.events, ["resolve", "start", "create", "stop"])
        XCTAssertFalse(calls.active)
        calls.events.removeAll()
        _ = SecurityScopedBookmarks.resolve(calls.old, operations: calls.operations)
        XCTAssertEqual(calls.events, ["resolve"], "A later URL read must not repeat the failed refresh")
    }

    func testAlreadyAccessibleFile_canCreateWithoutAnAcquiredScope() {
        let calls = SystemCalls()
        calls.startsScope = false
        XCTAssertEqual(SecurityScopedBookmarks.bookmark(for: calls.url, operations: calls.operations), calls.fresh)
        XCTAssertEqual(calls.events, ["start", "create"])
    }

    func testUnacquiredDeniedScope_isNotStopped() {
        let calls = SystemCalls()
        calls.startsScope = false
        calls.failsCreation = true
        XCTAssertNil(SecurityScopedBookmarks.bookmark(for: calls.url, operations: calls.operations))
        XCTAssertEqual(calls.events, ["start", "create"])
    }

    func testInvalidAndAbsentBookmarks_doNotAttemptFileAccess() {
        let calls = SystemCalls()
        XCTAssertNil(SecurityScopedBookmarks.resolve(nil, refreshingStaleBookmark: true, operations: calls.operations))
        XCTAssertTrue(calls.events.isEmpty)
        calls.failsResolution = true
        XCTAssertNil(SecurityScopedBookmarks.resolve(calls.old, refreshingStaleBookmark: true, operations: calls.operations))
        XCTAssertEqual(calls.events, ["resolve"])
    }

    func testPersistedFreshData_makesRepeatedExplicitRefreshIdempotent() throws {
        let calls = SystemCalls()
        var saved = calls.old
        for _ in 0 ..< 3 {
            let result = try XCTUnwrap(SecurityScopedBookmarks.resolve(saved, refreshingStaleBookmark: true, operations: calls.operations))
            if let fresh = result.refreshedBookmark {
                saved = fresh
            }
        }
        XCTAssertEqual(saved, calls.fresh)
        XCTAssertEqual(calls.events, ["resolve", "start", "create", "stop", "resolve", "resolve"])
    }
}
