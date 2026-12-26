//
//  FileSidebarView.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/10/23.
//

import SwiftData
import SwiftUI

struct FileSidebarView: View {
    // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
    @Environment(\.managedObjectContext) private var legacyContext
    @Environment(\.modelContext) private var modelContext

    // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \Lock.timestamp, ascending: true)],
        animation: .default
    )
    private var legacyLocks: FetchedResults<Lock>
    @Query(sort: \LockBookmark.timestamp, order: .forward)
    private var bookmarks: [LockBookmark]

    @ObservedObject var settings: AppSettings
    @ObservedObject var session: AppSession

    @Environment(\.openSettings) private var openSettings
    @State private var didRunInitialUpdate = false

    var body: some View {
        List(bookmarks, id: \.self, selection: $session.selection) {
            bookmarkRow(for: $0)
        }
        .listStyle(SidebarListStyle())
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text("Files")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)
        }
        .navigationTitle("Files")
        .toolbar {
            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Global Settings")
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        .onAppear {
            guard !didRunInitialUpdate else {
                return
            }
            didRunInitialUpdate = true
            Task { @MainActor in
                await Task.yield()
                // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
                migrateFromCoreData()
                if settings.remembersOpenedFiles {
                    session.selection = session.selection ?? bookmarks.first
                } else {
                    delete(bookmarks: Array(bookmarks))
                }
            }
        }
    }
}

private extension FileSidebarView {
    func bookmarkRow(for item: LockBookmark) -> some View {
        NavigationLink(value: item) {
            Label {
                Text(item.name ?? "Unknown")
                    .font(.system(size: 13))
                    .lineLimit(1)
            } icon: {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .contextMenu {
            Button("Delete") {
                self.delete(bookmarks: [item])
                if item == session.selection {
                    session.selection = nil
                }
            }

            Button("Copy Path") {
                Pasteboard.write(item.url?.path ?? "")
            }

            if let url = item.url {
                Button("Show in Finder") {
                    NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                }
            }
        }
    }
}

private extension FileSidebarView {
    private func delete(bookmarks: [LockBookmark]) {
        withAnimation {
            bookmarks.forEach(modelContext.delete)
            try? modelContext.save()
        }
    }

    // TODO: CoreData 迁移到 SwiftData 的代码，未来某一天应该删除
    private func migrateFromCoreData() {
        let existingIDs = Set(bookmarks.map(\.id))
        var migratedLocks: [Lock] = []

        for lock in legacyLocks {
            guard let bookmark = lock.bookmark, let id = lock.id, let timestamp = lock.timestamp else {
                continue
            }
            migratedLocks.append(lock)

            guard !existingIDs.contains(id) else {
                continue
            }
            modelContext.insert(LockBookmark(
                bookmark: bookmark,
                id: id,
                name: lock.name,
                next: lock.next,
                previous: lock.previous,
                timestamp: timestamp
            ))
        }

        guard !migratedLocks.isEmpty else {
            return
        }

        do {
            try modelContext.save()
            migratedLocks.forEach(legacyContext.delete)
            try legacyContext.save()
        } catch {
            modelContext.rollback()
            legacyContext.rollback()
        }
    }
}

#Preview {
    FileSidebarView(settings: .shared, session: .shared)
}
