//
//  LockfileDropModifier.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LockfileDropModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \LockBookmark.timestamp, order: .forward)
    private var bookmarks: [LockBookmark]

    @ObservedObject var session: AppSession
    @State private var isTargeted: Bool = false
    @State private var errorMessage: String?

    private static let supportedContentType = UTType.fileURL

    func body(content: Self.Content) -> some View {
        content
        .onOpenURL { openLockfile(at: $0) }
        .onDrop(
            of: session.isLoading ? [] : [Self.supportedContentType],
            isTargeted: $isTargeted
        ) {
            loadDroppedFile(from: $0)
        }
        .alert("Unable to Open File", isPresented: isErrorPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

private extension LockfileDropModifier {
    var isErrorPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            }
        )
    }

    func openLockfile(at url: URL) {
        guard url.lastPathComponent == "Podfile.lock" else {
            errorMessage = String(localized: "Please open a Podfile.lock file.")
            return
        }

        guard let bookmark = SecurityScopedBookmarks.bookmark(for: url) else {
            errorMessage = String(localized: "Aquarius could not get permission to access this file.")
            return
        }

        withAnimation {
            if let existingItem = bookmarks.first(where: { $0.url?.absoluteString == url.absoluteString }) {
                let previous = existingItem.bookmark
                existingItem.bookmark = bookmark
                do {
                    try modelContext.save()
                } catch {
                    existingItem.bookmark = previous
                    errorMessage = String(localized: "Unable to Save File Access")
                    return
                }
                session.selection = existingItem
                return
            }

            let newItem = LockBookmark(
                bookmark: bookmark,
                id: UUID(),
                name: url
                    .absoluteString
                    .components(separatedBy: "/")
                    .suffix(2)
                    .joined(separator: "/"),
                previous: bookmarks.last?.id,
                timestamp: Date()
            )

            bookmarks.last?.next = newItem.id

            modelContext.insert(newItem)
            session.selection = newItem
        }
    }
}

private extension LockfileDropModifier {
    private func loadDroppedFile(from providers: [NSItemProvider]) -> Bool {
        guard let item = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else {
            errorMessage = String(localized: "The dropped item is not a file URL.")
            return false
        }

        item.loadItem(forTypeIdentifier: Self.supportedContentType.identifier, options: nil) { data, error in
            if let error {
                Task { @MainActor in
                    errorMessage = error.localizedDescription
                }
                return
            }

            guard let urlData = data as? Data,
                  let urlString = String(data: urlData, encoding: .utf8),
                  let url = URL(string: urlString),
                  url.lastPathComponent == "Podfile.lock" else {
                      Task { @MainActor in
                          errorMessage = String(localized: "Please drop a Podfile.lock file.")
                      }
                      return
                  }

            Task { @MainActor in
                openLockfile(at: url)
            }
        }
        return true
    }
}

#Preview {
    EmptyView()
        .frame(width: 100, height: 100)
        .background(Color.red.opacity(0.1))
        .modifier(LockfileDropModifier(session: .shared))
}
