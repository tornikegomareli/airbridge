import Foundation

/// The facts of a provisioning profile that decide if a device can install the build.
struct Profile: Equatable {
    var devices: [String]
    /// True for an Enterprise profile, which covers every device.
    var allDevices: Bool
    var expiration: Date
    /// True for a profile that allows the debugger, which is a development profile.
    var development = false

    /// How the build is signed, in words for the install page.
    var summary: String {
        let kind = allDevices ? "Enterprise" : development ? "Development" : "Ad Hoc"
        return "\(kind) profile, valid until \(expiration.formatted(date: .abbreviated, time: .omitted))"
    }
}

/// What `run` knows about a build besides the app itself.
struct BuildContext {
    var configuration: String
    /// The folder of the project, for the branch and the commit.
    var folder: URL
    /// One line from the caller about what changed.
    var note: String?
}

/// Over-the-air install: the phone downloads the build from this Mac after a tap.
enum OTA {
    /// Packs the app, writes its build folder, and returns the link of the install page.
    static func publish(_ app: BuiltApp, for device: Device, context: BuildContext, store: Store) throws -> (token: String, url: String, note: String) {
        guard let tailscale = Tailscale.status(), tailscale.running, let host = tailscale.hostName else {
            throw Failure("Tailscale is not running. Start Tailscale on this Mac. OTA needs it.")
        }
        guard tailscale.hasCertificates else {
            throw Failure("The tailnet has no HTTPS certificates. Turn them on in the Tailscale admin console, on the DNS page.")
        }
        let profile = try profile(of: app)
        try check(profile, for: device, now: Date())

        // One live build per app: a link to an older build must fail, not install old code.
        removeBuilds(of: app.bundleId, in: store.builds)

        let token = newToken()
        let base = "https://\(host):\(Tailscale.port)/\(token)"
        let folder = store.builds.appending(path: token)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(app.bundleId.utf8).write(to: folder.appending(path: "bundle-id"))

        try makeIPA(from: app, in: folder)
        try manifest(for: app, ipaURL: "\(base)/app.ipa").write(to: folder.appending(path: "manifest.plist"))
        let size = (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: "app.ipa").path))?[.size] as? Int ?? 0
        let page = InstallPage(
            app: app,
            manifestURL: "\(base)/manifest.plist",
            statePath: "/\(token)/state",
            iconPath: copyIcon(of: app, to: folder) ? "/\(token)/icon.png" : nil,
            built: Date(),
            size: size,
            configuration: context.configuration,
            macName: Host.current().localizedName ?? "your Mac",
            deviceName: device.name,
            source: source(of: context.folder),
            signing: profile.summary,
            note: context.note
        )
        try Data(page.html().utf8).write(to: folder.appending(path: "index.html"))

        try Server.ensureRunning(store: store, port: Tailscale.port)
        let serve = Shell.run("tailscale", [
            "serve", "--bg", "--https=\(Tailscale.port)", "http://127.0.0.1:\(Tailscale.port)",
        ])
        guard serve.succeeded else {
            throw Failure("'tailscale serve' failed. \(Xcode.lastLines(serve.stderr + serve.stdout, 3))")
        }
        try waitForHTTPS(host: host, address: tailscale.address)

        let path = tailscale.iOSPeers.count == 1 ? Tailscale.path(to: tailscale.iOSPeers[0]) : nil
        return (token, "\(base)/", note(size: size, phoneOnline: tailscale.iOSPeerOnline, path: path))
    }

    /// What the person should know before the tap: the size, and a slow or missing connection.
    static func note(size: Int, phoneOnline: Bool, path: TailnetPath?) -> String {
        let megabytes = Int((Double(size) / 1_000_000).rounded())
        let download = megabytes < 1 ? "The download is less than 1 MB." : "The download is \(megabytes) MB."
        guard phoneOnline else {
            return "\(download) No iOS device is online in the tailnet: turn Tailscale on on the phone before you open the link."
        }
        guard case .relay = path else { return download }
        let seconds = Double(size) / Tailscale.relaySpeed
        let time = seconds < 90 ? "about \(max(1, Int((seconds / 10).rounded())) * 10) seconds" : "about \(Int((seconds / 60).rounded())) minutes"
        return "\(download) The phone is reached through a Tailscale relay, which is slow: expect \(time)."
    }

    /// Waits until the HTTPS name answers. Tailscale fetches the certificate on the first
    /// request, and that request can fail, so the phone must not be the first client.
    static func waitForHTTPS(host: String, address: String?) throws {
        // This Mac may not use MagicDNS, so the name is pinned to the tailnet address.
        let pin = address.map { ["--resolve", "\(host):\(Tailscale.port):\($0)"] } ?? []
        for _ in 0..<20 {
            let answer = Shell.run("curl", ["-s", "-m", "5"] + pin + ["https://\(host):\(Tailscale.port)/health"])
            if answer.stdout == "airbridge" { return }
            Thread.sleep(forTimeInterval: 2)
        }
        throw Failure("https://\(host):\(Tailscale.port) does not answer. Run 'tailscale serve status' and 'airbridge doctor'.")
    }

    // MARK: Provisioning profile

    static func profile(of app: BuiltApp) throws -> Profile {
        let file = app.path.appending(path: "embedded.mobileprovision")
        let result = Shell.run("security", ["cms", "-D", "-i", file.path])
        guard result.succeeded, let profile = parseProfile(Data(result.stdout.utf8)) else {
            throw Failure("This build has no provisioning profile, so a device cannot install it. Build with a signing team.")
        }
        return profile
    }

    static func parseProfile(_ data: Data) -> Profile? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let expiration = plist["ExpirationDate"] as? Date
        else { return nil }
        return Profile(
            devices: plist["ProvisionedDevices"] as? [String] ?? [],
            allDevices: plist["ProvisionsAllDevices"] as? Bool ?? false,
            expiration: expiration,
            development: (plist["Entitlements"] as? [String: Any])?["get-task-allow"] as? Bool ?? false
        )
    }

    static func check(_ profile: Profile, for device: Device, now: Date) throws {
        guard profile.expiration > now else {
            throw Failure("The provisioning profile of this build has expired. Build again with a current profile.")
        }
        guard profile.allDevices || profile.devices.contains(device.udid) else {
            throw Failure("The provisioning profile of this build does not include \(device.name). Add the device to the profile and build again.")
        }
    }

    // MARK: Build folder content

    /// An IPA is a zip archive with the app in a `Payload` folder.
    ///
    /// The archive must hold the app's files and nothing else. By default `ditto` stores the
    /// extended attributes of each file as an extra `._name` file, and such a file breaks the
    /// code signature on the device.
    static func makeIPA(from app: BuiltApp, in folder: URL) throws {
        let plain = ["--norsrc", "--noextattr", "--noqtn", "--noacl"]
        let payload = folder.appending(path: "Payload")
        let copy = Shell.run("ditto", plain + [app.path.path, payload.appending(path: app.path.lastPathComponent).path])
        let zip = Shell.run("ditto", ["-c", "-k", "--keepParent"] + plain + [payload.path, folder.appending(path: "app.ipa").path])
        try? FileManager.default.removeItem(at: payload)
        guard copy.succeeded, zip.succeeded else {
            throw Failure("Packing the IPA failed. \(copy.stderr) \(zip.stderr)")
        }
    }

    static func manifest(for app: BuiltApp, ipaURL: String) throws -> Data {
        let manifest: [String: Any] = [
            "items": [[
                "assets": [["kind": "software-package", "url": ipaURL]],
                "metadata": [
                    "bundle-identifier": app.bundleId,
                    "bundle-version": app.version,
                    "kind": "software",
                    "title": app.name,
                ],
            ]],
        ]
        return try PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)
    }

    /// Copies the app's icon into the build folder as `icon.png`. Returns false when the app has none.
    ///
    /// Xcode writes the icon next to the executable in a form that only iOS reads, so `pngcrush`
    /// turns it back into a normal PNG.
    static func copyIcon(of app: BuiltApp, to folder: URL) -> Bool {
        guard let icon = Xcode.iconFile(of: app) else { return false }
        let target = folder.appending(path: "icon.png")
        let reverted = Shell.run("xcrun", ["pngcrush", "-q", "-revert-iphone-optimizations", icon.path, target.path])
        if reverted.succeeded, FileManager.default.fileExists(atPath: target.path) { return true }
        return (try? FileManager.default.copyItem(at: icon, to: target)) != nil
    }

    /// The branch and the commit of the project, such as `main · 1a2b3c4 · uncommitted changes`.
    static func source(of folder: URL) -> String? {
        func git(_ arguments: String...) -> String? {
            let result = Shell.run("git", ["-C", folder.path] + arguments)
            return result.succeeded ? result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        }
        guard let branch = git("rev-parse", "--abbrev-ref", "HEAD"), let commit = git("rev-parse", "--short", "HEAD") else {
            return nil
        }
        let changed = git("status", "--porcelain")?.isEmpty == false
        return "\(branch) · \(commit)" + (changed ? " · uncommitted changes" : "")
    }

    static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func newToken() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<16).map { _ in alphabet.randomElement()! })
    }

    /// Deletes the published builds of one app.
    static func removeBuilds(of bundleId: String, in builds: URL) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: builds, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            let owner = try? String(contentsOf: folder.appending(path: "bundle-id"), encoding: .utf8)
            if owner == bundleId {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }
}
