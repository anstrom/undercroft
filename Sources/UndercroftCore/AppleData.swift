import Foundation

/// Recognises names that belong to Apple, which Undercroft never sizes or offers for removal.
public enum AppleData {
    /// Identifier namespaces that belong to Apple: `com.apple` and, for Shortcuts, `is.workflow`.
    static let namespaces = ["com.apple", "is.workflow"]

    /// Whether a single path component names Apple data, compared case-insensitively: it is an
    /// Apple namespace, or contains one as whole dot-separated labels (at the start, or after a
    /// `.`). That covers `com.apple.…`, `group.com.apple.…`, `groups.com.apple.…`,
    /// `systemgroup.com.apple.…`, `<TEAMID>.com.apple.…`, `<TEAMID>.group.com.apple.…` and
    /// `group.is.workflow.…`. Errs towards protecting: `my.com.apple.x` is protected too.
    public static func isProtected(_ component: String) -> Bool {
        let dotted = "." + component.lowercased() + "."
        return namespaces.contains { dotted.contains("." + $0 + ".") }
    }

    /// Whether any component of `path` (standardized) names Apple data, or `path` is `/System` or
    /// lies under it.
    public static func isProtected(path: URL) -> Bool {
        let components = path.standardizedFileURL.pathComponents
        if components.count >= 2, components[0] == "/",
           components[1].caseInsensitiveCompare("System") == .orderedSame {
            return true
        }
        return components.contains { isProtected($0) }
    }

    /// The leading team identifier (10 ASCII letters or digits followed by a dot), if any.
    /// Letters are accepted in either case so that Apple data is protected however it is spelled.
    static func teamIDPrefix(of component: String) -> Substring? {
        let labels = component.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard labels.count == 2, let first = labels.first, first.count == 10,
              first.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return nil }
        return first
    }
}
