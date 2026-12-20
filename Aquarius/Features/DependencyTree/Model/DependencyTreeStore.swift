import Foundation

@MainActor final class DependencyTreeStore: ObservableObject {
    static let shared = DependencyTreeStore()

    private let cache: NSCache<LockBookmark, DependencyTreeModel> = .init()

    private init() {}

    func model(for bookmark: LockBookmark) -> DependencyTreeModel? {
        if let model = cache.object(forKey: bookmark), model.activeLockfile != nil {
            return model
        }

        if let url = bookmark.url {
            let model = DependencyTreeModel(lockFile: LockfileLocation(url: url))
            cache.setObject(model, forKey: bookmark)
            return model
        }

        return nil
    }
}

