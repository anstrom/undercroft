/// The kind of ownership an item has, without the identifier it was matched on.
///
/// Declared in display order: the least certain owner first, the items most worth a look.
public enum OwnershipCategory: Int, CaseIterable, Comparable, Sendable {
    case noAppFound, sameVendor, sharedContainer, launchItem, belongsToApp

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .noAppFound: "No app found in scanned locations"
        case .sameVendor: "Same vendor as an installed app"
        case .sharedContainer: "Shared container"
        case .launchItem: "Login/background item"
        case .belongsToApp: "Belongs to installed apps"
        }
    }
}

/// The items of one ownership category.
public struct LeftoverGroup: Sendable {
    public let category: OwnershipCategory
    /// In the order they were given (the report's order: largest first).
    public let items: [LibraryItem]

    public var title: String { category.title }
    /// The group's estimated size; `≥` when any item could not be fully measured.
    public var total: String { CLIReport.total(items.map(\.size)) }
}

/// Groups leftover items by ownership for display.
public enum LeftoverGrouping {
    public static func category(of ownership: Ownership) -> OwnershipCategory {
        switch ownership {
        case .noAppFound: .noAppFound
        case .relatedVendor: .sameVendor
        case .shared: .sharedContainer
        case .launchItem: .launchItem
        case .matched: .belongsToApp
        }
    }

    /// One group per category that has items, in `OwnershipCategory` order.
    public static func groups(_ items: [LibraryItem]) -> [LeftoverGroup] {
        let byCategory = Dictionary(grouping: items) { category(of: $0.ownership) }
        return OwnershipCategory.allCases.compactMap { category in
            byCategory[category].map { LeftoverGroup(category: category, items: $0) }
        }
    }

    /// The estimated total of all app data in the report, including data of installed apps;
    /// `≥` when an item or folder could not be fully read. Skipped symbolic links are not a gap.
    public static func total(of report: LeftoverReport) -> String {
        total(report.items, in: report)
    }

    /// The estimated total of the items with no app found; `≥` when an item or folder could not be
    /// fully read, since an unreadable folder may hide more of them.
    public static func noAppFoundTotal(of report: LeftoverReport) -> String {
        total(report.items.filter { category(of: $0.ownership) == .noAppFound }, in: report)
    }

    private static func total(_ items: [LibraryItem], in report: LeftoverReport) -> String {
        var sizes = items.map(\.size)
        if report.issues.contains(where: \.leavesGap) {
            sizes.append(SizeEstimate(bytes: 0, complete: false))
        }
        return CLIReport.total(sizes)
    }
}
