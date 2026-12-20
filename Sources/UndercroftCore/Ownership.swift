/// Who a `~/Library` item most likely belongs to.
public enum Ownership: Equatable, Sendable {
    /// The item's identifier is, or extends, the bundle identifier of an installed app.
    case matched(bundleID: String)
    /// The item shares a vendor prefix (for example `com.google`) with an installed app, but no
    /// installed app matches it. Uncertain.
    case relatedVendor(String)
    /// No installed app matches the item's identifier.
    case noAppFound
    /// The item lives in `Group Containers`, which several apps of a vendor can share.
    case shared
    /// The item is a launch agent definition in `LaunchAgents`.
    case launchItem
}
