import Darwin
import Foundation
import Testing

/// Runs `body` with a fresh directory under the system temporary folder and removes it afterwards.
func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
    // Directory enumeration returns the physical path for macOS's /var alias.
    let temporaryPath = FileManager.default.temporaryDirectory.path(percentEncoded: false)
    let physicalPath = try #require(realpath(temporaryPath, nil))
    defer { free(physicalPath) }
    let root = URL(filePath: String(cString: physicalPath), directoryHint: .isDirectory)
        .appending(component: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
        #expect(throws: Never.self) {
            try FileManager.default.removeItem(at: root)
        }
    }
    try body(root)
}

/// Sets POSIX permissions on `url`; used to make fixtures unreadable.
func setPermissions(_ permissions: Int, of url: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
}

extension Array {
    var onlyElement: Element? { count == 1 ? first : nil }
}

/// The URL's file-system path without a trailing slash, so directory and file URLs compare equal.
func plainPath(_ url: URL) -> String {
    let path = url.standardizedFileURL.path(percentEncoded: false)
    return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
}

/// Writes a file of `bytes` bytes, creating intermediate directories.
func writeFile(at url: URL, bytes: Int) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 0x2A, count: bytes).write(to: url)
}

/// The allocated size the file system reports for a single file.
func allocatedSize(of url: URL) throws -> Int64 {
    let values = try url.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
    return Int64(try #require(values.totalFileAllocatedSize))
}
