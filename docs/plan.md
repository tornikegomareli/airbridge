# AirBridge plan

Date: 2026-12-05. Inputs: the engineering blueprint (not in this repository) and `docs/research/remote-ios-deployment.md` (sources and evidence for every claim below).

This plan is the input for the grill session. Section 6 lists the decisions to make there.

## 1. Fact check of the blueprint

| Blueprint statement | Verdict | What is true |
|---|---|---|
| Remote install, launch and debug over a mesh VPN is possible | True | It works when the phone is on a Wi-Fi. Two shipping tools do it with Apple's own `remotepairingd`, Xcode and `devicectl`. |
| RoamRun and Nuticast exist and show the base architecture | True, but understated | RoamRun (MIT, v0.14.0, last commit 2026-12-03) already has the bridge, a CLI (`run`, `install`, `logs`, `screenshot`, `ota`), an MCP server, an agent skill and an OTA page. The "agent-native" gap the blueprint wants to fill is mostly closed. |
| Direct deployment on cellular only is "experimental" | False | The phone refuses every new developer connection on cellular only, also through a VPN. Five independent sources agree. No tool has a way around it. |
| A session can move from Wi-Fi to cellular | True | A developer tunnel that started on Wi-Fi keeps working on cellular. One test record: 1 h 20 min on 5G, Run and a breakpoint worked. |
| OTA installs development and ad hoc builds | Half true | Ad Hoc (`release-testing`) installs over `itms-services`, also on cellular. A development-signed build is not verified, and RoamRun refuses it. |
| OTA needs HTTP range requests and retries | Not supported | RoamRun's server has no range support and its installs work. Large IPAs are untested. |
| LLDB debugging over the bridge is "potential" | True and proven | Breakpoints work. Attach is slow: about 1 minute with the debugger against 4 seconds without, for a 600 KB app over tethering. |
| `devicectl` gives install, launch and logs | Mostly true | Install, launch, terminate, `openURL`, screenshot and screen recording exist in Xcode 27.2. `--console` gives the output of an app that `devicectl` launched. No Apple command streams the unified log of a device. |
| pymobiledevice3 connects by explicit address | True | `--remotepairing-host`. Its license is GPL-3.0-or-later, so it is a bad fit for a product. `idevice` (Rust, MIT) is the permissive choice. |
| Daemon, SQLite, CryptoKit, SwiftNIO, menu bar app, 17 modules | Over-scoped | None of them is needed for a working tool. See section 4. |
| Scoped agent credentials, nonces, replay protection, allowlists | Not needed | The agent already runs a shell as the user on the Mac. A local CLI adds no new privilege, so these controls protect nothing. |

## 2. What works, by where the phone is

| Phone is on | Direct (install, launch, logs, debug, screenshot) | OTA (install only, one tap) |
|---|---|---|
| A Wi-Fi other than the Mac's | Works | Works |
| Cellular, after the session started on Wi-Fi | Works while the tunnel holds. A phone restart or a dropped tunnel needs Wi-Fi again. | Works |
| Cellular only, new session | Blocked by iOS | Works, Ad Hoc build only |

Consequence for the main scenario (phone on 5G, Mac at home): the only path is an Ad Hoc build, a tap on the install link, and a tap on the app icon. The system gives no logs on this path, so the app must send its own.

## 3. Decision: adopt, fork, or build

**Recommendation: adopt RoamRun for the bridge, and build only the missing layer on top.**

Reasons:

- The bridge is the hard and fragile part: one Bonjour stand-in record on one interface, a relay for the pairing port, relays for tunnel ports that are read from the `remotepairingd` log, reconnects, cellular detection. RoamRun has solved these and has test records on iOS 27.0 and Xcode 27.2.
- RoamRun is MIT. Using it, reading it and forking it are all allowed.
- The missing layer is small: one command that picks Direct or OTA, the Ad Hoc export, honest status, and logs for OTA builds.

What would change this recommendation:

- You want a product to sell or to ship inside Rex. Then fork RoamRun or write an own bridge, because a product cannot depend on an installed third-party app.
- Phase 0 shows that RoamRun is unreliable on Doomile. Then write an own bridge, or use `idevice` to talk to the phone without Apple's daemons.
- You do not want to depend on a project that is 10 weeks old and has one maintainer. A fork removes that risk at the cost of merging upstream fixes.

## 4. Architecture

```
iPhone (Claude Code Remote Control)
        |
Mac:  agent (Claude Code / Codex)
        |
      airbridge CLI  + SKILL.md          one SwiftPM executable, JSON output
        |-- build    xcodebuild
        |-- direct   devicectl (install, launch --console, screenshot)
        |              needs: roamrun bridge over Tailscale
        `-- ota      xcodebuild -exportArchive (release-testing)
                       -> local HTTP server -> tailscale serve -> itms-services link
                       -> app sends first-launch ping and logs to the Mac over the tailnet
```

Parts:

- **Bridge.** RoamRun (`roamrun up`, `roamrun status`). AirBridge only asks if the phone is ready.
- **Direct transport.** Plain `xcodebuild` and `devicectl`. No protocol library.
- **OTA transport.** Export with `method = release-testing`. Serve the manifest and the IPA on loopback. Publish with `tailscale serve`, never with Funnel. The agent sends the link in the chat.
- **Log shipper.** A small Swift package that the app adds for Ad Hoc builds. It reads `OSLogStore` for its own process and posts new entries to the Mac. It also posts one message at first launch, which is the only proof that an OTA install finished.
- **Agent interface.** A CLI with `--json` and a skill. Claude Code and Codex both have a shell, so they do not need MCP.

Cut from the blueprint, with the reason:

- **Daemon and LaunchAgent.** The CLI runs per command. RoamRun keeps the bridge alive.
- **SQLite.** A JSON lines file is enough for the deployment history.
- **MCP server.** Add it only when an agent without a shell needs it. Xcode 27 also has its own MCP server.
- **Menu bar app and iOS companion app.** No function in version 1 needs them.
- **Agent credentials, nonces, allowlists.** See section 1.
- **Transport protocol with three implementations.** Two code paths and one `if` are enough.

Security that stays:

- The OTA endpoint is reachable from the tailnet only. Each build has an unguessable path.
- Signing keys stay in the Keychain. AirBridge never reads or exports them.
- The bridge forwards bytes and cannot read them. Apple's pairing rejects hosts that are not paired.
- Every tailnet node can reach the pairing port of the phone, because iOS cannot block inbound traffic. Pairing protects it. Keep the tailnet personal.

## 5. Phases

### Phase 0: prove the facts on Doomile, before any code

These steps need the phone in your hand. Each result goes into the research file.

1. Turn Tailscale on for Doomile, with VPN On Demand. → verify: `tailscale ping my-iphone` answers.
2. Put the phone on a Wi-Fi that is not the Mac's. Run `nc -vz <phone tailnet IP> 49152`. Turn Wi-Fi off and run it again. → verify: open on Wi-Fi, closed on cellular. This confirms the cellular block on iOS 27.2.1.
3. Install RoamRun. Run `roamrun up` and `roamrun run --logs` for a test app. → verify: the app starts on the phone, logs arrive, `devicectl device capture screenshot` returns a PNG.
4. With the bridge ready, turn Wi-Fi off. Install again. Lock the phone for 10 minutes and install again. → verify: how long a session survives on cellular and through sleep.
5. Export one `release-testing` build and one `debugging` build. Publish both. Tap each link on cellular. → verify: which one installs. This decides if OTA can carry a debuggable build.
6. Log every request during step 5 (method, `Range`, `Cookie`, bytes). Repeat with an IPA above 200 MB. → verify: range requests, retries, size limit.
7. With the bridge ready, ask Xcode's MCP server for run destinations. → verify: whether Apple's own server can run and debug on the bridged phone.

Gate: confirm or change the decision in section 3 with these results.

### Phase 1: the loop with a skill only

1. Write `SKILL.md`: check `roamrun status`; if ready, `roamrun run --logs`; if not, export Ad Hoc, `roamrun ota`, send the link, wait for the user.
2. → verify: from the phone through Claude Code Remote Control, finish one full loop (change, build, install, launch, logs) on another Wi-Fi and one on cellular.

Gate: list what was slow, manual or unclear. Only those points go into Phase 2.

### Phase 2: the `airbridge` CLI, for the gaps only

Expected content, in order of value:

1. `airbridge run --device <name> --json`: build, pick the transport, install and launch or return the OTA link. States: `installed`, `launched`, `awaiting_user_install`, `first_launch_seen`. → verify: unit tests for the transport choice and the states; one end-to-end run per transport on Doomile.
2. Ad Hoc export with a generated `ExportOptions.plist`. → verify: the IPA installs through the link.
3. Log shipper package and first-launch ping. → verify: entries of an OTA build on cellular arrive on the Mac.
4. `airbridge doctor`: Tailscale, bridge, signing, phone. → verify: each broken condition gives one clear message.

### Phase 3: only with a reason from the earlier phases

- Own bridge in Swift, or a client on `idevice`, if RoamRun fails or the product goal needs it.
- MCP server, if an agent without a shell must use it.
- Screenshot feedback loop and UI tests on the device.
- Cellular start through a relay: a small device on the phone's own hotspot that routes the pairing port to the tailnet. The phone accepts developer connections on its hotspot interface (seen today: the Mac is on Doomile's hotspot and the tunnel is connected). This needs extra hardware and is untested.

## 6. Questions for the grill session

Each has a recommended answer.

1. Is this a tool for you, or a product for others? Recommended: a tool for you first. The answer decides section 3.
2. Adopt RoamRun, fork it, or build an own bridge? Recommended: adopt.
3. On cellular only, the flow is an Ad Hoc build and two taps, with no debugger. Is that acceptable? Recommended: yes. iOS blocks every alternative.
4. Is "start the session on Wi-Fi, continue on cellular" worth extra work to keep stable? Recommended: measure it in Phase 0 first.
5. MCP in version 1? Recommended: no. CLI and skill.
6. May the app carry a log shipper package in Ad Hoc builds? Recommended: yes, as an opt-in package.
7. Which app is the first target? Recommended: a minimal test app in Phase 0, then Drooop.
8. What is the "R-E-A repository" from your message? Assumed: RoamRun.

## 7. Risks

- **Private behavior.** The bridge depends on how `remotepairingd` behaves and on its log format. An Xcode or iOS update can break it. RoamRun carries this risk today; an own bridge would carry it too.
- **Tailscale on iOS.** Open issues describe a tunnel that shows Connected and passes no traffic after sleep or a network change. The fix is to turn the VPN off and on by hand.
- **Phone restart away from home.** RoamRun notes that Xcode needed the phone on USB once after a restart. Phase 0 does not cover this; test it before a long trip.
- **Ad Hoc limits.** The phone's UDID must be in the profile, the account must be paid, and Developer Mode must be on to launch.
- **Evidence depth.** The cellular block and the OTA install on cellular each rest on one test record plus maintainer statements. Phase 0 steps 2 and 5 replace that with our own measurement.
