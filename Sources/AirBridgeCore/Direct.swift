import Foundation

/// Install and launch through `devicectl`. Works when CoreDevice can reach the device.
enum Direct {
    static func install(_ app: BuiltApp, on device: Device) throws {
        let result = Shell.run("xcrun", [
            "devicectl", "device", "install", "app", "--device", device.udid, app.path.path, "--quiet",
        ])
        guard result.succeeded else {
            throw Failure("The install on \(device.name) failed. \(errors(in: result))")
        }
    }

    /// Launches the app with its console attached and confirms that it runs.
    ///
    /// `devicectl` stays alive as long as the app runs and writes the app's output to `log`.
    /// `AIRBRIDGE_CONSOLE` tells the drop-in that the console is already captured.
    static func launch(_ app: BuiltApp, on device: Device, log: URL) throws {
        let environment = #"{"AIRBRIDGE_CONSOLE": "1", "OS_ACTIVITY_DT_MODE": "enable"}"#
        guard let pid = Shell.spawnDetached("xcrun", [
            "devicectl", "device", "process", "launch", "--device", device.udid,
            "--terminate-existing", "--console", "--environment-variables", environment, app.bundleId,
        ], log: log, append: true) else {
            throw Failure("devicectl did not start.")
        }

        for _ in 0..<15 {
            if isRunning(app, on: device) { return }
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == pid {
                let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                if output.contains("Locked") {
                    throw Failure("\(app.name) is installed, but \(device.name) is locked. Unlock it and run again.")
                }
                throw Failure("The launch on \(device.name) failed. \(Xcode.lastLines(output, 4))")
            }
            Thread.sleep(forTimeInterval: 1)
        }
        throw Failure("The app did not show up in the process list of \(device.name) within 15 seconds.")
    }

    /// True when the app's executable is in the device's process list.
    static func isRunning(_ app: BuiltApp, on device: Device) -> Bool {
        let file = FileManager.default.temporaryDirectory.appending(path: "airbridge-processes-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let result = Shell.run("xcrun", [
            "devicectl", "device", "info", "processes", "--device", device.udid, "--quiet", "--json-output", file.path,
        ])
        guard result.succeeded, let data = try? Data(contentsOf: file) else { return false }
        return processList(data, contains: app)
    }

    static func processList(_ data: Data, contains app: BuiltApp) -> Bool {
        struct Output: Decodable {
            var result: Result
            struct Result: Decodable { var runningProcesses: [Process] }
            struct Process: Decodable { var executable: String? }
        }
        guard let output = try? JSONDecoder().decode(Output.self, from: data) else { return false }
        let suffix = "/\(app.path.lastPathComponent)/\(app.executable)"
        return output.result.runningProcesses.contains {
            ($0.executable?.removingPercentEncoding ?? "").hasSuffix(suffix)
        }
    }

    /// The error lines of a failed `devicectl` call.
    static func errors(in result: ShellResult) -> String {
        let lines = (result.stderr + "\n" + result.stdout).split(separator: "\n")
        let errors = lines.filter { $0.contains("ERROR") || $0.contains("error") }
        return (errors.isEmpty ? lines.suffix(3) : errors.prefix(3)).joined(separator: " ")
    }
}
