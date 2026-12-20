import Darwin
import Foundation
import Testing
@testable import UndercroftCore

@Suite struct LeftoverFinderTests {
    @Test func scannedFolders() {
        #expect(LeftoverFinder.scannedFolders == [
            "Application Support", "Caches", "Containers", "Group Containers", "Preferences",
            "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents", "Logs",
        ])
    }

    @Test(arguments: [
        ("com.foo.Bar.plist", "Preferences", "com.foo.Bar"),
        ("com.foo.Bar.plist", "LaunchAgents", "com.foo.Bar"),
        ("com.foo.Bar.savedState", "Saved Application State", "com.foo.Bar"),
        ("com.foo.Bar", "Caches", "com.foo.Bar"),
        ("ABCDE12345.com.foo.Bar", "Group Containers", "com.foo.Bar"),
        ("group.com.foo.Bar", "Group Containers", "com.foo.Bar"),
        ("Com.Foo.Bar.PLIST", "Preferences", "Com.Foo.Bar"),
        ("com.vendor.app.binarycookies", "HTTPStorages", "com.vendor.app"),
        ("com.vendor.app", "HTTPStorages", "com.vendor.app"),
    ] as [(String, String, String)])
    func candidateIDFromName(_ name: String, _ folder: String, _ expected: String) {
        #expect(LeftoverFinder.candidateID(fromName: name, folder: folder) == expected)
    }

    @Test(arguments: [
        ("Google", "Application Support"),
        ("com.apple.Safari", "Caches"),
        ("COM.APPLE.Safari.plist", "Preferences"),
        ("group.com.apple.notes", "Group Containers"),
        ("ABCDE12345.com.apple.x", "Group Containers"),
        (".DS_Store", "Caches"),
        ("com.", "Caches"),
        ("com..foo", "Caches"),
        ("2.0.foo", "Caches"),
        ("ABCDE12345.com.foo.Bar", "Caches"),
        ("group.com", "Group Containers"),
    ] as [(String, String)])
    func candidateIDRejects(_ name: String, _ folder: String) {
        #expect(LeftoverFinder.candidateID(fromName: name, folder: folder) == nil)
    }

    @Test func classifies() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            let paths = [
                "Caches/com.google.Chrome",
                "Caches/com.google.Chrome.helper",
                "Caches/com.google.Keystone",
                "Caches/com.gone.App",
                "Caches/io.github.someone.Tool",
                "Caches/uk.co.vendor.Thing",
                "Preferences/COM.GOOGLE.CHROME.plist",
                "Group Containers/group.com.google.Chrome",
                "Group Containers/ABCDE12345.com.gone.App",
                "LaunchAgents/com.google.keystone.agent.plist",
                "LaunchAgents/com.gone.agent.plist",
            ]
            for path in paths {
                try writeFile(at: library.appending(path: path).appending(component: "data.bin"), bytes: 1_000)
            }
            let inventory = InventoryResult(apps: [
                app("com.google.Chrome", root),
                app("io.github.other.Tool", root),
                app("uk.co.other.App", root),
            ], issues: [])

            let report = LeftoverFinder(libraryRoot: library, inventory: inventory).scan()

            let ownership = Dictionary(uniqueKeysWithValues: report.items.map {
                ("\($0.folder)/\($0.url.lastPathComponent)", $0.ownership)
            })
            #expect(ownership == [
                "Caches/com.google.Chrome": .matched(bundleID: "com.google.Chrome"),
                "Caches/com.google.Chrome.helper": .matched(bundleID: "com.google.Chrome"),
                "Caches/com.google.Keystone": .relatedVendor("com.google"),
                "Caches/com.gone.App": .noAppFound,
                "Caches/io.github.someone.Tool": .noAppFound,
                "Caches/uk.co.vendor.Thing": .noAppFound,
                "Preferences/COM.GOOGLE.CHROME.plist": .matched(bundleID: "com.google.Chrome"),
                "Group Containers/group.com.google.Chrome": .shared,
                "Group Containers/ABCDE12345.com.gone.App": .shared,
                "LaunchAgents/com.google.keystone.agent.plist": .launchItem,
                "LaunchAgents/com.gone.agent.plist": .launchItem,
            ])
            let candidates = Dictionary(uniqueKeysWithValues: report.items.map {
                ("\($0.folder)/\($0.url.lastPathComponent)", $0.candidateID)
            })
            #expect(candidates["Preferences/COM.GOOGLE.CHROME.plist"] == "COM.GOOGLE.CHROME")
            #expect(candidates["Group Containers/ABCDE12345.com.gone.App"] == "com.gone.App")
            #expect(report.issues.isEmpty)
            #expect(report.inventoryComplete)
        }
    }

    @Test func matchingRespectsDotBoundaryAndPrefersLongestID() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            for name in ["com.google.ChromeBeta", "com.google.Chrome.helper.Renderer"] {
                try writeFile(at: library.appending(path: "Caches/\(name)/a.bin"), bytes: 1_000)
            }
            func ownership(_ apps: [String]) -> [String: Ownership] {
                let inventory = InventoryResult(apps: apps.map { app($0, root) }, issues: [])
                let report = LeftoverFinder(libraryRoot: library, inventory: inventory).scan()
                return Dictionary(uniqueKeysWithValues: report.items.map { ($0.candidateID, $0.ownership) })
            }

            #expect(ownership(["com.google.Chrome"])["com.google.ChromeBeta"] == .relatedVendor("com.google"))
            #expect(ownership(["com.google.Chrome", "com.google.Chrome.helper"]) == [
                "com.google.ChromeBeta": .relatedVendor("com.google"),
                "com.google.Chrome.helper.Renderer": .matched(bundleID: "com.google.Chrome.helper"),
            ])
            #expect(ownership(["com.google.Chrome.helper", "com.google.Chrome"])["com.google.Chrome.helper.Renderer"]
                == .matched(bundleID: "com.google.Chrome.helper"))
        }
    }

    @Test func listsAndSizesItemsLargestFirst() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            let small = library.appending(path: "Caches/com.gone.Small")
            let big = library.appending(path: "Application Support/com.gone.Big")
            let pref = library.appending(path: "Preferences/com.gone.Big.plist")
            try writeFile(at: small.appending(component: "a.bin"), bytes: 10_000)
            try writeFile(at: big.appending(component: "a.bin"), bytes: 400_000)
            try writeFile(at: pref, bytes: 100)
            try writeFile(at: library.appending(path: "Caches/com.apple.Safari/a.bin"), bytes: 900_000)
            try writeFile(at: library.appending(path: "Group Containers/group.com.apple.notes/a.bin"), bytes: 900_000)
            try writeFile(at: library.appending(path: "Application Support/Google/a.bin"), bytes: 900_000)

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            #expect(report.items.map { plainPath($0.url) } == [big, small, pref].map(plainPath))
            #expect(report.items.map(\.folder) == ["Application Support", "Caches", "Preferences"])
            #expect(report.items.map(\.candidateID) == ["com.gone.Big", "com.gone.Small", "com.gone.Big"])
            #expect(report.items[0].size == SizeEstimate(bytes: try allocatedSize(of: big.appending(component: "a.bin")), complete: true))
            #expect(report.items.allSatisfy { $0.size.complete && $0.ownership == .noAppFound })
            #expect(report.issues.isEmpty)
        }
    }

    @Test func onlyAppDataKindsAreCandidates() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            for file in [
                "Logs/foo.log", "Caches/notes.txt", "Application Support/readme.md", "Caches/com.vendor.File",
                "Preferences/com.vendor.app.plist", "LaunchAgents/com.vendor.agent.plist",
                "HTTPStorages/com.vendor.app.binarycookies",
                "Preferences/com.vendor.app", "Preferences/notes.txt", "LaunchAgents/com.vendor.agent.txt",
                "LaunchAgents/readme.md", "HTTPStorages/notes.txt", "HTTPStorages/com.vendor.other",
            ] {
                try writeFile(at: library.appending(path: file), bytes: 1_000)
            }
            for folder in ["Caches/com.vendor.App", "Saved Application State/com.vendor.app.savedState"] {
                try writeFile(at: library.appending(path: folder).appending(component: "a.bin"), bytes: 1_000)
            }

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            let listed = Set(report.items.map { "\($0.folder)/\($0.url.lastPathComponent)" })
            #expect(listed == [
                "Caches/com.vendor.App",
                "Saved Application State/com.vendor.app.savedState",
                "Preferences/com.vendor.app.plist",
                "LaunchAgents/com.vendor.agent.plist",
                "HTTPStorages/com.vendor.app.binarycookies",
            ])
            let http = try #require(report.items.first { $0.folder == "HTTPStorages" })
            #expect(http.candidateID == "com.vendor.app")
            #expect(report.issues.isEmpty)
        }
    }

    @Test func symlinkedItemsAreReportedNotFollowed() throws {
        try withTemporaryDirectory { root in
            let target = root.appending(component: "Target", directoryHint: .isDirectory)
            try writeFile(at: target.appending(component: "big.bin"), bytes: 500_000)
            let targetPlist = root.appending(component: "dotfiles/com.vendor.linked.plist")
            try writeFile(at: targetPlist, bytes: 500_000)
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            try writeFile(at: library.appending(path: "Caches/com.vendor.Real/a.bin"), bytes: 1_000)
            let linkedPlist = library.appending(path: "Preferences/com.vendor.linked.plist")
            let linkedFolder = library.appending(path: "Caches/com.vendor.Linked")
            let notCandidate = library.appending(path: "Caches/Linked")
            try FileManager.default.createDirectory(
                at: linkedPlist.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: linkedPlist, withDestinationURL: targetPlist)
            try FileManager.default.createSymbolicLink(at: linkedFolder, withDestinationURL: target)
            try FileManager.default.createSymbolicLink(at: notCandidate, withDestinationURL: target)

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            let item = try #require(report.items.onlyElement)
            #expect(item.candidateID == "com.vendor.Real")
            #expect(item.size.bytes < 500_000)
            #expect(Set(report.issues.map { plainPath($0.url) }) == Set([linkedPlist, linkedFolder].map(plainPath)))
            #expect(report.issues.allSatisfy { $0.operation == "list" && $0.message == "Symbolic link not followed." })
            #expect(report.issues.allSatisfy { $0.kind == .symlinkSkipped && !$0.leavesGap })
        }
    }

    @Test func missingLibraryFoldersAreNotIssues() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            #expect(report.items.isEmpty)
            #expect(report.issues.isEmpty)
            #expect(report.inventoryComplete)
        }
    }

    @Test func protectedLibraryRootIsRefused() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(path: "com.apple.x/Library", directoryHint: .isDirectory)
            try writeFile(at: library.appending(path: "Caches/com.gone.App/a.bin"), bytes: 1_000)
            let linked = root.appending(component: "Library")
            try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: library)

            for candidate in [library, linked] {
                let report = LeftoverFinder(libraryRoot: candidate, inventory: InventoryResult(apps: [], issues: [])).scan()

                #expect(report.items.isEmpty)
                let issue = try #require(report.issues.onlyElement)
                #expect(issue.url == candidate)
                #expect(issue.operation == "protected-root")
                #expect(issue.kind == .other)
                #expect(!issue.message.isEmpty)
            }
        }
    }

    @Test func symlinkedScannedFolderIsNotFollowed() throws {
        try withTemporaryDirectory { root in
            let elsewhere = root.appending(component: "Elsewhere", directoryHint: .isDirectory)
            try writeFile(at: elsewhere.appending(path: "com.gone.App/a.bin"), bytes: 1_000)
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            try writeFile(at: library.appending(path: "Logs/com.gone.Other/a.log"), bytes: 1_000)
            let caches = library.appending(component: "Caches")
            try FileManager.default.createSymbolicLink(at: caches, withDestinationURL: elsewhere)

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            #expect(report.items.map(\.candidateID) == ["com.gone.Other"])
            let issue = try #require(report.issues.onlyElement)
            #expect(plainPath(issue.url) == plainPath(caches))
            #expect(issue.operation == "list")
            #expect(issue.message.localizedCaseInsensitiveContains("symbolic link"))
            // A whole scanned folder is missing from the results, so this is a gap, not a skipped item.
            #expect(issue.kind == .other)
        }
    }

    @Test func inventoryIssuesMarkIncomplete() throws {
        try withTemporaryDirectory { root in
            let inventory = InventoryResult(apps: [], issues: [
                ScanIssue(
                    url: root.appending(component: "Applications"), kind: .permissionDenied, operation: "list",
                    message: "denied"),
            ])

            let report = LeftoverFinder(libraryRoot: root, inventory: inventory).scan()

            #expect(report.inventoryComplete == false)
        }
    }

    @Test func skippedAppsDoNotMarkInventoryIncomplete() throws {
        try withTemporaryDirectory { root in
            let inventory = InventoryResult(apps: [], issues: [
                ScanIssue(
                    url: root.appending(component: "Launcher.app"), kind: .missingBundleIdentifier,
                    operation: "read-info-plist", message: "Info.plist has no CFBundleIdentifier."),
                ScanIssue(
                    url: root.appending(component: "Gone.app"), kind: .symlinkSkipped, operation: "resolve-link",
                    message: "Symbolic link does not point to an app bundle."),
            ])

            let report = LeftoverFinder(libraryRoot: root, inventory: inventory).scan()

            #expect(report.inventoryComplete)
        }
    }

    @Test(.disabled(if: geteuid() == 0, "Root can list directories with permissions 000."))
    func unreadableLibraryFolderIsAnIssue() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            let containers = library.appending(component: "Containers", directoryHint: .isDirectory)
            try writeFile(at: containers.appending(path: "com.gone.App/a.bin"), bytes: 1_000)
            try writeFile(at: library.appending(path: "Caches/com.gone.App/a.bin"), bytes: 1_000)
            try setPermissions(0o000, of: containers)
            defer { #expect(throws: Never.self) { try setPermissions(0o700, of: containers) } }

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            #expect(report.items.map(\.folder) == ["Caches"])
            let issue = try #require(report.issues.onlyElement)
            #expect(plainPath(issue.url) == plainPath(containers))
            #expect(issue.operation == "list")
            #expect(issue.kind == .permissionDenied)
            #expect(!issue.message.isEmpty)
        }
    }

    @Test(.disabled(if: geteuid() == 0, "Root can read directories with permissions 000."))
    func itemSizeIssuesAreReported() throws {
        try withTemporaryDirectory { root in
            let library = root.appending(component: "Library", directoryHint: .isDirectory)
            let item = library.appending(path: "Application Support/com.gone.App")
            let locked = item.appending(component: "locked", directoryHint: .isDirectory)
            try writeFile(at: locked.appending(component: "a.bin"), bytes: 1_000)
            try setPermissions(0o000, of: locked)
            defer { #expect(throws: Never.self) { try setPermissions(0o700, of: locked) } }

            let report = LeftoverFinder(libraryRoot: library, inventory: InventoryResult(apps: [], issues: [])).scan()

            let listed = try #require(report.items.onlyElement)
            #expect(listed.size.complete == false)
            #expect(report.issues.map { plainPath($0.url) } == [plainPath(locked)])
            #expect(report.issues.map(\.operation) == ["size"])
            #expect(report.issues.map(\.kind) == [.permissionDenied])
        }
    }
}

private func app(_ bundleID: String, _ root: URL) -> InstalledApp {
    InstalledApp(bundleID: bundleID, name: bundleID, url: root.appending(component: "\(bundleID).app"))
}
