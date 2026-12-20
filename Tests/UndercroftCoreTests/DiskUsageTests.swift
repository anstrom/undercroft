import Darwin
import Foundation
import Testing
@testable import UndercroftCore

@Suite struct DiskUsageTests {
    @Test func sumsFilesInNestedFolders() throws {
        try withTemporaryDirectory { root in
            let item = root.appending(component: "com.example.foo", directoryHint: .isDirectory)
            let first = item.appending(component: "a.bin")
            let second = item.appending(component: "nested/deeper/b.bin")
            try writeFile(at: first, bytes: 100_000)
            try writeFile(at: second, bytes: 50_000)
            let expected = try allocatedSize(of: first) + allocatedSize(of: second)

            let (estimate, issues) = DiskUsage.estimate(item)

            #expect(estimate == SizeEstimate(bytes: expected, complete: true))
            #expect(estimate.bytes >= 150_000)
            #expect(issues.isEmpty)
        }
    }

    @Test func skipsAppleData() throws {
        try withTemporaryDirectory { root in
            let item = root.appending(component: "com.example.foo", directoryHint: .isDirectory)
            let own = item.appending(component: "own.bin")
            try writeFile(at: own, bytes: 4_000)
            try writeFile(at: item.appending(path: "com.apple.nested/blob.bin"), bytes: 300_000)
            try writeFile(at: item.appending(component: "group.com.apple.x.plist"), bytes: 300_000)
            let appleItem = root.appending(component: "com.apple.Safari", directoryHint: .isDirectory)
            try writeFile(at: appleItem.appending(component: "blob.bin"), bytes: 300_000)

            let (estimate, issues) = DiskUsage.estimate(item)
            #expect(estimate == SizeEstimate(bytes: try allocatedSize(of: own), complete: true))
            #expect(issues.isEmpty)

            let (appleEstimate, appleIssues) = DiskUsage.estimate(appleItem)
            #expect(appleEstimate == SizeEstimate(bytes: 0, complete: true))
            #expect(appleIssues.isEmpty)

            let underApple = appleItem.appending(component: "com.gone.App", directoryHint: .isDirectory)
            try writeFile(at: underApple.appending(component: "blob.bin"), bytes: 300_000)
            let (nestedEstimate, nestedIssues) = DiskUsage.estimate(underApple)
            #expect(nestedEstimate == SizeEstimate(bytes: 0, complete: true))
            #expect(nestedIssues.isEmpty)
        }
    }

    @Test func linkedAncestorIntoAppleDataIsNotSized() throws {
        try withTemporaryDirectory { root in
            let protected = root.appending(component: "com.apple.x", directoryHint: .isDirectory)
            try writeFile(at: protected.appending(path: "Caches/com.gone.App/blob.bin"), bytes: 300_000)
            let alias = root.appending(component: "Alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: protected)

            let (estimate, issues) = DiskUsage.estimate(alias.appending(path: "Caches/com.gone.App"))

            #expect(estimate == SizeEstimate(bytes: 0, complete: true))
            #expect(issues.isEmpty)
        }
    }

    @Test func missingMetadataMakesEstimateIncomplete() throws {
        try withTemporaryDirectory { root in
            let item = root.appending(component: "com.example.foo", directoryHint: .isDirectory)
            let measured = item.appending(component: "measured.bin")
            let unmeasured = item.appending(path: "nested/unmeasured.bin")
            try writeFile(at: measured, bytes: 8_000)
            try writeFile(at: unmeasured, bytes: 8_000)

            let (estimate, issues) = DiskUsage.estimate(item) { url, values in
                url.lastPathComponent == "unmeasured.bin"
                    ? (nil, nil) : (values.totalFileAllocatedSize, values.fileAllocatedSize)
            }

            #expect(estimate == SizeEstimate(bytes: try allocatedSize(of: measured), complete: false))
            let issue = try #require(issues.onlyElement)
            #expect(plainPath(issue.url) == plainPath(unmeasured))
            #expect(issue.operation == "size")

            let (fileEstimate, fileIssues) = DiskUsage.estimate(unmeasured) { _, _ in (nil, nil) }
            #expect(fileEstimate == SizeEstimate(bytes: 0, complete: false))
            #expect(fileIssues.map(\.operation) == ["size"])
        }
    }

    @Test func fileSizePrefersTotalAllocatedSize() {
        let url = URL(filePath: "/tmp/a.bin")
        let (bytes, issue) = DiskUsage.fileSize(of: url, totalAllocated: 8_192, allocated: 4_096)
        #expect(bytes == 8_192)
        #expect(issue == nil)
    }

    @Test func fileSizeFallsBackToAllocatedSize() {
        let url = URL(filePath: "/tmp/a.bin")
        let (bytes, issue) = DiskUsage.fileSize(of: url, totalAllocated: nil, allocated: 4_096)
        #expect(bytes == 4_096)
        #expect(issue == nil)
    }

    @Test func missingFileSizeIsAnIssue() throws {
        let url = URL(filePath: "/tmp/a.bin")
        let (bytes, issue) = DiskUsage.fileSize(of: url, totalAllocated: nil, allocated: nil)
        #expect(bytes == 0)
        let reported = try #require(issue)
        #expect(reported.url == url)
        #expect(reported.operation == "size")
        #expect(!reported.message.isEmpty)
    }

    @Test func sizesASingleFile() throws {
        try withTemporaryDirectory { root in
            let file = root.appending(component: "com.example.foo.plist")
            try writeFile(at: file, bytes: 10_000)

            let (estimate, issues) = DiskUsage.estimate(file)

            #expect(estimate == SizeEstimate(bytes: try allocatedSize(of: file), complete: true))
            #expect(issues.isEmpty)
        }
    }

    @Test func missingItemIsAnIssue() throws {
        try withTemporaryDirectory { root in
            let missing = root.appending(component: "gone")

            let (estimate, issues) = DiskUsage.estimate(missing)

            #expect(estimate == SizeEstimate(bytes: 0, complete: false))
            let issue = try #require(issues.onlyElement)
            #expect(plainPath(issue.url) == plainPath(missing))
            #expect(issue.operation == "size")
            #expect(!issue.message.isEmpty)
        }
    }

    @Test func symlinksNotFollowed() throws {
        try withTemporaryDirectory { root in
            let big = root.appending(component: "big", directoryHint: .isDirectory)
            try writeFile(at: big.appending(component: "blob.bin"), bytes: 1_000_000)

            let linkItem = root.appending(component: "com.example.link")
            try FileManager.default.createSymbolicLink(at: linkItem, withDestinationURL: big)
            let (linkEstimate, linkIssues) = DiskUsage.estimate(linkItem)
            #expect(linkEstimate == SizeEstimate(bytes: 0, complete: true))
            #expect(linkIssues.isEmpty)

            let folder = root.appending(component: "com.example.folder", directoryHint: .isDirectory)
            let small = folder.appending(component: "small.bin")
            try writeFile(at: small, bytes: 4_000)
            try FileManager.default.createSymbolicLink(
                at: folder.appending(component: "to-big"), withDestinationURL: big)
            let (folderEstimate, folderIssues) = DiskUsage.estimate(folder)
            #expect(folderEstimate == SizeEstimate(bytes: try allocatedSize(of: small), complete: true))
            #expect(folderIssues.isEmpty)
        }
    }

    @Test(.disabled(if: geteuid() == 0, "Root can read directories with permissions 000."))
    func unreadableSubfolderMakesSizeIncomplete() throws {
        try withTemporaryDirectory { root in
            let item = root.appending(component: "com.example.foo", directoryHint: .isDirectory)
            let readable = item.appending(component: "readable.bin")
            try writeFile(at: readable, bytes: 8_000)
            let locked = item.appending(component: "locked", directoryHint: .isDirectory)
            try writeFile(at: locked.appending(component: "hidden.bin"), bytes: 500_000)
            try setPermissions(0o000, of: locked)
            defer { #expect(throws: Never.self) { try setPermissions(0o700, of: locked) } }

            let (estimate, issues) = DiskUsage.estimate(item)

            #expect(estimate == SizeEstimate(bytes: try allocatedSize(of: readable), complete: false))
            let issue = try #require(issues.onlyElement)
            #expect(plainPath(issue.url) == plainPath(locked))
            #expect(issue.operation == "size")
            #expect(issue.kind == .permissionDenied)
            #expect(!issue.message.isEmpty)
        }
    }
}
