# AirBridge

`airbridge` puts the current build of an iOS app on your iPhone and reads its logs. An agent on the Mac calls it. It works when the phone is next to the Mac, and when the phone is on cellular.

## Setup

1. On the Mac: Xcode 27 or later, and Tailscale with HTTPS certificates turned on for the tailnet.
2. On the iPhone: pair it with Xcode once, turn on Developer Mode, and turn on Tailscale with VPN On Demand.
3. Run `./install.sh`. It installs the `airbridge` command, the log drop-in and the agent skill.
4. Run `airbridge doctor`. It names each thing that is missing.

## Use

```sh
cd MyApp
airbridge run       # build, then install and launch, or print an install link
airbridge status    # launched, awaiting_user_install or downloaded
airbridge logs      # the app's output
```

Every command takes `--json`. `run` gives the words after `--` to `xcodebuild`, for example `airbridge run --scheme App -- -skipMacroValidation`.

## How it works

`airbridge run` builds a normal Debug build and then picks one of two transports.

- **Direct.** When the Mac can reach the phone, `devicectl` installs and launches the app, and its console goes to the log. This needs the phone unlocked. It works on the same network, and from another Wi-Fi when a bridge such as [RoamRun](https://github.com/mh-mobile/RoamRun) runs. AirBridge needs no setting for a bridge.
- **OTA.** When the Mac cannot reach the phone, `airbridge` packs the same build as an IPA and serves it to the tailnet through `tailscale serve`. You open the link on the phone, tap Install, and open the app. iOS allows no other path on cellular.

## Logs on OTA

On OTA the app sends its own logs. Add `~/.airbridge/AirBridgeLog.swift` to the app target and call it at launch. `airbridge doctor` prints the line with your Mac's name:

```swift
#if DEBUG
AirBridgeLog.start(server: URL(string: "https://<mac>.<tailnet>.ts.net:47443")!)
#endif
```

It sends stdout, stderr and the app's own `Logger` entries. Lines from the last second before a crash can be lost.

## Files

Everything is under `~/.airbridge`: the newest build of each app, the logs, and the server log. The server is a small background process that `run` starts when needed. It stops when the Mac restarts, and the next `run` starts it again. Stop it with `pkill -f "airbridge server"`. Remove the tailnet endpoint with `tailscale serve --https=47443 off`.

## Documents

`docs/research/` has the fact check, `docs/decisions.md` the design decisions, `docs/spec.md` the behavior, and `docs/issues.md` the build record.
