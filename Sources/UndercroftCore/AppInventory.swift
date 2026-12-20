import Darwin
import Foundation

public struct InstalledApp: Hashable, Sendable {
    public let bundleID: String
    public let name: String
    public let url: URL

    public init(bundleID: String, name: String, url: URL) {
        self.bundleID = bundleID
        self.name = name
        self.url = url
    }
}

public struct InventoryResult: Sendable {
    public let apps: [InstalledApp]
    public let issues: [ScanIssue]

    public init(apps: [InstalledApp], issues: [ScanIssue]) {
        self.apps = apps
        self.issues = issues
    }

    /// Whether every app that could own data was found: no folder or app bundle failed to read.
    /// Skipped links and apps without a bundle identifier do not count against it.
    public var isComplete: Bool { !issues.contains(where: \.leavesGap) }

    public func contains(bundleID: String) -> Bool {
        apps.contains { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }
}

public enum AppInventory {
    public static let defaultDirectories: [URL] = [
        URL(filePath: "/Applications", directoryHint: .isDirectory),
        FileManager.default.homeDirectoryForCurrentUser
            .appending(component: "Applications", directoryHint: .isDirectory),
        URL(filePath: "/System/Applications", directoryHint: .isDirectory),
    ]

    public static func scan(directories: [URL]) -> InventoryResult {
        var apps: [InstalledApp] = []
        var issues: [ScanIssue] = []
        for directory in directories {
            scanDirectory(directory, includeSubdirectories: true, apps: &apps, issues: &issues)
        }
        return InventoryResult(apps: apps, issues: issues)
    }

    private static func scanDirectory(
        _ directory: URL,
        includeSubdirectories: Bool,
        apps: inout [InstalledApp],
        issues: inout [ScanIssue]
    ) {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey]
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return
        } catch {
            issues.append(ScanIssue(
                url: directory, kind: ScanIssue.kind(of: error), operation: "list", message: error.localizedDescription))
            return
        }

        for entry in entries {
            let isApp = entry.pathExtension.caseInsensitiveCompare("app") == .orderedSame
            let values: URLResourceValues
            do {
                values = try entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            } catch {
                issues.append(ScanIssue(
                    url: entry, kind: ScanIssue.kind(of: error), operation: "list", message: error.localizedDescription))
                continue
            }

            // Apps are often symlinked into place (e.g. by Homebrew casks). Follow links only for
            // `.app` entries, so other linked folders cannot pull the scan elsewhere.
            var bundleURL = entry
            if values.isSymbolicLink == true {
                guard isApp else { continue }
                // stat follows the link and keeps the reason it failed: a link into a folder we may
                // not read is a gap in the app list, while a dangling link is a harmless skip.
                var info = stat()
                if stat(entry.path(percentEncoded: false), &info) != 0 {
                    let code = errno
                    let kind = ScanIssue.kind(ofErrno: code)
                    issues.append(ScanIssue(
                        url: entry, kind: kind == .permissionDenied ? .permissionDenied : .symlinkSkipped,
                        operation: "resolve-link",
                        message: kind == .permissionDenied
                            ? String(cString: strerror(code))
                            : "Symbolic link does not point to an app bundle."))
                    continue
                }
                guard info.st_mode & S_IFMT == S_IFDIR else {
                    issues.append(ScanIssue(
                        url: entry, kind: .symlinkSkipped, operation: "resolve-link",
                        message: "Symbolic link does not point to an app bundle."))
                    continue
                }
                bundleURL = entry.resolvingSymlinksInPath()
            } else if values.isDirectory != true {
                continue
            }

            if isApp {
                do {
                    let app = try readApp(at: bundleURL)
                    apps.append(InstalledApp(bundleID: app.bundleID, name: app.name, url: entry))
                } catch {
                    let kind: ScanIssue.Kind = error is AppMetadataError ? .missingBundleIdentifier : ScanIssue.kind(of: error)
                    issues.append(ScanIssue(
                        url: entry, kind: kind, operation: "read-info-plist", message: error.localizedDescription))
                }
            } else if includeSubdirectories {
                scanDirectory(entry, includeSubdirectories: false, apps: &apps, issues: &issues)
            }
        }
    }

    private static func readApp(at url: URL) throws -> InstalledApp {
        let data = try Data(contentsOf: try infoPlistURL(of: url))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let bundleID = info?["CFBundleIdentifier"] as? String, !bundleID.isEmpty else {
            throw AppMetadataError.missingBundleIdentifier
        }
        return InstalledApp(bundleID: bundleID, name: url.deletingPathExtension().lastPathComponent, url: url)
    }

    /// Where the bundle's Info.plist is: `Contents/Info.plist` for a Mac app. An iOS or iPadOS app
    /// installed on a Mac with Apple silicon has none; its Info.plist is at the root of the wrapped
    /// bundle, reached through `WrappedBundle` (a link to `Wrapper/<Name>.app`) or, without that
    /// link, the single app inside `Wrapper`. When none exists, `Contents/Info.plist` is returned
    /// so that reading it reports the missing file.
    private static func infoPlistURL(of bundle: URL) throws -> URL {
        let fileManager = FileManager.default
        let macInfo = bundle.appending(path: "Contents/Info.plist", directoryHint: .notDirectory)
        if try exists(macInfo) { return macInfo }
        let wrappedInfo = bundle.appending(path: "WrappedBundle/Info.plist", directoryHint: .notDirectory)
        if try exists(wrappedInfo) { return wrappedInfo }
        let wrapper = bundle.appending(component: "Wrapper", directoryHint: .isDirectory)
        let inner: [URL]
        do {
            inner = try fileManager.contentsOfDirectory(at: wrapper, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension.caseInsensitiveCompare("app") == .orderedSame }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            inner = []
        }
        if inner.count == 1 {
            let innerInfo = inner[0].appending(component: "Info.plist", directoryHint: .notDirectory)
            if try exists(innerInfo) { return innerInfo }
        }
        return macInfo
    }

    /// Whether `url` exists (following links). Absence is `false`; any other failure, such as a
    /// refused read, is thrown so the caller reports the real reason.
    private static func exists(_ url: URL) throws -> Bool {
        var info = stat()
        guard stat(url.path(percentEncoded: false), &info) != 0 else { return true }
        let code = errno
        if code == ENOENT || code == ENOTDIR { return false }
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
}

private enum AppMetadataError: LocalizedError {
    case missingBundleIdentifier

    var errorDescription: String? {
        "Info.plist has no CFBundleIdentifier."
    }
}
