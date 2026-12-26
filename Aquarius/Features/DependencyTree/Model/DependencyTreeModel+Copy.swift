//
//  DependencyTreeModel+Copy.swift
//  Aquarius
//
//  Created by Crazy凡 on 2021/12/4.
//

import Foundation
import Quartz

private enum TreeTextFormat {
    static let lConnector = Data("└── ".utf8)
    static let tConnector = Data("├── ".utf8)
    static let lastPrefix = Data("    ".utf8)
    static let middlePrefix = Data("│   ".utf8)
    static let newline = Data("\n".utf8)
}

private struct RecursiveCopyFrame {
    let names: [String]
    var nextIndex: Int
    let lastExistingIndex: Int
    let removesPrefixOnExit: Bool
}

// MARK: - Data Copy

@MainActor
extension DependencyTreeModel {
    func startCopy(of pod: Pod, strategy: CopyStrategy,
                   isShowingDependents direction: Bool? = nil, origin: CopyOrigin = .tree) {
        resetCopyState()
        isCopying = true
        copyStrategy = strategy
        copyOrigin = origin
        copyResult = nil
        copiedNodeCount = 0
        copyRequestID = UUID()

        copyTask?.cancel()
        copyProgressTask?.cancel()

        let isShowingDependents = direction ?? isShowingDependents
        let podsByName = podsByName
        let token = copyRequestID
        let (progressStream, progressContinuation) = AsyncStream<Int>.makeStream()

        copyProgressTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            for await processedCount in progressStream {
                guard copyRequestID == token else {
                    return
                }
                copiedNodeCount = processedCount
            }
        }

        let task = Task.detached(priority: .background) { () -> CopyResult in
            defer { progressContinuation.finish() }
            return Self.copyTree(
                for: pod,
                strategy: strategy,
                isShowingDependents: isShowingDependents,
                podsByName: podsByName,
                progress: { progressContinuation.yield($0) }
            )
        }
        copyTask = task
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            let result = await task.value
            guard !Task.isCancelled, copyRequestID == token else {
                return
            }
            resetCopyState()
            copyTask = nil
            copyProgressTask?.cancel()
            copyProgressTask = nil
            copyResult = result
        }
    }

    func resetCopyState() {
        isCopying = false
        copyStrategy = nil
    }

    func cancelCopy(reportsCancellation: Bool = true) {
        copyTask?.cancel()
        copyTask = nil
        copyProgressTask?.cancel()
        copyProgressTask = nil
        copyRequestID = UUID()
        resetCopyState()
        if reportsCancellation {
            copyResult = .cancelled
        }
    }
}

private extension DependencyTreeModel {
    nonisolated static func copyTree(
        for pod: Pod,
        strategy: CopyStrategy,
        isShowingDependents: Bool,
        podsByName: [String: Pod],
        progress: (@Sendable (Int) -> Void)?
    ) -> CopyResult {
        var context: TreeExportWriter?
        lazy var defaultErrorMessage = String(format: String(localized: "Failed to create tree of %@"), pod.name)

        do {
            let treeURL = try DependencyExportCache.createExportFile()
            let writer = try TreeExportWriter(
                strategy: strategy,
                fileHandle: FileHandle(forWritingTo: treeURL),
                fileURL: treeURL
            )
            context = writer

            try Self.iterativeContent(
                for: pod,
                isShowingDependents: isShowingDependents,
                podsByName: podsByName,
                context: writer,
                progress: progress
            )

            if Task.isCancelled {
                return .cancelled
            }

            try writer.close()

            func fileString(at url: URL = treeURL) -> CopyResult {
                defer {
                    try? FileManager.default.removeItem(at: url)
                }

                if let data = try? Data(contentsOf: treeURL), let string = String(data: data, encoding: .utf8) {
                    return .string(string)
                }
                return .failure(defaultErrorMessage)
            }

            return if strategy == .recursive {
                if let size = FileSystemPaths.fileSize(of: treeURL), size <= 4096 {
                    fileString()
                } else {
                    .file(treeURL)
                }
            } else {
                fileString()
            }
        } catch {
            if let url = context?.fileURL {
                try? FileManager.default.removeItem(at: url)
            }
            if let error = error as? CopyError {
                switch error {
                case .cancelled:
                    return .cancelled
                }
            }
            return .failure(defaultErrorMessage)
        }
    }

    nonisolated static func writeFormatted(names: [String], to context: TreeExportWriter) {
        guard let last = names.last else {
            return
        }

        for name in names.dropLast() {
            context.write(TreeTextFormat.newline)
            context.write(TreeTextFormat.tConnector)
            context.write(name)
        }

        context.write(TreeTextFormat.newline)
        context.write(TreeTextFormat.lConnector)
        context.write(last)
    }

    nonisolated static func lastExistingIndex(in names: [String], podsByName: [String: Pod]) -> Int? {
        var index = names.count - 1
        while index >= 0 {
            if podsByName[names[index]] != nil {
                return index
            }
            index -= 1
        }
        return nil
    }

    nonisolated static func write(_ prefixSegments: [Data], to context: TreeExportWriter) {
        for segment in prefixSegments {
            context.write(segment)
        }
    }

    nonisolated static func iterativeContent(
        for pod: Pod,
        currentPrefix: Data = .init(),
        nextPrefix: Data = .init(),
        isShowingDependents: Bool,
        podsByName: [String: Pod],
        context: TreeExportWriter,
        progress: (@Sendable (Int) -> Void)?
    ) throws(CopyError) {
        guard !Task.isCancelled else {
            throw .cancelled
        }

        switch context.strategy {
        case .nameOnly:
            context.write(pod.name)

        case .children:
            context.write(pod.name)

            let nexts = pod.relatedModuleNames(isShowingDependents)
            if !nexts.isEmpty {
                Self.writeFormatted(names: nexts, to: context)
            }

        case .recursive:
            context.write(currentPrefix)
            context.write(pod.nameData)
            context.write(TreeTextFormat.newline)

            var processed = 1
            var prefixSegments: [Data] = []
            prefixSegments.reserveCapacity(64)
            if !nextPrefix.isEmpty {
                prefixSegments.append(nextPrefix)
            }

            let rootNextNames = pod.relatedModuleNames(isShowingDependents)
            var frames: [RecursiveCopyFrame] = []
            frames.reserveCapacity(64)
            if let lastExistingIndex = Self.lastExistingIndex(in: rootNextNames, podsByName: podsByName) {
                frames.append(.init(
                    names: rootNextNames,
                    nextIndex: 0,
                    lastExistingIndex: lastExistingIndex,
                    removesPrefixOnExit: false
                ))
            }

            while var frame = frames.popLast() {
                guard !Task.isCancelled else {
                    throw CopyError.cancelled
                }

                var childIndex = frame.nextIndex
                while childIndex < frame.names.count, podsByName[frame.names[childIndex]] == nil {
                    childIndex += 1
                }

                guard childIndex < frame.names.count else {
                    if frame.removesPrefixOnExit {
                        prefixSegments.removeLast()
                    }
                    continue
                }

                frame.nextIndex = childIndex + 1
                frames.append(frame)

                let isLast = childIndex == frame.lastExistingIndex
                let child = podsByName[frame.names[childIndex]]!
                Self.write(prefixSegments, to: context)
                context.write(isLast ? TreeTextFormat.lConnector : TreeTextFormat.tConnector)
                context.write(child.nameData)
                context.write(TreeTextFormat.newline)

                let childNextNames = child.relatedModuleNames(isShowingDependents)
                if let childLastExistingIndex = Self.lastExistingIndex(in: childNextNames, podsByName: podsByName) {
                    prefixSegments.append(isLast ? TreeTextFormat.lastPrefix : TreeTextFormat.middlePrefix)
                    frames.append(.init(
                        names: childNextNames,
                        nextIndex: 0,
                        lastExistingIndex: childLastExistingIndex,
                        removesPrefixOnExit: true
                    ))
                }

                processed += 1
                if processed & 0x3FF == 0 {
                    progress?(processed)
                }
            }

        case .deduplicated:
            var names = pod.relatedModuleNames(isShowingDependents)
            var visited = Set(names)
            var index = 0

            while index < names.count {
                let nexts = podsByName[names[index]]?.relatedModuleNames(isShowingDependents) ?? []
                for name in nexts where visited.insert(name).inserted {
                    names.append(name)
                }
                index += 1
            }

            context.write(pod.name)
            Self.writeFormatted(names: names, to: context)
        }
    }
}
