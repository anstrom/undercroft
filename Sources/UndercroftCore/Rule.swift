import Foundation

/// One entry of the disk-hog catalogue: an app or tool whose data takes up much space.
public struct Rule: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let id: String
    public let name: String
    public let summary: String
    public let targets: [RuleTarget]
    /// Bundle identifiers of apps that should be quit before the data is touched.
    public let quitApps: [String]?
    /// URL of the vendor documentation or observation that backs the locations listed here.
    public let source: String

    public init(
        schemaVersion: Int, id: String, name: String, summary: String, targets: [RuleTarget],
        quitApps: [String]?, source: String
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.summary = summary
        self.targets = targets
        self.quitApps = quitApps
        self.source = source
    }
}

public struct RuleTarget: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// The app recreates this data on its own.
        case cache
        /// Reported for information only; may hold data the user cares about.
        case reportOnly
    }

    /// Starts with `~/`; `*` is allowed in the last component only and is the only wildcard.
    public let path: String
    public let kind: Kind
    public let note: String?

    public init(path: String, kind: Kind, note: String?) {
        self.path = path
        self.kind = kind
        self.note = note
    }
}

public enum RuleError: Error, Equatable {
    /// The rule (id, or file name if the id could not be read) uses an unknown `schemaVersion`.
    case unsupportedVersion(String)
    /// The rule id and the offending path.
    case invalidPath(String, String)
    case duplicateID(String)
    /// The rule id and the name of its file without extension.
    case idMismatch(String, String)
    case missingSource(String)
    /// The rule id; `source` is not an absolute https URL with a host.
    case invalidSource(String)
}

public enum RuleSet {
    public static let currentVersion = 1

    /// Loads every `*.json` rule in `directory`, sorted by id. Other files are ignored.
    public static func load(from directory: URL) throws -> [Rule] {
        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "json" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var rules: [Rule] = []
        var seen: Set<String> = []
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            let data = try Data(contentsOf: file)
            // Check the version before decoding the rest, which later versions may change.
            struct Header: Decodable { let schemaVersion: Int }
            let header = try JSONDecoder().decode(Header.self, from: data)
            guard header.schemaVersion == currentVersion else { throw RuleError.unsupportedVersion(name) }
            let rule = try JSONDecoder().decode(Rule.self, from: data)
            guard rule.id == name else { throw RuleError.idMismatch(rule.id, name) }
            guard !rule.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RuleError.missingSource(rule.id)
            }
            // No repair by Foundation: the URL must read back exactly as written.
            guard rule.source.utf8.allSatisfy({ (0x21...0x7E).contains($0) }),
                  let sourceURL = URL(string: rule.source), sourceURL.absoluteString == rule.source,
                  sourceURL.scheme == "https", sourceURL.host(percentEncoded: false)?.isEmpty == false
            else { throw RuleError.invalidSource(rule.id) }
            for target in rule.targets where !validate(path: target.path) {
                throw RuleError.invalidPath(rule.id, target.path)
            }
            guard seen.insert(rule.id).inserted else { throw RuleError.duplicateID(rule.id) }
            rules.append(rule)
        }
        return rules.sorted { $0.id < $1.id }
    }

    /// The rules shipped with Undercroft.
    public static func bundled() throws -> [Rule] {
        guard let directory = Bundle.module.url(forResource: "Rules", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try load(from: directory)
    }

    /// Splits on the `/` byte, keeping empty components.
    static func components(of path: String) -> [String] {
        path.utf8.split(separator: 0x2F, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Whether `path` is an acceptable rule location: under `~/`, printable ASCII only, no empty,
    /// `.` or `..` components, `*` only in the last component and no other `fnmatch` syntax (`?`,
    /// `[`, `]`, `\`), no Apple data, and specific enough not to cover a whole home or library folder. That means at least three components below `~`, or two when the
    /// first is a hidden tool folder such as `~/.npm` and the last has no `*`.
    static func validate(path: String) -> Bool {
        // Printable ASCII only: Swift compares Strings by grapheme cluster, so a combining mark
        // after `/` or `.` would otherwise hide a separator or a `..` from the checks below.
        guard path.utf8.allSatisfy({ (0x20...0x7E).contains($0) }), path.hasPrefix("~/") else { return false }
        // `*` is the only supported wildcard; `fnmatch` would read these as pattern syntax.
        guard !path.utf8.contains(where: { [0x3F, 0x5B, 0x5D, 0x5C].contains($0) }) else { return false }
        let components = components(of: String(path.dropFirst(2)))
        guard !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
        guard !components.dropLast().contains(where: { $0.contains("*") }) else { return false }
        guard !components.contains(where: AppleData.isProtected) else { return false }
        if components.count >= 3 { return true }
        return components.count == 2 && components[0].utf8.first == 0x2E && components[0].utf8.count > 1
            && !components[1].contains("*")
    }
}
