import Foundation

enum FileSystemPaths {
    private static var fileManager: FileManager { .default }

    static func fileSize(of fileURL: URL) -> UInt64? {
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

    static var userHomeDirectory: URL { .init(fileURLWithPath: userHomePath, isDirectory: true) }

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
