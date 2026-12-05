import Foundation

/// The last `airbridge run`.
struct Deployment: Codable, Equatable {
    var time: Date
    /// `direct` or `ota`.
    var transport: String
    var device: String
    var bundleId: String
    /// `launched` or `awaiting_user_install`, as `run` reported it.
    var status: String
    var url: String?
    var token: String?
}

/// Something the server saw: the phone fetched a build, or the app started.
struct Event: Codable, Equatable {
    enum Kind: String, Codable { case downloaded, launched }

    var kind: Kind
    var time: Date
    /// The build folder, for `downloaded`.
    var token: String?
    /// The app, for `launched`.
    var bundleId: String?
}

/// The files of airbridge under `~/.airbridge`.
struct Store: Sendable {
    var root: URL

    /// `~/.airbridge`, or the folder in `AIRBRIDGE_HOME`.
    static var standard: Store {
        if let home = ProcessInfo.processInfo.environment["AIRBRIDGE_HOME"] {
            return Store(root: URL(fileURLWithPath: home))
        }
        return Store(root: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".airbridge"))
    }

    var builds: URL { root.appending(path: "builds") }
    var logs: URL { root.appending(path: "logs") }
    var buildLog: URL { root.appending(path: "build.log") }
    var last: URL { root.appending(path: "last.json") }
    var runs: URL { root.appending(path: "runs") }
    var events: URL { root.appending(path: "events.jsonl") }
    var serverLog: URL { root.appending(path: "server.log") }

    func logFile(bundleId: String) -> URL {
        logs.appending(path: "\(bundleId).log")
    }

    func prepare() throws {
        for folder in [builds, logs, runs] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// Saves a run as the last one, and as the last one of its app.
    func save(_ deployment: Deployment) throws {
        let data = try Self.encoder.encode(deployment)
        try data.write(to: last, options: .atomic)
        try data.write(to: runs.appending(path: "\(deployment.bundleId).json"), options: .atomic)
    }

    /// The last run of one app, or the last run of all when no app is named.
    func lastDeployment(bundleId: String? = nil) -> Deployment? {
        let file = bundleId.map { runs.appending(path: "\($0).json") } ?? last
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? Self.decoder.decode(Deployment.self, from: data)
    }

    func record(_ event: Event) {
        guard let data = try? Self.encoder.encode(event) else { return }
        Self.appendLine(String(decoding: data, as: UTF8.self), to: events)
    }

    func recordedEvents() -> [Event] {
        guard let text = try? String(contentsOf: events, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? Self.decoder.decode(Event.self, from: Data($0.utf8)) }
    }

    /// The state of a deployment now.
    ///
    /// An OTA build counts as `launched` only when the app started after the phone fetched this
    /// build. A start of an older build of the same app does not count.
    static func status(of deployment: Deployment, events: [Event]) -> String {
        guard deployment.transport == "ota" else { return deployment.status }
        guard let download = events.last(where: { $0.kind == .downloaded && $0.token == deployment.token }) else {
            return "awaiting_user_install"
        }
        let launched = events.contains {
            $0.kind == .launched && $0.bundleId == deployment.bundleId && $0.time >= download.time
        }
        return launched ? "launched" : "downloaded"
    }

    /// Appends one line with a single write, so lines from several threads do not mix.
    static func appendLine(_ line: String, to file: URL) {
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        let bytes = Array((line + "\n").utf8)
        _ = write(descriptor, bytes, bytes.count)
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
