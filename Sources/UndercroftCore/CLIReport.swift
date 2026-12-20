import Foundation

public enum CLIReport {
    public enum Command: Equatable, Sendable {
        case leftovers, hogs, help, version
    }

    public enum UsageError: Error, Equatable, Sendable {
        case invalidArguments, removalUnavailable
    }

    public static let usage = "Usage: undercroft leftovers | hogs | --help | --version"
    public static let help = """
        \(usage)

          leftovers   Report app data in ~/Library, its likely owner, and what has no app.
          hogs        Report disk usage for known apps and tools.
          --help, -h  Show this help.
          --version   Show the version.
        """

    public static let version = "undercroft \(Undercroft.version)"

    public static func parse(_ args: [String]) -> Result<Command, UsageError> {
        if args.contains(where: { $0 == "--apply" || $0.hasPrefix("--apply=") }) {
            return .failure(.removalUnavailable)
        }
        switch args {
        case [], ["--help"], ["-h"], ["help"]: return .success(.help)
        case ["--version"]: return .success(.version)
        case ["leftovers"]: return .success(.leftovers)
        case ["hogs"]: return .success(.hogs)
        default: return .failure(.invalidArguments)
        }
    }

    public static func message(for error: UsageError) -> String {
        switch error {
        case .invalidArguments: usage
        case .removalUnavailable: "Removal is not available in v0.1 (scan-only)."
        }
    }

    public static func label(for ownership: Ownership) -> String {
        switch ownership {
        case .matched(let bundleID): "belongs to \(bundleID)"
        case .relatedVendor(let prefix): "same vendor as an installed app (\(prefix))"
        case .noAppFound: "no app found in scanned locations"
        case .shared: "shared container"
        case .launchItem: "login/background item"
        }
    }

    public static func total(_ sizes: [SizeEstimate]) -> String {
        format(SizeEstimate(bytes: sizes.reduce(0) { $0 + $1.bytes }, complete: sizes.allSatisfy(\.complete)))
    }

    public static func leftovers(
        _ report: LeftoverReport, searchedRoots: [URL], home: URL, inventoryIssues: [ScanIssue] = []
    ) -> String {
        let items = report.items.sorted { lhs, rhs in
            if lhs.size.bytes != rhs.size.bytes { return lhs.size.bytes > rhs.size.bytes }
            return lhs.url.path(percentEncoded: false) < rhs.url.path(percentEncoded: false)
        }
        var lines = [
            "No app found: \(LeftoverGrouping.noAppFoundTotal(of: report))",
            "All app data scanned: \(LeftoverGrouping.total(of: report)), including data of installed apps",
            "Sizes are estimates; ≥ means part could not be read.",
            "",
        ]
        lines += items.map { item in
            "\(size(item.size))\t\(label(for: item.ownership))\t\(path(item.url, home: home))"
        }
        lines.append("")
        lines.append("Searched for apps in: \(searchedRoots.map { path($0, home: home) }.joined(separator: ", "))")
        if !report.inventoryComplete {
            lines.append("The app list is incomplete, so \"no app found\" may be wrong.")
        }
        lines += issueLines(inventoryIssues + report.issues, home: home)
        lines += ["", footer]
        return lines.joined(separator: "\n")
    }

    public static func hogs(_ results: [(Rule, [RuleMatch])], issues: [ScanIssue], home: URL) -> String {
        var lines: [String] = []
        for (rule, matches) in results {
            lines += [rule.name, rule.summary]
            if matches.isEmpty {
                lines.append("  No matching locations.")
            }
            for match in matches {
                let kind = match.target.kind == .cache ? "cache" : "report only"
                lines.append("  \(size(match.size))\t\(kind)\t\(path(match.url, home: home))")
                if let note = match.target.note {
                    lines.append("    \(note)")
                }
            }
            if matches.contains(where: { $0.target.kind == .cache }), let apps = rule.quitApps, !apps.isEmpty {
                lines.append("  Close \(apps.joined(separator: ", ")) before clearing (clearing is planned for v0.2).")
            }
            lines += ["  Source: \(rule.source)", ""]
        }
        lines += issueLines(issues, home: home)
        if !issues.isEmpty { lines.append("") }
        lines.append(footer)
        return lines.joined(separator: "\n")
    }

    static let footer = "Undercroft v0.1 only reports; it does not remove anything."

    public static func ruleLoadingError(_ error: any Error) -> String {
        "Could not load bundled rules: \(error.localizedDescription)"
    }

    /// One item's size: `size unknown` when nothing of it could be measured, `≥` when only part.
    public static func size(_ estimate: SizeEstimate) -> String {
        estimate.bytes == 0 && !estimate.complete ? "size unknown" : format(estimate)
    }

    private static func format(_ size: SizeEstimate) -> String {
        let bytes = ByteCountFormatter.string(fromByteCount: size.bytes, countStyle: .file)
        return size.complete ? bytes : "≥ \(bytes)"
    }

    private static func path(_ url: URL, home: URL) -> String {
        let components = url.pathComponents
        let homeComponents = home.pathComponents
        guard components.starts(with: homeComponents) else {
            let path = url.path(percentEncoded: false)
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        return (["~"] + components.dropFirst(homeComponents.count)).joined(separator: "/")
    }

    /// Locations that could not be fully scanned, then skipped items, then the Full Disk Access
    /// hint when access was refused somewhere.
    private static func issueLines(_ issues: [ScanIssue], home: URL) -> [String] {
        let summary = IssueSummary(issues)
        let line = { (issue: ScanIssue) in "  \(path(issue.url, home: home)) (\(issue.operation)): \(issue.message)" }
        var lines: [String] = []
        if let heading = summary.gapsHeading { lines += [heading] + summary.gaps.map(line) }
        if let heading = summary.skippedHeading { lines += [heading] + summary.skipped.map(line) }
        if summary.suggestsFullDiskAccess {
            lines.append("Grant Full Disk Access to your terminal app in System Settings › Privacy & Security to scan everything.")
        }
        return lines
    }
}
