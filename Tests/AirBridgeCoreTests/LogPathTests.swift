import AirBridgeLog
import Foundation
import OSLog
import Testing

@testable import AirBridgeCore

/// The drop-in and the server together, in this process: stdout, a Logger entry and the launch
/// event must arrive in the store. The drop-in starts once per process, so this is one test.
struct LogPathTests {
    @Test func dropInDeliversLinesAndTheLaunchEvent() async throws {
        let store = Store(root: FileManager.default.temporaryDirectory.appending(path: "airbridge-test-\(UUID().uuidString)"))
        try store.prepare()
        defer { try? FileManager.default.removeItem(at: store.root) }

        let port = try freePort()
        Thread.detachNewThread { _ = try? Server.run(store: store, port: port) }
        try await wait("the server") { Server.isRunning(port: port) }

        AirBridgeLog.start(server: URL(string: "http://127.0.0.1:\(port)")!)
        print("line from print")
        Logger(subsystem: "airbridge.test", category: "cat").notice("line from Logger")
        Logger(subsystem: "airbridge.test", category: "cat").error("bad thing")

        let bundleId = Bundle.main.bundleIdentifier ?? "unknown"
        let file = store.logFile(bundleId: bundleId)
        func log() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
        try await wait("the lines") { log().contains("line from print") && log().contains("bad thing") }

        #expect(log().hasPrefix("--- launch "))
        #expect(log().contains("[cat] line from Logger"))
        #expect(log().contains("[cat] error: bad thing"))
        // What system frameworks log in this process must not be sent.
        #expect(!log().contains("[connection]"))
        #expect(store.recordedEvents().contains { $0.kind == .launched && $0.bundleId == bundleId })
    }

    /// A port that nothing uses now, from the system. A fixed number can collide with another server.
    func freePort() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        try #require(bound)
        return Int(in_port_t(bigEndian: address.sin_port))
    }

    func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<60 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        Issue.record("Timed out waiting for \(what).")
    }
}
