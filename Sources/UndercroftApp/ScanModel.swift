import Foundation
import Observation
import UndercroftCore

/// One disk-hog rule with the locations found for it.
struct HogResult: Identifiable, Sendable {
    let rule: Rule
    let matches: [RuleMatch]
    var id: String { rule.id }
}

/// Everything one scan found. Read-only data; nothing here changes the disk.
struct ScanResult: Sendable {
    let searchedRoots: [URL]
    let inventoryIssues: [ScanIssue]
    let leftovers: LeftoverReport
    let hogs: [HogResult]
    let hogIssues: [ScanIssue]
    /// Set when the bundled rules could not be loaded, so the disk-hog list is missing.
    let ruleLoadingError: String?

    var groups: [LeftoverGroup] { LeftoverGrouping.groups(leftovers.items) }
    var leftoversTotal: String { LeftoverGrouping.total(of: leftovers) }
    var noAppFoundTotal: String { LeftoverGrouping.noAppFoundTotal(of: leftovers) }

    var hogsTotal: String {
        var sizes = hogs.flatMap { $0.matches.map(\.size) }
        if hogIssues.contains(where: \.leavesGap) || ruleLoadingError != nil {
            sizes.append(SizeEstimate(bytes: 0, complete: false))
        }
        return CLIReport.total(sizes)
    }

    /// Every issue from all parts of the scan.
    var issues: [ScanIssue] { inventoryIssues + leftovers.issues + hogIssues }
    var issueSummary: IssueSummary { IssueSummary(issues) }

    /// Part of what should have been scanned is missing.
    var isIncomplete: Bool { !issueSummary.gaps.isEmpty || !leftovers.inventoryComplete || ruleLoadingError != nil }
}

/// Runs scans off the main actor and publishes the latest result.
@MainActor @Observable final class ScanModel {
    private(set) var isScanning = false
    private(set) var result: ScanResult?

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        let home = FileManager.default.homeDirectoryForCurrentUser
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Self.runScan(home: home, appDirectories: AppInventory.defaultDirectories)
            }.value
            self.result = result
            self.isScanning = false
        }
    }

    nonisolated static func runScan(home: URL, appDirectories: [URL]) -> ScanResult {
        let inventory = AppInventory.scan(directories: appDirectories)
        let library = home.appending(component: "Library", directoryHint: .isDirectory)
        let leftovers = LeftoverFinder(libraryRoot: library, inventory: inventory).scan()

        var hogs: [HogResult] = []
        var hogIssues: [ScanIssue] = []
        var ruleLoadingError: String?
        do {
            let evaluator = RuleEvaluator(home: home)
            for rule in try RuleSet.bundled() {
                let (matches, issues) = evaluator.matches(rule)
                hogs.append(HogResult(rule: rule, matches: matches))
                hogIssues += issues
            }
        } catch {
            ruleLoadingError = CLIReport.ruleLoadingError(error)
        }

        return ScanResult(
            searchedRoots: appDirectories, inventoryIssues: inventory.issues,
            leftovers: leftovers, hogs: hogs, hogIssues: hogIssues, ruleLoadingError: ruleLoadingError)
    }
}
