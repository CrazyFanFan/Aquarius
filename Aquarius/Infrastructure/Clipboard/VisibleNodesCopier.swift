import AppKit

/// One owner for both toolbar layouts. Only the latest request may update the pasteboard.
@MainActor final class VisibleNodesCopier {
    private let pasteboard: NSPasteboard
    private var generation = 0
    private(set) var task: Task<Void, Never>?

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    deinit { task?.cancel() }

    func copy(nodes: [TreeNode], onSuccess: @escaping @MainActor () -> Void = {}, onFailure: @escaping @MainActor () -> Void = {}) {
        task?.cancel()
        generation &+= 1
        let request = generation
        let changeCount = pasteboard.changeCount
        // Capture only immutable text data; the worker never reads mutable tree nodes.
        let lines = nodes.map(VisibleNodesText.Line.init(node:))
        let worker = Task.detached(priority: .userInitiated) {
            try VisibleNodesText.data(for: lines)
        }

        task = Task { @MainActor [weak self] in
            defer {
                if let self, self.generation == request {
                    self.task = nil
                }
            }
            do {
                let data = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                guard !Task.isCancelled, let self, generation == request,
                      pasteboard.changeCount == changeCount else {
                          return
                      }
                if Pasteboard.write(data, to: pasteboard) {
                    onSuccess()
                } else {
                    onFailure()
                }
            } catch is CancellationError {
                // Superseded requests must not publish data or show a failure.
            } catch {
                guard !Task.isCancelled, let self, generation == request else {
                    return
                }
                onFailure()
            }
        }
    }
}
