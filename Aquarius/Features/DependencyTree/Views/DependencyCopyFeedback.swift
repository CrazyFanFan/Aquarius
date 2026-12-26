import SwiftUI

/// Both copy entry points use the same result UI while keeping their own placement.
struct DependencyCopyFeedback: View {
    enum Presentation { case transient, persistent }
    private enum TransientStatus: Equatable { case copied, cancelled }
    private struct TransientNoticeID: Equatable {
        let status: TransientStatus
        let requestID: UUID
    }

    let treeModel: DependencyTreeModel
    let origin: DependencyTreeModel.CopyOrigin
    let presentation: Presentation

    var body: some View {
        if treeModel.copyOrigin == origin {
            if presentation == .transient, let status = transientStatus {
                StatusToast(
                    message: status == .cancelled ? Text("Copy cancelled") : Text("Copied"),
                    symbol: status == .cancelled ? "minus.circle" : "checkmark.circle"
                )
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: TransientNoticeID(status: status, requestID: treeModel.copyRequestID)) {
                    let requestID = treeModel.copyRequestID
                    do {
                        try await Task.sleep(for: .seconds(3))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, treeModel.copyOrigin == origin, treeModel.copyRequestID == requestID,
                          transientStatus == status else {
                              return
                          }
                    treeModel.copyResult = nil
                }
            } else if presentation == .persistent {
                switch treeModel.copyResult {
                case let .file(url):
                    DependencyCopyFileBanner(url: url) { dismiss() }
                case let .failure(message):
                    StatusBanner(title: Text("Copy Failed"), message: Text(message),
                                 symbol: "exclamationmark.triangle", tone: .error, onDismiss: { dismiss() })
                default: EmptyView()
                }
            }
        }
    }

    private var transientStatus: TransientStatus? {
        switch treeModel.copyResult {
        case .string, .copied: .copied
        case .cancelled: .cancelled
        default: nil
        }
    }

    private func dismiss() {
        if treeModel.copyOrigin == origin {
            treeModel.copyResult = nil
        }
    }
}

private struct DependencyCopyFileBanner: View {
    let url: URL
    let onDismiss: () -> Void

    var body: some View {
        StatusBanner(
            title: Text("Saved to Cache File"),
            message: Text("Tree content is too large, written to cache file, path has been copied to clipboard.\nCache file path: \(url.path)"),
            symbol: "doc.text", onDismiss: onDismiss
        ) {
            HStack(spacing: 8) {
                Button("Open") { NSWorkspace.shared.open(url) }
                Button("Show in Finder") { NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "") }
            }
        }
    }
}
