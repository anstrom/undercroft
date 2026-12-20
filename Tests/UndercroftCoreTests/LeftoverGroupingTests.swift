import Foundation
import Testing
import UndercroftCore

struct LeftoverGroupingTests {
    private func item(_ name: String, _ ownership: Ownership, bytes: Int64 = 1, complete: Bool = true) -> LibraryItem {
        LibraryItem(
            url: URL(filePath: "/fixture/Library/Caches").appending(component: name), folder: "Caches",
            candidateID: name, ownership: ownership, size: SizeEstimate(bytes: bytes, complete: complete))
    }

    @Test func categoryIgnoresIdentifiers() {
        #expect(LeftoverGrouping.category(of: .matched(bundleID: "com.a.app")) == .belongsToApp)
        #expect(LeftoverGrouping.category(of: .relatedVendor("com.a")) == .sameVendor)
        #expect(LeftoverGrouping.category(of: .noAppFound) == .noAppFound)
        #expect(LeftoverGrouping.category(of: .shared) == .sharedContainer)
        #expect(LeftoverGrouping.category(of: .launchItem) == .launchItem)
    }

    @Test func groupsAreOrderedFromLeastToMostCertainOwner() {
        let items = [
            item("com.a.matched", .matched(bundleID: "com.a.matched")),
            item("com.b.launch", .launchItem),
            item("com.c.shared", .shared),
            item("com.d.vendor", .relatedVendor("com.d")),
            item("com.e.orphan", .noAppFound),
        ]
        let groups = LeftoverGrouping.groups(items)
        #expect(groups.map(\.category) == [.noAppFound, .sameVendor, .sharedContainer, .launchItem, .belongsToApp])
        #expect(groups.map(\.title) == [
            "No app found in scanned locations", "Same vendor as an installed app", "Shared container",
            "Login/background item", "Belongs to installed apps",
        ])
    }

    @Test func groupsKeepItemOrderAndOmitEmptyCategories() {
        let items = [
            item("com.x.big", .noAppFound, bytes: 300),
            item("com.y.app", .matched(bundleID: "com.y.app"), bytes: 200),
            item("com.x.small", .noAppFound, bytes: 100),
            item("com.z.app", .matched(bundleID: "com.z.app"), bytes: 50),
        ]
        let groups = LeftoverGrouping.groups(items)
        #expect(groups.map(\.category) == [.noAppFound, .belongsToApp])
        #expect(groups.map { $0.items.map(\.candidateID) } == [
            ["com.x.big", "com.x.small"], ["com.y.app", "com.z.app"],
        ])
    }

    @Test func noItemsGiveNoGroups() {
        #expect(LeftoverGrouping.groups([]).isEmpty)
    }

    @Test func groupTotalMarksIncompleteSizes() throws {
        let groups = LeftoverGrouping.groups([
            item("com.x.a", .noAppFound, bytes: 4_096),
            item("com.x.b", .noAppFound, bytes: 4_096, complete: false),
        ])
        let group = try #require(groups.onlyElement)
        #expect(group.total == CLIReport.total(group.items.map(\.size)))
        #expect(group.total.hasPrefix("≥ "))
    }

    @Test func noAppFoundTotalCountsOnlyThoseItems() {
        let items = [
            item("com.x.gone", .noAppFound, bytes: 4_096),
            item("com.y.app", .matched(bundleID: "com.y.app"), bytes: 1_000_000),
            item("com.y.other", .relatedVendor("com.y"), bytes: 2_000),
        ]
        let formatted = ByteCountFormatter.string(fromByteCount: 4_096, countStyle: .file)
        let clean = LeftoverReport(items: items, issues: [], inventoryComplete: true)
        let partial = LeftoverReport(
            items: items,
            issues: [ScanIssue(
                url: URL(filePath: "/fixture/Library/Containers"), kind: .permissionDenied, operation: "list",
                message: "denied")],
            inventoryComplete: true)
        #expect(LeftoverGrouping.noAppFoundTotal(of: clean) == formatted)
        // An unreadable folder may hide more data with no app found.
        #expect(LeftoverGrouping.noAppFoundTotal(of: partial) == "≥ \(formatted)")
    }

    @Test func reportTotalIsIncompleteWhenTheScanHadIssues() {
        let items = [item("com.x.a", .noAppFound, bytes: 4_096)]
        let clean = LeftoverReport(items: items, issues: [], inventoryComplete: true)
        let partial = LeftoverReport(
            items: items,
            issues: [ScanIssue(
                url: URL(filePath: "/fixture/Library/Containers"), kind: .permissionDenied, operation: "list",
                message: "denied")],
            inventoryComplete: true)
        let skippedLink = LeftoverReport(
            items: items,
            issues: [ScanIssue(
                url: URL(filePath: "/fixture/Library/Preferences/com.x.a.plist"), kind: .symlinkSkipped,
                operation: "list", message: "Symbolic link not followed.")],
            inventoryComplete: true)
        let formatted = ByteCountFormatter.string(fromByteCount: 4_096, countStyle: .file)
        #expect(LeftoverGrouping.total(of: clean) == formatted)
        #expect(LeftoverGrouping.total(of: partial) == "≥ \(formatted)")
        #expect(LeftoverGrouping.total(of: skippedLink) == formatted)
    }
}
