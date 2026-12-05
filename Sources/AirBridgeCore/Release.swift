import Foundation

/// The release this build is, and the way to get a newer one.
enum Release {
    /// Matches the release tag: version 0.2.0 is tagged v0.2.0.
    static let version = "0.2.0"

    /// Where `install.sh` keeps the source it builds from. It reads the same variable as the installer.
    static var source: URL {
        if let custom = ProcessInfo.processInfo.environment["AIRBRIDGE_SRC"], !custom.isEmpty {
            return URL(fileURLWithPath: custom)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share/airbridge/src")
    }

    /// Runs the installer again. It fetches the newest release and rebuilds only when there is one.
    static func update() throws -> Never {
        let installer = source.appending(path: "install.sh").path
        guard FileManager.default.isReadableFile(atPath: installer) else {
            throw Failure("airbridge was not installed from a release, so it cannot update itself. Run install.sh again.")
        }
        let argv = ["sh", installer].map { strdup($0) } + [nil]
        execv("/bin/sh", argv)
        throw Failure("The installer did not start.")
    }
}
