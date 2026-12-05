# AirBridge issues, version 1

Each issue is one working slice of `docs/spec.md`. The order is the build order. "Verified" lines record what was run on the real device.

## 1. Devices and doctor

Status: done

Verified: `airbridge devices` lists Doomile and the four other paired devices. `airbridge doctor` reported the real state: Tailscale and certificates on, no iOS device online in the tailnet, Doomile not reachable while asleep.

- SwiftPM package with the `airbridge` executable, hand-written argument parsing, `--json`.
- `airbridge devices` from `devicectl list devices` JSON, with the device choice rule.
- `airbridge doctor` with the checks of the spec.

Done when: `airbridge devices` lists Doomile as reachable, and `airbridge doctor` reports the real state of this Mac.

## 2. Direct run

Status: done

Verified: on Doomile (iOS 27.2.1, unlocked, same network), `airbridge run` in `Example/Hello` ended with `launched` over Direct in 17 seconds, three times. With the phone locked, the run installed the app and failed with the locked-device message. A phone that just woke up failed the first reachability question, so `run` now asks up to three times.

- Find the project and the scheme. Build. Find the `.app` and its bundle ID.
- Install and launch with `devicectl`. Confirm the process on the device.
- An example app in `Example/Hello` for the checks.

Done when: `airbridge run` in `Example/Hello` ends with `launched` and the app is on Doomile's screen.

## 3. Logs on Direct

Status: done

Verified: after the Direct launch on Doomile, `airbridge logs` showed `hello from print` and `[app] hello from Logger`. `--follow` and `--lines` work. A bug was fixed: `--follow` emptied an existing log.

- Launch with `--console` in the background. Write the output to `~/.airbridge/logs/<bundle ID>.log`.
- `airbridge logs` with `--lines` and `--follow`.

Done when: `airbridge logs` shows a `print` line and a `Logger` line from the example app.

## 4. OTA publish

Status: download verified on the phone, install not verified

Verified: Doomile loaded the install page over the `ts.net` name, and after the tap `appstored` fetched the manifest and the IPA through Tailscale. `status` moved to `downloaded`. The install failed with "integrity could not be verified", because the IPA held `._` files for extended attributes. That is fixed and tested, and the fixed IPA installs over Direct. A retry on the phone fetched the failed build again, so each app now has one published build. Open: one tap on the page of the fixed build, which also decides if iOS accepts a development build over OTA.

- Profile check, IPA, manifest, install page, build folder, cleanup of old builds.
- `airbridge server` and its start on demand. `tailscale serve` setup.
- `airbridge status` with `awaiting_user_install` and `downloaded`.
- Experiment: does a development-signed IPA install through `itms-services` on iOS 27.2.1?

Done when: the install page loads over the `ts.net` name, and a tap on Doomile installs the example app. If iOS rejects the development build, add the Ad Hoc export here.

Needs Tornike: Tailscale on for Doomile, and the taps.

## 5. Logs on OTA

Status: code done, not verified on the device

Verified: a test runs the drop-in and the server in one process: a `print` line, a `Logger` line, an error-level entry and the launch event arrive, and system framework entries are left out. The drop-in compiles in `Example/Hello` with Swift 6 and MainActor default isolation. Open: the same on Doomile after an OTA install.

- `AirBridgeLog.swift`: launch event, stdout and stderr capture, `OSLogStore` polling, batching.
- `POST /log` in the server. `launched` in `airbridge status`.

Done when: after an OTA install on cellular, `airbridge status` shows `launched` and `airbridge logs` shows the app's lines.

Needs Tornike: the phone on cellular, and a tap on the app icon.

## 6. Install and skill

Status: done

Verified: `./install.sh` ran. A new login shell finds `airbridge` in `~/.local/bin` and `airbridge doctor` reports the real state. The skill is in `~/.claude/skills`, `~/.codex/skills` and `~/.pi/agent/skills`, and Claude Code lists it. Open: an agent in another project uses it for a full loop.

- `install.sh`: build, copy the binary to `~/.local/bin`, copy the drop-in, install the skill.
- `skills/airbridge/SKILL.md` for Claude Code and Codex.
- `README.md` with setup in a few lines.

Done when: a new shell runs `airbridge doctor`, and an agent in another project finds and uses the skill.
