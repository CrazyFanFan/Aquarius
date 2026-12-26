//
//  DependencyExportCache.swift
//  Aquarius
//
//  Created by Crazy凡 on 2022/8/7.
//

import Cocoa
import Foundation

enum DependencyExportCache {
    static var fileManager: FileManager { .default }

    private static var systemCacheDirectory: URL { cacheDirectory(in: fileManager.temporaryDirectory) }
    private static var applicationCacheDirectory: URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first.map { cacheDirectory(in: $0) }
    }

    private static func selectedDirectory() -> URL {
        switch AppSettings.shared.exportCacheLocation {
        case .system: systemCacheDirectory
        case .application: applicationCacheDirectory ?? systemCacheDirectory
        }
    }

    static func cacheDirectory(in root: URL) -> URL {
        root.appendingPathComponent("Aquarius.DependencyExports", isDirectory: true)
    }

    /// Only generated exports in the dedicated directory are eligible for cleanup.
    static func clearCache(in directory: URL) throws {
        guard fileManager.fileExists(atPath: directory.path) else {
            return
        }
        guard directory.lastPathComponent == "Aquarius.DependencyExports",
              try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        for url in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) {
            guard url.lastPathComponent.hasSuffix(".tree.txt"),
                  UUID(uuidString: String(url.lastPathComponent.dropLast(".tree.txt".count))) != nil,
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                  try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                      continue
                  }
            try fileManager.removeItem(at: url)
        }
    }

    @discardableResult static func clearGeneratedExports() -> Bool {
        var succeeded = true
        for directory in [systemCacheDirectory, applicationCacheDirectory].compactMap({ $0 }) {
            do {
                try clearCache(in: directory)
            } catch {
                succeeded = false
            }
        }
        return succeeded
    }

    private static func prepareCacheDirectory(_ directory: URL) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileWriteNoPermission)
        }
    }

    @discardableResult static func revealDirectory() -> Bool {
        do {
            try prepareCacheDirectory(selectedDirectory())
        } catch {
            return false
        }
        return NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: selectedDirectory().path)
    }

    static func createExportFile() throws -> URL {
        let directory = selectedDirectory()
        try prepareCacheDirectory(directory)

        let fileURL = directory.appendingPathComponent(UUID().uuidString + ".tree.txt")

        if !fileManager.fileExists(atPath: fileURL.path) {
            fileManager.createFile(atPath: fileURL.path, contents: nil)
        }

        return fileURL
    }
}
