# AirBridge issues, version 1

Each issue is one working slice of `docs/spec.md`. The order is the build order. "Verified" lines record what was run on the real device.

## 1. Devices and doctor

Status: open

- SwiftPM package with the `airbridge` executable, hand-written argument parsing, `--json`.
- `airbridge devices` from `devicectl list devices` JSON, with the device choice rule.
- `airbridge doctor` with the checks of the spec.

Done when: `airbridge devices` lists Doomile as reachable, and `airbridge doctor` reports the real state of this Mac.

## 2. Direct run

Status: open

- Find the project and the scheme. Build. Find the `.app` and its bundle ID.
- Install and launch with `devicectl`. Confirm the process on the device.
- An example app in `Example/Hello` for the checks.

Done when: `airbridge run` in `Example/Hello` ends with `launched` and the app is on Doomile's screen.

## 3. Logs on Direct

Status: open

- Launch with `--console` in the background. Write the output to `~/.airbridge/logs/<bundle ID>.log`.
- `airbridge logs` with `--lines` and `--follow`.

Done when: `airbridge logs` shows a `print` line and a `Logger` line from the example app.

## 4. OTA publish

Status: open

- Profile check, IPA, manifest, install page, build folder, cleanup of old builds.
- `airbridge server` and its start on demand. `tailscale serve` setup.
- `airbridge status` with `awaiting_user_install` and `downloaded`.
- Experiment: does a development-signed IPA install through `itms-services` on iOS 27.2.1?

Done when: the install page loads over the `ts.net` name, and a tap on Doomile installs the example app. If iOS rejects the development build, add the Ad Hoc export here.

Needs Tornike: Tailscale on for Doomile, and the taps.

## 5. Logs on OTA

Status: open

- `AirBridgeLog.swift`: launch event, stdout and stderr capture, `OSLogStore` polling, batching.
- `POST /log` in the server. `launched` in `airbridge status`.

Done when: after an OTA install on cellular, `airbridge status` shows `launched` and `airbridge logs` shows the app's lines.

Needs Tornike: the phone on cellular, and a tap on the app icon.

## 6. Install and skill

Status: open

- `install.sh`: build, copy the binary to `~/.local/bin`, copy the drop-in, install the skill.
- `skills/airbridge/SKILL.md` for Claude Code and Codex.
- `README.md` with setup in a few lines.

Done when: a new shell runs `airbridge doctor`, and an agent in another project finds and uses the skill.
