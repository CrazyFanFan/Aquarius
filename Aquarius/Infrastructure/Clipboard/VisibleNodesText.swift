import Foundation

/// The exact text of the visible rows: tabs, names and separators, with no added trailing newline.
enum VisibleNodesText {
    struct Line: Sendable {
        let depth: Int
        let name: Data

        init(depth: Int, name: Data) {
            self.depth = depth
            self.name = name
        }

        init(node: TreeNode) {
            self.init(depth: node.depth, name: node.pod.nameData)
        }
    }

    enum EncodingError: Error {
        case invalidDepth
        case contentTooLarge
    }

    static let memoryLimit = 1024 * 1024
    static let bufferLimit = 128 * 1024
    private static let tabs = Data(repeating: 9, count: 1024)

    static func data(for lines: [Line]) throws -> Data {
        let size = try byteCount(for: lines)
        try Task.checkCancellation()
        if size <= memoryLimit {
            var writer = Writer(capacity: size)
            try encode(lines, into: &writer)
            return writer.buffer
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Aquarius-copy-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        var writer = Writer(capacity: bufferLimit, handle: handle)
        try encode(lines, into: &writer)
        try writer.flush()
        try handle.close()
        try Task.checkCancellation()
        // Mapping survives unlinking the temporary file and avoids constructing a second full text buffer.
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    static func byteCount(for lines: [Line]) throws -> Int {
        var size = max(lines.count - 1, 0)
        for line in lines {
            guard line.depth >= 0 else {
                throw EncodingError.invalidDepth
            }
            let (withIndent, indentOverflow) = size.addingReportingOverflow(line.depth)
            let (withName, nameOverflow) = withIndent.addingReportingOverflow(line.name.count)
            guard !indentOverflow, !nameOverflow else {
                throw EncodingError.contentTooLarge
            }
            size = withName
        }
        return size
    }

    private static func encode(_ lines: [Line], into writer: inout Writer) throws {
        for (index, line) in lines.enumerated() {
            if index & 0xFF == 0 {
                try Task.checkCancellation()
            }
            if index != 0 {
                try writer.appendByte(10)
            }
            var remaining = line.depth
            while remaining > 0 {
                let count = min(remaining, tabs.count)
                try writer.append(tabs.prefix(count))
                remaining -= count
            }
            try writer.append(line.name)
        }
    }

    private struct Writer {
        var buffer = Data()
        let handle: FileHandle?

        init(capacity: Int, handle: FileHandle? = nil) {
            self.handle = handle
            buffer.reserveCapacity(capacity)
        }

        mutating func append(_ data: Data) throws {
            if let handle {
                if data.count >= bufferLimit {
                    try flush()
                    try handle.write(contentsOf: data)
                    return
                }
                if buffer.count + data.count > bufferLimit {
                    try flush()
                }
            }
            buffer.append(data)
        }

        mutating func appendByte(_ byte: UInt8) throws {
            if handle != nil, buffer.count == bufferLimit {
                try flush()
            }
            buffer.append(byte)
        }

        mutating func flush() throws {
            guard let handle, !buffer.isEmpty else {
                return
            }
            try handle.write(contentsOf: buffer)
            buffer.removeAll(keepingCapacity: true)
        }
    }
}
