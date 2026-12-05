import Foundation

/// What `airbridge run` reports.
struct RunResult: Encodable, Equatable {
    /// `launched` or `awaiting_user_install`.
    var status: String
    var transport: String
    var device: String
    var bundleId: String
    var url: String?
    /// For OTA: the size of the download, and a warning when the connection is slow or missing.
    var note: String?
}

enum Run {
    /// Builds the app in the current folder and puts it on the device.
    static func run(_ arguments: Arguments, store: Store) throws -> RunResult {
        let transport = arguments.options["transport"] ?? "auto"
        guard ["auto", "direct", "ota"].contains(transport) else {
            throw Failure("Unknown transport '\(transport)'. Use auto, direct or ota.")
        }

        let folder = FileManager.default.currentDirectoryPath
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        let container = try Xcode.container(
            in: entries, project: arguments.options["project"], workspace: arguments.options["workspace"])
        let request = BuildRequest(
            container: container,
            scheme: try Xcode.scheme(arguments.options["scheme"], container: container),
            configuration: arguments.options["configuration"] ?? "Debug",
            extra: arguments.passthrough
        )

        let wanted = arguments.options["device"]
        guard let device = Devices.choose(from: try Devices.list(), matching: wanted) else {
            throw Failure(wanted.map { "No paired device named '\($0)'. Run 'airbridge devices'." }
                ?? "No paired iPhone or iPad. Pair the device once in Xcode's Device Hub.")
        }

        try store.prepare()
        progress("Building \(request.scheme)")
        try Xcode.build(request, log: store.buildLog)
        let app = try Xcode.builtApp(request)

        let direct: Bool
        switch transport {
        case "direct": direct = true
        case "ota": direct = false
        default:
            progress("Looking for \(device.name)")
            direct = Devices.isReachable(device)
        }

        // Each run starts the log again.
        try? FileManager.default.removeItem(at: store.logFile(bundleId: app.bundleId))

        let result: RunResult
        var token: String?
        if direct {
            progress("Installing on \(device.name)")
            try Direct.install(app, on: device)
            progress("Launching")
            try Direct.launch(app, on: device, log: store.logFile(bundleId: app.bundleId))
            result = RunResult(
                status: "launched", transport: "direct", device: device.name, bundleId: app.bundleId, url: nil)
        } else {
            progress("Publishing for \(device.name)")
            let context = BuildContext(
                configuration: request.configuration, folder: URL(fileURLWithPath: folder), note: arguments.options["note"])
            let published = try OTA.publish(app, for: device, context: context, store: store)
            token = published.token
            result = RunResult(
                status: "awaiting_user_install", transport: "ota", device: device.name, bundleId: app.bundleId,
                url: published.url, note: published.note)
        }

        try store.save(Deployment(
            time: Date(), transport: result.transport, device: device.name, bundleId: app.bundleId,
            status: result.status, url: result.url, token: token))
        return result
    }

    /// Progress goes to stderr, so stdout carries only the result.
    static func progress(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
