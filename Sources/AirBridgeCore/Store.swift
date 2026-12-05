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

/// The files of airbridge under `~/.airbridge`.
struct Store {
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

    func logFile(bundleId: String) -> URL {
        logs.appending(path: "\(bundleId).log")
    }

    func prepare() throws {
        for folder in [builds, logs] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    func save(_ deployment: Deployment) throws {
        try Self.encoder.encode(deployment).write(to: last, options: .atomic)
    }

    func lastDeployment() -> Deployment? {
        guard let data = try? Data(contentsOf: last) else { return nil }
        return try? Self.decoder.decode(Deployment.self, from: data)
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
