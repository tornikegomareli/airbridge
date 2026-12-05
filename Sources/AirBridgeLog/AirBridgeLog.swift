#if DEBUG
import Foundation
import MachO
import OSLog

/// Sends this app's logs to the airbridge server on the Mac.
///
/// Call it once at launch, inside `#if DEBUG`:
///
///     AirBridgeLog.start(server: URL(string: "https://<mac>.<tailnet>.ts.net:47443")!)
///
/// It sends stdout, stderr and this process's `Logger` entries. `airbridge logs` on the Mac prints
/// them. Lines written in the last second before a crash can be lost.
public nonisolated enum AirBridgeLog {
    public static func start(server: URL) {
        // On a Direct launch, devicectl captures the console and sets this variable.
        guard ProcessInfo.processInfo.environment["AIRBRIDGE_CONSOLE"] == nil else { return }
        Shipper.shared.start(server: server)
    }
}

private nonisolated final class Shipper: @unchecked Sendable {
    static let shared = Shipper()

    /// Every property below is read and written on this queue only.
    private let queue = DispatchQueue(label: "airbridge.log")
    private var endpoint: URL?
    private var pending: [String] = []
    private var partialLines: [Int32: String] = [:]
    private var launchSent = false
    private var postInFlight = false
    private var newestLogEntry = Date.distantPast
    private var pipes: [Pipe] = []
    private var appImages: Set<String> = []
    private var imageCount: UInt32 = 0
    private var timer: DispatchSourceTimer?

    func start(server: URL) {
        // Synchronous, so a print right after `start` is already captured.
        queue.sync {
            guard self.endpoint == nil else { return }
            self.endpoint = server.appendingPathComponent("log")
            self.capture(STDOUT_FILENO)
            self.capture(STDERR_FILENO)

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            // A short wait, so the first post also carries what the app prints while it starts.
            timer.schedule(deadline: .now() + 0.3, repeating: 1)
            timer.setEventHandler {
                self.collectLoggerEntries()
                self.post()
            }
            timer.resume()
            self.timer = timer
        }
        // The name of UIApplication.willResignActiveNotification, without a need for UIKit.
        let leaving = Notification.Name("UIApplicationWillResignActiveNotification")
        NotificationCenter.default.addObserver(forName: leaving, object: nil, queue: nil) { _ in
            self.sendBeforeSuspension()
        }
    }

    /// Sends the waiting lines when the user leaves the app.
    ///
    /// iOS suspends an app soon after that, and a suspended app sends nothing. The user often
    /// leaves the app to write to the agent, so without this the last lines would wait for the
    /// next time the app is open.
    private func sendBeforeSuspension() {
        #if os(iOS)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "airbridge logs") { expired in
            guard !expired else { return }
            self.queue.async {
                self.collectLoggerEntries()
                self.post()
            }
            // The process stays awake while this block runs, and the timer keeps posting.
            // Stop when nothing waits, or after 8 seconds.
            for _ in 0..<40 {
                Thread.sleep(forTimeInterval: 0.2)
                if self.queue.sync(execute: { self.pending.isEmpty && !self.postInFlight }) { return }
            }
        }
        #endif
    }

    /// Routes a standard stream through a pipe. The original stream still gets every byte, so
    /// Xcode's console keeps working.
    private func capture(_ stream: Int32) {
        let original = dup(stream)
        let pipe = Pipe()
        dup2(pipe.fileHandleForWriting.fileDescriptor, stream)
        // A pipe makes stdout fully buffered. Line buffering keeps the lines prompt.
        if stream == STDOUT_FILENO { setvbuf(stdout, nil, _IOLBF, 0) }

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            data.withUnsafeBytes { _ = write(original, $0.baseAddress, $0.count) }
            let text = String(decoding: data, as: UTF8.self)
            self.queue.async { self.append(text, from: stream) }
        }
        pipes.append(pipe)
    }

    private func append(_ text: String, from stream: Int32) {
        var lines = ((partialLines[stream] ?? "") + text).components(separatedBy: "\n")
        partialLines[stream] = lines.removeLast()
        pending.append(contentsOf: lines)
    }

    /// Reads the `Logger` entries of this process that are newer than the last read.
    private func collectLoggerEntries() {
        guard #available(iOS 15.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *),
              let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(at: store.position(date: newestLogEntry))
        else { return }

        // iOS can ignore the position and return every entry, so the date is checked again.
        let after = newestLogEntry
        let images = appImageNames()
        for case let entry as OSLogEntryLog in entries where entry.date > after {
            newestLogEntry = max(newestLogEntry, entry.date)
            // The store also holds what system frameworks log in this process. Skip that.
            guard images.contains(entry.sender) else { continue }
            let level = entry.level == .error ? " error:" : entry.level == .fault ? " fault:" : ""
            pending.append("[\(entry.category)]\(level) \(entry.composedMessage)")
        }
    }

    /// The names of the loaded binaries that belong to the app and not to the system.
    private func appImageNames() -> Set<String> {
        let count = _dyld_image_count()
        guard count != imageCount else { return appImages }
        imageCount = count
        appImages = []
        let systemFolders = ["/System/", "/usr/", "/Developer/", "/Library/Developer/"]
        for index in 0..<count {
            guard let name = _dyld_get_image_name(index) else { continue }
            let path = String(cString: name)
            if !systemFolders.contains(where: path.hasPrefix) {
                appImages.insert(URL(fileURLWithPath: path).lastPathComponent)
            }
        }
        return appImages
    }

    /// Posts the waiting lines. The first post of the process carries the launch event.
    private func post() {
        guard let endpoint, !postInFlight, !pending.isEmpty || !launchSent else { return }
        let lines = pending
        var body: [String: Any] = ["bundle": Bundle.main.bundleIdentifier ?? "unknown", "lines": lines]
        if !launchSent { body["event"] = "launch" }

        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        pending = []
        postInFlight = true
        URLSession.shared.dataTask(with: request) { _, response, _ in
            let delivered = (response as? HTTPURLResponse)?.statusCode == 200
            self.queue.async {
                self.postInFlight = false
                if delivered {
                    self.launchSent = true
                } else {
                    // Keep the lines for the next try, but not without limit.
                    self.pending = Array((lines + self.pending).suffix(5000))
                }
            }
        }.resume()
    }
}
#endif
