import Foundation

/// The disk space an item occupies, and whether every part of it could be measured.
public struct SizeEstimate: Sendable, Equatable {
    public let bytes: Int64
    /// `false` when part of the item could not be read, so `bytes` is a lower bound.
    public let complete: Bool

    public init(bytes: Int64, complete: Bool) {
        self.bytes = bytes
        self.complete = complete
    }
}

public enum DiskUsage {
    private static let keys: [URLResourceKey] = [
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isSymbolicLinkKey, .isRegularFileKey,
    ]

    /// Sums the allocated size of the regular files at or below `url`.
    ///
    /// Symbolic links are never followed and count as zero bytes, including `url` itself.
    /// Apple data (see `AppleData`) is skipped and counts as zero bytes, whether it is `url`, one of
    /// its ancestors (also when reached through a symbolic link) or one of its descendants.
    /// Anything that cannot be read is returned as a `ScanIssue` (operation `size`) and makes the
    /// estimate incomplete.
    public static func estimate(_ url: URL) -> (SizeEstimate, [ScanIssue]) {
        estimate(url) { _, values in (values.totalFileAllocatedSize, values.fileAllocatedSize) }
    }

    /// `estimate(_:)` with the allocated-size lookup injectable, so tests can simulate files whose
    /// size the file system does not report.
    static func estimate(
        _ url: URL, allocatedSizes: (URL, URLResourceValues) -> (total: Int?, allocated: Int?)
    ) -> (SizeEstimate, [ScanIssue]) {
        var issues: [ScanIssue] = []
        // Check the resolved path too, so a linked ancestor cannot lead into Apple data.
        guard !AppleData.isProtected(path: url), !AppleData.isProtected(path: url.resolvingSymlinksInPath()) else {
            return (SizeEstimate(bytes: 0, complete: true), issues)
        }
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: Set(keys))
        } catch {
            issues.append(ScanIssue(url: url, kind: ScanIssue.kind(of: error), operation: "size", message: error.localizedDescription))
            return (SizeEstimate(bytes: 0, complete: false), issues)
        }
        if values.isSymbolicLink == true {
            return (SizeEstimate(bytes: 0, complete: true), issues)
        }
        if values.isRegularFile == true {
            let sizes = allocatedSizes(url, values)
            let (bytes, issue) = fileSize(of: url, totalAllocated: sizes.total, allocated: sizes.allocated)
            if let issue { issues.append(issue) }
            return (SizeEstimate(bytes: bytes, complete: issue == nil), issues)
        }

        var bytes: Int64 = 0
        var complete = true
        // Collected through a reference so the error handler closure can append to it.
        let enumeratorIssues = IssueCollector()
        let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [],
            errorHandler: { failedURL, error in
                enumeratorIssues.issues.append(
                    ScanIssue(
                        url: failedURL, kind: ScanIssue.kind(of: error), operation: "size",
                        message: error.localizedDescription))
                return true
            })
        guard let enumerator else {
            issues.append(ScanIssue(url: url, kind: .other, operation: "size", message: "The folder could not be opened."))
            return (SizeEstimate(bytes: 0, complete: false), issues)
        }
        for case let child as URL in enumerator {
            if AppleData.isProtected(child.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            do {
                let childValues = try child.resourceValues(forKeys: Set(keys))
                guard childValues.isSymbolicLink != true, childValues.isRegularFile == true else { continue }
                let sizes = allocatedSizes(child, childValues)
                let (childBytes, issue) = fileSize(of: child, totalAllocated: sizes.total, allocated: sizes.allocated)
                bytes += childBytes
                if let issue {
                    issues.append(issue)
                    complete = false
                }
            } catch {
                issues.append(ScanIssue(
                    url: child, kind: ScanIssue.kind(of: error), operation: "size", message: error.localizedDescription))
                complete = false
            }
        }
        if !enumeratorIssues.issues.isEmpty {
            issues.append(contentsOf: enumeratorIssues.issues)
            complete = false
        }
        return (SizeEstimate(bytes: bytes, complete: complete), issues)
    }
}

extension DiskUsage {
    /// The allocated size of one regular file from its resource values: the total allocated size,
    /// else the data-fork allocated size. With neither, the file counts as 0 bytes and an issue is
    /// returned, so the caller marks its estimate incomplete.
    static func fileSize(of url: URL, totalAllocated: Int?, allocated: Int?) -> (Int64, ScanIssue?) {
        if let size = totalAllocated ?? allocated {
            return (Int64(size), nil)
        }
        return (0, ScanIssue(
            url: url, kind: .other, operation: "size", message: "The file system did not report the file's size."))
    }
}

private final class IssueCollector {
    var issues: [ScanIssue] = []
}
