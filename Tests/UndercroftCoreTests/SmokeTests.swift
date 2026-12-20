import Testing
@testable import UndercroftCore

@Suite struct SmokeTests {
    @Test func versionIsSet() {
        #expect(!Undercroft.version.isEmpty)
    }
}
