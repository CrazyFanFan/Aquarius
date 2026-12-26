import CryptoKit
import Foundation

struct PodspecLookupContext: Sendable {
    enum Source: Sendable {
        case directory(String), file(String), git(DependencyTreeModel.GitPodspec), repository(String), unavailable(String), unrecorded
    }

    let name: String
    let version: String?
    let lockfileURL: URL
    let source: Source

    var projectURL: URL { lockfileURL.deletingLastPathComponent().standardizedFileURL }
    var selectionKey: String { name + "@" + (version ?? "") }
    var sourceDescription: String? {
        switch source {
        case let .directory(path), let .file(path), let .repository(path), let .unavailable(path): path
        case let .git(spec): spec.repositoryURLString
        case .unrecorded: nil
        }
    }

    init(pod: Pod, lockfile: PodfileLock?, lockfileURL: URL) {
        let name = String(pod.name.split(separator: "/").first ?? "")
        self.name = name
        version = pod.versionInfo?.version.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "()")))
        self.lockfileURL = lockfileURL
        if let config = lockfile?.externalSources[name] {
            if let path = config[":path"] {
                source = .directory(path)
            } else if let path = config[":podspec"] {
                source = .file(path)
            } else if let git = config[":git"] {
                let checkout = lockfile?.checkoutOptions[name] ?? [:]
                if let commit = config[":commit"] {
                    source = .git(.init(repositoryURLString: git, revision: .commit(commit)))
                } else if let tag = config[":tag"] {
                    source = .git(.init(repositoryURLString: git, revision: .tag(tag)))
                } else if let branch = config[":branch"], let commit = checkout[":commit"] {
                    source = .git(.init(repositoryURLString: git, revision: .branch(branch: branch, commit: commit)))
                } else if let commit = checkout[":commit"] {
                    source = .git(.init(repositoryURLString: git, revision: .autoCommit(commit)))
                } else {
                    source = .unavailable(git)
                }
            } else {
                source = .unrecorded
            }
        } else if let repository = lockfile?.specRepos.first(where: { $0.pods.contains(name) }) {
            source = .repository(repository.urlString)
        } else {
            source = .unrecorded
        }
    }

    func localURL(_ path: String) -> URL? {
        if let url = URL(string: path), let scheme = url.scheme {
            return scheme == "file" ? url : nil
        }
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
        }
        return projectURL.appendingPathComponent(path).standardizedFileURL
    }
}

struct PodspecLookupResult: Sendable {
    enum Reason: Sendable { case notFound, permissionRequired, sourceUnavailable, versionUnavailable }
    struct Location: Identifiable, Sendable {
        enum Kind: Sendable { case cocoaPods, lockfileSource, custom, selectedFile }
        enum Status: Sendable { case searched, missing, permissionRequired, failed }
        let url: URL
        let kind: Kind
        let status: Status
        var id: URL { url }
    }

    let info: DependencyTreeModel.PodspecInfo?
    let locations: [Location]
    let reason: Reason?

    init(info: DependencyTreeModel.PodspecInfo?, locations: [Location], reason: Reason?) {
        self.info = info
        self.reason = reason
        var unique: [Location] = []
        var indices: [URL: Int] = [:]
        for location in locations {
            let key = location.url.standardizedFileURL
            if let index = indices[key] {
                unique[index] = location
            } else {
                indices[key] = unique.count; unique.append(location)
            }
        }
        self.locations = unique
    }
}

enum PodspecLookup {
    struct Root: Sendable {
        let url: URL
        let kind: PodspecLookupResult.Location.Kind
    }

    struct Options: Sendable {
        var roots: [Root]
        var scopes: [URL]
        var selectedFile: URL?
    }

    @MainActor static func options(for context: PodspecLookupContext) -> Options {
        let settings = AppSettings.shared
        var scopes = [context.projectURL]
        func resolve(_ bookmarks: [URL: Data]) -> ([URL], [URL: Data]) {
            var urls: [URL] = []
            var updated = bookmarks
            for (key, data) in bookmarks.sorted(by: { $0.key.absoluteString < $1.key.absoluteString }) {
                guard let resolved = SecurityScopedBookmarks.resolve(data, refreshingStaleBookmark: true) else {
                    continue
                }
                urls.append(resolved.url)
                if let refreshed = resolved.refreshedBookmark {
                    updated[key] = refreshed
                }
            }
            return (urls, updated)
        }
        let (repositoryScopes, repositories) = resolve(settings.repositoryBookmarks)
        if repositories != settings.repositoryBookmarks {
            settings.repositoryBookmarks = repositories
        }
        scopes += repositoryScopes
        let (folderScopes, folders) = resolve(settings.podspecAccessBookmarks)
        if folders != settings.podspecAccessBookmarks {
            settings.podspecAccessBookmarks = folders
        }
        scopes += folderScopes
        let storedDirectories = settings.podspecSearchDirectories[context.projectURL] ?? [:]
        let (customScopes, directories) = resolve(storedDirectories)
        if directories != storedDirectories {
            settings.podspecSearchDirectories[context.projectURL] = directories
        }
        scopes += customScopes
        var selectedFile: URL?
        if let data = settings.podspecFileBookmarks[context.projectURL]?[context.selectionKey],
           let resolved = SecurityScopedBookmarks.resolve(data, refreshingStaleBookmark: true) {
            selectedFile = resolved.url
            scopes.append(resolved.url)
            if let refreshed = resolved.refreshedBookmark {
                settings.podspecFileBookmarks[context.projectURL, default: [:]][context.selectionKey] = refreshed
            }
        }
        let cocoaPods = FileSystemPaths.userHomeDirectory.appendingPathComponent(".cocoapods", isDirectory: true)
        var roots = [Root(url: cocoaPods.appendingPathComponent("repos", isDirectory: true), kind: .cocoaPods)]
        if case let .repository(path) = context.source,
           path.hasPrefix("/") || path.hasPrefix("file://"), let local = context.localURL(path) {
            roots.insert(Root(url: local, kind: .lockfileSource), at: 0)
        }
        let customURLs = Set(customScopes.map(\.standardizedFileURL))
        roots.removeAll { customURLs.contains($0.url.standardizedFileURL) }
        roots += customScopes.map { Root(url: $0, kind: .custom) }
        var seen: Set<URL> = []
        roots = roots.filter { seen.insert($0.url.standardizedFileURL).inserted }
        return Options(roots: roots, scopes: scopes, selectedFile: selectedFile)
    }

    @MainActor static func find(_ context: PodspecLookupContext) async -> PodspecLookupResult {
        let options = options(for: context)
        let worker = Task.detached(priority: .userInitiated) { search(context, options: options) }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    static func search(_ context: PodspecLookupContext, options: Options) -> PodspecLookupResult {
        var locations: [PodspecLookupResult.Location] = []
        if let selected = options.selectedFile, !Task.isCancelled {
            let selectedResult = withAccess(to: selected, scopes: options.scopes) {
                read(selected, scope: selected)
            }
            if let file = selectedResult, case .content = file.content, matches(file, context: context) {
                return .init(info: .local(file), locations: [], reason: nil)
            }
            locations.append(.init(url: selected, kind: .selectedFile, status: status(of: selectedResult)))
        }

        var fallbackReason: PodspecLookupResult.Reason = .notFound
        var usesCustomRootsOnly = false
        switch context.source {
        case let .git(spec): return .init(info: .git(spec), locations: locations, reason: nil)
        case let .directory(path):
            usesCustomRootsOnly = true
            if let directory = context.localURL(path) {
                let result = local(context, directory: directory, options: options, locations: locations)
                if result.info != nil {
                    return result
                }
                locations = result.locations
            } else {
                fallbackReason = .sourceUnavailable
            }
        case let .file(path):
            usesCustomRootsOnly = true
            if let url = context.localURL(path) {
                let scope = coveringScope(for: url, in: options.scopes)
                let file = withAccess(to: url, scopes: options.scopes) { read(url, scope: scope) }
                locations.append(.init(url: url, kind: .selectedFile, status: status(of: file)))
                if let file {
                    return .init(info: .local(file), locations: locations, reason: nil)
                }
            } else {
                fallbackReason = .sourceUnavailable
            }
        case .unavailable:
            usesCustomRootsOnly = true
            fallbackReason = .sourceUnavailable
        case .repository, .unrecorded: break
        }
        guard let version = context.version, !version.isEmpty, !version.contains("/"), !version.contains("\\"),
              version != ".", version != "..", !context.name.isEmpty, context.name != ".", context.name != ".." else {
            return .init(info: nil, locations: locations, reason: .versionUnavailable)
        }
        for root in options.roots {
            if usesCustomRootsOnly, root.kind != .custom {
                continue
            }
            if Task.isCancelled {
                return .init(info: nil, locations: locations, reason: .notFound)
            }
            let result: (DependencyTreeModel.PodspecFile?, PodspecLookupResult.Location.Status) = withAccess(to: root.url, scopes: options.scopes) {
                do {
                    let children = try FileManager.default.contentsOfDirectory(at: root.url, includingPropertiesForKeys: [.isDirectoryKey])
                        .sorted { $0.path < $1.path }
                    let urls = try candidates(context, version: version, root: root, children: children)
                    for url in urls {
                        if Task.isCancelled {
                            break
                        }
                        if let file = read(url, scope: coveringScope(for: url, in: options.scopes)), matches(file, context: context) {
                            return (file, status(of: file))
                        }
                    }
                    return (nil, .searched)
                } catch {
                    if FileReadAccess.isPermissionError(error) {
                        return (nil, .permissionRequired)
                    }
                    if isMissing(error) {
                        return (nil, .missing)
                    }
                    return (nil, .failed)
                }
            }
            locations.append(.init(url: root.url, kind: root.kind, status: result.1))
            if let file = result.0 {
                let info: DependencyTreeModel.PodspecInfo = if case let .repository(repository) = context.source {
                    .repo(.init(repositoryURLString: repository, podspecFile: file))
                } else {
                    .local(file)
                }
                return .init(info: info, locations: locations, reason: nil)
            }
        }
        let denied = locations.contains {
            if case .permissionRequired = $0.status {
                return true
            }; return false
        }
        return .init(info: nil, locations: locations, reason: denied ? .permissionRequired : fallbackReason)
    }

    private static func local(_ context: PodspecLookupContext, directory: URL, options: Options,
                              locations: [PodspecLookupResult.Location]) -> PodspecLookupResult {
        let scope = coveringScope(for: directory, in: options.scopes)
        let file = withAccess(to: directory, scopes: options.scopes) {
            read(directory.appendingPathComponent(context.name + ".podspec"), scope: scope)
                ?? read(directory.appendingPathComponent(context.name + ".podspec.json"), scope: scope)
        }
        return .init(info: file.map { .local($0) }, locations: locations + [.init(url: directory, kind: .selectedFile, status: status(of: file))], reason: file == nil ? .notFound : nil)
    }

    private static func candidates(_ context: PodspecLookupContext, version: String, root: Root, children: [URL]) throws -> [URL] {
        let repository: String? = if case let .repository(value) = context.source {
            value
        } else {
            nil
        }
        let repositories = children.filter { url in
            if let repository {
                return repositoryMatches(url, repository: repository)
            }
            return true
        }
        let digest = Insecure.MD5.hash(data: Data(context.name.utf8)).map { String(format: "%02x", $0) }.joined()
        let hashPath = digest.prefix(3).map(String.init).joined(separator: "/")
        // Default caches must belong to the repository recorded in the lockfile.
        // A user-added directory is an explicit override and can also be a flat cache.
        var bases = repositories
        if root.kind == .custom || root.kind == .lockfileSource || repository.map({ repositoryMatches(root.url, repository: $0) }) ?? true {
            bases.insert(root.url, at: 0)
        }
        let podDirectory = root.url.appendingPathComponent(context.name, isDirectory: true)
        do {
            let sources = try FileManager.default.contentsOfDirectory(at: podDirectory, includingPropertiesForKeys: [.isDirectoryKey])
            bases += sources.sorted { $0.path < $1.path }.filter { url in
                repository.map { repositoryMatches(url, repository: $0) } ?? true
            }
        } catch {
            if !isMissing(error) {
                throw error
            }
        }
        var urls: [URL] = []
        for base in bases {
            for ext in ["podspec.json", "podspec"] {
                let filename = context.name + "." + ext
                urls += [base.appendingPathComponent(context.name + "/" + version + "/" + filename),
                         base.appendingPathComponent("Specs/" + context.name + "/" + version + "/" + filename),
                         base.appendingPathComponent("Specs/" + hashPath + "/" + context.name + "/" + version + "/" + filename),
                         base.appendingPathComponent(hashPath + "/" + context.name + "/" + version + "/" + filename),
                         base.appendingPathComponent(version + "/" + filename)]
                if root.kind == .custom {
                    urls.append(base.appendingPathComponent(filename))
                }
            }
        }
        var seen: Set<URL> = []
        return urls.filter { seen.insert($0.standardizedFileURL).inserted }
    }

    private static func repositoryMatches(_ directory: URL, repository: String) -> Bool {
        let url = directory.appendingPathComponent(".git/config")
        if let contents = try? String(contentsOf: url, encoding: .utf8) {
            // Authoritative remote metadata takes precedence over directory aliases.
            let remotes = contents.split(separator: "\n").compactMap { line -> String? in
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                return parts.count == 2 && parts[0] == "url" ? parts[1] : nil
            }
            if !remotes.isEmpty {
                return remotes.contains { $0.lowercased() == repository.lowercased() }
            }
        }
        var name = String(repository.split(separator: "/").last ?? "").lowercased()
        if name.hasSuffix(".git") {
            name.removeLast(4)
        }
        guard !name.isEmpty else {
            return false
        }
        let alias = directory.lastPathComponent.lowercased()
        return alias == name || alias.hasSuffix("-" + name) || alias.hasSuffix("_" + name)
    }

    private static func status(of file: DependencyTreeModel.PodspecFile?) -> PodspecLookupResult.Location.Status {
        switch file?.content {
        case .content: .searched
        case .permissionRequired: .permissionRequired
        case .error: .failed
        case nil: .missing
        }
    }

    static func matches(_ file: DependencyTreeModel.PodspecFile, context: PodspecLookupContext) -> Bool {
        guard file.url.lastPathComponent == context.name + ".podspec" || file.url.lastPathComponent == context.name + ".podspec.json" else {
            return false
        }
        guard case let .content(contents) = file.content else {
            return true
        }
        if file.url.lastPathComponent.hasSuffix(".json") {
            guard let data = contents.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["name"] as? String == context.name else {
                      return false
                  }
            return context.version == nil || json["version"] as? String == context.version
        }
        // Validate literal Ruby metadata when present; computed values are left unevaluated.
        func literal(_ field: String) -> String? {
            let pattern = #"(?m)^\s*\w+\."# + field + #"\s*=\s*['"]([^'"]+)['"]"#
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(in: contents, range: NSRange(contents.startIndex..., in: contents)),
                  let range = Range(match.range(at: 1), in: contents) else {
                      return nil
                  }
            return String(contents[range])
        }
        if let name = literal("name"), name != context.name {
            return false
        }
        if let version = literal("version"), let expected = context.version, version != expected {
            return false
        }
        return true
    }

    static func read(_ url: URL, scope: URL?) -> DependencyTreeModel.PodspecFile? {
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            return .init(url: url, content: text.prettyPrintedJSON(), accessURL: scope)
        } catch {
            if isMissing(error) {
                return nil
            }
            let content: DependencyTreeModel.PodspecContent = FileReadAccess.isPermissionError(error)
                ? .permissionRequired(DependencyTreeModel.PodspecFile.permissionMessage)
                : .error(error.localizedDescription)
            return .init(url: url, loadedContent: content, accessURL: scope)
        }
    }

    static func withAccess<T>(to url: URL, scopes: [URL], operation: () -> T) -> T {
        let active = scopes.filter { FileReadAccess.directory($0, contains: url) && $0.startAccessingSecurityScopedResource() }
        defer { active.forEach { $0.stopAccessingSecurityScopedResource() } }
        return operation()
    }

    private static func coveringScope(for url: URL, in scopes: [URL]) -> URL? {
        scopes.filter { FileReadAccess.directory($0, contains: url) }.max { $0.pathComponents.count < $1.pathComponents.count }
    }

    private static func isMissing(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && [CocoaError.fileReadNoSuchFile.rawValue, CocoaError.fileNoSuchFile.rawValue].contains(error.code)
            || error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)
    }
}
