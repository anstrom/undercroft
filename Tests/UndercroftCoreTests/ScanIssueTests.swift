import Darwin
import Foundation
import Testing
import UndercroftCore

struct ScanIssueTests {
    @Test func permissionErrorsArePermissionDenied() {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        let errors: [any Error] = [
            CocoaError(.fileReadNoPermission),
            NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)),
            NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)),
            NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadUnknown.rawValue,
                    userInfo: [NSUnderlyingErrorKey: underlying]),
        ]
        for error in errors {
            #expect(ScanIssue.kind(of: error) == .permissionDenied)
        }
        #expect(ScanIssue.kind(ofErrno: EACCES) == .permissionDenied)
        #expect(ScanIssue.kind(ofErrno: EPERM) == .permissionDenied)
    }

    @Test func otherErrorsAreOther() {
        #expect(ScanIssue.kind(of: CocoaError(.fileReadCorruptFile)) == .other)
        #expect(ScanIssue.kind(of: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))) == .other)
        #expect(ScanIssue.kind(ofErrno: EIO) == .other)
    }

    @Test func onlyUnreadableLocationsLeaveGaps() {
        let url = URL(filePath: "/fixture")
        let issue = { (kind: ScanIssue.Kind) in ScanIssue(url: url, kind: kind, operation: "list", message: "x") }
        #expect(issue(.permissionDenied).leavesGap)
        #expect(issue(.other).leavesGap)
        #expect(!issue(.symlinkSkipped).leavesGap)
        #expect(!issue(.missingBundleIdentifier).leavesGap)
    }
}
