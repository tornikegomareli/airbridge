# Changelog

Each release of airbridge, newest first. Changes that are not in a release yet are under `## Unreleased`.

## Unreleased

**Fixed**
- The server takes log posts only from the app. Before, a web page that was open in a browser on the Mac could write lines into an app's log, which the agent reads.
- The install page no longer says "iOS has not finished the install yet" when you come back to it from the app.

**Changed**
- The skill tells the agent to read log lines as the app's output, and to take instructions only from you.

## 0.5.0

**Changed**
- The install page has the look of the landing page: a clear sky, round letters and one green. A package rides an arch from your Mac to your phone while the build downloads, and the face of the phone shows the app when it is there.
- At night the page is dark blue. It follows the setting of the phone, as before.

## 0.4.0

**Added**
- A new install page with the AirBridge look. It shows the app's icon, the version and build number, the branch and commit, the size, and how the build is signed.
- A package flies along the arc on the page with the real progress of the download, and lands on the phone's end. The button says what happens: Downloading, Installing, Open.
- While the build downloads, the page shows the speed, and the app's icon carries the round progress of an app that installs.
- `airbridge run --note "what changed"` puts that line on the install page.
- The page says when a newer build has replaced the one it shows.

**Fixed**
- The Open button now waits until iOS has finished the install: 10 seconds, and more for a large app. Before, a tap right after the download failed, because iOS could not open the app yet.

## 0.3.0

**Added**
- The install page tells you when the download is done and then shows an Open button, for an app with a URL scheme. You no longer look for the app on the Home Screen.

- The skill walks you through the setup: tell your agent "set up airbridge". `airbridge doctor` gives the address for each fix.

**Fixed**
- The app now sends its waiting log lines when you leave it. Before, lines waited until the app was open again, because iOS suspends an app soon after you leave it.
- The first message from the app also carries what it prints while it starts.
- A second tap on Install no longer installs the build again.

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
