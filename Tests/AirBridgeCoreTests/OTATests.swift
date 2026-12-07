import Foundation
import Testing

@testable import AirBridgeCore

struct HTTPTests {
    @Test func parsesHead() {
        let head = HTTP.parseHead(Data("POST /log?x=1 HTTP/1.1\r\nHost: mac\r\nContent-Length: 12".utf8))
        #expect(head == HTTPHead(method: "POST", path: "/log", headers: ["host": "mac", "content-length": "12"]))
        #expect(head?.contentLength == 12)
    }

    @Test func rejectsBrokenRequestLine() {
        #expect(HTTP.parseHead(Data("nonsense".utf8)) == nil)
    }

    static let token = "abcdefgh12345678"

    @Test(arguments: [
        ("GET", "/health", Route.health),
        ("GET", "/\(token)/", .file(token: token, name: "index.html")),
        ("GET", "/\(token)", .file(token: token, name: "index.html")),
        ("GET", "/\(token)/manifest.plist", .file(token: token, name: "manifest.plist")),
        ("HEAD", "/\(token)/app.ipa", .file(token: token, name: "app.ipa")),
        ("GET", "/\(token)/icon.png", .file(token: token, name: "icon.png")),
        ("POST", "/log", .log),
        ("GET", "/\(token)/state", .state(token: token)),
        ("HEAD", "/\(token)/state", .notFound),
        ("GET", "/\(token)/meta.json", .notFound),
        ("GET", "/\(token)/../last.json", .notFound),
        ("GET", "/../../etc/passwd", .notFound),
        ("GET", "/SHORT/app.ipa", .notFound),
        ("GET", "/", .notFound),
        ("DELETE", "/\(token)/app.ipa", .notFound),
        ("POST", "/\(token)/app.ipa", .notFound),
    ])
    func routes(method: String, path: String, expected: Route) {
        #expect(HTTP.route(method: method, path: path) == expected)
    }

    @Test(arguments: [("com.example.app", true), ("a-b_c.1", true), ("../x", false), (".hidden", false), ("a/b", false), ("", false)])
    func bundleIdCheck(text: String, valid: Bool) {
        #expect(Server.isBundleId(text) == valid)
    }
}

struct OTATests {
    let app = BuiltApp(
        path: URL(fileURLWithPath: "/d/Hello.app"), bundleId: "dev.airbridge.hello", name: "Hello <App>",
        version: "1.2", executable: "Hello")
    let device = Device(name: "Doomile", udid: "UDID-1", osVersion: "27.2", developerMode: true, state: "unavailable", lastConnection: 0)
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func ipaHoldsOnlyTheAppFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "airbridge-test-\(UUID().uuidString)")
        let bundle = folder.appending(path: "Hello.app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let binary = bundle.appending(path: "Hello")
        try Data("binary".utf8).write(to: binary)
        // An extended attribute, as the build system and macOS add them.
        #expect(setxattr(binary.path, "com.example.note", "x", 1, 0, 0) == 0)

        let built = BuiltApp(path: bundle, bundleId: "x", name: "Hello", version: "1", executable: "Hello")
        try OTA.makeIPA(from: built, in: folder)

        let entries = Shell.run("unzip", ["-Z1", folder.appending(path: "app.ipa").path]).stdout
            .split(separator: "\n").map(String.init)
        #expect(entries == ["Payload/", "Payload/Hello.app/", "Payload/Hello.app/Hello"])
    }

    @Test func publishingRemovesOlderBuildsOfTheSameAppOnly() throws {
        let builds = FileManager.default.temporaryDirectory.appending(path: "airbridge-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: builds) }
        for (token, owner) in [("old1", "dev.airbridge.hello"), ("old2", "dev.airbridge.hello"), ("other", "com.example.other")] {
            let folder = builds.appending(path: token)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(owner.utf8).write(to: folder.appending(path: "bundle-id"))
        }

        OTA.removeBuilds(of: "dev.airbridge.hello", in: builds)

        #expect(try FileManager.default.contentsOfDirectory(atPath: builds.path) == ["other"])
    }

    @Test func noteGivesSizeAndWarnsAboutASlowOrMissingPhone() {
        #expect(OTA.note(size: 26_003_613, phoneOnline: true, path: .direct) == "The download is 26 MB.")
        #expect(OTA.note(size: 26_003_613, phoneOnline: true, path: nil) == "The download is 26 MB.")
        #expect(OTA.note(size: 26_003_613, phoneOnline: true, path: .relay("waw"))
            == "The download is 26 MB. The phone is reached through a Tailscale relay, which is slow: expect about 70 seconds.")
        #expect(OTA.note(size: 250_000_000, phoneOnline: true, path: .relay("waw")).hasSuffix("expect about 11 minutes."))
        #expect(OTA.note(size: 91_000, phoneOnline: false, path: nil).contains("turn Tailscale on on the phone"))
        #expect(OTA.note(size: 91_000, phoneOnline: true, path: .direct) == "The download is less than 1 MB.")
    }

    @Test func manifestNamesTheIPAAndTheApp() throws {
        let data = try OTA.manifest(for: app, ipaURL: "https://mac.ts.net:47443/t/app.ipa")
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let item = try #require((plist["items"] as? [[String: Any]])?.first)
        #expect((item["assets"] as? [[String: String]]) == [["kind": "software-package", "url": "https://mac.ts.net:47443/t/app.ipa"]])
        #expect((item["metadata"] as? [String: String]) == [
            "bundle-identifier": "dev.airbridge.hello", "bundle-version": "1.2", "kind": "software", "title": "Hello <App>",
        ])
    }

    func page(scheme: String? = nil, icon: String? = nil, source: String? = nil, note: String? = nil) -> String {
        var shown = app
        shown.urlScheme = scheme
        shown.build = "7"
        return InstallPage(
            app: shown, manifestURL: "https://mac.ts.net:47443/t/manifest.plist", statePath: "/t/state", iconPath: icon,
            built: now, size: 26_003_613, configuration: "Debug", macName: "Ada's Mac", deviceName: "Doomile",
            source: source, signing: "Development profile, valid until 3 Nov 2027", note: note
        ).html()
    }

    @Test func installPageShowsTheBuildFacts() {
        let page = page(source: "main · 1a2b3c4 · uncommitted changes")
        #expect(page.contains("<h1>Hello &lt;App&gt;</h1>"))
        #expect(page.contains("Version 1.2 (7) · Debug"))
        #expect(page.contains("<dt>Size</dt><dd>26.0 MB</dd>"))
        #expect(page.contains("<dt>Source</dt><dd>main · 1a2b3c4 · uncommitted changes</dd>"))
        #expect(page.contains("<dt>Signed</dt><dd>Development profile, valid until 3 Nov 2027</dd>"))
        #expect(page.contains("<dt>Bundle</dt><dd>dev.airbridge.hello</dd>"))
        #expect(page.contains("<strong>Ada&#39;s Mac</strong>") || page.contains("<strong>Ada's Mac</strong>"))
        #expect(page.contains("<strong>Doomile</strong>"))
        #expect(page.contains(#"href="itms-services://?action=download-manifest&amp;url=https://mac.ts.net:47443/t/manifest.plist""#))
    }

    @Test func installPageCarriesThePackageAndItsFlight() {
        let page = page()
        #expect(page.contains(#"<g id="carrier"><g id="package">"#))
        #expect(page.contains("const send = share =>"))
        // The status line says the speed, and the icon carries the install pie.
        #expect(page.contains("const measure = sent =>"))
        #expect(page.contains(#"<div class="pie" id="pie"><i></i></div>"#))
        // The page honors a reader who asked for less motion.
        #expect(page.contains("prefers-reduced-motion"))
    }

    @Test func installPageSaysNothingWhenTheAppOpened() {
        // Safari goes to the back when the app opens. The line about an unfinished install is then dropped.
        #expect(page(scheme: "hello-app").contains("if (document.hidden) clearTimeout(unopened)"))
    }

    @Test func installPageLeavesOutWhatItDoesNotKnow() {
        let page = page()
        #expect(!page.contains("<dt>Source</dt>"))
        #expect(!page.contains("What changed"))
        // No icon file: the first letter of the name stands in.
        #expect(page.contains(#"<div class="icon monogram" id="icon" aria-hidden="true">H<div class="pie" id="pie">"#))
        // No URL scheme: the script gets no address to open.
        #expect(page.contains(#""open":null"#))
    }

    @Test func installPageShowsIconNoteAndOpenAddress() {
        let page = page(scheme: "hello-app", icon: "/t/icon.png", note: "Add a <heart> button")
        #expect(page.contains(#"<div class="icon" id="icon"><img src="/t/icon.png""#))
        #expect(page.contains("<h2>What changed</h2><p>Add a &lt;heart&gt; button</p>"))
        #expect(page.contains(#""open":"hello-app:\/\/""#))
    }

    @Test func installPageLoadsNothingFromOutsideTheMac() {
        let page = page(icon: "/t/icon.png")
        // The font is inside the page. No stylesheet, script, picture or font comes from another address.
        #expect(page.contains(#"url("data:font/woff2;base64,"#))
        #expect(!page.contains("<link"))
        #expect(!page.contains(#"src="http"#))
        #expect(!page.contains(#"url("http"#))
    }

    @Test func aValueCannotLeaveTheScript() {
        var hostile = app
        hostile.name = #"</script><script>alert(1)</script>"#
        let page = InstallPage(
            app: hostile, manifestURL: "https://mac/t/manifest.plist", statePath: "/t/state", iconPath: nil, built: now,
            size: 1, configuration: "Debug", macName: "Mac", deviceName: "Phone", source: nil, signing: nil, note: nil
        ).html()
        #expect(!page.contains("<script>alert(1)</script>"))
    }

    @Test func stateTellsThePageWhereTheDownloadIs() {
        #expect(Server.stateJSON(downloaded: false, sent: nil, size: 100) == #"{"state":"waiting","sent":0,"size":100}"#)
        #expect(Server.stateJSON(downloaded: false, sent: 40, size: 100) == #"{"state":"downloading","sent":40,"size":100}"#)
        #expect(Server.stateJSON(downloaded: true, sent: nil, size: 100) == #"{"state":"downloaded","sent":100,"size":100}"#)
    }

    @Test func logPostsComeFromTheAppOnly() {
        func post(_ headers: [String: String]) -> HTTPHead { HTTPHead(method: "POST", path: "/log", headers: headers) }
        // The drop-in sends JSON and names no page.
        #expect(Server.isFromApp(post(["content-type": "application/json"])))
        // A page in a browser names itself, also when it sends JSON.
        #expect(!Server.isFromApp(post(["content-type": "application/json", "origin": "https://example.com"])))
        #expect(!Server.isFromApp(post(["content-type": "application/json", "sec-fetch-site": "cross-site"])))
        // What a page may send to another site without a question first.
        #expect(!Server.isFromApp(post(["content-type": "text/plain"])))
        #expect(!Server.isFromApp(post([:])))
    }

    @Test func signingIsSaidInWords() {
        let expiry = Date(timeIntervalSince1970: 1_000_000)
        let day = expiry.formatted(date: .abbreviated, time: .omitted)
        #expect(Profile(devices: ["A"], allDevices: false, expiration: expiry, development: true).summary == "Development profile, valid until \(day)")
        #expect(Profile(devices: ["A"], allDevices: false, expiration: expiry).summary == "Ad Hoc profile, valid until \(day)")
        #expect(Profile(devices: [], allDevices: true, expiration: expiry).summary == "Enterprise profile, valid until \(day)")
    }

    @Test func tokensPassTheRouteCheck() {
        #expect(HTTP.isToken(OTA.newToken()))
        #expect(OTA.newToken() != OTA.newToken())
    }

    @Test func profileMustBeCurrentAndNameTheDevice() throws {
        let good = Profile(devices: ["UDID-1"], allDevices: false, expiration: now + 60)
        try OTA.check(good, for: device, now: now)
        try OTA.check(Profile(devices: [], allDevices: true, expiration: now + 60), for: device, now: now)
        #expect(throws: Failure.self) { try OTA.check(Profile(devices: ["OTHER"], allDevices: false, expiration: now + 60), for: device, now: now) }
        #expect(throws: Failure.self) { try OTA.check(Profile(devices: ["UDID-1"], allDevices: false, expiration: now - 60), for: device, now: now) }
    }

    @Test func parsesProfilePlist() throws {
        let plist: [String: Any] = ["ExpirationDate": now, "ProvisionedDevices": ["A", "B"]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        #expect(OTA.parseProfile(data) == Profile(devices: ["A", "B"], allDevices: false, expiration: now))
    }
}

struct StatusTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func ota() -> Deployment {
        Deployment(time: start, transport: "ota", device: "Doomile", bundleId: "x", status: "awaiting_user_install", url: "u", token: "t1")
    }

    @Test func directKeepsItsStatus() {
        let direct = Deployment(time: start, transport: "direct", device: "Doomile", bundleId: "x", status: "launched")
        #expect(Store.status(of: direct, events: []) == "launched")
    }

    @Test func otaWaitsUntilThePhoneFetchesThisBuild() {
        let otherBuild = Event(kind: .downloaded, time: start + 5, token: "t0")
        #expect(Store.status(of: ota(), events: [otherBuild]) == "awaiting_user_install")
        #expect(Store.status(of: ota(), events: [Event(kind: .downloaded, time: start + 5, token: "t1")]) == "downloaded")
    }

    @Test func aLaunchCountsOnlyAfterTheDownload() {
        let download = Event(kind: .downloaded, time: start + 10, token: "t1")
        let oldLaunch = Event(kind: .launched, time: start + 2, bundleId: "x")
        let newLaunch = Event(kind: .launched, time: start + 30, bundleId: "x")
        let otherApp = Event(kind: .launched, time: start + 30, bundleId: "y")
        #expect(Store.status(of: ota(), events: [oldLaunch, download]) == "downloaded")
        #expect(Store.status(of: ota(), events: [oldLaunch, download, otherApp]) == "downloaded")
        #expect(Store.status(of: ota(), events: [oldLaunch, download, newLaunch]) == "launched")
        #expect(Store.status(of: ota(), events: [oldLaunch]) == "awaiting_user_install")
    }

    @Test func eachAppKeepsItsOwnLastRun() throws {
        let store = Store(root: FileManager.default.temporaryDirectory.appending(path: "airbridge-test-\(UUID().uuidString)"))
        try store.prepare()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let first = Deployment(time: start, transport: "ota", device: "Doomile", bundleId: "app.one", status: "awaiting_user_install", url: "u1", token: "t1")
        let second = Deployment(time: start + 1, transport: "direct", device: "Doomile", bundleId: "app.two", status: "launched")
        try store.save(first)
        try store.save(second)

        #expect(store.lastDeployment() == second)
        #expect(store.lastDeployment(bundleId: "app.one") == first)
        #expect(store.lastDeployment(bundleId: "app.none") == nil)
    }

    @Test func eventsSurviveTheFile() throws {
        let store = Store(root: FileManager.default.temporaryDirectory.appending(path: "airbridge-test-\(UUID().uuidString)"))
        try store.prepare()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let event = Event(kind: .downloaded, time: start, token: "t1")
        store.record(event)
        store.record(Event(kind: .launched, time: start + 1, bundleId: "x"))
        #expect(store.recordedEvents().count == 2)
        #expect(store.recordedEvents().first == event)
    }
}
