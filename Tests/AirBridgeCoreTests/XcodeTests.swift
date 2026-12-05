import Foundation
import Testing

@testable import AirBridgeCore

struct XcodeTests {
    @Test func flagWinsOverFolderContent() throws {
        #expect(try Xcode.container(in: ["A.xcodeproj"], project: "B.xcodeproj", workspace: nil) == ["-project", "B.xcodeproj"])
    }

    @Test func workspaceWinsOverProject() throws {
        let entries = ["App.xcodeproj", "App.xcworkspace", "README.md"]
        #expect(try Xcode.container(in: entries, project: nil, workspace: nil) == ["-workspace", "App.xcworkspace"])
    }

    @Test func singleProjectIsUsed() throws {
        #expect(try Xcode.container(in: ["App.xcodeproj"], project: nil, workspace: nil) == ["-project", "App.xcodeproj"])
    }

    @Test(arguments: [[], ["A.xcodeproj", "B.xcodeproj"], ["A.xcworkspace", "B.xcworkspace"]])
    func noneOrSeveralFails(entries: [String]) {
        #expect(throws: Failure.self) { try Xcode.container(in: entries, project: nil, workspace: nil) }
    }

    @Test func readsSchemesOfProjectAndWorkspace() throws {
        #expect(try Xcode.schemes(fromList: Data(#"{"project": {"schemes": ["Hello"]}}"#.utf8)) == ["Hello"])
        #expect(try Xcode.schemes(fromList: Data(#"{"workspace": {"schemes": ["A", "B"]}}"#.utf8)) == ["A", "B"])
    }

    @Test func findsTheiOSAppAmongTargets() throws {
        let json = """
            [{"buildSettings": {"PRODUCT_TYPE": "com.apple.product-type.framework", "PLATFORM_NAME": "iphoneos",
                                "TARGET_BUILD_DIR": "/d/Debug-iphoneos", "FULL_PRODUCT_NAME": "Kit.framework"}},
             {"buildSettings": {"PRODUCT_TYPE": "com.apple.product-type.application", "PLATFORM_NAME": "iphoneos",
                                "TARGET_BUILD_DIR": "/d/Debug-iphoneos", "FULL_PRODUCT_NAME": "Hello.app"}}]
            """
        #expect(try Xcode.appPath(fromBuildSettings: Data(json.utf8)).path == "/d/Debug-iphoneos/Hello.app")
    }

    @Test func readsTheFirstUsableURLScheme() {
        let info: [String: Any] = ["CFBundleURLTypes": [
            ["CFBundleURLSchemes": ["bad scheme\"", "my-app"]],
            ["CFBundleURLSchemes": ["other"]],
        ]]
        #expect(Xcode.urlScheme(in: info) == "my-app")
        #expect(Xcode.urlScheme(in: [:]) == nil)
    }

    @Test func keepsEachErrorLineOnce() {
        let log = "note: x\n/a.swift:1:1: error: boom\n/a.swift:1:1: error: boom\nwarning: y\nerror: signing"
        #expect(Xcode.errorLines(inBuildLog: log) == "/a.swift:1:1: error: boom\nerror: signing")
    }

    @Test func findsTheAppInTheProcessList() {
        let app = BuiltApp(
            path: URL(fileURLWithPath: "/d/My App.app"), bundleId: "x", name: "My App", version: "1", executable: "My App")
        let running = #"{"result": {"runningProcesses": [{"executable": "file:///private/var/containers/Bundle/Application/1/My%20App.app/My%20App"}]}}"#
        let other = #"{"result": {"runningProcesses": [{"executable": "file:///usr/libexec/lockdownd"}]}}"#
        #expect(Direct.processList(Data(running.utf8), contains: app))
        #expect(!Direct.processList(Data(other.utf8), contains: app))
    }
}
