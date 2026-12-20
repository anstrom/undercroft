import Foundation
import Testing
import UndercroftCore

struct IssueSummaryTests {
    private func issue(_ name: String, _ kind: ScanIssue.Kind) -> ScanIssue {
        ScanIssue(url: URL(filePath: "/fixture").appending(component: name), kind: kind, operation: "list", message: "x")
    }

    @Test func splitsGapsFromSkippedItems() {
        let summary = IssueSummary([
            issue("a", .symlinkSkipped), issue("b", .other), issue("c", .missingBundleIdentifier),
            issue("d", .permissionDenied),
        ])
        #expect(summary.gaps.map(\.url.lastPathComponent) == ["b", "d"])
        #expect(summary.skipped.map(\.url.lastPathComponent) == ["a", "c"])
        #expect(summary.suggestsFullDiskAccess)
        #expect(summary.gapsHeading == "Could not fully scan 2 locations:")
        #expect(summary.skippedHeading == "Skipped 2 items:")
    }

    @Test func fullDiskAccessOnlyForPermissionErrors() {
        let summary = IssueSummary([issue("a", .other), issue("b", .symlinkSkipped)])
        #expect(!summary.suggestsFullDiskAccess)
        #expect(summary.gapsHeading == "Could not fully scan 1 location:")
        #expect(summary.skippedHeading == "Skipped 1 item:")
    }

    @Test func noIssuesHaveNoHeadings() {
        let summary = IssueSummary([])
        #expect(summary.gapsHeading == nil)
        #expect(summary.skippedHeading == nil)
        #expect(!summary.suggestsFullDiskAccess)
    }
}
