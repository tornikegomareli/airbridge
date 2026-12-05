import Foundation

public enum CLI {
    static let usage = """
        airbridge puts the current build on your iPhone and reads its logs.

          airbridge run [--scheme S] [--project P | --workspace W] [--configuration C]
                        [--device D] [--transport auto|direct|ota]
          airbridge status
          airbridge logs [--bundle ID] [--lines N] [--follow]
          airbridge devices
          airbridge doctor [--device D]

        Every command takes --json.
        """

    /// Runs one command and returns the exit code.
    public static func main(_ raw: [String]) -> Int32 {
        let json = raw.contains("--json")
        do {
            let arguments = try Arguments(raw)
            switch arguments.command {
            case "devices": try devices(arguments)
            case "doctor": return doctor(arguments)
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
