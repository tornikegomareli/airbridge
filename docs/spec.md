# AirBridge specification, version 1

Decisions behind this document are in `docs/decisions.md`.

## Purpose

`airbridge` runs on the Mac. An agent calls it to put the current build of an iOS app on a physical iPhone and to read the app's logs. It works when the phone is next to the Mac, on another Wi-Fi behind a bridge, or on cellular.

## Terms

- **Direct**: install and launch through `devicectl`. Works when CoreDevice can reach the phone.
- **OTA**: the phone downloads the build over HTTPS after the user taps Install.
- **Build folder**: `~/.airbridge/builds/<token>/`, one per published OTA build.
- **Drop-in**: the file `AirBridgeLog.swift` that an app adds to send its logs.

## Commands

Every command takes `--json`. With it, the command prints one JSON object on stdout and nothing else. Exit code 0 means success.

### `airbridge run`

```
airbridge run [--scheme S] [--project P | --workspace W] [--configuration C]
              [--device D] [--transport auto|direct|ota] [--note TEXT] [--json] [-- xcodebuild flags]
```

`--note` takes one line about what changed. The install page shows it.

The words after `--` go to `xcodebuild` unchanged. A project with Swift macros needs `-- -skipMacroValidation` in an unattended build.

1. **Find the project.** Use the flag. Without a flag, use the only `.xcworkspace` in the current folder, or else the only `.xcodeproj`. Fail when there are none or several.
2. **Find the scheme.** Use the flag. Without a flag, use the only scheme. Fail with the list when there are several.
3. **Find the device.** See "Device choice".
4. **Build.** `xcodebuild build` with `-destination generic/platform=iOS`, `-configuration Debug` by default, and `-allowProvisioningUpdates`. The output goes to `~/.airbridge/build.log`. On failure, print the `error:` lines and the path of the log.
5. **Pick the transport.** `auto` uses Direct when `devicectl device info lockState` succeeds, and OTA otherwise. The question is asked up to three times, 2 seconds apart, because a phone that just woke up fails the first one. A phone that is away fails each one at once. The device list is not used for this, because its state lags behind a network change.
6. **Direct.** Install the `.app`. Launch it with `--terminate-existing` and `--console`, with the output appended to the log file. Report `launched` only when the app is in the device's process list. A locked device fails with "Unlock it and run again"; the app is installed at that point.
7. **OTA.** Check that the provisioning profile in the `.app` names the device and has not expired. Pack the IPA without extended attribute files, which would break the code signature. Write the build folder. Make sure the server and `tailscale serve` are up. Wait until the HTTPS name answers, because Tailscale fetches the certificate on the first request and that request can fail. Report `awaiting_user_install` with the link.

JSON result:

```json
{
  "status": "launched",
  "transport": "direct",
  "device": "Doomile",
  "bundleId": "com.example.app",
  "url": null,
  "note": null
}
```

`status` is `launched` or `awaiting_user_install`. `url` is the install page for OTA. `note` is a sentence for the person who taps: the download size, a warning when no iOS device is online in the tailnet, and a time estimate when the phone is reached through a Tailscale relay.

### `airbridge status`

```
airbridge status [--bundle ID]
```

Prints the state of the last `run`, or of the last `run` of one app: `launched`, `awaiting_user_install`, or `downloaded`.

- `downloaded`: the server sent the whole IPA to a client.
- `launched` for OTA: a log post with the launch event arrived from that bundle ID after the download.

### `airbridge logs`

```
airbridge logs [--bundle ID] [--lines N] [--follow]
```

Prints `~/.airbridge/logs/<bundle ID>.log`. The default bundle ID is the one of the last `run`. Each `run` starts the file again.

### `airbridge devices`

Lists the paired physical iPhones and iPads: name, UDID, OS version, and whether Direct can reach each one now.

### `airbridge doctor`

Checks, each with one line and a fix:

- Xcode and `devicectl` are present. `airbridge` reads the device list format of Xcode 27.
- Tailscale runs, and the tailnet has HTTPS certificates.
- The line to paste for the drop-in, with this Mac's tailnet name.
- A device is paired, and its Developer Mode is on.
- Whether Direct can reach the default device.
- Whether an iOS device is online in the tailnet. OTA needs that.
- The path to that device: direct, or through a Tailscale relay. A relay carried about 0.4 MB per second when measured.

### `airbridge server`

Internal. `run` starts it in the background when `GET /health` on `127.0.0.1:47443` gets no answer.

## Device choice

Candidates are paired physical devices with iOS or iPadOS. `--device` takes a name or a UDID. When several candidates remain, the order is: tunnel connected first, then the latest connection date.

## Server

Binds `127.0.0.1:47443`. `tailscale serve --bg --https=47443 http://127.0.0.1:47443` publishes it inside the tailnet.

| Request | Answer |
|---|---|
| `GET /health` | `ok` |
| `GET /<token>/` | Install page |
| `GET /<token>/manifest.plist` | Manifest, `text/xml` |
| `GET` or `HEAD /<token>/app.ipa` | IPA, `application/octet-stream`. A complete `GET` records `downloaded`. |
| `GET /<token>/icon.png` | The app's icon, when it has one. |
| `GET /<token>/state` | JSON for the install page: `state` (`waiting`, `downloading` or `downloaded`), `sent` and `size` in bytes. 404 when the build is gone. |
| `POST /log` | Appends the lines to the log file. A launch event records `launched`. Only the app may post: a request with an `Origin` header, or with a body that is not `application/json`, gets 403. |

A token is 16 lowercase letters and digits. Any other path gets 404. The server does not support range requests or keep-alive.

## Install page

The look is in `docs/brand.md`. The page is one file and loads nothing from outside the Mac: its font is inside it. It is light or dark as the phone is.

It shows what a developer can check before the install:

- The Mac and the device, at the two feet of an arch. Under the Mac it says when it built the app, and under the device what the device does now.
- The app's icon, name, version, build number and configuration. An app without an icon file gets the first letter of its name.
- What changed, when `run` got `--note`.
- When it was built, the size of the download, the branch and commit with a mark for uncommitted changes, how it is signed and until when, and the bundle ID.

Its behavior:

- A tap on Install starts the iOS install. The button then rests for 20 seconds, because a second tap would install again and close the app.
- The page asks `state` every second. While the phone downloads, a package flies along the arc to the share that the server has sent, the arc fills behind it, and the page shows the megabytes and the speed. The app's icon is dim and carries a round progress, as an app that installs on the Home Screen. The server reports in uneven steps, and the package follows them smoothly.
- At `downloaded` the package lands on the device's end of the arc, a ring goes out once, the face of the device shows the app, and the icon becomes clear and settles. The button becomes Open after the landing, and not before 10 seconds have passed (more for a large app, at most 30), so iOS has time to finish. When a tap on Open does not open the app, the page says after 1.5 seconds that iOS has not finished. When the app opened, the page says nothing on the return to it. It links to the first URL scheme of the app (`CFBundleURLTypes`). An app without a scheme gets the text "Open the app from the Home Screen".
- When `state` answers 404, a newer build has replaced this one, and the page says so.
- With reduced motion turned on, the package moves along the arc without the smooth follow and the bob.

The flight and the arrival were chosen in two labs, `lab/route` and `lab/page`. Each keeps the choice in its `chosen.json`. Run `python3 lab/serve.py` to open them. The look was chosen from five versions: decision 30 in `docs/decisions.md`.

## Files

```
~/.airbridge/
  builds/<token>/app.ipa, manifest.plist, index.html, icon.png, bundle-id
  logs/<bundle ID>.log
  events.jsonl        one line per published, downloaded, launched event
  last.json           the last run
  runs/<bundle ID>.json  the last run of each app
  build.log
  server.log
  AirBridgeLog.swift  the drop-in, copied by install.sh
```

Each app has one published build. A new `run` deletes the older builds of the same app, so a link to an old build returns 404 and cannot install old code.

## Drop-in

```swift
#if DEBUG
AirBridgeLog.start(server: URL(string: "https://<mac>.<tailnet>.ts.net:47443")!)
#endif
```

- The whole file is inside `#if DEBUG`.
- It does nothing when the environment has `AIRBRIDGE_CONSOLE`, which Direct sets, because `devicectl` already captures the console.
- It posts one launch event, then new lines every second: stdout, stderr, and `OSLogStore` entries of the current process.
- It sends only entries that the app's own binaries logged. The store also holds what system frameworks log in the process.
- Limit: lines written in the last second before a crash can be lost.

## Errors

Each failure prints one sentence that says what failed and what to do. Examples:

- "The device is locked. Unlock it and run again."
- "The provisioning profile of this build does not include Doomile. Add the device to the profile."
- "Tailscale is not running. Start Tailscale on this Mac."

## Not in version 1

A bridge, MCP, GUI, debugger, screenshots, UI automation, range requests, Ad Hoc export (added only if the development build fails over OTA).

## Acceptance

1. With Doomile reachable, `airbridge run` in the example project ends with `launched`, and `airbridge logs` shows a `print` line and a `Logger` line from the app.
2. With Doomile on cellular and Tailscale on, `airbridge run` ends with `awaiting_user_install`. After the taps, `airbridge status` shows `launched` and `airbridge logs` shows the app's lines.
3. `airbridge doctor` names each missing precondition.
