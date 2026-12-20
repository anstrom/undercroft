import Darwin
import Foundation
import UndercroftCore

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(status)
}

let home = FileManager.default.homeDirectoryForCurrentUser
switch CLIReport.parse(Array(CommandLine.arguments.dropFirst())) {
case .success(.help):
    print(CLIReport.help)
case .success(.version):
    print(CLIReport.version)
case .success(.leftovers):
    let roots = AppInventory.defaultDirectories
    let inventory = AppInventory.scan(directories: roots)
    let library = home.appending(component: "Library", directoryHint: .isDirectory)
    let report = LeftoverFinder(libraryRoot: library, inventory: inventory).scan()
    print(CLIReport.leftovers(report, searchedRoots: roots, home: home, inventoryIssues: inventory.issues))
case .success(.hogs):
    do {
        let rules = try RuleSet.bundled()
        let evaluator = RuleEvaluator(home: home)
        var issues: [ScanIssue] = []
        let results = rules.map { rule in
            let (matches, ruleIssues) = evaluator.matches(rule)
            issues += ruleIssues
            return (rule, matches)
        }
        print(CLIReport.hogs(results, issues: issues, home: home))
    } catch {
        fail(CLIReport.ruleLoadingError(error), status: 1)
    }
case .failure(let error):
    fail(CLIReport.message(for: error), status: 2)
}
