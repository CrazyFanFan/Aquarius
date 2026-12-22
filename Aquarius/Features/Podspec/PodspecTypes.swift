//
//  PodspecTypes.swift
//  Aquarius
//
//  Created by Crazy凡 on 2023/5/7.
//

import Foundation

extension DependencyTreeModel {
    enum PodspecContent {
        case content(String)
        case error(String)
        case permissionRequired(String)
    }

    struct PodspecFile {
        var url: URL
        var content: PodspecContent
        var accessURL: URL?

        init(url: URL, loadedContent: PodspecContent, accessURL: URL?) {
            self.url = url
            content = loadedContent
            self.accessURL = accessURL
        }

        static var permissionMessage: String {
            String(localized: "To preview this Podspec, grant read access to its folder or an enclosing folder.")
        }

        init(url: URL, content: String? = nil, accessURL: URL? = nil, requiresSecurityScopedAccess: Bool = false) {
            func urlContent(of url: URL, accessURL: URL?) -> PodspecContent {
                if requiresSecurityScopedAccess, let accessURL, !FileReadAccess.directory(accessURL, contains: url) {
                    return .permissionRequired(Self.permissionMessage)
                }
                do {
                    let scopedURL = accessURL ?? url
                    let isAccessing = requiresSecurityScopedAccess && scopedURL.startAccessingSecurityScopedResource()
                    defer {
                        if isAccessing {
                            scopedURL.stopAccessingSecurityScopedResource()
                        }
                    }

                    // Existing access from the open panel or sandbox can permit reads even if scope activation returns false.
                    return try .content(String(contentsOf: url, encoding: .utf8).prettyPrintedJSON())
                } catch {
                    if FileReadAccess.isPermissionError(error) {
                        return .permissionRequired(Self.permissionMessage)
                    }
                    print(error)
                    return .error(NSLocalizedString("Failed to load podspec contents.", comment: ""))
                }
            }

            self.url = url
            self.accessURL = accessURL

            if let string = content {
                self.content = .content(string)
            } else {
                self.content = urlContent(of: url, accessURL: accessURL)
            }
        }

        func reloaded(with accessURL: URL? = nil) -> PodspecFile {
            PodspecFile(url: url, accessURL: accessURL ?? self.accessURL, requiresSecurityScopedAccess: true)
        }
    }

    struct RepositoryPodspec {
        var repositoryURLString: String
        var podspecFile: PodspecFile
    }

    enum GitRevision: Hashable {
        /// branch and commit
        case branch(branch: String, commit: String)
        case tag(String)
        case commit(String)
        case autoCommit(String)
    }

    struct GitPodspec {
        var repositoryURLString: String
        var revision: GitRevision
    }

    enum PodspecInfo {
        case repo(RepositoryPodspec)
        case local(PodspecFile)
        case git(GitPodspec)
    }
}

extension DependencyTreeModel.PodspecContent: Sendable {}

extension DependencyTreeModel.PodspecFile: Sendable {}

extension DependencyTreeModel.RepositoryPodspec: Sendable {}

extension DependencyTreeModel.GitRevision: Sendable {}

extension DependencyTreeModel.GitPodspec: Sendable {}

extension DependencyTreeModel.PodspecInfo: Sendable {}
