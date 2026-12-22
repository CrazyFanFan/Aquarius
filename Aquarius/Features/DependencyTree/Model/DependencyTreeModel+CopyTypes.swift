//
//  DependencyTreeModel+CopyTypes.swift
//  Aquarius
//
//  Created by Crazy凡 on 2025/3/26.
//

import Quartz

extension DependencyTreeModel {
    enum CopyOrigin { case tree, inspector }
    enum CopyStrategy: Hashable {
        case nameOnly
        case children
        case recursive
        case deduplicated
    }

    enum CopyResult: Equatable {
        case file(URL)
        case string(String)
        case copied
        case failure(String)
        case cancelled
    }

    final class TreeExportWriter {
        let strategy: CopyStrategy

        private let bufferCapacity = 128 * 1024

        private var fileHandle: FileHandle
        private var buffer: Data = .init()

        var fileURL: URL?

        init(
            strategy: CopyStrategy,
            fileHandle: FileHandle,
            fileURL: URL
        ) {
            self.strategy = strategy
            self.fileHandle = fileHandle
            self.fileURL = fileURL
            buffer.reserveCapacity(bufferCapacity)
        }

        @inline(__always) private func flushBuffer(_ append: Data? = nil) {
            if !buffer.isEmpty {
                let flushed = buffer
                buffer.removeAll(keepingCapacity: true)
                fileHandle.write(flushed)
                if let append {
                    fileHandle.write(append)
                }
            }
        }

        func write(_ data: Data) {
            if data.count >= bufferCapacity {
                if buffer.isEmpty {
                    fileHandle.write(data)
                } else {
                    flushBuffer(data)
                }
            } else if buffer.isEmpty {
                buffer = data
            } else if buffer.count + data.count >= bufferCapacity {
                flushBuffer(data)
            } else {
                buffer += data
            }
        }

        @inline(__always) func write(_ string: String) {
            write(Data(string.utf8))
        }

        func close() throws {
            if !buffer.isEmpty {
                flushBuffer()
            }
            try fileHandle.synchronize()
            try fileHandle.close()
        }
    }

    enum CopyError: Error {
        case cancelled
    }
}
