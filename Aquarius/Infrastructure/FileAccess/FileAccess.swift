//
//  FileAccess.swift
//  Aquarius
//
//  Created by Crazy凡 on 2023/5/7.
//

import AppKit
import Foundation

enum FileAccess {
    @MainActor static func requireReadAccess(
        of url: URL,
        directoryURL: URL? = nil,
        title: String = "Select Cocoapod's Repo Root Directory",
        prompt: String = "Select Cocoapod's Repo Root Directory",
        allowsEnclosingDirectory: Bool = false,
        message: String? = nil
    ) -> URL? {
        let panel = NSOpenPanel()

        // Sets up so user can only select a single directory
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = url.pathComponents.contains { $0.hasPrefix(".") }
        panel.title = title
        panel.prompt = prompt
        if let message {
            panel.message = message
        }
        panel.directoryURL = directoryURL ?? url
        panel.representedURL = url
        let validator = FolderAccessValidator(target: url, allowsEnclosingDirectory: allowsEnclosingDirectory)
        panel.delegate = validator

        let response = withExtendedLifetime(validator) { panel.runModal() }
        if response == .OK, let panelURL = panel.url,
           validator.accepts(panelURL) {
            return panelURL
        } else {
            return nil
        }
    }
}

@MainActor final class FolderAccessValidator: NSObject, NSOpenSavePanelDelegate {
    let target: URL
    let allowsEnclosingDirectory: Bool

    init(target: URL, allowsEnclosingDirectory: Bool) {
        self.target = target
        self.allowsEnclosingDirectory = allowsEnclosingDirectory
    }

    func accepts(_ directory: URL) -> Bool {
        if allowsEnclosingDirectory {
            return FileReadAccess.directory(directory, contains: target)
        }
        return directory.standardizedFileURL.resolvingSymlinksInPath() == target.standardizedFileURL.resolvingSymlinksInPath()
    }

    func panel(_ sender: Any, validate url: URL) throws {
        guard accepts(url) else {
            let message = allowsEnclosingDirectory
                ? String(localized: "Select the requested folder or an enclosing folder that contains it.")
                : String(localized: "Select the requested folder.")
            throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoPermission.rawValue,
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}
