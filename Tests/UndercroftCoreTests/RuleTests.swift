import Foundation
import Testing
@testable import UndercroftCore

@Suite struct RuleTests {
    private func ruleJSON(
        id: String = "demo", version: Int = 1,
        path: String = "~/Library/Caches/demo", source: String = "https://example.com/docs"
    ) -> String {
        """
        {"schemaVersion": \(version), "id": "\(id)", "name": "Demo", "summary": "Demo data.",
         "targets": [{"path": "\(path)", "kind": "cache"}], "source": "\(source)"}
        """
    }

    private func loadRule(_ json: String, fileName: String = "demo.json") throws -> [Rule] {
        var result: [Rule] = []
        try withTemporaryDirectory { dir in
            try Data(json.utf8).write(to: dir.appending(component: fileName))
            result = try RuleSet.load(from: dir)
        }
        return result
    }

    @Test func loadsBundledRules() throws {
        let rules = try RuleSet.bundled()
        #expect(rules.count == 6)
        #expect(Set(rules.map(\.id)).count == 6)
        #expect(rules.map(\.id) == rules.map(\.id).sorted())
        for rule in rules {
            #expect(rule.schemaVersion == RuleSet.currentVersion)
            #expect(!rule.targets.isEmpty)
            #expect(URL(string: rule.source)?.scheme == "https")
            for target in rule.targets {
                #expect(RuleSet.validate(path: target.path))
            }
        }
        let xcode = try #require(rules.first { $0.id == "xcode" })
        #expect(xcode.targets.contains { $0.path.hasSuffix("DerivedData") && $0.kind == .reportOnly })
        #expect(xcode.targets.contains { $0.path.hasSuffix("Archives") && $0.kind == .reportOnly })
        let docker = try #require(rules.first { $0.id == "docker" })
        #expect(!docker.targets.isEmpty)
        #expect(docker.targets.allSatisfy { $0.kind == .reportOnly })
    }

    @Test func loadsValidRuleFile() throws {
        let rules = try loadRule(ruleJSON())
        #expect(rules.map(\.id) == ["demo"])
        #expect(rules[0].targets[0].kind == .cache)
        #expect(rules[0].quitApps == nil)
    }

    @Test func rejectsBroadPath() throws {
        for path in ["~/*", "~/Documents", "~/Library/Caches", "/Library/Caches/foo/bar",
                     "~/Library/../Documents/x", "~/Library/*/foo", "~/Library//Caches/x",
                     "~/Library/./Caches/x", "~/Library/Caches/com.apple.Safari",
                     "~/.config", "~/.ssh/*", "~/Library/Caches/Foo*/bar"] {
            #expect(throws: RuleError.invalidPath("demo", path)) {
                try loadRule(ruleJSON(path: path))
            }
        }
    }

    /// `fnmatch` treats `?`, `[`, `]` and `\` as pattern syntax; only `*` is supported.
    @Test func rejectsWildcardsOtherThanStar() throws {
        for path in ["~/Library/Caches/x/a?.tmp", "~/Library/Caches/x/[ab].tmp", "~/Library/Caches/x/a].tmp",
                     "~/Library/Caches/x?/a"] {
            #expect(throws: RuleError.invalidPath("demo", path)) {
                try loadRule(ruleJSON(path: path))
            }
        }
        #expect(!RuleSet.validate(path: #"~/Library/Caches/x/a\*.tmp"#))
        #expect(!RuleSet.validate(path: #"~/Library/Caches/x\y/a"#))
    }

    @Test func acceptsGlobInLastComponent() throws {
        #expect(try loadRule(ruleJSON(path: "~/Library/Caches/x/*.tmp")).count == 1)
        #expect(try loadRule(ruleJSON(path: "~/.npm/_cacache")).count == 1)
    }

    @Test func rejectsUnknownVersion() throws {
        #expect(throws: RuleError.unsupportedVersion("demo")) {
            try loadRule(ruleJSON(version: 2))
        }
    }

    @Test func rejectsMismatchedFileName() throws {
        try withTemporaryDirectory { dir in
            try Data(ruleJSON().utf8).write(to: dir.appending(component: "demo.json"))
            try Data(ruleJSON().utf8).write(to: dir.appending(component: "other.json"))
            #expect(throws: RuleError.idMismatch("demo", "other")) {
                try RuleSet.load(from: dir)
            }
        }
    }

    @Test func rejectsControlCharactersInPath() {
        #expect(throws: RuleError.invalidPath("demo", "~/..\u{0}/..\u{0}/x")) {
            try loadRule(ruleJSON(path: "~/..\\u0000/..\\u0000/x"))
        }
        #expect(!RuleSet.validate(path: "~/Library/Caches/a\nb"))
        #expect(!RuleSet.validate(path: "~/Library/Caches/a\u{7F}b"))
    }

    @Test func rejectsNonASCIIPaths() {
        for path in ["~/Library/Caches/x/\u{301}y", "~/Library/Caches/x/.\u{301}y", "~/Library/.\u{301}./x",
                     "~/Library/Caches\u{301}/x/y", "~/Library/Caches/caf\u{E9}"] {
            #expect(!RuleSet.validate(path: path))
            #expect(throws: RuleError.self) { try loadRule(ruleJSON(path: path)) }
        }
    }

    @Test func rejectsSourcesFoundationWouldRepair() {
        for source in ["https://example.com/a b", "https://example.com/caf\u{E9}", "https://exa mple.com/"] {
            #expect(throws: RuleError.invalidSource("demo")) { try loadRule(ruleJSON(source: source)) }
        }
        #expect(throws: Never.self) { try loadRule(ruleJSON(source: "https://example.com/a%20b")) }
    }

    @Test func rejectsBadSources() {
        for source in ["not a url", "docs.example.com/x", "http://example.com/x", "https://", "ftp://example.com", "\\n"] {
            #expect(throws: RuleError.self) { try loadRule(ruleJSON(source: source)) }
        }
        #expect(throws: RuleError.invalidSource("demo")) { try loadRule(ruleJSON(source: "http://example.com/x")) }
    }

    @Test func rejectsMalformedAndEmptySource() throws {
        #expect(throws: DecodingError.self) { try loadRule("{ not json") }
        #expect(throws: RuleError.missingSource("demo")) { try loadRule(ruleJSON(source: "")) }
    }

    @Test func missingDirectoryThrows() {
        let missing = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        #expect(throws: (any Error).self) { try RuleSet.load(from: missing) }
    }

    @Test func ignoresNonJSONFiles() throws {
        try withTemporaryDirectory { dir in
            try Data("# readme".utf8).write(to: dir.appending(component: "README.md"))
            try Data(ruleJSON().utf8).write(to: dir.appending(component: "demo.json"))
            #expect(try RuleSet.load(from: dir).count == 1)
        }
    }
}

@Suite struct RuleEvaluatorTests {
    private func rule(_ paths: [(String, RuleTarget.Kind)]) -> Rule {
        Rule(
            schemaVersion: 1, id: "demo", name: "Demo", summary: "Demo.",
            targets: paths.map { RuleTarget(path: $0.0, kind: $0.1, note: nil) },
            quitApps: nil, source: "https://example.com")
    }

    @Test func expandsGlob() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: "a.tmp"), bytes: 10_000)
            try writeFile(at: dir.appending(component: "b.tmp"), bytes: 10_000)
            try writeFile(at: dir.appending(component: "c.dat"), bytes: 10_000)
            try writeFile(at: dir.appending(component: ".hidden.tmp"), bytes: 10_000)

            let (matches, issues) = RuleEvaluator(home: home)
                .matches(rule([("~/Library/Caches/x/*.tmp", .cache)]))

            #expect(matches.map { $0.url.lastPathComponent }.sorted() == ["a.tmp", "b.tmp"])
            #expect(matches.allSatisfy { $0.ruleID == "demo" && $0.target.kind == .cache && $0.size.bytes > 0 })
            #expect(issues.isEmpty)
        }
    }

    @Test func plainPathMatchesAndSizes() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: ".npm/_cacache")
            let file = dir.appending(component: "f.bin")
            try writeFile(at: file, bytes: 50_000)
            let (matches, issues) = RuleEvaluator(home: home).matches(rule([("~/.npm/_cacache", .cache)]))
            let match = try #require(matches.onlyElement)
            #expect(plainPath(match.url) == plainPath(dir))
            #expect(match.size == SizeEstimate(bytes: try allocatedSize(of: file), complete: true))
            #expect(issues.isEmpty)
        }
    }

    @Test func missingPathIsEmpty() throws {
        try withTemporaryDirectory { home in
            let (matches, issues) = RuleEvaluator(home: home).matches(rule([
                ("~/Library/Caches/none/deep", .cache), ("~/Library/Caches/none/*", .reportOnly),
            ]))
            #expect(matches.isEmpty)
            #expect(issues.isEmpty)
        }
    }

    @Test func hiddenEntriesMatchOnlyDotPatterns() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: ".h1"), bytes: 1_000)
            try writeFile(at: dir.appending(component: "v1"), bytes: 1_000)
            let evaluator = RuleEvaluator(home: home)
            let star = evaluator.matches(rule([("~/Library/Caches/x/*", .cache)])).0
            #expect(star.map { $0.url.lastPathComponent } == ["v1"])
            let dot = evaluator.matches(rule([("~/Library/Caches/x/.h*", .cache)])).0
            #expect(dot.map { $0.url.lastPathComponent } == [".h1"])
        }
    }

    @Test func unreadableParentIsReported() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: "a.tmp"), bytes: 1_000)
            try setPermissions(0o000, of: dir)
            defer { try? setPermissions(0o755, of: dir) }
            let (matches, issues) = RuleEvaluator(home: home).matches(rule([("~/Library/Caches/x/*.tmp", .cache)]))
            #expect(matches.isEmpty)
            let issue = try #require(issues.onlyElement)
            #expect(issue.operation == "list")
            #expect(issue.kind == .permissionDenied)
            #expect(plainPath(issue.url) == plainPath(dir))
        }
    }

    @Test func symlinkedMatchIsNotFollowed() throws {
        try withTemporaryDirectory { home in
            let target = home.appending(path: "elsewhere")
            try writeFile(at: target.appending(component: "big.bin"), bytes: 100_000)
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: "real.tmp"), bytes: 1_000)
            try FileManager.default.createSymbolicLink(
                at: dir.appending(component: "link.tmp"), withDestinationURL: target)
            let (matches, issues) = RuleEvaluator(home: home).matches(rule([("~/Library/Caches/x/*.tmp", .cache)]))
            #expect(matches.map { $0.url.lastPathComponent } == ["real.tmp"])
            let issue = try #require(issues.onlyElement)
            #expect(issue.operation == "list")
            #expect(issue.message == "Symbolic link not followed.")
            #expect(issue.kind == .symlinkSkipped)
            #expect(issue.url.lastPathComponent == "link.tmp")
        }
    }

    @Test func symlinkedPlainTargetIsNotFollowed() throws {
        try withTemporaryDirectory { home in
            let target = home.appending(path: "elsewhere")
            try writeFile(at: target.appending(component: "big.bin"), bytes: 100_000)
            try FileManager.default.createDirectory(
                at: home.appending(path: "Library/Caches"), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: home.appending(path: "Library/Caches/Homebrew"), withDestinationURL: target)
            let (matches, issues) = RuleEvaluator(home: home).matches(rule([("~/Library/Caches/Homebrew", .cache)]))
            #expect(matches.isEmpty)
            #expect(issues.onlyElement?.message == "Symbolic link not followed.")
            #expect(issues.onlyElement?.kind == .symlinkSkipped)
        }
    }

    @Test func neverReturnsAppleData() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(path: "com.apple.thing/a.bin"), bytes: 1_000)
            try writeFile(at: dir.appending(path: "mine/a.bin"), bytes: 1_000)
            let (matches, _) = RuleEvaluator(home: home).matches(rule([("~/Library/Caches/x/*", .cache)]))
            #expect(matches.map { $0.url.lastPathComponent } == ["mine"])
        }
    }

    private func countingIssues(_ home: URL, _ target: String) -> ([RuleMatch], [ScanIssue]) {
        RuleEvaluator(home: home).matches(rule([(target, .cache)]))
    }

    @Test func invalidPathInDirectRuleIsReported() throws {
        try withTemporaryDirectory { home in
            try writeFile(at: home.appending(component: "x/a.bin"), bytes: 1_000)
            let (matches, issues) = countingIssues(home, "~/../x")
            #expect(matches.isEmpty)
            #expect(issues.onlyElement?.operation == "validate")
            for path in ["~/Library/Caches/a\nb/c", "~/Library/Caches/a\u{0}b/c", "~/Library/\u{301}./x",
                         "~/Library/Caches/x/.\u{301}y", "~/Library/Caches/x/\u{301}y"] {
                let (m, i) = countingIssues(home, path)
                #expect(m.isEmpty)
                #expect(i.onlyElement?.operation == "validate")
            }
        }
    }

    @Test func combiningMarkAfterDotIsNotHiddenOrMatchedByStar() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: ".\u{301}x"), bytes: 1_000)
            try writeFile(at: dir.appending(component: "v1"), bytes: 1_000)
            let (matches, _) = countingIssues(home, "~/Library/Caches/x/*")
            #expect(matches.map { $0.url.lastPathComponent } == ["v1"])
        }
    }

    @Test func protectedResolvedParentIsNotListed() throws {
        try withTemporaryDirectory { home in
            // Home itself reached through a link whose real folder is Apple data.
            let real = home.appending(path: "com.apple.real/home")
            try writeFile(at: real.appending(path: "Library/Caches/x/a.tmp"), bytes: 1_000)
            let linkedHome = home.appending(component: "linked")
            try FileManager.default.createSymbolicLink(at: linkedHome, withDestinationURL: real)
            let (matches, issues) = countingIssues(linkedHome, "~/Library/Caches/x/*.tmp")
            #expect(matches.isEmpty)
            // Only the check that runs before listing reports this; filtering afterwards would not.
            #expect(issues.onlyElement?.message == "Folder is protected or outside the home folder.")
            #expect(issues.onlyElement?.operation == "list")
        }
    }

    @Test func linkedAncestorOfLiteralTargetIsNotFollowed() throws {
        try withTemporaryDirectory { home in
            let apple = home.appending(path: "elsewhere/com.apple.x")
            try writeFile(at: apple.appending(path: "_cacache/f.bin"), bytes: 10_000)
            let outside = home.deletingLastPathComponent().appending(path: "outside-\(UUID().uuidString)")
            try writeFile(at: outside.appending(path: "Caches/f.bin"), bytes: 10_000)
            defer { try? FileManager.default.removeItem(at: outside) }
            try FileManager.default.createSymbolicLink(at: home.appending(component: ".npm"), withDestinationURL: apple)
            try FileManager.default.createDirectory(at: home.appending(component: "Library"), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: home.appending(path: "Library/Foo"), withDestinationURL: outside)

            let (m1, i1) = countingIssues(home, "~/.npm/_cacache")
            #expect(m1.isEmpty)
            #expect(i1.onlyElement?.message == "Symbolic link not followed.")
            #expect(i1.onlyElement?.url.lastPathComponent == ".npm")

            let (m2, i2) = countingIssues(home, "~/Library/Foo/Caches")
            #expect(m2.isEmpty)
            #expect(i2.onlyElement?.operation == "list")
            #expect(i2.onlyElement?.url.lastPathComponent == "Foo")
        }
    }

    @Test func linkedAncestorOfGlobTargetIsNotFollowed() throws {
        try withTemporaryDirectory { home in
            let apple = home.appending(path: "elsewhere/com.apple.x")
            try writeFile(at: apple.appending(path: "a.tmp"), bytes: 10_000)
            let outside = home.deletingLastPathComponent().appending(path: "outside-\(UUID().uuidString)")
            try writeFile(at: outside.appending(path: "a.tmp"), bytes: 10_000)
            defer { try? FileManager.default.removeItem(at: outside) }
            let caches = home.appending(path: "Library/Caches")
            try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: caches.appending(component: "viaApple"), withDestinationURL: apple)
            try FileManager.default.createSymbolicLink(at: caches.appending(component: "viaOut"), withDestinationURL: outside)

            for name in ["viaApple", "viaOut"] {
                let (matches, issues) = countingIssues(home, "~/Library/Caches/\(name)/*.tmp")
                #expect(matches.isEmpty)
                #expect(issues.onlyElement?.message == "Symbolic link not followed.")
                #expect(issues.onlyElement?.url.lastPathComponent == name)
            }
        }
    }

    @Test func escapedDotDoesNotMatchHiddenEntries() throws {
        try withTemporaryDirectory { home in
            let dir = home.appending(path: "Library/Caches/x")
            try writeFile(at: dir.appending(component: ".test"), bytes: 1_000)
            let (matches, _) = countingIssues(home, "~/Library/Caches/x/\\.*")
            #expect(matches.isEmpty)
            #expect(countingIssues(home, "~/Library/Caches/x/.te*").0.count == 1)
        }
    }
}
