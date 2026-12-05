import Foundation

/// The result of a subprocess that has finished.
struct ShellResult {
    var status: Int32
    var stdout: String
    var stderr: String

    var succeeded: Bool { status == 0 }
}

enum Shell {
    /// Runs a program and waits for it to finish.
    ///
    /// Arguments go to the program as an array, never through a shell. With `log`, both output
    /// streams go to that file and the result's strings are empty.
    static func run(_ program: String, _ arguments: [String], directory: URL? = nil, log: URL? = nil) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [program] + arguments
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice

        let stdout = Pipe()
        let stderrFile = FileManager.default.temporaryDirectory.appending(path: "airbridge-\(UUID().uuidString).err")
        defer { try? FileManager.default.removeItem(at: stderrFile) }

        if let log {
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let handle = FileHandle(forWritingAtPath: log.path)
            process.standardOutput = handle
            process.standardError = handle
        } else {
            FileManager.default.createFile(atPath: stderrFile.path, contents: nil)
            process.standardOutput = stdout
            process.standardError = FileHandle(forWritingAtPath: stderrFile.path)
        }

        do {
            try process.run()
        } catch {
            return ShellResult(status: 127, stdout: "", stderr: "\(program) did not start: \(error.localizedDescription)")
        }
        // Only stdout is a pipe, so reading it to the end cannot deadlock.
        let output = log == nil ? stdout.fileHandleForReading.readDataToEndOfFile() : Data()
        process.waitUntilExit()

        return ShellResult(
            status: process.terminationStatus,
            stdout: String(decoding: output, as: UTF8.self),
            stderr: (try? String(contentsOf: stderrFile, encoding: .utf8)) ?? ""
        )
    }

    /// Starts a program that keeps running after this process exits. Its output goes to `log`.
    ///
    /// The child gets its own session, so a signal to the caller's process group does not reach it.
    @discardableResult
    static func spawnDetached(_ program: String, _ arguments: [String], log: URL, append: Bool = false) -> pid_t? {
        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        let flags = O_WRONLY | O_CREAT | (append ? O_APPEND : O_TRUNC)
        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, log.path, flags, 0o644)
        posix_spawn_file_actions_adddup2(&fileActions, STDOUT_FILENO, STDERR_FILENO)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        let argv = (["/usr/bin/env", program] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }

        var pid: pid_t = 0
        let result = posix_spawn(&pid, "/usr/bin/env", &fileActions, &attributes, argv, environ)
        return result == 0 ? pid : nil
    }
}
