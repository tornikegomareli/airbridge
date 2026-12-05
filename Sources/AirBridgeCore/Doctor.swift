/// One line of `airbridge doctor`. When `ok` is false, `detail` says how to fix it.
struct Check: Equatable, Encodable {
    var name: String
    var ok: Bool
    var detail: String
}

enum Doctor {
    static func run(device wanted: String?) -> [Check] {
        var checks: [Check] = []

        let xcode = Shell.run("xcodebuild", ["-version"])
        checks.append(Check(
            name: "Xcode",
            ok: xcode.succeeded,
            detail: xcode.succeeded
                ? xcode.stdout.split(separator: "\n").first.map(String.init) ?? "found"
                : "xcodebuild does not run. Install Xcode 27 or later and run 'xcode-select -s' on it."
        ))

        let tailscale = Tailscale.status()
        checks.append(Check(
            name: "Tailscale",
            ok: tailscale?.running == true,
            detail: tailscale?.running == true
                ? tailscale?.hostName ?? "running"
                : "Tailscale is not running. Start Tailscale on this Mac and sign in."
        ))
        if let host = tailscale?.hostName {
            checks.append(Check(
                name: "Log drop-in",
                ok: true,
                detail: #"AirBridgeLog.start(server: URL(string: "https://\#(host):\#(Tailscale.port)")!)"#
            ))
        }
        if let tailscale, tailscale.running {
            checks.append(Check(
                name: "HTTPS certificates",
                ok: tailscale.hasCertificates,
                detail: tailscale.hasCertificates
                    ? "on"
                    : "Turn on HTTPS certificates in the Tailscale admin console, on the DNS page."
            ))
            checks.append(Check(
                name: "Phone in the tailnet",
                ok: tailscale.iOSPeerOnline,
                detail: tailscale.iOSPeerOnline
                    ? "an iOS device is online"
                    : "No iOS device is online in the tailnet. Turn Tailscale on on the phone. OTA needs it."
            ))
            // A relay is no fault of the setup, so the line stays ok.
            if tailscale.iOSPeers.count == 1, let path = Tailscale.path(to: tailscale.iOSPeers[0]) {
                checks.append(Check(
                    name: "Path to the phone",
                    ok: true,
                    detail: path == .direct
                        ? "direct"
                        : "through a Tailscale relay. OTA downloads are slow, about 0.4 MB per second. A direct path needs an open UDP port at the Mac's router or at the phone's network."
                ))
            }
        }

        guard let devices = try? Devices.list(), let device = Devices.choose(from: devices, matching: wanted) else {
            checks.append(Check(
                name: "Device",
                ok: false,
                detail: "No paired iPhone or iPad. Pair the device once in Xcode's Device Hub."
            ))
            return checks
        }
        checks.append(Check(name: "Device", ok: true, detail: "\(device.name), iOS \(device.osVersion)"))
        checks.append(Check(
            name: "Developer Mode",
            ok: device.developerMode,
            detail: device.developerMode
                ? "on"
                : "Turn on Developer Mode on \(device.name): Settings, Privacy & Security, Developer Mode."
        ))
        // Not reachable is no fault: 'run' then uses OTA.
        checks.append(Check(
            name: "Direct",
            ok: true,
            detail: Devices.isReachable(device)
                ? "\(device.name) is reachable. 'run' installs and launches directly."
                : "\(device.name) is not reachable now. 'run' uses OTA."
        ))
        return checks
    }
}
