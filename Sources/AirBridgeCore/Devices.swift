import Foundation

/// A paired physical iPhone or iPad, as CoreDevice reports it.
struct Device: Equatable, Encodable {
    var name: String
    var udid: String
    var osVersion: String
    var developerMode: Bool
    /// CoreDevice's connection state: `connected`, `disconnected` or `unavailable`.
    var state: String
    var lastConnection: Double
}

enum Devices {
    /// Reads the paired physical iPhones and iPads from `devicectl`.
    static func list() throws -> [Device] {
        let file = FileManager.default.temporaryDirectory.appending(path: "airbridge-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let result = Shell.run("xcrun", ["devicectl", "list", "devices", "--quiet", "--json-output", file.path])
        guard result.succeeded, let data = try? Data(contentsOf: file) else {
            throw Failure("devicectl did not list the devices. Install Xcode 27 or later. \(result.stderr)")
        }
        return try parse(data)
    }

    /// Decodes the JSON of `devicectl list devices` (JSON version 5, Xcode 27).
    static func parse(_ data: Data) throws -> [Device] {
        struct Output: Decodable {
            var result: Result
            struct Result: Decodable { var devices: [Entry] }
            struct Entry: Decodable { var properties: Properties? }
            struct Properties: Decodable {
                var connection: Connection
                var hardware: Hardware
                var software: Software?
                var state: State
            }
            struct Connection: Decodable {
                var pairingState: String?
                var state: String?
                var lastConnectionDate: Double?
            }
            struct Hardware: Decodable {
                var platform: String?
                var reality: String?
                var udid: String?
            }
            struct Software: Decodable {
                var osVersionNumber: Version?
                struct Version: Decodable { var stringValue: String? }
            }
            struct State: Decodable {
                var name: String?
                var developerModeStatus: [String: AnyValue]?
            }
            /// Accepts any JSON value. Only the key of `developerModeStatus` is read.
            struct AnyValue: Decodable {
                init(from decoder: any Decoder) {}
            }
        }

        guard let output = try? JSONDecoder().decode(Output.self, from: data) else {
            throw Failure("The device list from devicectl has an unknown format. airbridge needs Xcode 27 or later.")
        }
        return output.result.devices.compactMap { entry in
            guard let properties = entry.properties,
                  properties.hardware.reality == "physical",
                  properties.hardware.platform == "iOS",
                  properties.connection.pairingState == "paired",
                  let udid = properties.hardware.udid
            else { return nil }
            return Device(
                name: properties.state.name ?? udid,
                udid: udid,
                osVersion: properties.software?.osVersionNumber?.stringValue ?? "?",
                developerMode: properties.state.developerModeStatus?["enabled"] != nil,
                state: properties.connection.state ?? "unavailable",
                lastConnection: properties.connection.lastConnectionDate ?? 0
            )
        }
    }

    /// Picks the device for a run.
    ///
    /// `wanted` is a name or a UDID. When several devices fit, a connected one wins, then the one
    /// that connected last.
    static func choose(from devices: [Device], matching wanted: String?) -> Device? {
        let candidates = devices.filter { device in
            guard let wanted else { return true }
            return device.udid == wanted || device.name.caseInsensitiveCompare(wanted) == .orderedSame
        }
        return candidates.max { first, second in
            let firstConnected = first.state == "connected"
            let secondConnected = second.state == "connected"
            if firstConnected != secondConnected { return secondConnected }
            return first.lastConnection < second.lastConnection
        }
    }

    /// Asks the device a small question to learn if Direct works now.
    ///
    /// The connection state in the device list can lag behind a network change, so this is the
    /// only reliable check. A phone that just woke up fails the first question and passes the
    /// next one, so it is asked three times. A phone that is away fails each one at once.
    static func isReachable(_ device: Device) -> Bool {
        for attempt in 1...3 {
            let answer = Shell.run("xcrun", [
                "devicectl", "device", "info", "lockState", "--device", device.udid, "--timeout", "15", "--quiet",
            ])
            if answer.succeeded { return true }
            if attempt < 3 { Thread.sleep(forTimeInterval: 2) }
        }
        return false
    }
}
