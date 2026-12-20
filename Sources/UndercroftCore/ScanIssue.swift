import Darwin
import Foundation

/// A location where a scan could not collect all expected information.
public struct ScanIssue: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The system refused access (for example without Full Disk Access).
        case permissionDenied
        /// A symbolic link that was not followed, or that does not lead to an app bundle. Skipping
        /// links is deliberate, so this leaves no gap in the results.
        case symlinkSkipped
        /// An app bundle whose Info.plist has no `CFBundleIdentifier`. Such an app cannot own
        /// identifier-named data, so this leaves no gap in the app list.
        case missingBundleIdentifier
        /// Anything else that could not be read or was not scanned.
        case other
    }

    public let url: URL
    public let kind: Kind
    public let operation: String
    public let message: String

    public init(url: URL, kind: Kind, operation: String, message: String) {
        self.url = url
        self.kind = kind
        self.operation = operation
        self.message = message
    }

    /// Whether part of what the scan should have seen is missing, so totals are lower bounds and
    /// "no app found" may be wrong.
    public var leavesGap: Bool {
        switch kind {
        case .permissionDenied, .other: true
        case .symlinkSkipped, .missingBundleIdentifier: false
        }
    }

    /// `permissionDenied` for a refused read (`EACCES`, `EPERM`, or Cocoa's no-permission
    /// errors, also when wrapped), else `other`.
    public static func kind(of error: any Error) -> Kind {
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain where error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError:
            return .permissionDenied
        case NSPOSIXErrorDomain where error.code == Int(EACCES) || error.code == Int(EPERM):
            return .permissionDenied
        default:
            if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                return kind(of: underlying)
            }
            return .other
        }
    }

    /// `permissionDenied` for `EACCES` and `EPERM`, else `other`.
    public static func kind(ofErrno code: Int32) -> Kind {
        code == EACCES || code == EPERM ? .permissionDenied : .other
    }
}
