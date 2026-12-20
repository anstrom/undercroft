import Darwin
import Foundation

public struct RuleMatch: Sendable {
    public let ruleID: String
    public let target: RuleTarget
    public let url: URL
    public let size: SizeEstimate

    public init(ruleID: String, target: RuleTarget, url: URL, size: SizeEstimate) {
        self.ruleID = ruleID
        self.target = target
        self.url = url
        self.size = size
    }
}

/// Finds and measures the locations a rule describes. Read-only.
public struct RuleEvaluator: Sendable {
    public let home: URL

    public init(home: URL) {
        self.home = home
    }

    /// The existing locations of every target of `rule`, with their sizes. Missing locations are
    /// not an error. Symbolic links are not followed (also not on the way to a location), invalid
    /// paths are reported, and Apple data is never returned.
    public func matches(_ rule: Rule) -> ([RuleMatch], [ScanIssue]) {
        var matches: [RuleMatch] = []
        var issues: [ScanIssue] = []
        let resolvedHome = home.resolvingSymlinksInPath().standardizedFileURL
        for target in rule.targets {
            guard RuleSet.validate(path: target.path) else {
                issues.append(ScanIssue(
                    url: home, kind: .other, operation: "validate", message: "Invalid rule path: \(target.path)"))
                continue
            }
            let (urls, targetIssues) = resolve(target.path, resolvedHome: resolvedHome)
            issues.append(contentsOf: targetIssues)
            for url in urls where isAllowed(url, resolvedHome: resolvedHome) {
                let (size, sizeIssues) = DiskUsage.estimate(url)
                issues.append(contentsOf: sizeIssues)
                matches.append(RuleMatch(ruleID: rule.id, target: target, url: url, size: size))
            }
        }
        return (matches, issues)
    }

    /// Not Apple data, also after resolving links, and inside the home folder.
    private func isAllowed(_ url: URL, resolvedHome: URL, allowHome: Bool = false) -> Bool {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard !AppleData.isProtected(path: url), !AppleData.isProtected(path: resolved) else { return false }
        let home = resolvedHome.pathComponents
        return resolved.pathComponents.count > home.count - (allowHome ? 1 : 0) && Array(resolved.pathComponents.prefix(home.count)) == home
    }

    private func resolve(_ path: String, resolvedHome: URL) -> ([URL], [ScanIssue]) {
        var components = RuleSet.components(of: String(path.dropFirst(2))).filter { !$0.isEmpty }
        guard let last = components.popLast() else { return ([], []) }

        // Walk the folders on the way, so a link cannot lead out of the home folder.
        var parent = home
        for component in components {
            parent = parent.appending(component: component, directoryHint: .isDirectory)
            switch inspect(parent) {
            case .directoryOrFile: continue
            case .missing: return ([], [])
            case .link: return ([], [linkIssue(parent)])
            case .failed(let issue): return ([], [issue])
            }
        }

        guard last.contains("*") else {
            return check(parent.appending(component: last))
        }

        // Check where the parent really is before listing it.
        let resolvedParent = parent.resolvingSymlinksInPath().standardizedFileURL
        guard isAllowed(resolvedParent, resolvedHome: resolvedHome, allowHome: true) else {
            return ([], [ScanIssue(
                url: parent, kind: .other, operation: "list", message: "Folder is protected or outside the home folder.")])
        }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: parent.path(percentEncoded: false))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return ([], [])
        } catch {
            return ([], [ScanIssue(
                url: parent, kind: ScanIssue.kind(of: error), operation: "list", message: error.localizedDescription)])
        }
        var urls: [URL] = []
        var issues: [ScanIssue] = []
        for name in names.sorted() where fnmatch(last, name, 0) == 0 {
            // Hidden entries only match a pattern that starts with a literal dot.
            if name.utf8.first == 0x2E && last.utf8.first != 0x2E { continue }
            let (found, foundIssues) = check(parent.appending(component: name))
            urls.append(contentsOf: found)
            issues.append(contentsOf: foundIssues)
        }
        return (urls, issues)
    }

    private enum Inspection {
        case directoryOrFile, missing, link
        case failed(ScanIssue)
    }

    private func inspect(_ url: URL) -> Inspection {
        var info = stat()
        // A trailing slash would make lstat follow a final symbolic link.
        var path = url.path(percentEncoded: false)
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        guard lstat(path, &info) == 0 else {
            let code = errno
            if code == ENOENT || code == ENOTDIR { return .missing }
            return .failed(ScanIssue(
                url: url, kind: ScanIssue.kind(ofErrno: code), operation: "list", message: String(cString: strerror(code))))
        }
        return info.st_mode & S_IFMT == S_IFLNK ? .link : .directoryOrFile
    }

    private func linkIssue(_ url: URL) -> ScanIssue {
        ScanIssue(url: url, kind: .symlinkSkipped, operation: "list", message: "Symbolic link not followed.")
    }

    /// `url` if it exists and is not a symbolic link, else nothing (and an issue where it matters).
    private func check(_ url: URL) -> ([URL], [ScanIssue]) {
        switch inspect(url) {
        case .directoryOrFile: return ([url], [])
        case .missing: return ([], [])
        case .link: return ([], [linkIssue(url)])
        case .failed(let issue): return ([], [issue])
        }
    }
}
