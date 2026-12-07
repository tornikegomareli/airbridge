import Foundation

/// What the drop-in posts to `/log`.
struct LogPost: Decodable {
    var bundle: String
    /// `launch` on the first post of a process.
    var event: String?
    var lines: [String]
}

/// The airbridge server: a static file server for build folders, plus the log receiver.
///
/// It binds loopback only. `tailscale serve` is the only way in from other machines. It uses
/// blocking sockets and one thread per connection, because a download on cellular can take
/// minutes and there are only a few connections.
/// How many bytes of each build the running download has sent. The connection threads share it.
final class DownloadProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [String: Int] = [:]

    func set(_ bytes: Int?, for token: String) {
        lock.lock()
        sent[token] = bytes
        lock.unlock()
    }

    func bytes(for token: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return sent[token]
    }
}

enum Server {
    static let progress = DownloadProgress()

    static func run(store: Store, port: Int) throws -> Never {
        signal(SIGPIPE, SIG_IGN)
        setvbuf(stdout, nil, _IOLBF, 0)

        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(listener, 16) == 0 else {
            throw Failure("Port \(port) on this Mac is in use. Is another airbridge server running?")
        }
        print("airbridge server on 127.0.0.1:\(port)")

        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { continue }
            Thread.detachNewThread {
                handle(client, store: store)
                close(client)
            }
        }
    }

    static func handle(_ client: Int32, store: Store) {
        setTimeout(client, SO_RCVTIMEO, seconds: 30)
        setTimeout(client, SO_SNDTIMEO, seconds: 120)

        guard let (head, body) = readRequest(client) else { return }
        let agent = head.headers["user-agent"] ?? "-"
        let range = head.headers["range"].map { " range=\($0)" } ?? ""

        func log(_ status: Int, _ bytes: Int) {
            print("\(head.method) \(head.path) \(status) \(bytes) \(agent)\(range)")
        }

        switch HTTP.route(method: head.method, path: head.path) {
        case .health:
            log(200, respond(client, status: 200, type: "text/plain", body: Data("airbridge".utf8)))

        case .file(let token, let name):
            let file = store.builds.appending(path: token).appending(path: name)
            guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int,
                  let handle = try? FileHandle(forReadingFrom: file)
            else {
                log(404, respond(client, status: 404, type: "text/plain", body: Data("not found".utf8)))
                return
            }
            defer { try? handle.close() }
            guard sendHead(client, status: 200, type: HTTP.contentType(of: name), length: size) else { return }
            guard head.method == "GET" else { return log(200, 0) }

            var sent = 0
            while let chunk = try? handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
                guard sendAll(client, chunk) else { break }
                sent += chunk.count
                if name == "app.ipa" { progress.set(sent, for: token) }
            }
            log(200, sent)
            if name == "app.ipa" {
                if sent == size {
                    store.record(Event(kind: .downloaded, time: Date(), token: token))
                }
                // After the event, so the page never sees "waiting" between the two.
                progress.set(nil, for: token)
            }

        case .state(let token):
            let ipa = store.builds.appending(path: token).appending(path: "app.ipa")
            guard let size = (try? FileManager.default.attributesOfItem(atPath: ipa.path))?[.size] as? Int else {
                // The page reads this as "a newer build replaced this one".
                respond(client, status: 404, type: "text/plain", body: Data("not found".utf8))
                return
            }
            let downloaded = store.recordedEvents().contains { $0.kind == .downloaded && $0.token == token }
            respond(client, status: 200, type: "application/json", body: Data(
                stateJSON(downloaded: downloaded, sent: progress.bytes(for: token), size: size).utf8))

        case .log:
            guard isFromApp(head) else {
                log(403, respond(client, status: 403, type: "text/plain", body: Data("log posts come from the app".utf8)))
                return
            }
            guard let post = try? JSONDecoder().decode(LogPost.self, from: body), isBundleId(post.bundle) else {
                log(400, respond(client, status: 400, type: "text/plain", body: Data("bad log post".utf8)))
                return
            }
            let file = store.logFile(bundleId: post.bundle)
            if post.event == "launch" {
                store.record(Event(kind: .launched, time: Date(), bundleId: post.bundle))
                Store.appendLine("--- launch \(Date().formatted(.iso8601)) ---", to: file)
            }
            if !post.lines.isEmpty {
                Store.appendLine(post.lines.joined(separator: "\n"), to: file)
            }
            log(200, respond(client, status: 200, type: "text/plain", body: Data("ok".utf8)))

        case .notFound:
            log(404, respond(client, status: 404, type: "text/plain", body: Data("not found".utf8)))
        }
    }

    /// The answer to the install page: where the download is.
    static func stateJSON(downloaded: Bool, sent: Int?, size: Int) -> String {
        if downloaded { return #"{"state":"downloaded","sent":\#(size),"size":\#(size)}"# }
        guard let sent else { return #"{"state":"waiting","sent":0,"size":\#(size)}"# }
        return #"{"state":"downloading","sent":\#(sent),"size":\#(size)}"#
    }

    /// Whether a log post can come from the app's drop-in, and not from a page in a browser.
    ///
    /// The agent reads the log, so a web page must not write into it. A browser names the page
    /// with `Origin` on every POST, and it sends JSON to another site only after a question
    /// that this server never answers. The drop-in sends JSON and no `Origin`.
    static func isFromApp(_ head: HTTPHead) -> Bool {
        head.headers["origin"] == nil && head.headers["sec-fetch-site"] == nil
            && (head.headers["content-type"] ?? "").lowercased().hasPrefix("application/json")
    }

    /// A bundle ID becomes a file name, so only its legal characters pass.
    static func isBundleId(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix(".") && text.utf8.count <= 155 && text.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "." || $0 == "-" || $0 == "_")
        }
    }

    // MARK: Socket reading and writing

    /// Reads one request: the head, then a body of at most 2 MB.
    static func readRequest(_ client: Int32) -> (HTTPHead, Data)? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)

        var headEnd: Range<Data.Index>?
        while headEnd == nil {
            let count = read(client, &chunk, chunk.count)
            guard count > 0, buffer.count < 64 * 1024 else { return nil }
            buffer.append(chunk, count: count)
            headEnd = buffer.range(of: HTTP.endOfHead)
        }
        guard let headEnd, let head = HTTP.parseHead(buffer[..<headEnd.lowerBound]) else { return nil }

        var body = Data(buffer[headEnd.upperBound...])
        guard head.contentLength <= 2 * 1024 * 1024 else { return nil }
        while body.count < head.contentLength {
            let count = read(client, &chunk, chunk.count)
            guard count > 0 else { return nil }
            body.append(chunk, count: count)
        }
        return (head, body)
    }

    static func sendHead(_ client: Int32, status: Int, type: String, length: Int) -> Bool {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"][status] ?? "Error"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n"
        return sendAll(client, Data(head.utf8))
    }

    @discardableResult
    static func respond(_ client: Int32, status: Int, type: String, body: Data) -> Int {
        guard sendHead(client, status: status, type: type, length: body.count), sendAll(client, body) else { return 0 }
        return body.count
    }

    static func sendAll(_ client: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = write(client, bytes.baseAddress! + offset, bytes.count - offset)
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
    }

    static func setTimeout(_ client: Int32, _ option: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    // MARK: Starting the server from `run`

    static func isRunning(port: Int) -> Bool {
        Shell.run("curl", ["-s", "-m", "2", "http://127.0.0.1:\(port)/health"]).stdout == "airbridge"
    }

    /// Starts the server in the background when it does not answer.
    static func ensureRunning(store: Store, port: Int) throws {
        if isRunning(port: port) { return }
        guard let executable = Bundle.main.executablePath else {
            throw Failure("airbridge could not find its own executable to start the server.")
        }
        Shell.spawnDetached(executable, ["server"], log: store.serverLog, append: true)
        for _ in 0..<20 {
            if isRunning(port: port) { return }
            Thread.sleep(forTimeInterval: 0.25)
        }
        throw Failure("The airbridge server did not start. See \(store.serverLog.path).")
    }
}
