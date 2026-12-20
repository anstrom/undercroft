import Foundation

/// A location where a scan could not collect all expected information.
public struct ScanIssue: Sendable, Equatable {
    public let url: URL
    public let operation: String
    public let message: String

    public init(url: URL, operation: String, message: String) {
        self.url = url
        self.operation = operation
        self.message = message
    }
}
