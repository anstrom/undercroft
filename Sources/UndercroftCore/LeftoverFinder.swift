import Foundation

/// A top-level entry in one of the scanned `~/Library` folders.
public struct LibraryItem: Sendable {
    public let url: URL
    /// The `~/Library` subfolder the item was found in, e.g. `Caches`.
    public let folder: String
    /// The bundle-identifier-like name derived from the item's name.
    public let candidateID: String
    public let ownership: Ownership
    public let size: SizeEstimate

    public init(url: URL, folder: String, candidateID: String, ownership: Ownership, size: SizeEstimate) {
        self.url = url
        self.folder = folder
        self.candidateID = candidateID
        self.ownership = ownership
        self.size = size
    }
}

public struct LeftoverReport: Sendable {
    /// Items sorted by size, largest first.
    public let items: [LibraryItem]
    /// Folders and items that could not be listed or fully sized.
    public let issues: [ScanIssue]
    /// `false` when part of the app inventory could not be read, so `noAppFound` may be wrong.
    public let inventoryComplete: Bool

    public init(items: [LibraryItem], issues: [ScanIssue], inventoryComplete: Bool) {
        self.items = items
        self.issues = issues
        self.inventoryComplete = inventoryComplete
    }
}

/// Lists the items apps leave in `~/Library` and relates them to installed apps. Read-only.
public struct LeftoverFinder: Sendable {
    public static let scannedFolders: [String] = [
        "Application Support", "Caches", "Containers", "Group Containers", "Preferences",
        "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents", "Logs",
    ]

    /// Two-label prefixes shared by unrelated publishers; never evidence of a common vendor.
    static let genericVendorPrefixes: Set<String> = [
        "io.github", "com.github", "uk.co", "org.sourceforge", "com.googlecode", "net.sourceforge",
    ]

    /// Folders where apps keep data in single files, with the suffix such a file must have.
    /// Elsewhere only folders are app data; a loose file such as `Logs/foo.log` is not evidence of an app.
    static let fileCandidateSuffixes: [String: String] = [
        "Preferences": ".plist", "LaunchAgents": ".plist", "HTTPStorages": ".binarycookies",
    ]

    /// Whether an entry named `name` of this kind in `folder` can stand for an app's data: any
    /// directory, or a regular file with the folder's required suffix. Symbolic links are handled
    /// by the caller.
    static func isCandidateKind(folder: String, name: String, isDirectory: Bool, isRegularFile: Bool) -> Bool {
        if isDirectory { return true }
        guard isRegularFile, let suffix = fileCandidateSuffixes[folder] else { return false }
        return name.count > suffix.count && name.lowercased().hasSuffix(suffix.lowercased())
    }

    private let libraryRoot: URL
    private let inventory: InventoryResult

    public init(libraryRoot: URL, inventory: InventoryResult) {
        self.libraryRoot = libraryRoot
        self.inventory = inventory
    }

    /// The bundle-identifier-like name an item in `folder` stands for, or `nil` when the name does
    /// not look like one or names Apple data. Keeps the original spelling.
    public static func candidateID(fromName name: String, folder: String) -> String? {
        guard !AppleData.isProtected(name) else { return nil }
        var candidate = Substring(name)
        switch folder {
        case "Preferences", "LaunchAgents":
            candidate = dropSuffix(".plist", from: candidate)
        case "Saved Application State":
            candidate = dropSuffix(".savedState", from: candidate)
        case "HTTPStorages":
            candidate = dropSuffix(".binarycookies", from: candidate)
        case "Group Containers":
            if candidate.lowercased().hasPrefix("group.") {
                candidate = candidate.dropFirst("group.".count)
            } else if let teamID = AppleData.teamIDPrefix(of: name) {
                candidate = candidate.dropFirst(teamID.count + 1)
            }
        default:
            break
        }
        let result = String(candidate)
        guard !AppleData.isProtected(result) else { return nil }
        let labels = result.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }),
              labels[0].allSatisfy({ $0.isLetter })
        else { return nil }
        return result
    }

    public func scan() -> LeftoverReport {
        let inventoryComplete = inventory.isComplete
        // Check the root as given and with links resolved, so a link cannot lead into Apple data.
        if AppleData.isProtected(path: libraryRoot) || AppleData.isProtected(path: libraryRoot.resolvingSymlinksInPath()) {
            let issue = ScanIssue(
                url: libraryRoot, kind: .other, operation: "protected-root",
                message: "The folder is Apple system data or lies inside it, so it was not scanned.")
            return LeftoverReport(items: [], issues: [issue], inventoryComplete: inventoryComplete)
        }
        var items: [LibraryItem] = []
        var issues: [ScanIssue] = []
        for folder in Self.scannedFolders {
            // No trailing slash: a path ending in "/" would resolve a symbolic link.
            let directory = libraryRoot.appending(component: folder, directoryHint: .notDirectory)
            if (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                // A whole scanned folder is left out, so this is a gap rather than a skipped item.
                issues.append(ScanIssue(
                    url: directory, kind: .other, operation: "list",
                    message: "The folder is a symbolic link, which is not followed."))
                continue
            }
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                continue
            } catch {
                issues.append(ScanIssue(
                    url: directory, kind: ScanIssue.kind(of: error), operation: "list", message: error.localizedDescription))
                continue
            }
            for entry in entries {
                let name = entry.lastPathComponent
                guard !AppleData.isProtected(name),
                      let candidate = Self.candidateID(fromName: name, folder: folder)
                else { continue }
                let kind: URLResourceValues
                do {
                    kind = try entry.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                } catch {
                    issues.append(ScanIssue(
                        url: entry, kind: ScanIssue.kind(of: error), operation: "list", message: error.localizedDescription))
                    continue
                }
                if kind.isSymbolicLink == true {
                    issues.append(ScanIssue(
                        url: entry, kind: .symlinkSkipped, operation: "list", message: "Symbolic link not followed."))
                    continue
                }
                guard Self.isCandidateKind(
                    folder: folder, name: name,
                    isDirectory: kind.isDirectory == true, isRegularFile: kind.isRegularFile == true)
                else { continue }
                let (size, sizeIssues) = DiskUsage.estimate(entry)
                issues.append(contentsOf: sizeIssues)
                items.append(LibraryItem(
                    url: entry, folder: folder, candidateID: candidate,
                    ownership: ownership(of: candidate, folder: folder), size: size))
            }
        }
        items.sort { lhs, rhs in
            if lhs.size.bytes != rhs.size.bytes { return lhs.size.bytes > rhs.size.bytes }
            return lhs.url.path(percentEncoded: false) < rhs.url.path(percentEncoded: false)
        }
        return LeftoverReport(items: items, issues: issues, inventoryComplete: inventoryComplete)
    }

    private func ownership(of candidate: String, folder: String) -> Ownership {
        switch folder {
        case "Group Containers": return .shared
        case "LaunchAgents": return .launchItem
        default: break
        }
        let lowered = candidate.lowercased()
        // Prefer the longest installed identifier, the most specific match.
        let match = inventory.apps
            .filter { app in
                let id = app.bundleID.lowercased()
                return lowered == id || lowered.hasPrefix(id + ".")
            }
            .max { $0.bundleID.count < $1.bundleID.count }
        if let match {
            return .matched(bundleID: match.bundleID)
        }
        let vendor = Self.vendorPrefix(of: candidate)
        if let vendor, !Self.genericVendorPrefixes.contains(vendor.lowercased()),
           inventory.apps.contains(where: { Self.vendorPrefix(of: $0.bundleID)?.lowercased() == vendor.lowercased() }) {
            return .relatedVendor(vendor)
        }
        return .noAppFound
    }

    /// The first two dot-separated labels, e.g. `com.google` for `com.google.Chrome`.
    private static func vendorPrefix(of identifier: String) -> String? {
        let labels = identifier.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, !labels[0].isEmpty, !labels[1].isEmpty else { return nil }
        return labels[0] + "." + labels[1]
    }

    private static func dropSuffix(_ suffix: String, from name: Substring) -> Substring {
        guard name.count > suffix.count, name.lowercased().hasSuffix(suffix.lowercased()) else { return name }
        return name.dropLast(suffix.count)
    }
}
