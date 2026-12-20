//
//  DependencyTreeView+CopyFeedback.swift
//  Aquarius
//
//  Created by Crazy凡 on 2025/3/26.
//

import SwiftUI

extension DependencyTreePane {
    private static let tipsDismissDelay: UInt64 = 3_000_000_000

    @inline(__always) @ViewBuilder func bannerTip(
        _ title: String,
        _ message: String? = nil,
        isError: Bool = false
    ) -> some View {
        if let message {
            bannerTip(title, Text(message), isError: isError) {
                EmptyView()
            }
        } else {
            bannerTip(title, isError: isError) {
                EmptyView()
            }
        }
    }

    @ViewBuilder func bannerTip(
        _ title: String,
        _ message: Text? = nil,
        isError: Bool = false,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(isError ? Color.red : Color.blue)

            VStack(alignment: .leading, spacing: 6) {
                Text(LocalizedStringKey(title))
                    .font(.callout.weight(.semibold))
                if let message {
                    message
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    actions()
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                treeModel.copyResult = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background((isError ? Color.red : Color.blue).opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder((isError ? Color.red : Color.blue).opacity(0.12))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder func floatingTips() -> some View {
        switch treeModel.copyOrigin == .tree ? treeModel.copyResult : nil {
        case .some(.string), .some(.copied):
            floatingTip("Copied")
        case .some(.cancelled):
            floatingTip("Copy cancelled")
        default:
            EmptyView()
        }
    }

    @ViewBuilder func floatingTip(_ title: String) -> some View {
        StatusToast(message: Text(LocalizedStringKey(title)), symbol: title == "Copy cancelled" ? "minus.circle" : "checkmark.circle")
            .transition(.move(edge: .top).combined(with: .opacity))
            .zIndex(1)
            .task(id: treeModel.copyResult) {
                do { try await Task.sleep(nanoseconds: Self.tipsDismissDelay) }
                catch { return }
                switch treeModel.copyResult {
                case .some(.string), .some(.copied), .some(.cancelled):
                    treeModel.copyResult = nil
                default:
                    break
                }
            }
    }

    @MainActor @ViewBuilder func blockingTips() -> some View {
        if treeModel.copyOrigin == .tree, let result = treeModel.copyResult {
            switch result {
            case let .file(url):
                let message = String(
                    format: String(localized: "Tree content is too large, written to cache file, path has been copied to clipboard.\nCache file path: %@"),
                    url.path
                )
                bannerTip(
                    "Saved to Cache File",
                    Text(message)
                ) {
                    Button("Open") {
                        NSWorkspace.shared.open(url)
                    }

                    Button("Show in Finder") {
                        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                    }
                }
            case let .failure(string):
                bannerTip("Copy Failed", string, isError: true)
            default:
                EmptyView()
            }
        }
    }
}
