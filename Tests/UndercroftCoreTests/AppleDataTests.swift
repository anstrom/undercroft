import Foundation
import Testing
@testable import UndercroftCore

@Suite struct AppleDataTests {
    @Test(arguments: [
        "com.apple.Safari",
        "COM.APPLE.Safari.plist",
        "group.com.apple.notes",
        "Group.Com.Apple.notes",
        "ABCDE12345.com.apple.x",
        "UBF8T346G9.com.apple.MobileSMS",
        "abcde12345.COM.APPLE.x",
        "243LU875E5.groups.com.apple.podcasts",
        "systemgroup.com.apple.icloud.searchpartyd.sharedsettings.plist",
        "group.is.workflow.shortcuts",
        "group.is.workflow.my.app",
        "K36BKF7T3D.group.com.apple.configurator",
        "is.workflow.my.workflows",
        "com.apple",
        "my.com.apple.x",
        "ABCDE1234.com.apple.x",
        "ABCDE123456.com.apple.x",
        "ABCDE-1234.com.apple.x",
    ])
    func protectsAppleComponents(_ component: String) {
        #expect(AppleData.isProtected(component))
    }

    @Test(arguments: [
        "com.google.Chrome",
        "com.applemusic.fan",
        "org.apple.thing",
        "com.applesauce.app",
        "org.example.com.applex",
        "com.apple-fan.app",
        "mycom.apple.x",
        "com.example.workflow",
        "group.com.foo.Bar",
        "Apple",
        "",
    ])
    func allowsOtherComponents(_ component: String) {
        #expect(!AppleData.isProtected(component))
    }

    @Test(arguments: [
        "/System",
        "/System/Library/x",
        "/Users/a/Library/Caches/com.apple.Safari/x",
        "/Users/a/Library/Group Containers/group.com.apple.notes",
        "/Users/a/ABCDE12345.com.apple.x/Library",
        "/Users/a/Library/Caches/../Caches/com.apple.Safari",
        "/Users/a/Library/Group Containers/243LU875E5.groups.com.apple.podcasts/x",
        "/Users/a/Library/Group Containers/group.is.workflow.shortcuts",
    ])
    func protectsApplePaths(_ path: String) {
        #expect(AppleData.isProtected(path: URL(filePath: path)))
    }

    @Test(arguments: [
        "/Users/a/Library/Caches/com.google.Chrome/x",
        "/Users/a/System/x",
        "/SystemFoo/x",
        "/",
    ])
    func allowsOtherPaths(_ path: String) {
        #expect(!AppleData.isProtected(path: URL(filePath: path)))
    }
}
