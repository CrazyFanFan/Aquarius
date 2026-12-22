//
//  PodspecView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/12/4.
//

import SwiftUI

struct PodspecView: View {
    @State private var feedback = OperationFeedback()
    @State private var searchFocusRequest = 0

    var podspec: DependencyTreeModel.PodspecInfo?
    @State private var reloadedPodspec: DependencyTreeModel.PodspecInfo?
    @State private var searchText = ""
    @State private var searchNavigationToken = 0
    @State private var searchNavigationDirection = 1

    private var currentPodspec: DependencyTreeModel.PodspecInfo? {
        reloadedPodspec ?? podspec
    }

    var body: some View {
        Group {
            switch currentPodspec {
            case .none:
                VStack {
                    ContentUnavailableView("No Podspec Selected", systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

            case let .local(spec):
                localPodspecView(for: spec)
                    .onChange(of: spec.url) { _, _ in
                        resetSearch()
                    }

            case let .repo(spec):
                repositoryPodspecView(for: spec)
                    .onChange(of: spec.podspecFile.url) { _, _ in
                        resetSearch()
                    }

            case let .git(spec):
                gitPodspecView(for: spec)
            }
        }
        .modifier(OperationFeedbackModifier(feedback: feedback))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .toolbar { windowToolbar }
    }
}

private extension PodspecView {
    @ToolbarContentBuilder
    var windowToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            if currentFile != nil {
                Button { searchFocusRequest += 1 } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!hasSearchableContent)
                .help("Search")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if let file = currentFile {
                CopyToolbarButton(title: "Contents", help: "Copy File Contents") {
                    if case let .content(contents) = file.content {
                        feedback.copy(contents)
                    }
                }
                .disabled(!hasSearchableContent)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if let file = currentFile {
                CopyToolbarButton(title: "Path", help: "Copy Path") { feedback.copy(file.url.path) }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if let repositoryURLString {
                CopyToolbarButton(title: "Repository", help: "Copy Repository URL") {
                    feedback.copy(repositoryURLString)
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if let file = currentFile {
                Button {
                    NSWorkspace.shared.selectFile(file.url.path, inFileViewerRootedAtPath: "")
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                .help("Show in Finder")
            }
        }
    }

    var currentFile: DependencyTreeModel.PodspecFile? {
        switch currentPodspec {
        case let .local(file): file
        case let .repo(spec): spec.podspecFile
        default: nil
        }
    }

    var repositoryURLString: String? {
        switch currentPodspec {
        case let .repo(spec): spec.repositoryURLString
        case let .git(spec): spec.repositoryURLString
        default: nil
        }
    }

    var hasSearchableContent: Bool {
        if let file = currentFile, case .content = file.content {
            return true
        }
        return false
    }

    func localPodspecView(for spec: DependencyTreeModel.PodspecFile) -> some View {
        podspecDetailView(file: spec)
    }

    func gitPodspecView(for spec: DependencyTreeModel.GitPodspec) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headerView(
                title: Text("Git Source"),
                subtitle: spec.repositoryURLString,
                systemImage: "point.3.connected.trianglepath.dotted"
            )

            VStack(alignment: .leading, spacing: 8) {
                switch spec.revision {
                case let .commit(commit):
                    metadataRow("Commit", commit)
                case let .branch(branch, commit):
                    metadataRow("Branch", branch)
                    metadataRow("Commit", commit)
                case let .tag(tag):
                    metadataRow("Tag", tag)
                case let .autoCommit(commit):
                    metadataRow("Resolved Commit", commit)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            StatusBanner(title: Text("Podspec preview is not available for Git sources."),
                         symbol: "doc.text.magnifyingglass", tone: .neutral)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func repositoryPodspecView(for spec: DependencyTreeModel.RepositoryPodspec) -> some View {
        podspecDetailView(
            file: spec.podspecFile,
            source: ("Repository", spec.repositoryURLString)
        )
    }

    func podspecDetailView(
        file spec: DependencyTreeModel.PodspecFile,
        source: (title: LocalizedStringKey, value: String)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headerView(
                title: Text(spec.url.lastPathComponent.isEmpty ? "Podspec" : spec.url.lastPathComponent),
                subtitle: spec.url.deletingLastPathComponent().path,
                systemImage: "doc.text"
            )

            if let source {
                metadataRow(source.title, source.value)
                    .padding(.top, -2)
            }

            Divider()

            podspecContentView(for: spec)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    func podspecContentView(for spec: DependencyTreeModel.PodspecFile) -> some View {
        switch spec.content {
        case let .content(contents):
            VStack(spacing: 10) {
                previewToolbar
                previewContainer {
                    highlightedPodspecContents(contents)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case let .error(error):
            VStack(alignment: .leading, spacing: 10) {
                StatusBanner(title: Text("Unable to Read Podspec"), message: Text(error),
                             symbol: "exclamationmark.triangle", tone: .error)
                previewContainer {
                    FilePreviewView(url: spec.url)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case let .permissionRequired(message):
            PodspecAccessStatusView(directory: spec.url.deletingLastPathComponent(), message: message) {
                grantAccess(for: spec)
            }
        }
    }

    func headerView(title: Text, subtitle: String, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundColor(.secondary)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 3) {
                title
                    .font(.headline)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 0)
        }
    }

    func metadataRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 72, alignment: .leading)

            Text(value)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer(minLength: 0)
        }
    }

    func previewContainer(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(InformationPanelModifier())
    }

    @ViewBuilder
    func highlightedPodspecContents(_ contents: String) -> some View {
        if contents.firstNonWhitespace == "{" || contents.firstNonWhitespace == "[" {
            JSONHighlightedText(
                contents: contents,
                searchText: searchText,
                searchNavigationToken: searchNavigationToken,
                searchNavigationDirection: searchNavigationDirection
            )
        } else {
            RubyDSLHighlightedText(
                contents: contents,
                searchText: searchText,
                searchNavigationToken: searchNavigationToken,
                searchNavigationDirection: searchNavigationDirection
            )
        }
    }

    var previewToolbar: some View {
        HStack(spacing: 6) {
            NativeSearchField(text: $searchText, onNavigate: { navigateSearch(direction: $0) },
                              focusRequest: searchFocusRequest)
                .frame(minHeight: 28)

            Button {
                navigateSearch(direction: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 28, height: 32)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(searchText.isEmpty)
            .help("Previous Match")
            .accessibilityLabel("Previous Match")

            Button {
                navigateSearch(direction: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 28, height: 32)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(searchText.isEmpty)
            .help("Next Match")
            .accessibilityLabel("Next Match")
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }

    func navigateSearch(direction: Int) {
        searchNavigationDirection = direction
        searchNavigationToken += 1
    }

    func resetSearch() {
        searchText = ""
        searchNavigationToken = 0
        searchNavigationDirection = 1
    }

    func grantAccess(for spec: DependencyTreeModel.PodspecFile) {
        let podspecDirectoryURL = spec.url.deletingLastPathComponent()
        guard let selectedURL = FileAccess.requireReadAccess(
            of: podspecDirectoryURL,
            directoryURL: podspecDirectoryURL,
            title: NSLocalizedString("Grant Podspec Access", comment: ""),
            prompt: NSLocalizedString("Grant Access", comment: ""),
            allowsEnclosingDirectory: true,
            message: String(localized: "Choose \(podspecDirectoryURL.path) or an enclosing folder to preview this Podspec.")
        ) else {
            return
        }

        let isAccessing = selectedURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                selectedURL.stopAccessingSecurityScopedResource()
            }
        }
        let reloadedSpec = spec.reloaded(with: selectedURL)
        if case .content = reloadedSpec.content {
            if let bookmark = SecurityScopedBookmarks.bookmark(for: selectedURL) {
                AppSettings.shared.podspecAccessBookmarks[selectedURL] = bookmark
            } else {
                feedback.show("Unable to Save Folder Access", isError: true)
            }
        }

        switch currentPodspec {
        case let .repo(repoSpec):
            reloadedPodspec = .repo(.init(
                repositoryURLString: repoSpec.repositoryURLString,
                podspecFile: reloadedSpec
            ))
        default:
            reloadedPodspec = .local(reloadedSpec)
        }
    }
}

private struct PodspecAccessStatusView: View {
    let directory: URL
    let message: String
    let onAuthorize: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StatusBanner(title: Text("Folder Access Required"), message: Text(message),
                             symbol: "lock", tone: .warning) {
                    Button("Grant Folder Access", action: onAuthorize)
                        .buttonStyle(.borderedProminent)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Local Path", systemImage: "folder")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(directory.path)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(InformationPanelModifier())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private extension String {
    var firstNonWhitespace: Character? {
        first { !$0.isWhitespace }
    }
}

#Preview {
    PodspecView(podspec: .local(.init(url: URL(fileURLWithPath: "/tmp"), content: "Test content")))
}
