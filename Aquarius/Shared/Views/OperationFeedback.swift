import Observation
import SwiftUI

@MainActor @Observable final class OperationFeedback {
    struct Notice: Identifiable {
        let id = UUID()
        let message: LocalizedStringResource
        let isError: Bool
    }

    var notice: Notice?

    func show(_ message: LocalizedStringResource, isError: Bool = false) {
        notice = Notice(message: message, isError: isError)
    }

    func copy(_ text: String) {
        if Pasteboard.write(text) {
            show("Copied")
        } else {
            show("Failed to copy text.", isError: true)
        }
    }
}
