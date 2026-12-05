import Foundation
import Testing

@testable import AirBridgeCore

struct ArgumentsTests {
    @Test func parsesCommandOptionsAndFlags() throws {
        let arguments = try Arguments(["run", "--scheme", "Hello", "--json"])
        #expect(arguments.command == "run")
        #expect(arguments.options == ["scheme": "Hello"])
        #expect(arguments.flags == ["json"])
    }

    @Test func wordsAfterTheSeparatorGoToXcodebuild() throws {
        let arguments = try Arguments(["run", "--scheme", "App", "--", "-skipMacroValidation", "--json"])
        #expect(arguments.options == ["scheme": "App"])
        #expect(arguments.flags.isEmpty)
        #expect(arguments.passthrough == ["-skipMacroValidation", "--json"])

        let request = BuildRequest(container: ["-project", "A.xcodeproj"], scheme: "App", configuration: "Debug", extra: arguments.passthrough)
        #expect(request.arguments.suffix(2) == ["-skipMacroValidation", "--json"])
    }

    @Test func noArgumentsMeansHelp() throws {
        #expect(try Arguments([]).command == "help")
    }

    @Test(arguments: [["run", "--nope"], ["run", "--scheme"], ["run", "stray"]])
    func rejectsBadInput(raw: [String]) {
        #expect(throws: Failure.self) { try Arguments(raw) }
    }
}

struct DevicesTests {
    static func device(_ name: String, udid: String, state: String, last: Double) -> Device {
        Device(name: name, udid: udid, osVersion: "27.2", developerMode: true, state: state, lastConnection: last)
    }

    let old = device("Doomile", udid: "A", state: "unavailable", last: 100)
    let current = device("Doomile", udid: "B", state: "unavailable", last: 200)
    let other = device("iPad", udid: "C", state: "connected", last: 50)

    @Test func connectedDeviceWins() {
        #expect(Devices.choose(from: [old, current, other], matching: nil) == other)
    }

    @Test func sameNamePicksLatestConnection() {
        #expect(Devices.choose(from: [old, current, other], matching: "doomile") == current)
    }

    @Test func matchesUDID() {
        #expect(Devices.choose(from: [old, current, other], matching: "A") == old)
    }

    @Test func unknownNameGivesNothing() {
        #expect(Devices.choose(from: [old, current, other], matching: "Nobody") == nil)
    }

    @Test func parsesDeviceList() throws {
        let json = """
            {"result": {"devices": [
              {"properties": {
                "connection": {"pairingState": "paired", "state": "connected", "lastConnectionDate": 818148420},
                "hardware": {"platform": "iOS", "reality": "physical", "udid": "00008160-AAAA"},
                "software": {"osVersionNumber": {"stringValue": "27.2.1"}},
                "state": {"name": "Doomile", "developerModeStatus": {"enabled": {"mode": 1}}}}},
              {"properties": {
                "connection": {"pairingState": "paired", "state": "disconnected"},
                "hardware": {"platform": "watchOS", "reality": "physical", "udid": "WATCH"},
                "state": {"name": "Watch", "developerModeStatus": {"disabled": {}}}}},
              {"properties": {
                "connection": {},
                "hardware": {"platform": "iOS", "reality": "simulated", "udid": "SIM"},
                "state": {"name": "Simulator"}}}
            ]}}
            """
        let devices = try Devices.parse(Data(json.utf8))
        #expect(devices == [
            Device(name: "Doomile", udid: "00008160-AAAA", osVersion: "27.2.1", developerMode: true,
                   state: "connected", lastConnection: 818_148_420),
        ])
    }
}

struct TailscaleTests {
    @Test func parsesStatus() {
        let json = """
            {"BackendState": "Running", "CertDomains": ["mac.tail1.ts.net"],
             "Self": {"DNSName": "mac.tail1.ts.net.", "OS": "macOS", "Online": true,
                      "TailscaleIPs": ["fd7a::1", "100.1.2.3"]},
             "Peer": {"k1": {"OS": "iOS", "Online": false, "TailscaleIPs": ["100.9.9.9"]},
                      "k2": {"OS": "iOS", "Online": true, "TailscaleIPs": ["100.7.7.7", "fd7a::7"]},
                      "k3": {"OS": "linux", "Online": true, "TailscaleIPs": ["100.5.5.5"]}}}
            """
        #expect(Tailscale.parse(Data(json.utf8)) == TailscaleStatus(
            running: true, hostName: "mac.tail1.ts.net", address: "100.1.2.3", hasCertificates: true,
            iOSPeers: ["100.7.7.7"]))
    }

    @Test(arguments: [
        ("pong from iphone (100.7.7.7) via DERP(waw) in 316ms", TailnetPath.relay("waw")),
        ("pong from iphone (100.7.7.7) via DERP(waw) in 40ms\npong from iphone (100.7.7.7) via 10.2.3.4:41641 in 12ms", .direct),
        ("pong from iphone (100.7.7.7) via [2001:db8::1]:41641 in 9ms", .direct),
    ])
    func readsThePathFromPing(output: String, expected: TailnetPath) {
        #expect(Tailscale.parsePath(output) == expected)
    }

    @Test func noAnswerGivesNoPath() {
        #expect(Tailscale.parsePath("ping \"100.7.7.7\" timed out\nno reply") == nil)
    }
}
