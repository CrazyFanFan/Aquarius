//
//  SecurityScopedBookmarks.swift
//  Aquarius
//
//  Created by Crazy凡 on 2019/12/12.
//  Copyright © 2019 Crazy凡. All rights reserved.
//

import Foundation

enum SecurityScopedBookmarks {
    /// System operations stay per call so tests can verify scope lifetime without changing global state.
    struct Operations {
        var resolve: (Data) throws -> (url: URL, isStale: Bool)
        var startAccess: (URL) -> Bool
        var stopAccess: (URL) -> Void
        var create: (URL) throws -> Data

        static var live: Operations {
            Operations(resolve: { bookmark in
                var isStale = false
                let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                                  relativeTo: nil, bookmarkDataIsStale: &isStale)
                return (url, isStale)
            }, startAccess: { $0.startAccessingSecurityScopedResource() },
                       stopAccess: { $0.stopAccessingSecurityScopedResource() }, create: {
                try $0.bookmarkData(options: .withSecurityScope,
                                    includingResourceValuesForKeys: nil, relativeTo: nil)
            })
        }
    }

    struct ResolvedBookmark {
        let url: URL
        let isStale: Bool
        let refreshedBookmark: Data?
    }

    static func bookmark(for url: URL, operations: Operations = .live) -> Data? {
        let isAccessing = operations.startAccess(url)
        defer {
            if isAccessing {
                operations.stopAccess(url)
            }
        }
        do {
            return try operations.create(url)
        } catch {
            print("Failed to save bookmark data for \(url)", error)
            return nil
        }
    }

    static func resolve(_ bookmark: Data?, refreshingStaleBookmark: Bool = false,
                        operations: Operations = .live) -> ResolvedBookmark? {
        guard let bookmark else {
            return nil
        }

        do {
            let (url, isStale) = try operations.resolve(bookmark)
            let refreshedBookmark = isStale && refreshingStaleBookmark ? Self.bookmark(for: url, operations: operations) : nil
            return ResolvedBookmark(url: url, isStale: isStale, refreshedBookmark: refreshedBookmark)

        } catch {
            print("Error resolving bookmark:", error)
            return nil
        }
    }

    static func url(for bookmark: Data?) -> (URL, Bool)? {
        guard let resolved = resolve(bookmark) else {
            return nil
        }
        return (resolved.url, resolved.isStale)
    }
}
