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

        let port = 47444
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

    func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<60 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        Issue.record("Timed out waiting for \(what).")
    }
}
