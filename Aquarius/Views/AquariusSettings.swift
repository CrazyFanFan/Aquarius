import SwiftUI

struct AquariusSettings: View {
    @ObservedObject var settings: AppSettings
    @State private var feedback = OperationFeedback()
    @State private var isClearingCache = false

    var body: some View {
        Form {
            Section("General") {
                Toggle("Bookmark", isOn: $settings.isBookmarkEnable)
                Toggle("Ignore Modification Date", isOn: $settings.isIgnoreLastModificationDate)
                Picker("Indentation", selection: $settings.isIgnoreNodeDeep) {
                    Text("Automatic").tag(false)
                    Text("Ignore").tag(true)
                }
                Picker("List Style", selection: $settings.useNewListStyle) {
                    Label("Tree List", systemImage: "list.bullet.indent").tag(false)
                    Label("Table", systemImage: "tablecells").tag(true)
                }
            }

            Section {
                PageCommonSettings(orderRule: $settings.orderRule, detailMode: $settings.detailMode,
                                   isSubspeciesShow: $settings.isSubspeciesShow)
            } header: {
                Text("Default Settings")
            } footer: {
                Text("""
                    These are the defaults used when you open a new file.
                    Changes made on the details page won't modify the global settings.
                    Detail-page changes reset when you quit the app.
                    """)
            }

            Section("Cache") {
                Picker("Cache Location", selection: $settings.locationOfCacheFile) {
                    Text("Temporary Folder").tag(LocationOfCacheFile.system)
                    Text("Application").tag(LocationOfCacheFile.application)
                }
                HStack {
                    Button("Clear Cache") {
                        isClearingCache = true
                        Task {
                            let succeeded = await Task.detached { Utils.clear() }.value
                            isClearingCache = false
                            feedback.show(succeeded ? "Cache Cleared" : "Failed to clear cache.", isError: !succeeded)
                        }
                    }
                    .disabled(isClearingCache)
                    Button("Open Cache Folder") {
                        if !Utils.openTheCacheDirectory() { feedback.show("Unable to Open Cache Folder", isError: true) }
                    }
                    if isClearingCache { ProgressView().controlSize(.small) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, idealWidth: 500, maxWidth: 680, minHeight: 440, idealHeight: 560)
        .navigationTitle("Preferences")
        .modifier(FeedbackOverlay(feedback: feedback))
    }
}

#Preview {
    AquariusSettings(settings: .shared)
}
