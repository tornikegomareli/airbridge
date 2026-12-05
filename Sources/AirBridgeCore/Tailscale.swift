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
    var iOSPeerOnline: Bool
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
            iOSPeerOnline: output.Peer?.values.contains { $0.OS == "iOS" && $0.Online == true } ?? false
        )
    }
}
