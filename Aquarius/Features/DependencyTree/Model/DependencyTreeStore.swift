import Foundation

@MainActor final class DependencyTreeStore: ObservableObject {
    static let shared = DependencyTreeStore()

    private final class Entry {
        let bookmark: Data
        let model: DependencyTreeModel

        init(bookmark: Data, model: DependencyTreeModel) {
            self.bookmark = bookmark
            self.model = model
        }
    }

    private let cache: NSCache<LockBookmark, Entry> = .init()

    private init() {}

    func model(for bookmark: LockBookmark) -> DependencyTreeModel? {
        if let entry = cache.object(forKey: bookmark), entry.bookmark == bookmark.bookmark,
           entry.model.activeLockfile != nil {
            return entry.model
        }

        if let url = bookmark.url {
            let model = DependencyTreeModel(lockFile: LockfileLocation(url: url))
            cache.setObject(Entry(bookmark: bookmark.bookmark, model: model), forKey: bookmark)
            return model
        }

        return nil
    }
}
