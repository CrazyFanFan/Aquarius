import SwiftUI

struct OperationFeedbackModifier: ViewModifier {
    let feedback: OperationFeedback

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let notice = feedback.notice {
                StatusToast(message: Text(notice.message), isError: notice.isError)
                    .padding(.top, 8)
                    .task(id: notice.id) {
                        do {
                            try await Task.sleep(for: .seconds(notice.isError ? 4 : 2))
                        } catch {
                            return
                        }
                        if feedback.notice?.id == notice.id {
                            feedback.notice = nil
                        }
                    }
            }
        }
    }
}
