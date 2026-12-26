import AppKit
import Foundation

@MainActor enum PodspecLocationPicker {
    static func selectFile(for context: PodspecLookupContext) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = context.projectURL
        panel.title = String(localized: "Select Local Podspec")
        panel.prompt = String(localized: "Select")
        panel.message = String(localized: "Choose a Podspec file for \(context.name).")
        let validator = PodspecFileValidator(name: context.name)
        panel.delegate = validator
        let response = withExtendedLifetime(validator) { panel.runModal() }
        return response == .OK ? panel.url : nil
    }

    static func selectDirectory(for context: PodspecLookupContext) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = context.projectURL
        panel.title = String(localized: "Add Search Directory")
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose the folder containing your cached Podspecs. This directory will be used for this project.")
        return panel.runModal() == .OK ? panel.url : nil
    }
}

@MainActor final class PodspecFileValidator: NSObject, NSOpenSavePanelDelegate {
    let name: String
    init(name: String) { self.name = name }

    func panel(_ sender: Any, validate url: URL) throws {
        guard url.lastPathComponent == name + ".podspec" || url.lastPathComponent == name + ".podspec.json" else {
            throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadUnknown.rawValue,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "Choose \(name).podspec or \(name).podspec.json.")])
        }
    }
}
