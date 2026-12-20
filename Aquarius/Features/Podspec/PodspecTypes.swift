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

        init(url: URL, content: String? = nil, accessURL: URL? = nil, requiresSecurityScopedAccess: Bool = false) {
            func urlContent(of url: URL, accessURL: URL?) -> PodspecContent {
                do {
                    let scopedURL = accessURL ?? url
                    let isAccessing = requiresSecurityScopedAccess && scopedURL.startAccessingSecurityScopedResource()
                    defer {
                        if isAccessing {
                            scopedURL.stopAccessingSecurityScopedResource()
                        }
                    }

                    guard !requiresSecurityScopedAccess || isAccessing else {
                        return .permissionRequired(NSLocalizedString("""
                        Failed to load podspec contents.
                        Aquarius does not have permission to read this podspec file. \
                        Grant access to the project folder to preview it.
                        """, comment: ""))
                    }

                    return try .content(String(contentsOf: url).prettyPrintedJSON())
                } catch {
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
