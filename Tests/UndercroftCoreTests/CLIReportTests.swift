import Foundation
import Testing
import UndercroftCore

struct CLIReportTests {
    @Test func ownershipLabels() {
        #expect(CLIReport.label(for: .matched(bundleID: "com.example.app")) == "belongs to com.example.app")
        #expect(CLIReport.label(for: .relatedVendor("com.example")) == "same vendor as an installed app (com.example)")
        #expect(CLIReport.label(for: .noAppFound) == "no app found in scanned locations")
        #expect(CLIReport.label(for: .shared) == "shared container")
        #expect(CLIReport.label(for: .launchItem) == "login/background item")
    }

    @Test func totalMarksIncompleteSizes() {
        let complete = SizeEstimate(bytes: 4_096, complete: true)
        let incomplete = SizeEstimate(bytes: 8_192, complete: false)
        let formatted = ByteCountFormatter.string(fromByteCount: 12_288, countStyle: .file)
        #expect(CLIReport.total([complete, incomplete]) == "≥ \(formatted)")
        #expect(CLIReport.total([complete, SizeEstimate(bytes: 8_192, complete: true)]) == formatted)
    }

    @Test func commandParsing() {
        #expect(CLIReport.parse([]) == .success(.help))
        #expect(CLIReport.parse(["leftovers"]) == .success(.leftovers))
        #expect(CLIReport.parse(["hogs"]) == .success(.hogs))
        #expect(CLIReport.parse(["--help"]) == .success(.help))
        #expect(CLIReport.parse(["-h"]) == .success(.help))
        #expect(CLIReport.parse(["help"]) == .success(.help))
        #expect(CLIReport.parse(["--version"]) == .success(.version))
        #expect(CLIReport.parse(["unknown"]) == .failure(.invalidArguments))
        #expect(CLIReport.parse(["leftovers", "--unknown"]) == .failure(.invalidArguments))
        #expect(CLIReport.parse(["--apply"]) == .failure(.removalUnavailable))
        #expect(CLIReport.parse(["hogs", "--apply"]) == .failure(.removalUnavailable))
    }

    @Test func leftoversReportSizesPathsAndScanLimitations() throws {
        try withTemporaryDirectory { home in
            let cache = home.appending(component: "Library").appending(component: "Caches")
            let small = LibraryItem(
                url: cache.appending(component: "com.example.small"), folder: "Caches",
                candidateID: "com.example.small", ownership: .shared, size: SizeEstimate(bytes: 1, complete: true))
            let large = LibraryItem(
                url: cache.appending(component: "com.example.large"), folder: "Caches",
                candidateID: "com.example.large", ownership: .noAppFound,
                size: SizeEstimate(bytes: 4_096, complete: true))
            let roots = [home.appending(component: "Applications")]
            let issue = ScanIssue(url: cache, kind: .permissionDenied, operation: "list", message: "Permission denied")
            let hint = "Grant Full Disk Access to your terminal app in System Settings › Privacy & Security to scan everything."
            let warning = "The app list is incomplete, so \"no app found\" may be wrong."

            for inventoryComplete in [true, false] {
                for issues in [[], [issue]] {
                    let report = LeftoverReport(items: [small, large], issues: issues, inventoryComplete: inventoryComplete)
                    let output = CLIReport.leftovers(report, searchedRoots: roots, home: home)
                    let rows = output.split(separator: "\n").filter { $0.contains("\t") }
                    #expect(rows[0].contains("no app found in scanned locations\t~/Library/Caches/com.example.large"))
                    #expect(rows[1].contains("shared container\t~/Library/Caches/com.example.small"))
                    #expect(output.contains("Searched for apps in: ~/Applications"))
                    #expect(output.contains(hint) == !issues.isEmpty)
                    #expect(output.contains(warning) == !inventoryComplete)
                    if !issues.isEmpty {
                        #expect(output.contains("No app found: ≥ "))
                        #expect(output.contains("All app data scanned: ≥ "))
                        #expect(output.contains("Could not fully scan 1 location:"))
                        #expect(output.contains("~/Library/Caches (list): Permission denied"))
                    }
                }
            }

            let report = LeftoverReport(items: [small], issues: [], inventoryComplete: false)
            let inventoryIssue = ScanIssue(
                url: roots[0], kind: .permissionDenied, operation: "list", message: "Permission denied")
            let output = CLIReport.leftovers(report, searchedRoots: roots, home: home, inventoryIssues: [inventoryIssue])
            #expect(output.contains("~/Applications (list): Permission denied"))
            #expect(output.contains(hint))
            #expect(!output.contains("All app data scanned: ≥"))

            let link = ScanIssue(
                url: cache.appending(component: "com.example.link"), kind: .symlinkSkipped, operation: "list",
                message: "Symbolic link not followed.")
            let linked = LeftoverReport(items: [small], issues: [link], inventoryComplete: true)
            #expect(!CLIReport.leftovers(linked, searchedRoots: roots, home: home).contains("All app data scanned: ≥"))
        }
    }

    @Test func leftoversLeadWithTheNoAppFoundTotal() throws {
        try withTemporaryDirectory { home in
            let cache = home.appending(component: "Library").appending(component: "Caches")
            let item = { (name: String, ownership: Ownership, bytes: Int64) in
                LibraryItem(
                    url: cache.appending(component: name), folder: "Caches", candidateID: name,
                    ownership: ownership, size: SizeEstimate(bytes: bytes, complete: true))
            }
            let items = [
                item("com.example.installed", .matched(bundleID: "com.example.installed"), 1_000_000),
                item("com.example.gone", .noAppFound, 4_000),
                item("com.example.vendor", .relatedVendor("com.example"), 2_000),
            ]
            let report = LeftoverReport(items: items, issues: [], inventoryComplete: true)
            let format = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

            let lines = CLIReport.leftovers(report, searchedRoots: [], home: home).split(separator: "\n").map(String.init)

            #expect(lines[0] == "No app found: \(format(4_000))")
            #expect(lines[1] == "All app data scanned: \(format(1_006_000)), including data of installed apps")
            #expect(lines[2] == "Sizes are estimates; ≥ means part could not be read.")
            #expect(lines.last == "Undercroft v0.1 only reports; it does not remove anything.")
        }
    }

    @Test func hogsReportKindsNotesAndSource() throws {
        try withTemporaryDirectory { home in
            let data = RuleTarget(path: "~/.example/data", kind: .reportOnly, note: "Contains projects.")
            let cache = RuleTarget(path: "~/.example/cache", kind: .cache, note: nil)
            let rule = Rule(
                schemaVersion: 1, id: "example", name: "Example", summary: "Stores projects and caches.",
                targets: [data, cache], quitApps: ["com.example.app"], source: "https://example.com/data")
            let folder = home.appending(component: ".example")
            let size = SizeEstimate(bytes: 4_096, complete: true)
            let matches = [
                RuleMatch(ruleID: rule.id, target: data, url: folder.appending(component: "data"), size: size),
                RuleMatch(ruleID: rule.id, target: cache, url: folder.appending(component: "cache"), size: size),
            ]
            let output = CLIReport.hogs([(rule, matches)], issues: [], home: home)
            #expect(output.contains("Example\nStores projects and caches."))
            #expect(output.contains("report only\t~/.example/data"))
            #expect(output.contains("Contains projects."))
            #expect(output.contains("cache\t~/.example/cache"))
            #expect(output.contains("Close com.example.app before clearing (clearing is planned for v0.2)."))
            #expect(output.contains("Source: https://example.com/data"))
            #expect(output.hasSuffix("Undercroft v0.1 only reports; it does not remove anything."))
            #expect(!CLIReport.hogs([(rule, [matches[0]])], issues: [], home: home).contains("before clearing"))
        }
    }

    @Test func hogsReportListsIssues() throws {
        try withTemporaryDirectory { home in
            let target = RuleTarget(path: "~/.example/cache", kind: .cache, note: nil)
            let rule = Rule(
                schemaVersion: 1, id: "example", name: "Example", summary: "Caches.",
                targets: [target], quitApps: nil, source: "https://example.com/data")
            let issue = ScanIssue(
                url: home.appending(component: ".example"), kind: .permissionDenied, operation: "list",
                message: "Permission denied")

            let output = CLIReport.hogs([(rule, [])], issues: [issue], home: home)

            #expect(output.contains("  No matching locations."))
            #expect(output.contains("Could not fully scan 1 location:"))
            #expect(output.contains("  ~/.example (list): Permission denied"))
            #expect(output.hasSuffix("Undercroft v0.1 only reports; it does not remove anything."))
        }
    }

    @Test func fullDiskAccessHintOnlyForPermissionErrors() throws {
        try withTemporaryDirectory { home in
            let roots = [home.appending(component: "Applications")]
            let hint = "Grant Full Disk Access to your terminal app in System Settings › Privacy & Security to scan everything."
            let library = home.appending(component: "Library")
            let link = ScanIssue(
                url: library.appending(path: "Preferences/com.example.a.plist"), kind: .symlinkSkipped,
                operation: "list", message: "Symbolic link not followed.")
            let launcher = ScanIssue(
                url: roots[0].appending(component: "Launcher.app"), kind: .missingBundleIdentifier,
                operation: "read-info-plist", message: "Info.plist has no CFBundleIdentifier.")
            let broken = ScanIssue(
                url: library.appending(path: "Caches/com.example.b"), kind: .other, operation: "size",
                message: "The file system did not report the file's size.")
            let denied = ScanIssue(
                url: library.appending(component: "Containers"), kind: .permissionDenied, operation: "list",
                message: "Permission denied")
            let report = { (issues: [ScanIssue]) in
                CLIReport.leftovers(
                    LeftoverReport(items: [], issues: issues, inventoryComplete: true), searchedRoots: roots,
                    home: home, inventoryIssues: [launcher])
            }

            let skippedOnly = report([link])
            #expect(skippedOnly.contains("Skipped 2 items:"))
            #expect(skippedOnly.contains("  ~/Library/Preferences/com.example.a.plist (list): Symbolic link not followed."))
            #expect(skippedOnly.contains("  ~/Applications/Launcher.app (read-info-plist): Info.plist has no CFBundleIdentifier."))
            #expect(!skippedOnly.contains("Could not fully scan"))
            #expect(!skippedOnly.contains("Full Disk Access"))

            let otherGap = report([link, broken])
            #expect(otherGap.contains("Could not fully scan 1 location:"))
            #expect(otherGap.contains("Skipped 2 items:"))
            #expect(!otherGap.contains("Full Disk Access"))

            let permission = report([broken, denied])
            #expect(permission.contains("Could not fully scan 2 locations:"))
            #expect(permission.contains(hint))
        }
    }

    @Test func unreadableSizeIsUnknown() {
        #expect(CLIReport.size(SizeEstimate(bytes: 0, complete: false)) == "size unknown")
        let formatted = ByteCountFormatter.string(fromByteCount: 4_096, countStyle: .file)
        #expect(CLIReport.size(SizeEstimate(bytes: 4_096, complete: false)) == "≥ \(formatted)")
        #expect(CLIReport.size(SizeEstimate(bytes: 0, complete: true)) == ByteCountFormatter.string(fromByteCount: 0, countStyle: .file))
    }

    @Test func pathsOutsideHomeHaveNoTrailingSlash() throws {
        try withTemporaryDirectory { home in
            let unreadable = LibraryItem(
                url: home.appending(path: "Library/Caches/com.example.locked", directoryHint: .isDirectory),
                folder: "Caches", candidateID: "com.example.locked", ownership: .noAppFound,
                size: SizeEstimate(bytes: 0, complete: false))
            let report = LeftoverReport(items: [unreadable], issues: [], inventoryComplete: true)
            let roots = [
                URL(filePath: "/Applications", directoryHint: .isDirectory),
                home.appending(component: "Applications", directoryHint: .isDirectory),
            ]

            let output = CLIReport.leftovers(report, searchedRoots: roots, home: home)

            let lines = output.split(separator: "\n").map(String.init)
            #expect(lines.contains("Searched for apps in: /Applications, ~/Applications"))
            #expect(lines.contains("size unknown\tno app found in scanned locations\t~/Library/Caches/com.example.locked"))
        }
    }
}
