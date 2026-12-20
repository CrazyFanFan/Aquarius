//
//  Utils.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/8/7.
//

import Cocoa
import Foundation

enum Utils {
    static var fileManager: FileManager { .default }

    private static var systemCacheDirectory: URL { cacheDirectory(in: fileManager.temporaryDirectory) }
    private static var applicationCacheDirectory: URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first.map { cacheDirectory(in: $0) }
    }

    private static func rootCacheDir() -> URL {
        switch AppSettings.shared.locationOfCacheFile {
        case .system: systemCacheDirectory
        case .application: applicationCacheDirectory ?? systemCacheDirectory
        }
    }

    static func cacheDirectory(in root: URL) -> URL {
        root.appendingPathComponent("Aquarius.DependencyExports", isDirectory: true)
    }

    /// Only generated exports in the dedicated directory are eligible for cleanup.
    static func clearCache(in directory: URL) throws {
        guard fileManager.fileExists(atPath: directory.path) else { return }
        guard directory.lastPathComponent == "Aquarius.DependencyExports",
              try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        for url in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) {
            guard url.lastPathComponent.hasSuffix(".tree.txt"),
                  UUID(uuidString: String(url.lastPathComponent.dropLast(".tree.txt".count))) != nil,
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                  try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { continue }
            try fileManager.removeItem(at: url)
        }
    }

    @discardableResult static func clear() -> Bool {
        var succeeded = true
        for directory in [systemCacheDirectory, applicationCacheDirectory].compactMap({ $0 }) {
            do { try clearCache(in: directory) }
            catch { succeeded = false }
        }
        return succeeded
    }

    private static func prepareCacheDirectory(_ directory: URL) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
    }
    @discardableResult static func openTheCacheDirectory() -> Bool {
        do { try prepareCacheDirectory(rootCacheDir()) }
        catch { return false }
        return NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: rootCacheDir().path)
    }

    static func cacheFile() throws -> URL {
        let cacheDir = rootCacheDir()
        try prepareCacheDirectory(cacheDir)

        let tmp = cacheDir.appendingPathComponent(UUID().uuidString + ".tree.txt")

        if !fileManager.fileExists(atPath: tmp.path) {
            fileManager.createFile(atPath: tmp.path, contents: nil)
        }

        return tmp
    }

    static func size(of fileURL: URL) -> UInt64? {
        do {
            let attr = try fileManager.attributesOfItem(atPath: fileURL.path)
            var fileSize = attr[FileAttributeKey.size] as? UInt64

            if fileSize == nil {
                let dict = attr as NSDictionary
                fileSize = dict.fileSize()
            }

            return fileSize
        } catch {
            return nil
        }
    }

    static var userHome: URL { .init(fileURLWithPath: userHomePath, isDirectory: true) }

    static var userHomePath: String {
        let pwd = getpwuid(getuid())

        if let home = pwd?.pointee.pw_dir {
            return FileManager.default.string(withFileSystemRepresentation: home, length: Int(strlen(home)))
        }

        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .path
    }
}
