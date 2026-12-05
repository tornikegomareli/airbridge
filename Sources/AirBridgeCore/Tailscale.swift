import Foundation

/// What `airbridge` needs to know about Tailscale on this Mac.
struct TailscaleStatus: Equatable {
    var running: Bool
    /// The Mac's name in the tailnet, such as `mac.tail1234.ts.net`.
    var hostName: String?
    /// The Mac's IPv4 address in the tailnet.
    var address: String?
    /// True when the tailnet issues HTTPS certificates, which `tailscale serve` needs.
    var hasCertificates: Bool
    /// The tailnet addresses of the iOS devices that are online.
    var iOSPeers: [String]

    var iOSPeerOnline: Bool { !iOSPeers.isEmpty }
}

/// How this Mac reaches a device in the tailnet.
enum TailnetPath: Equatable {
    case direct
    /// Through one of Tailscale's relay servers, which is slow.
    case relay(String)
}

enum Tailscale {
    /// The HTTPS port inside the tailnet, and the loopback port of the airbridge server.
    static let port = 47443

    static func status() -> TailscaleStatus? {
        let result = Shell.run("tailscale", ["status", "--json"])
        guard result.succeeded else { return nil }
        return parse(Data(result.stdout.utf8))
    }

    static func parse(_ data: Data) -> TailscaleStatus? {
        struct Output: Decodable {
            var BackendState: String?
            var CertDomains: [String]?
            var TailscaleIPs: [String]?
            var `Self`: Node?
            var Peer: [String: Node]?
            struct Node: Decodable {
                var DNSName: String?
                var TailscaleIPs: [String]?
                var OS: String?
                var Online: Bool?
            }
        }
        guard let output = try? JSONDecoder().decode(Output.self, from: data) else { return nil }
        let name = output.Self?.DNSName.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }
        return TailscaleStatus(
            running: output.BackendState == "Running",
            hostName: name?.isEmpty == false ? name : nil,
            address: (output.Self?.TailscaleIPs ?? output.TailscaleIPs)?.first { !$0.contains(":") },
            hasCertificates: output.CertDomains?.isEmpty == false,
            iOSPeers: (output.Peer ?? [:]).values
                .filter { $0.OS == "iOS" && $0.Online == true }
                .compactMap { $0.TailscaleIPs?.first { !$0.contains(":") } }
                .sorted()
        )
    }

    /// The speed that was measured through a relay, in bytes per second. A direct path is far faster.
    static let relaySpeed = 375_000.0

    /// Pings a device to learn the path. Tailscale stops at the first direct answer.
    static func path(to address: String) -> TailnetPath? {
        let result = Shell.run("tailscale", ["ping", "--c", "4", "--timeout", "3s", address])
        return parsePath(result.stdout)
    }

    /// Reads the last answer of `tailscale ping`, such as `pong from x (ip) via DERP(waw) in 30ms`.
    static func parsePath(_ output: String) -> TailnetPath? {
        guard let line = output.split(separator: "\n").last(where: { $0.hasPrefix("pong") }),
              let via = line.range(of: " via ")
        else { return nil }
        let route = line[via.upperBound...]
        guard route.hasPrefix("DERP(") else { return .direct }
        return .relay(String(route.dropFirst(5).prefix { $0 != ")" }))
    }
}
