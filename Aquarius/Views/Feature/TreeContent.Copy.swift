//
//  TreeContent.Copy.swift
//  Aquarius
//
//  Created by Crazy凡 on 2025/3/26.
//

import SwiftUI

extension TreeContent {
    private static let tipsDismissDelay: UInt64 = 3_000_000_000

    @inline(__always) @ViewBuilder func bannerTip(
        _ title: String,
        _ message: String? = nil
    ) -> some View {
        if let message {
            bannerTip(title, Text(LocalizedStringKey(message))) {
                EmptyView()
            }
        } else {
            bannerTip(title) {
                EmptyView()
            }
        }
    }

    @ViewBuilder func bannerTip(
        _ title: String,
        _ message: Text? = nil,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)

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
                treeData.copyResult = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.orange.opacity(0.12))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder func floatingTips() -> some View {
        switch treeData.copyResult {
        case .some(.string):
            floatingTip("Copy success! 🎉 ")
        case .some(.cancelled):
            floatingTip("Copy cancelled")
        default:
            EmptyView()
        }
    }

    @ViewBuilder func floatingTip(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(.callout)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.2 : 0.08), radius: 6, y: 2)
            .transition(.move(edge: .top).combined(with: .opacity))
            .zIndex(1)
            .task(id: treeData.copyResult) {
                try? await Task.sleep(nanoseconds: Self.tipsDismissDelay)
                switch treeData.copyResult {
                case .some(.string), .some(.cancelled):
                    treeData.copyResult = nil
                default:
                    break
                }
            }
    }

    @MainActor @ViewBuilder func blockingTips() -> some View {
        if let result = treeData.copyResult {
            switch result {
            case let .file(url):
                let message = String(
                    format: String(localized: "Tree content is too large, written to cache file, path has been copied to clipboard.\nCache file path: %@"),
                    url.path
                )
                bannerTip(
                    "Saved to Cache File",
                    Text(LocalizedStringKey(message))
                ) {
                    Button("Open") {
                        NSWorkspace.shared.open(url)
                    }

                    Button("Show in Finder") {
                        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                    }
                }
            case let .failure(string):
                bannerTip("Copy Failed", string)
            default:
                EmptyView()
            }
        }
    }
}
