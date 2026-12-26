//
//  LockBookmark+FileAccess.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/6/27.
//

import Foundation

extension LockBookmark {
    func resolvedURL(refreshingStaleBookmark: Bool = false,
                     operations: SecurityScopedBookmarks.Operations = .live) -> URL? {
        guard let resolved = SecurityScopedBookmarks.resolve(bookmark, refreshingStaleBookmark: refreshingStaleBookmark,
                                                             operations: operations) else {
            return nil
        }

        if refreshingStaleBookmark, let refreshedBookmark = resolved.refreshedBookmark {
            bookmark = refreshedBookmark
        }

        return resolved.url
    }

    @discardableResult
    func refreshBookmarkIfNeeded(operations: SecurityScopedBookmarks.Operations = .live) -> URL? {
        resolvedURL(refreshingStaleBookmark: true, operations: operations)
    }

    var url: URL? {
        resolvedURL()
    }
}
