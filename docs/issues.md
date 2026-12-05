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

Status: done, on Wi-Fi and on cellular only.

Verified: on Doomile (iOS 27.2.1), a development-signed IPA installed through the `itms-services` link. `appstored` fetched the manifest and the IPA through `tailscale serve`, `status` moved to `downloaded`, and the app appeared in the device's app list, where it was absent before. No Ad Hoc export is needed. With Wi-Fi off, the same flow worked on cellular only, through a Tailscale relay: `airbridge run` chose OTA by itself, and the phone downloaded and installed a changed build. Two bugs were found and fixed on the way: the IPA held `._` files that broke the signature, and a retry on the phone installed an older build, so each app now has one published build.

- Profile check, IPA, manifest, install page, build folder, cleanup of old builds.
- `airbridge server` and its start on demand. `tailscale serve` setup.
- `airbridge status` with `awaiting_user_install` and `downloaded`.
- Experiment: does a development-signed IPA install through `itms-services` on iOS 27.2.1?

Done when: the install page loads over the `ts.net` name, and a tap on Doomile installs the example app. If iOS rejects the development build, add the Ad Hoc export here.

Needs Tornike: Tailscale on for Doomile, and the taps.

## 5. Logs on OTA

Status: done, on Wi-Fi and on cellular only.

Verified: after the OTA install on Doomile, the app was started without a console. `airbridge status` moved to `launched`, and `airbridge logs` showed `[app] hello from Logger` and `hello from print`, sent by the drop-in over the tailnet. On cellular only, the changed build reported `launched` 4 seconds after its start, and its `Logger` line and its changed `print` line arrived. A test also runs the drop-in and the server in one process.

- `AirBridgeLog.swift`: launch event, stdout and stderr capture, `OSLogStore` polling, batching.
- `POST /log` in the server. `launched` in `airbridge status`.

Done when: after an OTA install on cellular, `airbridge status` shows `launched` and `airbridge logs` shows the app's lines.

Needs Tornike: the phone on cellular, and a tap on the app icon.

## 6. Install and skill

Status: done

Verified: `./install.sh` ran. A new login shell finds `airbridge` in `~/.local/bin` and `airbridge doctor` reports the real state. The skill is in `~/.claude/skills`, `~/.codex/skills` and `~/.pi/agent/skills`, and Claude Code lists it. An agent followed the skill for the full loop on cellular: run, link, status, logs. Open: the same from a session that is driven from the phone.

- `install.sh`: build, copy the binary to `~/.local/bin`, copy the drop-in, install the skill.
- `skills/airbridge/SKILL.md` for Claude Code and Codex.
- `README.md` with setup in a few lines.

Done when: a new shell runs `airbridge doctor`, and an agent in another project finds and uses the skill.

## 7. Real app and larger IPA

Status: download done, install and 250 MB not confirmed

Verified: `airbridge run --scheme drooop-iOS --transport ota -- -skipMacroValidation` in the Drooop repository built in 40 seconds and published a 26 MB IPA. Doomile downloaded it on cellular through a Tailscale relay in about 70 seconds, in one request. Drooop's source was not changed, so it sends no logs after OTA.

- `run` passes the words after `--` to `xcodebuild`.
- `run` and `doctor` report the download size and a relayed path.
- `status --bundle` for two apps that wait at the same time.

Open: Tornike confirms that Drooop opens with its data. A 250 MB build is published for a test on Wi-Fi. Logs from Drooop need the drop-in in Drooop, which is his decision.

## 8. Product scope and packaging

Status: done

- `docs/product.md`: scope, alternatives, limits, next steps.
- `airbridge version` and `airbridge update`, `CHANGELOG.md`, `scripts/release.sh`, a test workflow.
- `install.sh` builds the newest release from source. Verified in a scratch folder: fresh install, repeat, and `airbridge update`.
- The example project takes the team and the server from the environment, so the tree holds no team ID and no tailnet name.

Done: the repository is `tornikegomareli/airbridge`, private, with the MIT license. Releases 0.1.0 and 0.2.0 are published, and the test workflow passes on `main`. This Mac runs an install from the release, so `airbridge update` works.

## 9. A session driven from the phone

Status: done, except the Open button on the phone

Verified: Tornike wrote from the phone over Remote Control, on 5G, with the Mac at home. Three loops of change, `airbridge run`, link, install and launch worked. Edit, build and publish took 14 to 17 seconds on the Mac. `status` reported `launched` each time.

Found and fixed in this session:

- Only the first log line arrived, because the user leaves the app to write to the agent and iOS then suspends it. The drop-in now sends the waiting lines when the user leaves the app, and the first message also carries what the app prints while it starts. After the fix, the `print` line and 11 taps arrived.
- Each build was installed twice, because of a second tap on Install. The button now rests for 20 seconds.
- The user had to leave Safari and look for the app. The install page now checks for the download and shows an Open button, for an app with a URL scheme.

Open: the Open button and the resting Install button have not run on the phone yet.
