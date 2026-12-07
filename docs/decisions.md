# AirBridge decisions

Date: 2026-12-05. This is the grill session for `docs/plan.md`. Tornike delegated the answers, so each answer below is a decision. The rule for every answer: simple, easy to set up, and it must work.

Evidence tags: **checked** means verified on this Mac today. **research** points to `docs/research/remote-ios-deployment.md`. **open** means an experiment on the phone must confirm it.

## Goal and scope

**1. Who is it for?**
Tornike first. Nothing personal is hard-coded, so it can be shared later.

**2. What is the one job?**
An agent on the Mac puts the current build on the iPhone and reads its logs, wherever the phone is.

**3. What is out of version 1?**
A bridge of our own, an MCP server, a menu bar app, an iOS companion app, the debugger, UI automation, and more than one target device per run.

## Transports

**4. How does AirBridge know that Direct works?**
It asks CoreDevice: `devicectl device info lockState` with a short timeout. Success means Direct. This check knows nothing about networks.

**5. Does AirBridge depend on RoamRun?**
No. This changes `docs/plan.md` section 4. The check in answer 4 passes on the same LAN, and also when RoamRun or Nuticast bridges the phone from another Wi-Fi. So a bridge is an optional add-on with no code in AirBridge. Reason: one tool to install, and the main scenario (cellular) does not use a bridge.

**6. What happens on cellular only?**
OTA. iOS blocks every other path (**research**, claim 6).

**7. Who picks the transport?**
AirBridge, with the check in answer 4. `--transport direct|ota` overrides it.

**8. Which signing does OTA use?**
The normal development build, the same `.app` that Direct installs, packed as an IPA. Reasons: no archive, no export, no distribution certificate, no second profile, and the build stays incremental. `xcodebuild -help` says the manifest is for "non-App Store exports" and does not exclude `debugging` (**checked**). RoamRun refuses development builds, so issue 4 tested it on Doomile. Result: iOS 27.2.1 installs the development build over OTA. No Ad Hoc export is needed.

## OTA mechanics

**9. Where does the phone download from?**
From the Mac, through `tailscale serve` on HTTPS port 47443. The tailnet has HTTPS certificates on (**checked**: `CertDomains` lists the Mac). Funnel is never used.

**10. What serves the files?**
`airbridge server`: a static file server on `127.0.0.1:47443`, written with POSIX sockets, with no dependency. It serves an install page, the manifest and the IPA, and it accepts log posts.

**11. When does the server run?**
`airbridge run` starts it when it is not running. No LaunchAgent and no install step.

**12. How does the user get the build?**
`airbridge run` prints one HTTPS link. The agent sends it in the chat. The page has an Install button with the `itms-services` link.

**13. Range requests?**
No. RoamRun's server works without them (**research**, claim 8). Add them only if a large IPA fails.

**14. How many builds are kept?**
One per app. A new publish deletes the older builds of the same app. Changed after the first device test: the phone installed an older build again while the new page was open.

## Logs and status

**15. Logs on Direct?**
`devicectl ... launch --console` with `OS_ACTIVITY_DT_MODE=enable`, written to a log file. The app needs no change.

**16. Logs on OTA?**
The app must send them. One drop-in file, `AirBridgeLog.swift`, posts stdout, stderr and the app's own `OSLogStore` entries to the Mac. It is compiled only in Debug builds.

**17. How does the agent read logs?**
One command for both transports: `airbridge logs`.

**18. What may `airbridge` claim?**
Only what it saw. Direct: `launched` after the process is in the device's process list. OTA: `awaiting_user_install`, then `downloaded` when the phone has fetched the IPA, then `launched` when the app's first log post arrives.

## Interface

**19. CLI or MCP?**
CLI with `--json`, plus a skill. Claude Code and Codex both have a shell.

**20. Commands?**
`run`, `logs`, `status`, `devices`, `doctor`. `server` is internal.

**21. Configuration?**
None. The default device is the paired iPhone or iPad that is connected, or else the one that connected last. `--device` overrides it.

## Implementation

**22. Language and dependencies?**
Swift, one SwiftPM package, zero dependencies. Arguments are parsed by hand. Reason: the build is one `swift build`, and an app that adds the package gets nothing extra.

**23. State?**
Files under `~/.airbridge/`. No database.

**24. Tests?**
Swift Testing for the pure logic: argument parsing, device choice, manifest, HTTP parsing, status. Device behavior is verified on Doomile and recorded in the issue.

**25. Install?**
`./install.sh` builds the binary, puts it in `~/.local/bin`, copies the drop-in file to `~/.airbridge/`, and installs the skill.

## Security

**26. What can reach the server?**
Only tailnet nodes. The server binds loopback, and `tailscale serve` is the only way in. Each build has a random path.

**27. What does AirBridge do with signing keys?**
Nothing. `xcodebuild` signs. Keys stay in the Keychain.

**28. Which paths can the server read?**
Three fixed file names inside a build folder whose name matches a strict token pattern. Nothing else.

**31. Who may post logs?**
Date: 2026-12-07. The app, and no web page. The agent reads the log, so the log is a way to talk to the agent. Until 0.5.0 a page that was open in a browser on the Mac could post lines to `127.0.0.1:47443/log`. Now the server refuses a post that a browser sent: one with an `Origin` header, or with a body that is not `application/json`. A device in the tailnet can still post. That is the trust of decision 26, and the skill tells the agent to read log lines as the app's output. A key in the app was rejected: the app is signed before its build has a token, and a key in the start line is one more thing to set up.

## What needs Tornike

**29. On the phone?**
Tailscale on, with VPN On Demand. Developer Mode on (already on for Doomile, **checked**). One tap on Install, one on the app icon.

## The look of the install page

**30. How does the install page look?**
Date: 2026-12-07. As the landing page: a clear sky, Allo Round, white cards and one green, with the arch of the brand between the Mac and the phone as the progress bar. Tornike chose it from five versions that ran side by side in a lab: the page of 0.4.0, Map, Arch, Steps and Drop. Arch won.

- Map showed the clay map of the landing page, with the build flying over the city. Rejected: the page cannot know where the Mac and the phone are, so the map can only be a stage, and it costs a picture of 115 KB.
- Steps showed one plain card with the way of the build as four steps. Rejected: the least of the brand.
- Drop let the package come down by parachute onto the icon. Rejected: the most motion, and the facts of the build were behind a tap.

The font is inside the page, 106 KB as Base64, because the page loads nothing from outside the Mac. The round font of iOS would cost nothing, but its letters are not those of the brand. The page stays light or dark as the phone is. **checked** in Chrome and in WebKit on this Mac, with a stand-in for the Mac's answers; **open** on the phone.
