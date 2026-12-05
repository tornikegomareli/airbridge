# Changelog

Each release of airbridge, newest first. Changes that are not in a release yet are under `## Unreleased`.

## 0.2.0

**Added**
- `airbridge run` gives the words after `--` to `xcodebuild`, for example `-- -skipMacroValidation` for a project with Swift macros.
- `airbridge run` says how large an over-the-air download is. It warns when no iOS device is online in the tailnet, and when the phone is reached through a Tailscale relay, with the time to expect.
- `airbridge doctor` shows the path to the phone: direct, or through a relay.
- `airbridge status --bundle ID` shows the last run of one app.
- `airbridge version` and `airbridge update`.
- The installer builds the newest release from source. `./install.sh --here` installs a checkout.

**Changed**
- Each app has one published build. A link to an older build now fails and cannot install old code.
- The skill tells agents to use airbridge for every run on a real device, with a cable or without.

## 0.1.0

The first working loop.

- `airbridge run` builds the Xcode project in the current folder. It installs and launches the app when the Mac can reach the iPhone, and prints an install link when it cannot. The link works on cellular.
- `airbridge logs` prints the app's output. After an over-the-air install, the app sends its own logs with the `AirBridgeLog.swift` drop-in.
- `airbridge status`, `airbridge devices` and `airbridge doctor`.
- A skill for Claude Code, Codex and pi.
