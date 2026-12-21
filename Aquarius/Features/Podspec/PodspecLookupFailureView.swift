import SwiftUI

struct PodspecLookupFailureView: View {
    let request: ToolWindowStore.PodspecRequest
    let windows: ToolWindowStore
    @State private var feedback = OperationFeedback()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PodspecLookupFailureHeader(
                    name: request.context.name, version: request.context.version
                ) { windows.retryPodspec() }

                PodspecLookupStatus(reason: request.lookup?.reason)

                PodspecLookupDetails(
                    source: request.context.sourceDescription,
                    locations: request.lookup?.locations ?? [], windows: windows
                ) { report($0) }

                PodspecLookupActions {
                    report(windows.addPodspecSearchDirectory())
                } onSelectFile: {
                    report(windows.chooseLocalPodspec())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .modifier(OperationFeedbackModifier(feedback: feedback))
    }

    private func report(_ error: LocalizedStringResource?) {
        if let error { feedback.show(error, isError: true) }
    }
}

private struct PodspecLookupFailureHeader: View {
    let name: String
    let version: String?
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.text")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Podspec").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(name).font(.title3.weight(.semibold)).textSelection(.enabled)
                    VersionBadgeView(version: version)
                }
            }

            Spacer(minLength: 16)
            Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

private struct PodspecLookupStatus: View {
    let reason: PodspecLookupResult.Reason?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: reason == .permissionRequired ? "lock" : "doc.text.magnifyingglass")
                .font(.callout)
                .foregroundStyle(reason == .permissionRequired ? Color.orange : Color.secondary)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.semibold))
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
    }

    private var title: LocalizedStringKey {
        reason == .permissionRequired ? "Folder Access Required" : "Podspec Not Found"
    }

    private var explanation: LocalizedStringKey {
        switch reason {
        case .permissionRequired: "Grant access to the locations below, or select a local Podspec."
        case .versionUnavailable: "Podfile.lock does not provide a version for automatic lookup. Select a local Podspec to preview it."
        case .sourceUnavailable: "This source cannot be previewed locally. Select a local Podspec to preview it."
        default: "No matching Podspec was found below. Add your cache directory or select a local file."
        }
    }
}

private struct PodspecLookupDetails: View {
    let source: String?
    let locations: [PodspecLookupResult.Location]
    let windows: ToolWindowStore
    let onFeedback: (LocalizedStringResource?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Source Recorded in Podfile.lock", systemImage: "link")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if let source {
                    Text(source)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Podfile.lock does not record a supported source for this module.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)

            if !locations.isEmpty {
                Divider()
                HStack(spacing: 8) {
                    Text("Search Locations").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    ModuleBadgeView(value: String(locations.count), role: .count)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)

                VStack(spacing: 0) {
                    ForEach(locations) { location in
                        VStack(spacing: 0) {
                            PodspecSearchLocationRow(location: location) {
                                onFeedback(windows.authorizePodspecSearchLocation(location.url))
                            } onRemove: {
                                windows.removePodspecSearchDirectory(location.url)
                            }
                            if location.id != locations.last?.id { Divider().padding(.leading, 42) }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct PodspecLookupActions: View {
    let onAddDirectory: () -> Void
    let onSelectFile: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text("Only used for Podspec previews in this project.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button("Select Local Podspec", action: onSelectFile)
                .buttonStyle(.bordered)
            Button("Add Search Directory", action: onAddDirectory)
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.regular)
    }
}

private struct PodspecSearchLocationRow: View {
    let location: PodspecLookupResult.Location
    let onAuthorize: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: location.kind == .selectedFile ? "doc.text" : "folder")
                .font(.callout).foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(kindTitle).font(.callout.weight(.medium))
                Text(location.url.path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Label(statusTitle, systemImage: statusSymbol)
                .font(.caption)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(location.status == .permissionRequired || location.status == .failed ? Color.orange : Color.secondary)
                .padding(.top, 2)

            if location.status == .permissionRequired {
                Button("Grant Folder Access", action: onAuthorize).controlSize(.small)
            }
            if location.kind == .custom {
                Button(action: onRemove) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Remove Search Directory")
                    .accessibilityLabel("Remove Search Directory")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contextMenu {
            if location.kind == .custom { Button("Remove Search Directory", action: onRemove) }
        }
    }

    private var statusSymbol: String {
        switch location.status {
        case .searched: "magnifyingglass"
        case .missing: "minus.circle"
        case .permissionRequired: "lock"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var kindTitle: LocalizedStringKey {
        switch location.kind {
        case .cocoaPods: "CocoaPods Cache"
        case .lockfileSource: "Source Recorded in Podfile.lock"
        case .custom: "Custom Search Directory"
        case .selectedFile: "Local Source"
        }
    }
    private var statusTitle: LocalizedStringKey {
        switch location.status {
        case .searched: "No Matching Podspec"
        case .missing: "Location Not Found"
        case .permissionRequired: "Needs Folder Access"
        case .failed: "Unable to Read Location"
        }
    }
}
