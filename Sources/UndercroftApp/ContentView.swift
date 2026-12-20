import AppKit
import SwiftUI
import UndercroftCore

struct ContentView: View {
    /// Owned by the app; views observe it through Observation.
    let model: ScanModel

    var body: some View {
        VStack(spacing: 0) {
            if let result = model.result {
                ResultsView(result: result)
            } else {
                ContentUnavailableView {
                    Label("No scan yet", systemImage: "folder.badge.questionmark")
                } description: {
                    Text("Scan to see the data apps keep in ~/Library. Scanning only reads; nothing is changed.")
                } actions: {
                    Button("Scan") { model.scan() }
                        .disabled(model.isScanning)
                }
            }
            Divider()
            Text("Undercroft v0.1 only shows what's there; it doesn't remove anything.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(8)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.isScanning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Button("Scan") {}.disabled(true)
                    }
                } else {
                    Button("Scan", systemImage: "magnifyingglass") { model.scan() }
                        .labelStyle(.titleAndIcon)
                }
            }
        }
    }
}

private struct ResultsView: View {
    let result: ScanResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if result.isIncomplete || !result.issueSummary.skipped.isEmpty {
                IssuesBanner(result: result)
            }
            TabView {
                VStack(alignment: .leading) {
                    Text("No app found: \(result.noAppFoundTotal)").font(.headline)
                    Text("All app data scanned: \(result.leftoversTotal), including data of installed apps. Sizes are estimates.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    LeftoversList(result: result)
                }
                .padding(8)
                .tabItem { Text("App data") }

                VStack(alignment: .leading) {
                    Text("Estimated total: \(result.hogsTotal)").font(.headline)
                    HogsList(result: result)
                }
                .padding(8)
                .tabItem { Text("Disk hogs") }
            }
        }
        .padding()
    }
}

private struct IssuesBanner: View {
    let result: ScanResult

    var body: some View {
        let summary = result.issueSummary
        VStack(alignment: .leading, spacing: 6) {
            if result.isIncomplete {
                Label("Some locations couldn't be read — results are incomplete.", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
            } else if let heading = summary.skippedHeading {
                Label(heading.dropLast() + " (symbolic links and apps without an identifier).", systemImage: "info.circle")
                    .font(.headline)
            }
            if !result.leftovers.inventoryComplete {
                Text("The app list is incomplete, so \"no app found\" may be wrong.")
            }
            if let error = result.ruleLoadingError {
                Text(error)
            }
            if !result.issues.isEmpty {
                DisclosureGroup("Details (\(result.issues.count))") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            IssueLines(heading: summary.gapsHeading, issues: summary.gaps)
                            IssueLines(heading: summary.skippedHeading, issues: summary.skipped)
                        }
                    }
                    .frame(maxHeight: 150)
                }
            }
            if summary.suggestsFullDiskAccess {
                Button("Open Full Disk Access Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct IssueLines: View {
    let heading: String?
    let issues: [ScanIssue]

    var body: some View {
        if let heading {
            Text(heading).font(.caption.bold())
            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                Text("\(issue.url.path(percentEncoded: false)) (\(issue.operation)): \(issue.message)")
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct LeftoversList: View {
    let result: ScanResult

    var body: some View {
        List {
            ForEach(result.groups, id: \.category) { group in
                Section {
                    ForEach(group.items, id: \.url) { item in
                        LeftoverRow(item: item)
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        Text(group.total).monospacedDigit()
                    }
                }
            }
            Section {
                Text("Searched for apps in: \(result.searchedRoots.map { $0.path(percentEncoded: false) }.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .overlay {
            if result.groups.isEmpty {
                Text("No app data found in the scanned folders.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct LeftoverRow: View {
    let item: UndercroftCore.LibraryItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent)
                Text("\(item.folder) · \(CLIReport.label(for: item.ownership))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(CLIReport.size(item.size)).monospacedDigit()
            ShowInFinderButton(url: item.url)
        }
        .help(item.url.path(percentEncoded: false))
        .contextMenu {
            Button("Show in Finder") { showInFinder(item.url) }
        }
    }
}

private struct HogsList: View {
    let result: ScanResult

    var body: some View {
        List {
            ForEach(result.hogs) { hog in
                Section {
                    Text(hog.rule.summary).foregroundStyle(.secondary)
                    if hog.matches.isEmpty {
                        Text("No matching locations.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(hog.matches, id: \.url) { match in
                        HogMatchRow(match: match)
                    }
                } header: {
                    HStack {
                        Text(hog.rule.name)
                        Spacer()
                        Text(CLIReport.total(hog.matches.map(\.size))).monospacedDigit()
                    }
                }
            }
        }
        .overlay {
            if result.hogs.isEmpty {
                Text("No disk-hog rules were loaded.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct HogMatchRow: View {
    let match: RuleMatch

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(match.url.lastPathComponent)
                Text(match.target.kind == .cache ? "cache" : "report only")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = match.target.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(CLIReport.size(match.size)).monospacedDigit()
            ShowInFinderButton(url: match.url)
        }
        .help(match.url.path(percentEncoded: false))
        .contextMenu {
            Button("Show in Finder") { showInFinder(match.url) }
        }
    }
}

private struct ShowInFinderButton: View {
    let url: URL

    var body: some View {
        Button {
            showInFinder(url)
        } label: {
            Image(systemName: "magnifyingglass.circle")
        }
        .buttonStyle(.borderless)
        .help("Show in Finder")
        .accessibilityLabel("Show in Finder")
    }
}

/// Reveals `url` in Finder. Read-only: selects the item, changes nothing.
@MainActor private func showInFinder(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
}
