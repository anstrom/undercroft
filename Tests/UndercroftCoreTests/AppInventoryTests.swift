import Darwin
import Foundation
import Testing
@testable import UndercroftCore

@Suite struct AppInventoryTests {
    @Test func findsAppsWithBundleID() throws {
        try withTemporaryDirectory { root in
            let app = root.appending(component: "Foo.app", directoryHint: .isDirectory)
            try writeApp(at: app, bundleID: "com.example.foo")
            try FileManager.default.createDirectory(
                at: root.appending(component: "Other"), withIntermediateDirectories: false
            )

            let result = AppInventory.scan(directories: [root])

            #expect(result.apps == [InstalledApp(bundleID: "com.example.foo", name: "Foo", url: app)])
            #expect(result.issues.isEmpty)
        }
    }

    @Test func keepsDuplicateCopies() throws {
        try withTemporaryDirectory { root in
            let first = root.appending(component: "First", directoryHint: .isDirectory)
            let second = root.appending(component: "Second", directoryHint: .isDirectory)
            let firstApp = first.appending(component: "Foo.app", directoryHint: .isDirectory)
            let secondApp = second.appending(component: "Foo Copy.app", directoryHint: .isDirectory)
            try writeApp(at: firstApp, bundleID: "com.example.foo")
            try writeApp(at: secondApp, bundleID: "com.example.foo")

            let result = AppInventory.scan(directories: [first, second])

            #expect(result.apps.count == 2)
            #expect(Set(result.apps.map(\.url)) == Set([firstApp, secondApp]))
            #expect(result.apps.allSatisfy { $0.bundleID == "com.example.foo" })
            #expect(result.issues.isEmpty)
        }
    }

    @Test func findsOneLevelDeep() throws {
        try withTemporaryDirectory { root in
            let standalone = root.appending(component: "Foo.app", directoryHint: .isDirectory)
            try writeApp(at: standalone, bundleID: "com.example.foo")
            try writeApp(at: standalone.appending(component: "Helper.app"), bundleID: "com.example.helper")
            let utilities = root.appending(component: "Utilities", directoryHint: .isDirectory)
            try writeApp(at: utilities.appending(component: "Bar.app"), bundleID: "com.example.bar")
            let deep = root.appending(component: "a").appending(component: "b")
            try writeApp(at: deep.appending(component: "Baz.app"), bundleID: "com.example.baz")

            let result = AppInventory.scan(directories: [root])

            #expect(result.apps.map(\.name).sorted() == ["Bar", "Foo"])
            #expect(result.issues.isEmpty)
        }
    }

    @Test func missingDirectoryIsNotAnIssue() throws {
        try withTemporaryDirectory { root in
            let missing = root.appending(component: "Missing", directoryHint: .isDirectory)

            let result = AppInventory.scan(directories: [missing])

            #expect(result.apps.isEmpty)
            #expect(result.issues.isEmpty)
        }
    }

    @Test(.disabled(if: geteuid() == 0, "Root can list directories with permissions 000."))
    func unreadableDirectoryIsAnIssue() throws {
        try withTemporaryDirectory { root in
            let unreadable = root.appending(component: "Unreadable", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: false)
            let app = root.appending(component: "Foo.app", directoryHint: .isDirectory)
            try writeApp(at: app, bundleID: "com.example.foo")
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
            defer {
                #expect(throws: Never.self) {
                    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: unreadable.path)
                }
            }

            let result = AppInventory.scan(directories: [unreadable])
            #expect(result.apps.isEmpty)
            let issue = try #require(result.issues.onlyElement)
            #expect(issue.url == unreadable)
            #expect(issue.operation == "list")
            #expect(issue.kind == .permissionDenied)
            #expect(!issue.message.isEmpty)
            #expect(!result.isComplete)

            let parentResult = AppInventory.scan(directories: [root])
            #expect(parentResult.apps.map(\.url) == [app])
            #expect(parentResult.issues == [issue])
        }
    }

    @Test func containsIsCaseInsensitive() throws {
        try withTemporaryDirectory { root in
            try writeApp(at: root.appending(component: "Foo.app"), bundleID: "com.Example.Foo")

            let result = AppInventory.scan(directories: [root])

            #expect(result.contains(bundleID: "COM.EXAMPLE.FOO"))
            #expect(!result.contains(bundleID: "com.example"))
        }
    }

    @Test func followsSymlinkedApps() throws {
        try withTemporaryDirectory { root in
            let real = root.appending(component: "Caskroom/Foo.app", directoryHint: .isDirectory)
            try writeApp(at: real, bundleID: "com.example.foo")
            let apps = root.appending(component: "Applications", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: false)
            let link = apps.appending(component: "Foo.app")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
            let broken = apps.appending(component: "Gone.app")
            try FileManager.default.createSymbolicLink(
                at: broken, withDestinationURL: root.appending(component: "nowhere.app"))

            let result = AppInventory.scan(directories: [apps])

            let app = try #require(result.apps.onlyElement)
            #expect(app.bundleID == "com.example.foo")
            #expect(app.url == link)
            #expect(result.issues.map(\.url) == [broken])
            #expect(result.issues.map(\.kind) == [.symlinkSkipped])
            #expect(result.isComplete)
        }
    }

    @Test func invalidAppMetadataIsAnIssue() throws {
        try withTemporaryDirectory { root in
            let missing = root.appending(component: "MissingPlist.app", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: false)
            let noIdentifier = root.appending(component: "MissingID.app", directoryHint: .isDirectory)
            try writeApp(at: noIdentifier, bundleID: nil)
            try writeApp(at: root.appending(component: "Good.app"), bundleID: "com.example.good")

            let result = AppInventory.scan(directories: [root])

            #expect(result.apps.map(\.name) == ["Good"])
            #expect(result.issues.count == 2)
            #expect(Set(result.issues.map(\.url)) == Set([missing, noIdentifier]))
            #expect(result.issues.allSatisfy { $0.operation == "read-info-plist" && !$0.message.isEmpty })
            #expect(result.issues.first { $0.url == missing }?.kind == .other)
            #expect(result.issues.first { $0.url == noIdentifier }?.kind == .missingBundleIdentifier)
            #expect(!result.isComplete)
        }
    }

    /// An app without a bundle identifier cannot own identifier-named data, so the app list is
    /// still complete enough to say "no app found".
    @Test func appWithoutIdentifierLeavesInventoryComplete() throws {
        try withTemporaryDirectory { root in
            try writeApp(at: root.appending(component: "Launcher.app"), bundleID: nil)

            let result = AppInventory.scan(directories: [root])

            #expect(result.issues.map(\.kind) == [.missingBundleIdentifier])
            #expect(result.isComplete)
        }
    }

    /// iOS and iPadOS apps installed on a Mac with Apple silicon: `Foo.app/WrappedBundle` links to
    /// `Wrapper/Foo.app`, whose Info.plist sits at the bundle root, not in `Contents`.
    @Test func findsWrappedIOSApps() throws {
        try withTemporaryDirectory { root in
            let linked = root.appending(component: "Linked.app", directoryHint: .isDirectory)
            let linkedInner = linked.appending(path: "Wrapper/Linked.app", directoryHint: .isDirectory)
            try writeInfoPlist(in: linkedInner, bundleID: "com.example.linked")
            try FileManager.default.createSymbolicLink(
                atPath: linked.appending(component: "WrappedBundle").path(percentEncoded: false),
                withDestinationPath: "Wrapper/Linked.app")
            let wrapperOnly = root.appending(component: "WrapperOnly.app", directoryHint: .isDirectory)
            try writeInfoPlist(
                in: wrapperOnly.appending(path: "Wrapper/Inner.app", directoryHint: .isDirectory),
                bundleID: "com.example.wrapper-only")

            let result = AppInventory.scan(directories: [root])

            #expect(Set(result.apps) == [
                InstalledApp(bundleID: "com.example.linked", name: "Linked", url: linked),
                InstalledApp(bundleID: "com.example.wrapper-only", name: "WrapperOnly", url: wrapperOnly),
            ])
            #expect(result.issues.isEmpty)
        }
    }

    /// A linked app whose target cannot be read is a permission gap, not a harmless skipped link.
    @Test(.disabled(if: geteuid() == 0, "Root can read directories with permissions 000."))
    func unreadableLinkedAppIsPermissionGap() throws {
        try withTemporaryDirectory { root in
            let privateDir = root.appending(component: "Private", directoryHint: .isDirectory)
            try writeApp(at: privateDir.appending(component: "Real.app"), bundleID: "com.example.real")
            let apps = root.appending(component: "Applications", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: false)
            let link = apps.appending(component: "Linked.app")
            try FileManager.default.createSymbolicLink(
                at: link, withDestinationURL: privateDir.appending(component: "Real.app"))
            try setPermissions(0o000, of: privateDir)
            defer { try? setPermissions(0o755, of: privateDir) }

            let result = AppInventory.scan(directories: [apps])

            #expect(result.apps.isEmpty)
            let issue = try #require(result.issues.onlyElement)
            #expect(issue.url == link)
            #expect(issue.kind == .permissionDenied)
            #expect(!result.isComplete)
        }
    }

    /// An iOS wrapper that cannot be read reports the permission error, not a missing Mac Info.plist.
    @Test(.disabled(if: geteuid() == 0, "Root can read directories with permissions 000."))
    func unreadableWrapperIsPermissionGap() throws {
        try withTemporaryDirectory { root in
            let app = root.appending(component: "Wrapped.app", directoryHint: .isDirectory)
            let wrapper = app.appending(component: "Wrapper", directoryHint: .isDirectory)
            try writeInfoPlist(
                in: wrapper.appending(component: "Real.app", directoryHint: .isDirectory),
                bundleID: "com.example.wrapped")
            try FileManager.default.createSymbolicLink(
                atPath: app.appending(component: "WrappedBundle").path(percentEncoded: false),
                withDestinationPath: "Wrapper/Real.app")
            try setPermissions(0o000, of: wrapper)
            defer { try? setPermissions(0o755, of: wrapper) }

            let result = AppInventory.scan(directories: [root])

            #expect(result.apps.isEmpty)
            let issue = try #require(result.issues.onlyElement)
            #expect(issue.url == app)
            #expect(issue.kind == .permissionDenied)
            #expect(!result.isComplete)
        }
    }
}

private func writeInfoPlist(in directory: URL, bundleID: String) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let data = try PropertyListSerialization.data(
        fromPropertyList: ["CFBundleIdentifier": bundleID], format: .xml, options: 0)
    try data.write(to: directory.appending(component: "Info.plist"))
}

private func writeApp(at url: URL, bundleID: String?) throws {
    let contents = url.appending(component: "Contents", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let info = bundleID.map { ["CFBundleIdentifier": $0] } ?? [:]
    let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try data.write(to: contents.appending(component: "Info.plist"))
}
