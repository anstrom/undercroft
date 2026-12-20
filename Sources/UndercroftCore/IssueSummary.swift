/// Scan issues split for display: locations that could not be fully scanned, and items skipped on
/// purpose (symbolic links, apps without a bundle identifier).
public struct IssueSummary: Sendable {
    /// Issues that leave a gap in the results, in the order given.
    public let gaps: [ScanIssue]
    /// Issues that do not, in the order given.
    public let skipped: [ScanIssue]

    public init(_ issues: [ScanIssue]) {
        gaps = issues.filter(\.leavesGap)
        skipped = issues.filter { !$0.leavesGap }
    }

    /// Whether Full Disk Access might help: access to some location was refused.
    public var suggestsFullDiskAccess: Bool { gaps.contains { $0.kind == .permissionDenied } }

    public var gapsHeading: String? {
        gaps.isEmpty ? nil : "Could not fully scan \(gaps.count) \(gaps.count == 1 ? "location" : "locations"):"
    }

    public var skippedHeading: String? {
        skipped.isEmpty ? nil : "Skipped \(skipped.count) \(skipped.count == 1 ? "item" : "items"):"
    }
}
