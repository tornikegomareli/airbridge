# Remote iOS deployment: research findings

Research date: 2026-12-05. Target setup: macOS 27.2, Xcode 27.2, Tailscale, iPhone on iOS 26.x or 27.x.

Nothing in this file was tested on a device by the researcher. Every claim comes from a document, from source code, or from a test that a maintainer wrote down.

## How to read this file

Terms used with one meaning:

- **phone**: the target iPhone.
- **control channel**: the RemotePairing TCP connection to the phone's `_remotepairing._tcp` port (49152 as seen by three projects).
- **developer tunnel**: the encrypted CoreDevice tunnel that carries RSD and the developer services (install, launch, debug).
- **bridge**: a Bonjour stand-in record on the Mac plus a TCP relay to the phone over the VPN.

Evidence labels:

- **Doc**: a source states it.
- **Code**: source code shows it. The file path and commit are given.
- **Test record**: a maintainer wrote down a test with a device model and an OS version.
- **Inference**: a conclusion of this research. It is not a fact.

Source tags such as `[R1]` point to section 6.

Quote checking:

- Checked against the raw text: Apple documentation and release notes, [A12], [A20], [A21], [A22], [N1], [I2], [T1] to [T5], all repository files, and all GitHub issue and commit text.
- Read through a fetch tool that summarizes, so the wording is not byte-checked: [A16], [A17], [A18], [A19], [A23], [A25], [T7], [F1], [N2].

## 1. Verdict table

| # | Claim | Verdict | Evidence in one line | Source |
|---|---|---|---|---|
| 1 | iOS 17 introduced CoreDevice, RemotePairing, RSD, RemoteXPC and encrypted tunnels. USB also uses the network stack. Cited: TN3158. | Partly true | The architecture is real. TN3158 states only that "Xcode 15 uses a network-based interface to communicate with Apple devices connected to the Mac with a USB cable" and that the traffic is link-local IPv6. TN3158 does not name CoreDevice, RemotePairing, RSD, RemoteXPC or device tunnels. Apple uses "CoreDevice" elsewhere (Xcode 27 release notes). The other names come from pymobiledevice3's protocol notes and the rppairing spec. | [A1] [A5] [P3] [I2] |
| 2 | RoamRun exists and does remote Xcode deployment and debugging over a mesh VPN. It needs Wi-Fi to start and survives some moves to cellular. | Confirmed | MIT, v0.14.0, last commit 2026-12-03. README: "Cellular alone can't start a connection". PR #40 records a session that stayed up 1 h 20 min on 5G. RoamRun does more than the blueprint assumes: CLI, MCP server, OTA page, agent skill. | [R1] [R3] |
| 3 | Nuticast does Bonjour proxying and CoreDevice forwarding and says cellular-only is unsupported. | Confirmed | Page text: "The iPhone is on cellular. Cellular does not work." The only reason given: "Apple's wireless debugging doesn't run the same way over cellular." No mechanism is given. | [N1] |
| 4 | pymobiledevice3 can connect to a paired device by explicit address, over a VPN, without Bonjour. | Confirmed | Docs: "Where bonjour does not reach the device, e.g. over a VPN, `--remotepairing-host HOST[:PORT]` ... connects to it at that address instead. PORT defaults to 49152." Lockdown by address: `--mobdev2-host`, `create_using_tcp`, `create_using_mobdev2`. | [P1] [P2] |
| 5 | Virtual local device bridge: republish the phone's Bonjour record on the Mac, relay over the VPN, and Apple's `remotepairingd`, Xcode and `devicectl` use the remote phone. | Confirmed | Two shipping products do this. RoamRun has test records on iOS 27.0 (2026-09-30) and with Xcode 27.2 (2026-11-26). `remotepairingd` binds its connection to the interface where it found the record. | [R1] [R3] [N1] |
| 6 | A custom VPN does not make iOS expose developer services on cellular. | Confirmed in effect. The mechanism is not verified. | The limit is on the phone. It is not Bonjour and not Tailscale. On cellular only, the phone refuses new control channel and lockdown connections, even when they arrive through a VPN interface. A developer tunnel that was set up on Wi-Fi keeps working on cellular. | [J2] [R2] [R3] [K1] [V2] |
| 7 | iOS installs development-signed and ad hoc builds over the air through an `itms-services` manifest, with a user tap. | Partly true | Apple documents `itms-services` for in-house (Enterprise) builds only. Ad Hoc works in practice: RoamRun's commit states an install "onto an iPhone on cellular with no Wi-Fi". Development-signed OTA is not verified. RoamRun refuses such a build "since iOS would only fail obscurely". | [A12] [A13] [R4] [R1] |
| 8 | The installer cannot be assumed to inherit Safari's session. It needs retries and HTTP range requests. | Unverifiable (session, retries). Contradicted in one case (ranges). | Apple states only "Make sure that users are authenticated". RoamRun's OTA server is "GET and HEAD, no ranges, no keep-alive" and its installs work. Large IPAs were not tested by any source. | [A12] [R1] |
| 9 | TestFlight latency for an internal tester build. | Unverifiable as a number | Apple publishes no processing time. Apple states that a build "needs to be processed", that an email follows, and that more than 24 hours in Processing "may be an issue". | [A20] [A21] |

First-party TestFlight statements behind claim 9:

- "the build needs to be processed in Apple's system before it appears in App Store Connect." "You'll receive an email when this process is complete." [A20]
- "If you upload a build and it remains in the Processing state for more than 24 hours, there may be an issue." [A21]
- Up to 100 internal testers. "You can choose to automatically distribute builds to internal groups or add them manually." "You must always manually add builds created by Xcode Cloud to groups". [A19]
- Beta review is described for external testers only. [A18]
- TestFlight app: automatic updates allow "the latest available beta builds to install automatically". "TestFlight will notify you each time a new build is installed on your device." Apple gives no install delay. [A22]
- "Specify encryption use for your build to avoid the beta being marked as Missing Compliance." [A23]

## 2. Findings

### A. Reaching the phone over a VPN, including cellular

**Result: over a VPN on Wi-Fi, yes. On cellular only, no new connection. An existing developer tunnel survives.**

What works on Wi-Fi through a VPN:

- **Control channel over Tailscale.** Test record, iPhone 15 Pro, iOS 27.0: "Direct over Tailscale, same record, same Wi‑Fi: pair‑verify succeeds." [R2]
- **Lockdown (TCP 62078) and CoreDeviceProxy over a VPN.** Code: JitStreamer-EB takes the phone's VPN address, opens lockdown with a pairing file, starts a heartbeat, calls `CoreDeviceProxy::connect`, builds an in-process tunnel and connects to RSD (`src/main.rs` lines 401-470, commit `a670ae9`). The repo has a Tailscale install guide. [J1]
- **A packet arriving through a Network Extension tunnel reaches the system daemons.** Code: LocalDevVPN reads each IPv4 packet from the tunnel, swaps source and destination address, and writes it back (`TunnelProv/PacketTunnelProvider.swift` lines 82-95, commit `ea9a6f4`). StikDebug uses that loop to reach the phone's own control channel at `10.7.0.1`. [V1] [K1]

What fails on cellular only:

| Source | Statement | Type |
|---|---|---|
| jkcoxson, owner of JitStreamer-EB and `idevice` | "Cellular is strictly disallowed by lockdown." Later: "That's unfortunately the expected result from trying to activate over cellular." | Doc, maintainer, 2025-03-23 [J2] |
| RoamRun PR #40 | "On cellular the iPhone doesn't answer RemotePairing, so the control channel goes away for good when the device leaves Wi‑Fi. Apple's tunnel, set up on Wi‑Fi, keeps working." | Test record, iPhone 15 Pro, iOS 27.0 [R3] |
| RoamRun PR #40 | "Tailscale back on, still on 5G: stayed Waiting, as expected, since a new tunnel needs 49152." | Test record [R3] |
| RoamRun code | `/// On cellular the iPhone doesn't answer RemotePairing` (`Sources/RoamRun/Bridge/ProxyBridge.swift:870`). `(on cellular the device refuses every port ...)` (`Sources/RoamRun/App/AppCoordinator.swift:1359`). Commit `e9ab664`. | Code [R1] |
| `roamrunctl` README | "A device using cellular alone will not accept these new connections." | Doc [R1] |
| StikDebug code | A `.cellular` problem case whose title is "Enable Airplane Mode". A notice: "Connected over Airplane Mode. You can now disable Airplane Mode if you wish, StikDebug will remain connected." (`StikDebug/Services/ConnectionDiagnostics.swift` lines 22, 160, 172, commit `63713ea`). | Code [K1] |
| StosVPN collaborator | "Have the VPN enabled and disable cellular / enable airplane mode" | Doc, maintainer, 2025-05-25 [V2] |
| Nuticast | "Cellular does not work." | Doc, vendor [N1] |
| JitStreamer-EB issue #41 | A contributor claimed that a Tailscale exit node made cellular work. The same person retested and withdrew it: "Sorry, I guess it doesn't work ... I got the error 'socket io failed'". | Anecdote [J2] |

What survives on cellular:

- **A developer tunnel set up on Wi-Fi.** Test record: "Bridged over Tailscale from another Wi‑Fi, then moved to 5G. It stayed `connected` and Ready for 1 h 20 min; Run and a breakpoint worked after 3 and after 10+ min." [R3]
- **A held RemotePairing connection (iOS 27).** Doc: "A connection that was open stayed open when the device's Wi-Fi was switched off (seen on iOS 27.0)." [R1 `docs/device-control.md`]
- **A phone that goes from the Mac's own Wi-Fi to cellular loses the session.** `remotepairingd` used the direct LAN path over IPv6 link-local and never the bridge. Test record. [R2]

Other device-side checks found:

- **Loopback is rejected.** Test record, iOS 27.0 (24A437). The phone's log: `remotepairingdeviced: tcp-1205: Rejecting control channel connection originating from local machine`. This holds for an ordinary app and for a Network Extension. [R2]
- **StikDebug moved from lockdown to RemotePairing.** Commit `c780843` (2026-03-27, by jkcoxson): "Replace lockdown code with rppairing (#354)". No maintainer statement gives the reason. A SideStore user issue says "On versions iOS 26.4+, Lockdown is not supported". That is a user report. [K1] [SS1]
- **Conflict to note.** pymobiledevice3's current docs describe lockdown over the LAN on port 62078 and mention iOS 27.2 behaviour ("iOS and tvOS 27.2 do so within seconds"). So lockdown over a LAN still works on iOS 27.2 by that doc. Whether it works through a VPN interface on iOS 26.4 or later is **not verified**. [P2]

What the evidence proves and what it does not:

- It proves, with one test record and several maintainer statements, that a new connection fails on cellular only. The phone tested was one iPhone 15 Pro on iOS 27.0. The lockdown statements date from 2025.
- It does not prove the mechanism. No source shows the iOS code path.
- **Inference**: the daemons refuse when the phone's active network path is cellular, whatever interface the packet arrives on. Three facts support this: the refusal also happens for an on-device loopback VPN (StikDebug), the same loopback VPN works in Airplane Mode, and an existing tunnel survives the move to cellular.
- Secondary only: one blog claims that StosVPN works on cellular. The StosVPN collaborator's statement above contradicts it.

### B. Tailscale on iOS

**Inbound connections.**

- Doc: "iOS does not support blocking incoming connections." Shields-up exists on macOS, Windows and Linux only. Tailnet access rules still apply. [T4]
- Test record: pair-verify to the phone's control channel succeeds over Tailscale on Wi-Fi. [R2]
- Doc, consequence: "Other members of your tailnet can reach the device's pairing port. Pairing verification rejects them". [R1 `docs/troubleshooting.md`]

**Reliability.**

- Doc: VPN On Demand exists since Tailscale 1.48 for iOS. The default policy is meant to "ensure that the VPN remains active in the event of a system restart, auto-update, crash". Rules can be set per Wi-Fi, cellular and Ethernet. "you can only have one VPN app with On Demand enabled at any given time." [T3]
- Tailscale's docs say nothing about behaviour while the phone is locked or asleep. [T3] [T7]
- Doc, RoamRun: "when the device sleeps, Tailscale on it pauses too. While debugging, keep it unlocked with its screen on." [R1 `docs/troubleshooting.md`]
- Doc, RoamRun: "Tailscale on iOS has been seen to stop passing traffic after sleep or a network change while it still looks connected ('MagicSock function ReceiveIPv4 is not running'). Turn the VPN off and on." [R1]
- Tailscale's issue tracker has open reports of the same class. #19504 (open since 2026-04-23, 81 comments): the data plane dies while the client shows Connected. #22268 (open): the tunnel stays dead after leaving a Wi-Fi with no internet. #21355 (open): the iOS client tears down the tunnel during large uploads. #22193 (closed): the client stops passing traffic on cellular while it shows Connected. These are user reports. [T6]
- Network Extension memory: Tailscale's blog (2021-10-07) states "We get 15MB" and "When we use too much memory, iOS snipes our network extension, and your VPN access goes down." The limit on current iOS is **not verified**. [T5]

### C. Library choice for the Direct engine

| | pymobiledevice3 | go-ios | libimobiledevice | idevice |
|---|---|---|---|---|
| Version read | v11.69.1, commit `a49b9e7`, 2026-12-03 | v1.3.2, commit `ce32dae`, 2026-11-20 | 1.4.0, commit `a7c6a13`, 2026-11-25 | 0.1.68, commit `49e9584`, 2026-12-02 |
| Language | Python 3.9+ | Go | C | Rust, with C FFI and C++ bindings |
| License | GPL-3.0-or-later (`pyproject.toml`) | MIT | LGPL-2.1-or-later (file headers) | MIT |
| iOS 17+ developer tunnel | Yes. In-process tunnel with no root on iOS 17.4+. Kernel tunnel needs root. | Yes. README: "you need to run `sudo ios tunnel start`". A userspace mode exists (`ENABLE_GO_IOS_AGENT=user`, `cli_setup.go:92`). | No. A search of `src`, `include`, `tools` for CoreDeviceProxy, RemoteXPC, RSD and remotepairing finds nothing. | Yes. Features `core_device_proxy`, `tunnel_tcp_stack` (in-process), `remote_pairing`, `rsd`. |
| Connect by address | Yes: `--remotepairing-host`, `--mobdev2-host` | Not found. A search for 62078, `_remotepairing`, mobdev2 and a TCP dial finds nothing. | `-n, --network` uses the host's usbmuxd network devices | Yes: `--host` plus `--pairing-file` (`tools/src/main.rs:123-455`) |
| Install | `apps install` | `ios install` | Not in this repo | `installation_proxy` |
| Launch | `developer dvt launch`, `developer core-device launch-application --console` | `ios launch` | No (needs the tunnel) | `dvt` process control |
| Logs | `syslog live`, `developer dvt oslog` | `ios syslog`, `ios ostrace` | `idevicesyslog`, `os_trace_relay` added in 1.4.0 | `syslog_relay`, `os_trace_relay` |
| Debug server | `developer debugserver`. An external `lldb` needs a kernel tunnel, `--native`, or `start-server --local-port`. | `ios debug` | `idevicedebug` (lockdown path, no tunnel) | `debug_proxy` |
| Screenshot | `developer dvt screenshot` | `ios screenshot` | `idevicescreenshot` | `screenshotr`, and a display stream used by RoamRun |
| Call from Swift | Child process. Docs have a machine-readable output guide. A remote `tunneld` HTTP API also exists. | Child process. README: "All output as JSON". | Link the C library | Link a static library through the C ABI. RoamRun does this (`Rust/RoamRunDevice`, `Sources/DeviceControl`). `swift/Package.swift` expects a prebuilt `IDevice.xcframework`. |
| Maintenance | Active. Commits in the last week. | Active. 118 open issues and pull requests. | Active commits. Last release 1.4.0. 850 open issues and pull requests. | Active. README: "Breaking changes will happen at each point release until 0.2.0" and "development and research stage". |

Sources: [P1] [P2] [G1] [L1] [I1] [R1].

pymobiledevice3 privilege details (Doc, [P1]):

- `lockdown start-tunnel`, `remote start-tunnel` and `remote tunneld` create a TUN device and need root. Code: `@sudo_required` on `cli_start_tunnel` (`pymobiledevice3/cli/lockdown.py:341-356`).
- The default in-process tunnel needs no root. It serves iOS 17.4+ through CoreDeviceProxy, or a network-paired phone through `--remotepairing` and `--remotepairing-host`.
- iOS 17.0 to 17.3 has no CoreDeviceProxy. Only the RemotePairing path (QUIC) reaches it.
- Code: `tunneld` also builds a CoreDeviceProxy tunnel over a network lockdown connection (`pymobiledevice3/tunneld/server.py:552-590`, `CoreDeviceTunnelProxy.create(lockdown)`).
- The network pairing record must exist first: "The device must already be paired for the network (`pymobiledevice3 lockdown remotepairing --pair` over USB)".
- Library entry: `UserspaceRsdTunnel(serial=udid, remotepairing_address=("192.0.2.1", 49152))` (`pymobiledevice3/remote/userspace_tunnel.py:945`).

License meaning for a distributed product. This is not legal advice.

- **GPL-3.0-or-later (pymobiledevice3).** A product that includes or links it must meet the GPL for the combined work. The FSF FAQ states that "pipes, sockets and command-line arguments are communication mechanisms normally used between two separate programs", and that intimate data exchange "could be a basis to consider the two parts as combined". The FAQ calls this "a legal question". A closed-source product that bundles pymobiledevice3 needs a legal review. [F1]
- **MIT (go-ios, idevice).** Keep the copyright notice. RoamRun ships a `THIRD-PARTY-LICENSES.txt` for the Rust crates.
- **LGPL-2.1-or-later (libimobiledevice).** Dynamic linking is the usual route.
- **AGPL-3.0 (StikDebug) and AGPLv3 or paid (JitStreamer-EB).** Read for facts only. Do not copy code.

**Inference**: `idevice` is the only one of the four that is permissively licensed, links into a Swift program, and has RemotePairing by address. Its API is not stable. RoamRun pins `=0.1.68` and patches it from a fork (`mh-mobile/idevice`, rev `89cdb24`).

### D. Apple's own tools

`devicectl` (Doc, [A3] unless marked):

- Install: `devicectl device install app --device <uuid|ecid|udid|name> <path>`.
- Launch: `devicectl device process launch --device <...> <bundle-identifier-or-path>`. Environment variables: `--environment-variables`.
- Console: "`devicectl device process launch` now supports a `--console` option to capture standard output and standard error from the launched app and to wait until the app exits." Xcode 16. [A6]
- Device info: `devicectl device info details`, `devicectl device info lockState`.
- Files: `devicectl device info files`, `devicectl device copy to`, `devicectl device copy from`. Domains: `appDataContainer`, `appGroupDataContainer`, `systemCrashLogs`, `temporary`.
- Mount point: `~/Library/Developer/CoreDevice/DeviceFS`.
- Sysdiagnose: `xcrun devicectl device sysdiagnose`. Xcode 26.1. [A7]
- Developer disk images: `devicectl manage ddis`. Xcode 16. [A6]
- Pairing: `devicectl manage pair` for a cabled device. It also pairs Apple TV and Apple Vision Pro wirelessly.
- JSON: `--json-output`. Xcode 27: "–json-output now fully supports passing JSON output to stdout." JSON version 5 deprecates `hardwareProperties`, `deviceProperties`, `connectionProperties` in favour of `properties`. [A5]
- Reboot: "`simctl` and `devicectl` now support rebooting a simulator using the reboot command." [A5]
- Screenshot: Code, RoamRun runs `devicectl --quiet device capture screenshot --device <udid>` and says it "was run with Xcode 26.3 and later" (`Sources/RoamRun/CLI/CLI+Control.swift:369-376`). Apple's doc page does not list this subcommand. [R1]
- Terminate: **not verified**. Apple's doc page does not list it. `devicectl help device process` settles it.
- Attach a console to a running app: Doc, RoamRun: "`devicectl` cannot attach a console to one that is already running." [R1 `docs/cli.md`]

Addressing a device:

- Doc: "the `--device` option followed by the UUID, ECID, UDID, or name". [A3]
- Xcode 16 release note: "name, DNS name, CoreDevice identifier, UDID, serial number, or ECID". [A6]
- No Apple source lists an IP address. What "DNS name" accepts is **not verified**.
- Doc, RoamRun: `remotepairingd` "ties its connection to the network interface where it found the device (as seen), so advertising the device's VPN address is not enough either." [R1 `docs/how-it-works.md`]

Xcode 26 and 27, remote and off-LAN:

- Xcode 27 adds Device Hub and network pairing: "Device Hub adds a new way to pair iPhone, iPad and Apple Watch running iOS 27/iPadOS 27/watchOS 27 and later over a network." [A5]
- The pairing needs one network: "ensure that the device is on the same Wi-Fi network as your Mac so that it can discover it." [A2]
- After a cable pairing: "run apps on the device through Xcode using Wi-Fi with IPv6 enabled on the same network as your Mac." [A2]
- A search of the release notes for Xcode 26.0 to 27.3 beta 2 for VPN, tunnel, cellular and off-LAN finds no feature for a phone on another network. [A5] [A10] [A11]
- Xcode 27.3 beta 2: drop an `.app` or `.ipa` on a device in Device Hub to install it. [A11]
- Xcode has its own MCP server. Xcode 26.3 added it. Xcode 27 adds tools "to debug projects by manipulating the active run state, interacting with and reading the contents of the debugger console; listing and switching between available schemes and run destinations". A preview runs without an open workspace: `sudo xcrun mcp-server enable`, with `--unsafe-always-allow-all-agents` for unattended use. [A9] [A5]
- Xcode 27 note "Agents can now boot simulators, install and launch apps, synthesize touch events, and capture screenshots" names simulators only. [A5]

Unified log from the command line:

- `log stream` has no device option in the macOS 27.2 man page. [A26]
- `log collect` has `--device`, `--device-name` and `--device-udid`: "Collect system logs from paired device". This is a snapshot, not a stream. [A26]
- `devicectl ... --console` gives stdout and stderr of an app that `devicectl` launched. [A6]
- Console.app shows an attached device's log. That is a GUI. [A25]
- **Result**: no official command streams a physical device's unified log. Third-party tools do it through `os_trace_relay` (see C).

### E. Device-side preconditions

Pairing:

- Doc: "Upgrade your iPhone or iPad to iOS or iPadOS 27 or later to wirelessly pair it; otherwise, use a cable." The wireless path needs the same Wi-Fi and a PIN. [A2]
- Doc: "If you upgrade the operating system later, you'll need to pair the device again." This sentence is in the wireless pairing section. [A2]
- Doc: "After the device restarts, its pairing port may have changed". "Xcode has also needed the device on USB once after a restart, to prepare it again." [R1 `docs/troubleshooting.md`]
- Doc: "resetting or changing your device's passcode will invalidate its pairing file." [K1 `PAIRING.md`]
- A Mac that was never near the phone can be paired on iOS 27 and Xcode 27 if something on the phone's Wi-Fi relays the pairing offer. RoamRun documents three ways. [R1 `docs/far-mac.md`]
- A lockdown connection over TCP cannot create a pairing: "A device does not pair with a network host this way". [P2 `pymobiledevice3/lockdown.py:1695-1730`]

Developer Mode:

- Doc: Developer Mode covers "building and running an app from Xcode, or installing an `.ipa` file with" Apple Configurator. It "doesn't affect ordinary installation techniques, such as buying apps from the App Store or participating in a TestFlight team." Turning it on restarts the phone and asks for the passcode. [A4]
- Doc, WWDC22: "deploying your application through TestFlight or using Enterprise in-house distribution does not require Developer Mode." "You should turn Developer Mode on if you need to run and install development signed applications". [A16]
- Apple does not mention Ad Hoc builds. Doc, RoamRun: "An Ad Hoc build needs Developer Mode on to launch, on iOS 16 and later." [R1 `docs/ota.md`]

Developer Disk Image (DDI):

- Doc: the DDI "is unmounted by every reboot, including the one an iOS update ends with." [P1 `docs/guides/troubleshooting.md`]
- Doc: on iOS 17+, the `com.apple.coredevice.*` services (screenshots, HID input, apps, files) come from the mounted DDI. The DVT services do not need it. [P1]
- Doc: iOS 17.0 to 26.x use a `PersonalizedDMG`. iOS 27 uses a Cryptex1 DDI installed through `cryptexd`. [P1 `docs/guides/cli-recipes.md`]
- Code: the host asks Apple's signing server for the ticket. The mounter first asks the phone for a stored manifest, then falls back to TSS (`pymobiledevice3/services/mobile_image_mounter.py:410-452`). [P2]
- Code comment: CoreDevice uses `gs.apple.com` and caches the ticket: "repeated DDI installs make no TSS request at all (verified with tcpdump ...)" (`pymobiledevice3/restore/tss.py:16-36`). [P2]
- **Result**: the Mac must reach Apple the first time. The phone does not. Whether a DDI mount works over a bridge after a reboot away from home is **not verified**. RoamRun's note about USB after a restart points to a problem here.

Unlocked and awake:

- Doc: "unlock the device before entering `devicectl` commands." [A3]
- Doc, RoamRun CI: the phone must be "unlocked once since it started". The locked or asleep case is listed under "Not tried". [R1 `docs/ci.md`]
- Doc, pymobiledevice3: "Pairing (and some lockdown operations) require the device to be unlocked." [P1]
- Whether install and launch work on a locked phone over an existing developer tunnel is **not verified**.

### F. OTA details

Export method names:

- Doc: Xcode's UI names are "Release Testing" and "Debugging". The Custom flow still shows "Ad Hoc" and "Development". [A14] [A15]
- Doc, RoamRun: `xcodebuild -exportArchive` with `"method": "release-testing"` makes a Release Testing (Ad Hoc) IPA. [R1 `docs/ota.md`]
- Local check, Xcode 27.2: the `IDEDistribution` binary contains the strings `ad-hoc`, `development`, `app-store`, `app-store-connect`, `enterprise`, `developer-id`, `mac-application`, and a format string `%@ (deprecated: use %@)`. A byte search does not find `release-testing` or `debugging`. [A27]
- Secondary only: forum posts quote `xcodebuild -help` with `ad-hoc` deprecated for `release-testing` and `development` for `debugging` since Xcode 15.3.
- The Xcode release notes for 15.3 do not mention the rename. The exact plist values are **not verified**. `xcodebuild -help` settles it.
- Local check, Xcode 27.2: the same binary has the help text for the `manifest` key: "For non-App Store exports, users can download your app over the web by opening your distribution manifest file in a web browser." Sub-keys: `appURL`, `displayImageURL`, `fullSizeImageURL`. [A27]

Manifest (Doc, [A13]):

- Top key `items`. Each item has `assets` and `metadata`.
- Asset: `kind` = `software-package`, `url` ("The URL needs to start with `https://`"). Optional `sha256`, or `sha256s` with `sha256-size`. MD5 keys exist. SHA-256 wins when both are present.
- Metadata: `bundle-identifier` (required), `kind` = `software` (required), `title` (required), `bundle-version`, `subtitle`.
- Apple's example also has a `display-image` asset.

Server rules (Doc, [A12], written for in-house builds):

- "They need to be downloaded from a website whose address begins with HTTPS."
- "Installation fails if a self-signed certificate doesn't have a trusted anchor and can't be validated by the device."
- MIME types: `application/octet-stream` for `.ipa`, `text/xml` for `.plist`.
- The link form: `itms-services://?action=download-manifest&url=https://.../manifest.plist`.
- "Verification of the provisioning profile requires internet connectivity."
- iOS 18 and later: in-house apps installed by hand "require a device restart to complete the trust of the provisioning profile."

Provisioning:

- Doc: an Ad Hoc or Debugging export installs on "devices your team registers". Apple's install path for these files is "Device Hub or Apple Configurator". Apple's page does not mention a web install for them. [A14]
- Code: RoamRun tells Development from Ad Hoc by `get-task-allow` in the embedded profile and refuses Development, App Store builds and expired profiles (`Sources/RoamRun/OTA/OTA.swift:265-292`). [R1]

`tailscale serve`:

- Doc: "Tailscale Serve requires you to enable HTTPS certificates in your tailnet." Names have the form `device-name.tailnet-name.ts.net`. Enabling HTTPS needs MagicDNS. [T1] [T2]
- Doc: certificates come from Let's Encrypt. "the machine names are still published in the public ledger." [T2]
- Doc: "Serving a file, directory, or Unix socket requires root." "Forwarding a port does not require root." On macOS, serving files is limited to the open source client. [T1]
- Doc: Serve adds identity headers (`Tailscale-User-Login` and others) for user devices. Access rules apply. [T1]
- Code and Doc: RoamRun runs a loopback HTTP server and lets `tailscale serve` proxy to it, on port 41443. [R1 `Sources/RoamRun/OTA/OTAServer.swift:37-42`, `docs/ota.md`]
- Doc, commit message: "an over-the-air install is just the device fetching a file over HTTPS, and the mesh VPN carries that on cellular fine ... Verified end to end: installed onto an iPhone on cellular with no Wi-Fi." [R4]
- **Result**: the iOS installer downloads through the VPN and resolves the `ts.net` name. The evidence is one maintainer statement. The device, iOS version and IPA size of that test are not recorded.

Open points:

- Size limit over cellular for `itms-services` installs: **not verified**. No source states one.
- Detecting that the install finished: **not verified**. No source describes a signal. **Inference**: the server can see the IPA request end. That does not prove the install. The app must report its first launch.
- Remote launch after an OTA install: no source shows a way. The user taps the icon.

### G. Logs without a developer tunnel

- Doc, Apple DTS: "Currently, an iOS app can only read entries created by that specific process, using `.currentProcessIdentifier` scope." [A25]
- Doc, same post: `getEntries(with:at:matching:)` "doesn't honour its position argument ... You always get all available log entries", and `.reverse` does not work. [A25]
- Doc: `OSLogStore.init(scope:)` exists on iOS 15.0+. `OSLogStore.local()` is macOS only. Apple's reference pages for the scope cases have no text. [A24]
- Doc: values logged as private "are omitted from the log by default". [A25]
- **Inference**: on cellular with OTA only, the app must send its own logs. Two options: read `OSLogStore` with `.currentProcessIdentifier` on a timer and POST new entries to the Mac over the tailnet, or wrap `Logger` calls and send each line. The first option cannot return logs of a launch that crashed.
- Crash reports: `devicectl device info files --domain-type systemCrashLogs` needs a developer tunnel. [A3]
- An Ad Hoc build cannot be debugged. Doc, RoamRun: OTA is "install only: no debugger, no `roamrun logs`, no `roamrun screenshot`". [R1]

### H. MCP in Swift

Source: [M1], commit `234e412` (2026-11-23), latest tag `0.12.1`.

- Requirements: "Swift 6.1+ (Xcode 16.3+)". A Swift 6.0 manifest exists but CI does not test it.
- Platforms: macOS 13.0+, iOS 16.0+, Linux with glibc or musl.
- Transports: `StdioTransport`, `HTTPClientTransport`, stateful and stateless HTTP server transports, `NetworkTransport`, `InMemoryTransport` (`Sources/MCP/Base/Transports/`).
- `StdioTransport()` with no arguments uses the process's stdin and stdout.
- Protocol versions: `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05` (`Sources/MCP/Base/Versioning.swift`).
- License: in transition from MIT to Apache-2.0 (`LICENSE`).
- The version is below 1.0. RoamRun does not use it. RoamRun has no Swift package dependency and implements MCP itself (`Package.swift`, `Sources/RoamRun/Control/DeviceMCP.swift`). [R1]

### I. Prior art

| Project | What it gives an agent | Link |
|---|---|---|
| RoamRun | Bridge over Tailscale, `roamrun` CLI (`run`, `install`, `logs`, `screenshot`, `ota`), MCP server (`roamrun mcp`), agent skill, device control on iOS 27. MIT. | https://github.com/mh-mobile/RoamRun |
| Nuticast | Bridge over Tailscale, ZeroTier or Netbird. MCP server (`nuticast mcp`), Claude and Codex plugins. "It can't ... install apps": the agent runs `xcodebuild`. $49 per year. | https://www.nuticast.com/ai-agents |
| Xcode MCP server | Apple's own server. Build, test, run state, debugger console, run destinations. Nothing for a phone on another network. | https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes |
| MobileBuildMCP (was XcodeBuildMCP) | MCP server and CLI over Xcode tools, with device tools such as `build_run_device` and `launch_app_device`. MIT. | https://github.com/getsentry/MobileBuildMCP |
| mobile-mcp | MCP server for simulators and real devices. iOS real device: "Device connected over USB and trusted". Tool `mobile_get_device_logs`. | https://github.com/mobile-next/mobile-mcp |
| pymobiledevice3 | Ships a Claude plugin folder (`misc/claude-plugin`) and a Codex skill guide. | https://github.com/doronz88/pymobiledevice3 |
| roamrun-action | GitHub Action that installs an IPA on a phone over Tailscale from CI. | https://github.com/mh-mobile/roamrun-action |
| iphone-tailnet-bridge | Bonjour plus a socat relay as shell scripts. Listed by RoamRun. Not read. | https://github.com/Viaaaron/iphone-tailnet-bridge |
| iphone-tailnet-bridge (fork) | macOS app and Go tools. Listed by RoamRun. Not read. | https://github.com/ahmadtawakol/iphone-tailnet-bridge |
| remote-ios-deploy-skill | The same approach as an agent skill. Listed by RoamRun. Not read. | https://github.com/CodeEagle/remote-ios-deploy-skill |
| ios-ota | Installs signed apps over Tailscale. Listed by RoamRun. Not read. | https://github.com/lyo-eos/ios-ota |
| Kevin Paterson's write-up | The `dns-sd -P` and `socat` method that RoamRun credits. Secondary. Not read. | https://dev.to/kvnpt/how-to-remotely-iterate-deploy-your-sideloaded-ios-apps-over-tailnet-jak |

RoamRun details for claim 2 ([R1], commit `e9ab664`):

- **How it works.** It captures the phone's `_remotepairing._tcp` record on the LAN. It republishes the record with `dns-sd -i <interface> -P`, with the Mac's LAN address as the target. `remotepairingd` connects to a relay on the Mac. The relay forwards bytes to the phone's VPN address. Pairing and encryption stay end to end. (`Sources/RoamRun/Bridge/DNSServiceProxy.swift:3-11`, `docs/how-it-works.md`)
- **Tunnel ports.** Each developer tunnel uses a new port. RoamRun reads the port from `remotepairingd`'s log through `log stream` and opens relays for that port and the next 16. (`Sources/RoamRun/Bridge/TunnelPortWatcher.swift:3-26`)
- **Interface rule.** The record is published on one interface only. Published on all, `remotepairingd` tries other paths and the control channel stays down.
- **Privileges.** No root. It needs an administrator account because `log stream` needs one. It needs the Local Network permission.
- **On the phone.** Only the VPN app. An optional Introducer app exists for pairing a far Mac.
- **Versions.** macOS 13+ on Apple silicon. Xcode 15+ (16 for logs). iOS 17.4+: "RoamRun relays TCP only; it has no support for the QUIC tunnel of iOS 17.0–17.3". Device control needs iOS 27.
- **Tested.** iPhone 15 Pro on iOS 27.0, and Xcode 27.2 on 2026-11-26.
- **Speed.** "With a 600 KB app over tethering it took about a minute with the debugger and about 4 seconds without." (`docs/away.md`)
- **Known limits.** The control channel drops about every 42 seconds and reconnects within half a second. A Mac sleep of minutes ends the session. Quitting RoamRun ends the session.

## 3. What is possible today

Cell marks:

- **Proven**: Apple documentation, or a shipped code path plus a test record.
- **Reported**: a maintainer or vendor statement without a full test record.
- **Unknown**: no source.

| Capability | Same LAN | Other Wi-Fi through VPN | Cellular through VPN | OTA on cellular |
|---|---|---|---|---|
| Install | Proven. `devicectl device install app`. [A3] | Proven. Bridge plus Xcode or `devicectl`. `roamrunctl install` on iOS 27. [R1] [R3] | New connection: refused. Proven by a test record on iOS 27.0, and Reported by four more sources. Session set up on Wi-Fi: Proven, Run worked on 5G. [R3] [J2] [K1] [V2] [N1] | Reported. Ad Hoc build, one maintainer statement. Needs a user tap. Development-signed: Unknown. [R4] |
| Launch | Proven. `devicectl device process launch`. [A3] | Proven. Same path as install. [R1] | Same as install. | Unknown. No source shows a remote launch. The user taps the icon. |
| Logs | Proven for stdout and stderr (`--console`) and for a snapshot (`log collect --device-udid`). Live unified log: third-party tools only. [A6] [A26] [P1] | Proven for `--console` over the bridge (`roamrun logs`). Reported for pymobiledevice3 with `--remotepairing-host`. [R1] [P1] | Session set up on Wi-Fi only. No test record names logs on cellular. Unknown. | Unknown from the system. In-app reporting only, limited to the current process. [A25] |
| Debug | Proven. Xcode over Wi-Fi on the same network. [A2] [A5] | Proven. Breakpoints work. Attach is slow. [R1] | Session set up on Wi-Fi: Proven, "Run and a breakpoint worked on 5G". New session: refused. [R3] | Not possible. Ad Hoc builds carry no debugger entitlement. Reported. [R1] |
| Screenshot | Reported. `devicectl device capture screenshot` as RoamRun calls it. Device Hub shows the live screen. [R1] [A17] | Reported. `roamrun screenshot` "run with Xcode 26.3 and later". `roamrun look` on iOS 27. [R1] | Reported. A held iOS 27 connection stayed open after Wi-Fi went off. [R1] | Not possible. [R1] |

## 4. Experiments that would settle the unknowns

Each experiment needs the real phone. None was run.

| # | Step | Expected observation | What it decides |
|---|---|---|---|
| 1 | Phone on another Wi-Fi with Tailscale on. On the Mac: `nc -vz <phone-tailnet-ip> 49152`. Turn Wi-Fi off on the phone. Run `tailscale ping <phone>` and the `nc` command again. | Wi-Fi: connect succeeds. Cellular: `tailscale ping` answers and `nc` is refused or times out. | Whether claim 6 holds on this phone and iOS version. |
| 2 | Same as 1 with port 62078. | Unknown on iOS 26.4 or later. | Whether lockdown over a VPN is still open on current iOS, and whether the lockdown path is worth building. |
| 3 | Start a bridged session on a hotspot Wi-Fi. Run `xcrun devicectl device process launch --console ...`. Turn the phone's Wi-Fi off. Then run `xcrun devicectl device install app ...` again. | The console keeps printing. The second install works over the same developer tunnel. | Whether install, launch and logs continue on cellular after a Wi-Fi start. |
| 4 | Repeat 3, lock the phone for 10 minutes on cellular, then run `tailscale ping` and an install. | Unknown. | Whether the Tailscale extension and the developer tunnel survive sleep. Whether VPN On Demand changes it. |
| 5 | Export one archive with the Debugging method and one with Release Testing. Serve both manifests through `tailscale serve`. Tap each `itms-services` link on cellular. | Release Testing installs. Debugging: unknown. | Claim 7 for development-signed builds. Whether OTA can deliver a debuggable build. |
| 6 | During 5, log every request on the server: method, `User-Agent`, `Cookie`, `Range`, status, bytes sent. Use a small IPA and one above 200 MB, on Wi-Fi and on cellular. | Unknown. | Claim 8: session sharing, range requests, retries. The cellular size limit. |
| 7 | During 5, put the manifest behind HTTP basic auth or a cookie that Safari holds. | Unknown. | Whether the installer shares Safari's session. |
| 8 | Install the Release Testing build with Developer Mode off. Launch it. | RoamRun says it does not launch. | Whether Ad Hoc needs Developer Mode on this iOS. |
| 9 | Run `xcodebuild -help` and read the `method` section. | The current names and the deprecated names. | Export method names for Xcode 27.2. |
| 10 | Run `xcrun devicectl help device`, `xcrun devicectl help device process` and `xcrun devicectl help device capture`. | The subcommand list. | Terminate, screenshot, sysdiagnose, and what `--device` accepts. |
| 11 | Reboot the phone on another Wi-Fi. Start the bridge. Run a `devicectl` install and a screenshot. | RoamRun reports that Xcode "needed the device on USB once after a restart". | Whether a DDI mount works without USB after a reboot. |
| 12 | With the bridge up: `xcrun mcp-server status`, then ask Xcode's MCP server to list run destinations. | The bridged phone is listed or not. | Whether Xcode's own MCP server can replace the planned CLI for run and debug. |
| 13 | Ship a test app that reads `OSLogStore(scope: .currentProcessIdentifier)` every few seconds and POSTs new entries to the Mac's tailnet address. Run it on cellular. | Entries of the current launch arrive. | Whether in-app log shipping is enough for the OTA engine. The delay and the cost. |
| 14 | In the same app, POST a "first launch" message with the build number. Compare its time with the end of the IPA request on the server. | Unknown. | How to detect that an OTA install finished. |
| 15 | With a pymobiledevice3 install: `pymobiledevice3 developer dvt screenshot --remotepairing-host <phone-tailnet-ip> screen.png` on Wi-Fi, then on cellular. | Wi-Fi: a PNG. Cellular: a connection error. | A second check of claim 6 with a different client. Whether the userspace tunnel works over Tailscale. |

## 5. Local checks on this Mac

Run on 2026-12-05 after the research, on macOS 27.2 with Xcode 27.2 and the phone Doomile (iOS 27.2.1). These settle some "not verified" points above. All checks were read-only.

- **Export method names.** `xcodebuild -help` lists `app-store-connect`, `release-testing`, `enterprise`, `debugging`, `developer-id`, `mac-application`, `validation`. It marks `ad-hoc` as deprecated for `release-testing` and `development` as deprecated for `debugging`. The default is `debugging`.
- **Manifest key.** `xcodebuild -help`: "For non-App Store exports, users can download your app over the web by opening your distribution manifest file in a web browser." Sub-keys: `appURL`, `displayImageURL`, `fullSizeImageURL`. The text does not exclude a `debugging` export.
- **`devicectl` subcommands.** `devicectl help device process` lists `launch`, `terminate`, `signal`, `suspend`, `resume`, `openURL`, `awaitTermination`, `sendMemoryWarning`. `devicectl help device capture` lists `screenshot` and `screen-record`. `devicectl help device info` lists `lockState`, `apps`, `processes`, `files`, `details`, `ddiServices` and others. No subcommand streams logs.
- **Device selector.** `--device` takes `uuid|ecid|serial_number|udid|name|dns_name`. The JSON for Doomile lists its DNS names as `*.coredevice.local`. An IP address is not listed.
- **Xcode MCP server.** `xcrun mcp-server` exists. Commands: `open`, `stop`, `enable`, `disable`, `approve`, `allow-folder`, `status`, `show-logs` and others. Its help names `mcpbridge` for the stdio tools.
- **Pairing service of the phone.** `dns-sd -B _remotepairing._tcp` finds one record. It resolves to `Doomile.local:49152` with TXT `identifier=<uuid> authTag=<tag> ver=26 minVer=8 flags=0`. `_apple-mobdev2._tcp` is not advertised.
- **Open ports.** TCP 49152 and TCP 62078 both accept a connection on the phone's LAN address.
- **Hotspot.** The Mac is on Doomile's Personal Hotspot (Mac `172.20.10.11`, phone `172.20.10.1`). CoreDevice reports `transportType: localNetwork`, `tunnelState: connected`, `tunnelTransportProtocol: tcp`. So the phone accepts developer connections on its hotspot interface. Inference: its uplink is cellular at that time, so the cellular block is about the interface a connection arrives on, not about the uplink.
- **Host daemons.** `remotepairingd` and `CoreDeviceService` run as the user, not as root. The tunnel is a `utun` interface with an `fd33:…::2` address.
- **Tailscale.** Mac client 1.98.5. The phone's node is offline, so no VPN test was possible. `tailscale serve` has no config.
- **Spot checks of the sources.** Read again from GitHub: RoamRun PR #40 (the 1 h 20 min record on 5G), JitStreamer-EB issue #41 ("Cellular is strictly disallowed by lockdown"), RoamRun commit `0fb7b99` (OTA on cellular), RoamRun's license, README and `docs/ota.md`. All match the text above.

### Device checks with `airbridge` on Doomile

Run on 2026-12-05 on Doomile (iPhone19,4, iOS 27.2.1), with the Mac and the phone on Wi-Fi.

- **Direct on the same network.** Build, install and launch of a small app took 17 seconds. `launch --console` with `OS_ACTIVITY_DT_MODE=enable` returned the `print` line and the `Logger` line.
- **Locked phone.** `devicectl device install app` worked while the phone was locked. `launch` failed with `FBSOpenApplicationErrorDomain error 7`, "Locked". This answers the open point in section E for the same network.
- **Reachability.** The connection state in `devicectl list devices` lagged behind a network change. `devicectl device info lockState` fails at once for a phone that is away. For a phone that just woke up, the first call failed and the next one passed.
- **OTA requests.** After the tap on the `itms-services` link, the client `com.apple.appstored/1.0 iOS/27.2.1` sent `GET manifest.plist`, then `HEAD app.ipa`, then `GET app.ipa`. It sent no `Range` header. This settles the range part of claim 8 for a 93 KB IPA.
- **OTA through Tailscale.** Safari and `appstored` both resolved the Mac's `ts.net` name and downloaded through `tailscale serve`. The phone was on Wi-Fi. The cellular result is below.
- **This Mac does not resolve its own `ts.net` name.** `curl` on the Mac needs `--resolve` with the tailnet address. The phone resolves the name.
- **First HTTPS request.** The first request to a new `tailscale serve` port failed while Tailscale fetched the certificate. Later requests passed.
- **A broken IPA.** An IPA that `ditto -c -k` made with its default options held `._name` files for extended attributes. iOS answered: "Unable to Install. This app cannot be installed because its integrity could not be verified." `ditto --norsrc --noextattr` makes a clean archive.
- **Retry installs the old build.** After a failed install, a second attempt on the phone fetched the manifest of the failed build again, while the page of a newer build was open.
- **Development build over OTA.** It works. A Debug build signed with an Xcode-managed development profile (`get-task-allow` true, the phone's UDID in the profile) installed through the `itms-services` link after the tap on the iOS alert. Developer Mode was on. This contradicts RoamRun's statement that iOS rejects such a build, and it changes the verdict of claim 7 to confirmed for development builds on iOS 27.2.1.
- **Logs after an OTA install.** The app read its own `OSLogStore` entries and its stdout, and posted them to the Mac over the tailnet. Both arrived within 5 seconds of the launch.
- **Cellular only, developer ports.** With Wi-Fi off, `tailscale ping` reached the phone through a relay (DERP). TCP 49152 and TCP 62078 on the phone's tailnet address gave no answer, and CoreDevice could not reach the phone. This confirms claim 6 on this phone and iOS 27.2.1.
- **Cellular only, OTA.** Safari and `appstored` downloaded the page, the manifest and a 91 KB IPA through the relay. The development build installed, started, and sent its launch event and its logs to the Mac. Large IPAs were not tested.
- **A real app over OTA on cellular.** Drooop (Debug build, 26 MB IPA, one embedded framework, Swift macros) was built with `-skipMacroValidation`, published, and downloaded by the phone in one `GET`, with no `Range` header and no retry. Its `drooop.debug.dylib` is 66 MB raw and 18.5 MB in the archive, which is most of the download.
- **Relay speed.** On cellular the path was a Tailscale relay (DERP, Warsaw), not a direct one. The transfer ran at about 377 KB per second, so 26 MB took about 70 seconds. `tailscale netcheck` on the Mac reports `MappingVariesByDestIP: true` and `PortMapping: UPnP`. On Wi-Fi the path to the phone was direct.
- **The app is suspended when the user leaves it.** In a session driven from the phone, the user opens the app and goes back to the chat within seconds. A timer that posts logs every second then sent only its first post. `ProcessInfo.performExpiringActivity` on `UIApplicationWillResignActiveNotification` gives the time to send the rest.
- **No automatic start after an OTA install.** iOS starts no app after an `itms-services` install. A link to the app's URL scheme on the install page is the shortest way: one tap in Safari.
- **Screenshot.** `devicectl device capture screenshot` works. This phone has two displays, and the default one can be off, so `--display-unique-id` from `devicectl device info displays` is needed.
- **Open a URL.** `devicectl device process openURL` opened a page in Safari while the phone was unlocked.

## 6. Sources

Apple:

- [A1] TN3158: Resolving Xcode 15 device connection issues. Revised 2024-02-27. https://developer.apple.com/documentation/technotes/tn3158-resolving-xcode-15-device-connection-issues
- [A2] Managing your simulated and physical devices in Device Hub. https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub
- [A3] Interacting with devices using the command line. https://developer.apple.com/documentation/xcode/interacting-with-devices-using-the-command-line
- [A4] Enabling Developer Mode on a device. https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device
- [A5] Xcode 27 Release Notes. https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes
- [A6] Xcode 16 Release Notes. https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes
- [A7] Xcode 26.1 Release Notes. https://developer.apple.com/documentation/xcode-release-notes/xcode-26_1-release-notes
- [A8] Xcode 15 Release Notes (VPN known issue 110337781). https://developer.apple.com/documentation/xcode-release-notes/xcode-15-release-notes
- [A9] Xcode 26.3 Release Notes (MCP). https://developer.apple.com/documentation/xcode-release-notes/xcode-26_3-release-notes
- [A10] Xcode 27.2 Release Notes. https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes
- [A11] Xcode 27.3 Beta 2 Release Notes. https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes
- [A12] Distribute proprietary in-house apps to Apple devices. Published 2026-11-03. https://support.apple.com/guide/deployment/distribute-proprietary-in-house-apps-depce7cefc4d/web
- [A13] ManifestURL, AssetsItem, Metadata (Device Management). https://developer.apple.com/documentation/devicemanagement/manifesturl
- [A14] Distributing apps to your development devices. https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices
- [A15] Distributing your app for beta testing and releases. https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases
- [A16] WWDC22 session 110344, Get to know Developer Mode. https://developer.apple.com/videos/play/wwdc2022/110344/
- [A17] WWDC26 session 260, Get the most out of Device Hub. https://developer.apple.com/videos/play/wwdc2026/260/
- [A18] TestFlight overview. https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview
- [A19] Add internal testers. https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers
- [A20] Upload builds. https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds
- [A21] Build upload statuses. https://developer.apple.com/help/app-store-connect/reference/build-upload-statuses
- [A22] TestFlight tester page. https://testflight.apple.com/
- [A23] Provide export compliance information for beta builds. https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-export-compliance-information-for-beta-builds
- [A24] OSLogStore. https://developer.apple.com/documentation/oslog/oslogstore
- [A25] Your Friend the System Log, Apple DTS forum post, revised 2026-05-11. https://developer.apple.com/forums/thread/705868
- [A26] Local file: `man log` on macOS 27.2.
- [A27] Local file: strings in `/Applications/Xcode.app/Contents/SharedFrameworks/IDEDistribution.framework/Versions/A/IDEDistribution`, Xcode 27.2. Read only. `xcodebuild` was not run.

Projects, with the commit read:

- [R1] mh-mobile/RoamRun, commit `e9ab66417b86f1a66df5528b088de4932191067d` (2026-12-03), v0.14.0, MIT. https://github.com/mh-mobile/RoamRun
- [R2] RoamRun issue #41, tests on iPhone 15 Pro, iOS 27.0, 2026-09-30. https://github.com/mh-mobile/RoamRun/issues/41
- [R3] RoamRun PR #40, tests on iPhone 15 Pro, iOS 27.0, 2026-09-30. https://github.com/mh-mobile/RoamRun/pull/40
- [R4] RoamRun commit `0fb7b99fadc04bbe6a9e33916414b38262283d37` (2026-09-28), "roamrun ota: install a build when the device can't be on Wi-Fi". https://github.com/mh-mobile/RoamRun/commit/0fb7b99fadc04bbe6a9e33916414b38262283d37
- [N1] Nuticast, How it works, updated 2026-11-06. https://www.nuticast.com/how-it-works
- [N2] Nuticast, AI agents. https://www.nuticast.com/ai-agents
- [P1] doronz88/pymobiledevice3 docs, commit `a49b9e77707b5f47083b14c5f50c2b55b16b8240` (2026-12-03), latest tag v11.69.1, GPL-3.0-or-later: `docs/guides/ios17-tunnels.md`, `docs/guides/network-stacks.md`, `docs/guides/troubleshooting.md`, `docs/guides/cli-recipes.md`. https://github.com/doronz88/pymobiledevice3
- [P2] pymobiledevice3 code, same commit: `pymobiledevice3/lockdown.py`, `pymobiledevice3/tunneld/server.py`, `pymobiledevice3/remote/userspace_tunnel.py`, `pymobiledevice3/remote/tunnel_service.py`, `pymobiledevice3/cli/lockdown.py`, `pymobiledevice3/services/mobile_image_mounter.py`, `pymobiledevice3/restore/tss.py`.
- [P3] pymobiledevice3 protocol notes, same commit: `misc/RemoteXPC.md`, `misc/understanding_idevice_protocol_layers.md`.
- [G1] danielpaulus/go-ios, commit `ce32daee2115b3d25eebb1f23cfa892df0e82503` (2026-11-20), v1.3.2, MIT. https://github.com/danielpaulus/go-ios
- [L1] libimobiledevice/libimobiledevice, commit `a7c6a134fec64be56bf689032d0487f728e22d84` (2026-11-25), 1.4.0, LGPL-2.1-or-later. https://github.com/libimobiledevice/libimobiledevice
- [I1] jkcoxson/idevice, commit `49e95846aede47a819177fcd51fcfbf92f1087a1` (2026-12-02), 0.1.68, MIT. https://github.com/jkcoxson/idevice
- [I2] jkcoxson, RPPairing Protocol Specification. https://jkcoxson.com/blog/rppairing-spec
- [J1] jkcoxson/JitStreamer-EB, commit `a670ae977e40c83f214b612ec2f291e6369ac876` (2025-03-22), AGPLv3 or paid license. https://github.com/jkcoxson/JitStreamer-EB
- [J2] JitStreamer-EB issue #41, "Cellular Data", 2025-03-23. https://github.com/jkcoxson/JitStreamer-EB/issues/41
- [K1] StikDebug, commit `63713ea2100660dc7066ee0e8d962858026f97aa` (2026-11-20), AGPL-3.0. Also commits `c780843` and `9d7a917`. https://github.com/StephenDev0/StikDebug
- [V1] jkcoxson/LocalDevVPN, commit `ea9a6f496fd2708f2b7924a890ad0fddf20c6de7` (2026-11-29). https://github.com/jkcoxson/LocalDevVPN
- [V2] SideStore/StosVPN issue #13, "Doesn't work on cellular". https://github.com/SideStore/StosVPN/issues/13
- [SS1] SideStore issue #1656, user report. https://github.com/SideStore/SideStore/issues/1656
- [M1] modelcontextprotocol/swift-sdk, commit `234e412874267c16309a4fc76a6e3629c9fea13f` (2026-11-23), tag 0.12.1. https://github.com/modelcontextprotocol/swift-sdk

Tailscale:

- [T1] Tailscale Serve, validated 2026-01-20. https://tailscale.com/kb/1312/serve
- [T2] Enabling HTTPS, validated 2025-12-10. https://tailscale.com/kb/1153/enabling-https
- [T3] VPN On Demand on iOS, validated 2026-01-05. https://tailscale.com/kb/1291/ios-vpn-on-demand
- [T4] Manage client preferences, validated 2026-01-05. https://tailscale.com/docs/features/client/manage-preferences?tab=ios
- [T5] Tailscale blog, 2021-10-07. https://tailscale.com/blog/go-linker
- [T6] Tailscale issues: https://github.com/tailscale/tailscale/issues/19504 , https://github.com/tailscale/tailscale/issues/22268 , https://github.com/tailscale/tailscale/issues/21355 , https://github.com/tailscale/tailscale/issues/22193
- [T7] Install Tailscale on iOS, validated 2025-02-21. https://tailscale.com/kb/1020/install-ios

Other:

- [F1] GNU GPL FAQ, MereAggregation. https://www.gnu.org/licenses/gpl-faq.html#MereAggregation
