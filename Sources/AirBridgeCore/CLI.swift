import Foundation

public enum CLI {
    static let usage = """
        airbridge puts the current build on your iPhone and reads its logs.

          airbridge run [--scheme S] [--project P | --workspace W] [--configuration C]
                        [--device D] [--transport auto|direct|ota] [--note "what changed"]
                        [-- xcodebuild flags]
          airbridge status [--bundle ID]
          airbridge logs [--bundle ID] [--lines N] [--follow]
          airbridge devices
          airbridge doctor [--device D]
          airbridge version
          airbridge update

        Every command takes --json.
        """

    /// Runs one command and returns the exit code.
    public static func main(_ raw: [String]) -> Int32 {
        let json = raw.contains("--json")
        do {
            let arguments = try Arguments(raw)
            switch arguments.command {
            case "run": try run(arguments)
            case "status": try status(arguments)
            case "logs": try logs(arguments)
            case "server":
                let store = Store.standard
                try store.prepare()
                try Server.run(store: store, port: Tailscale.port)
            case "devices": try devices(arguments)
            case "doctor": return doctor(arguments)
            case "version", "--version": print(Release.version)
            case "update": try Release.update()
            case "help", "--help", "-h": print(usage)
            default: throw Failure("Unknown command '\(arguments.command)'. Run 'airbridge help'.")
            }
            return 0
        } catch {
            let message = (error as? Failure)?.message ?? error.localizedDescription
            if json {
                printJSON(["status": "failed", "error": message])
            } else {
                FileHandle.standardError.write(Data("error: \(message)\n".utf8))
            }
            return 1
        }
    }

    static func run(_ arguments: Arguments) throws {
        let result = try Run.run(arguments, store: .standard)
        if arguments.flags.contains("json") {
            printJSON(result)
        } else if let url = result.url {
            print("Open this link on \(result.device) and tap Install:\n\(url)")
            if let note = result.note { print(note) }
        } else {
            print("\(result.bundleId) runs on \(result.device).")
        }
    }

    static func status(_ arguments: Arguments) throws {
        let store = Store.standard
        let bundleId = arguments.options["bundle"]
        if let bundleId, !Server.isBundleId(bundleId) {
            throw Failure("'\(bundleId)' is not a bundle identifier.")
        }
        guard let deployment = store.lastDeployment(bundleId: bundleId) else {
            throw Failure(bundleId.map { "No run yet for \($0)." } ?? "No run yet. Run 'airbridge run' first.")
        }
        let state = Store.status(of: deployment, events: store.recordedEvents())
        if arguments.flags.contains("json") {
            printJSON(RunResult(
                status: state, transport: deployment.transport, device: deployment.device,
                bundleId: deployment.bundleId, url: deployment.url))
            return
        }
        switch state {
        case "launched":
            print("\(deployment.bundleId) runs on \(deployment.device).")
        case "downloaded":
            print("\(deployment.device) has downloaded the build. Open the app from the Home Screen.")
        default:
            print("Waiting for the install. Open this link on \(deployment.device) and tap Install:\n\(deployment.url ?? "")")
        }
    }

    static func logs(_ arguments: Arguments) throws {
        let store = Store.standard
        guard let bundleId = arguments.options["bundle"] ?? store.lastDeployment()?.bundleId else {
            throw Failure("No run yet. Run 'airbridge run' first, or pass --bundle.")
        }
        let file = store.logFile(bundleId: bundleId)
        let lines = arguments.options["lines"].flatMap(Int.init) ?? 200

        if arguments.flags.contains("follow") {
            // tail needs the file to exist. An existing log must stay as it is.
            if !FileManager.default.fileExists(atPath: file.path) {
                FileManager.default.createFile(atPath: file.path, contents: nil)
            }
            let argv = ["tail", "-n", "\(lines)", "-F", file.path].map { strdup($0) } + [nil]
            execv("/usr/bin/tail", argv)
            throw Failure("tail did not start.")
        }
        guard let text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty else {
            throw Failure("No log lines yet for \(bundleId). The app has not started, or it has no AirBridgeLog drop-in.")
        }
        print(text.split(separator: "\n", omittingEmptySubsequences: false).suffix(lines + 1).joined(separator: "\n"), terminator: "")
    }

    static func devices(_ arguments: Arguments) throws {
        let devices = try Devices.list()
        if arguments.flags.contains("json") {
            printJSON(devices)
        } else if devices.isEmpty {
            print("No paired iPhone or iPad. Pair the device once in Xcode's Device Hub.")
        } else {
            for device in devices {
                print("\(device.name)  iOS \(device.osVersion)  \(device.state)  \(device.udid)")
            }
        }
    }

    static func doctor(_ arguments: Arguments) -> Int32 {
        let checks = Doctor.run(device: arguments.options["device"])
        if arguments.flags.contains("json") {
            printJSON(checks)
        } else {
            for check in checks {
                print("\(check.ok ? "ok  " : "FIX ") \(check.name): \(check.detail)")
            }
        }
        return checks.allSatisfy(\.ok) ? 0 : 1
    }

    static func printJSON(_ value: some Encodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            print(String(decoding: data, as: UTF8.self))
        }
    }
}
