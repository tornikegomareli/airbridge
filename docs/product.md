# AirBridge product scope

Date: 2026-12-05.

## What it is

AirBridge is a command for coding agents on a Mac. It puts the current build of an iOS app on your physical iPhone and reads the app's logs, wherever the phone is.

## Who it is for, and when

An iOS developer who works with a coding agent (Claude Code, Codex, pi) and has the Mac at home and the iPhone in the hand.

The moment: you asked the agent for a change from the phone, and now you want to hold the result. You say "run it on my iPhone".

## What people use today

| Today | What stops them |
|---|---|
| Xcode over a cable or the same Wi-Fi | You must be next to the Mac. |
| TestFlight | Upload, processing and a tester build for each try. Minutes per loop, and no logs. |
| RoamRun or Nuticast (a bridge over a VPN) | The phone must be on a Wi-Fi to start. On cellular, RoamRun installs only an Ad Hoc build, which needs an export and gives no logs. |

## What AirBridge does that they do not

1. **It works on cellular with the normal Debug build.** No archive, no export, no second profile. Tested on iOS 27.2.1.
2. **It sends logs back after an over-the-air install.** One file in the app.
3. **It needs one command and no choice.** `airbridge run` picks the path. The agent needs no knowledge of networks.
4. **It reports only what it saw.** `launched` means the app started and said so.

It is not a bridge. When a bridge runs, AirBridge uses the direct path by itself.

## In version 1

- `airbridge run`: build, then install and launch directly, or publish an install link.
- `airbridge status`, `logs`, `devices`, `doctor`, `version`, `update`.
- The `AirBridgeLog.swift` drop-in, also as a Swift package product.
- A skill for Claude Code, Codex and pi.
- An installer that builds from source.

## Not in version 1, on purpose

| Not included | Reason |
|---|---|
| A bridge of our own | RoamRun and Nuticast do this. It depends on private behavior of Apple's daemons. |
| Debugger and breakpoints | They need the direct path. Xcode and its own MCP server cover them. |
| Screenshots and taps on the device | Useful, and `devicectl` has them on the direct path. Next step, not the core loop. |
| An MCP server | Agents with a shell do not need it. |
| A menu bar app or an iOS companion app | No function of version 1 needs one. |
| Cloud storage for builds | The build stays on your Mac and in your tailnet. |
| Teams, shared devices, CI | One developer, own devices. |

## Limits to state openly

- **Cellular means taps.** iOS refuses developer connections on cellular. The install needs a tap on Install and a tap on the app icon.
- **Cellular can be slow.** When Tailscale cannot open a direct path, the download goes through a relay. Measured: 0.4 MB per second, so 70 seconds for a 26 MB app. `airbridge` says so before the tap.
- **Logs after an over-the-air install need the drop-in.** Lines from the last second before a crash can be lost.
- **The phone must be in the provisioning profile, with Developer Mode on.** As for every development build.
- **A direct launch needs the phone unlocked.**

## Requirements

- Mac: Xcode 27 or later, Tailscale with HTTPS certificates.
- iPhone: paired with Xcode once, Developer Mode on, Tailscale on.

## How it is shipped

- MIT license. The repository is `tornikegomareli/airbridge` on GitHub, private for now.
- Install: `curl -fsSL https://raw.githubusercontent.com/tornikegomareli/airbridge/main/install.sh | sh`. It builds from source, as duorex does.
- Releases: a GitHub release per version, with notes from `CHANGELOG.md`, made by `scripts/release.sh`.
- Name: AirBridge, command `airbridge`.
- While the repository is private, the install line works only for an account with access to it.

## How we know it works

One number: the time from "run it on my iPhone" to the app on the screen.

| Path | Measured on 2026-12-05 |
|---|---|
| Direct, small app | 17 seconds |
| Over the air on cellular, 26 MB app (Drooop), through a relay | 40 seconds build, 70 seconds download, then the taps |

## Next, in order of value

1. **A faster path on cellular.** Options: a forwarded UDP port at home so Tailscale connects directly, a Tailscale peer relay, or an opt-in upload to a bucket.
2. **Screenshot of the device on the direct path**, so the agent sees the result.
3. **Crash logs.** The drop-in keeps the last lines on the phone and sends them at the next start.
4. **Add the drop-in for the user.** `airbridge` offers the Swift package instead of a copied file.
5. **Several devices per run.**
