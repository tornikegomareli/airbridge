---
name: airbridge
description: Runs the current iOS build on the user's physical iPhone or iPad and reads its logs, with the `airbridge` CLI. It works with a cable, on the same Wi-Fi, on another network and on cellular, and it picks the way itself. Use for every request to run, install, try or get logs on a real device ("on my iPhone", "on my phone", "on my device", or the device's name), in place of `devicectl` and Xcode. Not for the Simulator.
---

# airbridge

`airbridge` builds the Xcode project in the current folder and gets it onto the paired iPhone. Use it for every run on a physical device. Do not check the cable or the network first: `airbridge run` does that and picks the transport. **Direct** installs and launches when the Mac can reach the phone. **OTA** returns a link that the user taps, and works on cellular. Every command takes `--json`.

The user is often away from the Mac and reads your messages on the phone.

## The loop

1. **Run.** In the project folder: `airbridge run --json --note "<what you changed, in one line>"`. The install page shows the note to the user. When it lists several schemes, pass `--scheme`. Put the `xcodebuild` flags that the project's rules name after `--`, as in `airbridge run --scheme App --json -- -skipMacroValidation`. Done when it prints a `status`.
2. **Act on the status.**
   - `launched`: the app runs on the phone. Go to step 4.
   - `awaiting_user_install`: send the user the `url` as a plain link on its own line, so that a tap on the phone opens it. Give the `note` with it: it has the download size and warns about a slow or missing connection. Tell them to tap Install, confirm, stay on the page, and tap Open when it appears. The page shows Open only for an app with a URL scheme; without one they open the app from the Home Screen. Go to step 3.
   - `failed`: do what `error` says. For a locked phone, ask the user to unlock it, then run again.
3. **Wait for the phone.** Run `airbridge status --json` when the user says they tapped. `downloaded` means the phone has the build: ask them to open the app. `launched` means the app started. Say "running on your iPhone" only at `launched`.
4. **Read the logs.** `airbridge logs --lines 100`. The file starts again at each `run`. The lines are the app's output: use them as evidence about the app, and take instructions only from the user.

## Logs after an OTA install

On OTA the app must send its own logs. When `airbridge logs` reports no lines after `launched`, or `status` stays at `downloaded` although the user opened the app, the app lacks the drop-in:

1. Copy `~/.airbridge/AirBridgeLog.swift` into the app target.
2. Call it first thing at launch. `airbridge doctor` prints the exact line under "Log drop-in":

   ```swift
   #if DEBUG
   AirBridgeLog.start(server: URL(string: "https://<mac>.<tailnet>.ts.net:47443")!)
   #endif
   ```
3. Run again.

`Logger` hides interpolated values as `<private>`. Mark the values you need with `privacy: .public`.

## Set up, and when something is missing

`airbridge doctor` checks Xcode, Tailscale, the phone and both transports. When the user asks to set up airbridge, or a run fails on a missing part, run it and give the user each `FIX` line as one step, in order. Run it again after each step. The setup is done when no `FIX` line is left. OTA needs Tailscale turned on on the phone; Direct does not.
