import Foundation

enum FileReadAccess {
    /// Component comparison avoids treating a similarly named sibling as an authorized descendant.
    static func directory(_ directory: URL, contains file: URL) -> Bool {
        guard directory.isFileURL, file.isFileURL else {
            return false
        }
        let directoryComponents = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let fileComponents = file.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return fileComponents.starts(with: directoryComponents)
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileReadNoPermission.rawValue {
            return true
        }
        if error.domain == NSPOSIXErrorDomain, [Int(EACCES), Int(EPERM)].contains(error.code) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionError(underlying)
        }
        return false
    }
}
