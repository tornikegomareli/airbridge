import Foundation

/// The facts of a provisioning profile that decide if a device can install the build.
struct Profile: Equatable {
    var devices: [String]
    /// True for an Enterprise profile, which covers every device.
    var allDevices: Bool
    var expiration: Date
}

/// Over-the-air install: the phone downloads the build from this Mac after a tap.
enum OTA {
    /// Packs the app, writes its build folder, and returns the link of the install page.
    static func publish(_ app: BuiltApp, for device: Device, store: Store) throws -> (token: String, url: String, note: String) {
        guard let tailscale = Tailscale.status(), tailscale.running, let host = tailscale.hostName else {
            throw Failure("Tailscale is not running. Start Tailscale on this Mac. OTA needs it.")
        }
        guard tailscale.hasCertificates else {
            throw Failure("The tailnet has no HTTPS certificates. Turn them on in the Tailscale admin console, on the DNS page.")
        }
        try check(try profile(of: app), for: device, now: Date())

        // One live build per app: a link to an older build must fail, not install old code.
        removeBuilds(of: app.bundleId, in: store.builds)

        let token = newToken()
        let base = "https://\(host):\(Tailscale.port)/\(token)"
        let folder = store.builds.appending(path: token)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(app.bundleId.utf8).write(to: folder.appending(path: "bundle-id"))

        try makeIPA(from: app, in: folder)
        try manifest(for: app, ipaURL: "\(base)/app.ipa").write(to: folder.appending(path: "manifest.plist"))
        try Data(installPage(for: app, manifestURL: "\(base)/manifest.plist", statePath: "/\(token)/state", built: Date()).utf8)
            .write(to: folder.appending(path: "index.html"))

        try Server.ensureRunning(store: store, port: Tailscale.port)
        let serve = Shell.run("tailscale", [
            "serve", "--bg", "--https=\(Tailscale.port)", "http://127.0.0.1:\(Tailscale.port)",
        ])
        guard serve.succeeded else {
            throw Failure("'tailscale serve' failed. \(Xcode.lastLines(serve.stderr + serve.stdout, 3))")
        }
        try waitForHTTPS(host: host, address: tailscale.address)

        let size = (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: "app.ipa").path))?[.size] as? Int ?? 0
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
            expiration: expiration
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

    /// The page that the user opens on the phone.
    ///
    /// After the tap on Install it asks the server every 2 seconds if the phone has the build.
    /// Then it shows an Open button, when the app has a URL scheme. iOS gives no way to start
    /// an app after an install without a tap, so this is the shortest way into the app.
    static func installPage(for app: BuiltApp, manifestURL: String, statePath: String, built: Date) -> String {
        let name = escapeHTML(app.name)
        let time = built.formatted(date: .abbreviated, time: .shortened)
        let open = app.urlScheme.map { "<a id=\"open\" class=\"button\" href=\"\($0)://\" hidden>Open \(name)</a>" } ?? ""
        return """
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Install \(name)</title>
            <style>
            :root { color-scheme: light dark; }
            body { font: 17px/1.4 -apple-system, system-ui, sans-serif; margin: 0; padding: 48px 24px; text-align: center; }
            h1 { font-size: 28px; margin: 0 0 4px; }
            p { margin: 0 0 32px; opacity: 0.6; }
            .button { display: block; max-width: 320px; margin: 0 auto 32px; padding: 14px; border-radius: 14px;
                background: #0a84ff; color: white; font-weight: 600; text-decoration: none; }
            .button.busy { opacity: 0.4; pointer-events: none; }
            [hidden] { display: none !important; }
            </style>
            </head>
            <body>
            <h1>\(name)</h1>
            <p>Version \(escapeHTML(app.version)), built \(escapeHTML(time))</p>
            <a id="install" class="button" href="itms-services://?action=download-manifest&amp;url=\(escapeHTML(manifestURL))">Install</a>
            <p id="step">Tap Install and confirm.</p>
            \(open)
            <script>
            const install = document.getElementById("install");
            const step = document.getElementById("step");
            const open = document.getElementById("open");
            let asking;
            install.addEventListener("click", () => {
              // A second tap would install again and close the app, so the button rests for 20 seconds.
              setTimeout(() => install.classList.add("busy"), 50);
              setTimeout(() => install.classList.remove("busy"), 20000);
              step.textContent = "Confirm the install, and stay on this page.";
              clearInterval(asking);
              asking = setInterval(async () => {
                const state = await fetch("\(statePath)?" + Date.now()).then(r => r.text()).catch(() => "");
                if (state !== "downloaded") return;
                clearInterval(asking);
                install.hidden = true;
                step.textContent = "Downloaded. iOS is installing it now.";
                setTimeout(() => {
                  if (open) {
                    open.hidden = false;
                    step.textContent = "If it does not open, wait a moment and tap again.";
                  } else {
                    step.textContent = "Installed. Open \(name) from the Home Screen.";
                  }
                }, 4000);
              }, 2000);
            });
            </script>
            </body>
            </html>
            """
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
