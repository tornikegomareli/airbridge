<h1 align="center">AirBridge</h1>

<h3 align="center">Run your iOS app on your iPhone from anywhere, by asking your agent.</h3>

<p align="center">
  <img src=".github/assets/hero.jpg" width="100%" alt="You would need a 4.1 km cable. Or airbridge. A cable crosses San Francisco from your Mac, at home, to you, 4.1 km away." />
  <br />
  <sub>Map data © <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors</sub>
</p>

<p align="center"><a href="https://tryairbridge.com">tryairbridge.com</a></p>

`airbridge` is a cli tool for coding agents for macOS. It installs the current build of an iOS app on your physical iPhone and reads the app's logs, even when your iPhone is on a different network anywhere in the world without need of testflight or archive. 

## Why?

You are remotely connected to your agent and working on your iOS app from your phone, but the problem is that you are developing it blindly. Now, with AirBridge, you can remotely install builds on your device from anywhere, test them, and continue prompting.

<p align="center">
  <img src=".github/assets/session.webp" width="100%" alt="One real session, on a map. On the left the Mac at home: the agent edits the app, builds it and sends a link. On the right the iPhone, out in the city: the install page, the package that crosses, and then the app with its new heart button." />
</p>

This is one session, with the phone on another network.

## Set up

1. **Install airbridge.**

   ```sh
   curl -fsSL https://raw.githubusercontent.com/tornikegomareli/airbridge/main/install.sh | sh
   ```

   It builds airbridge from source, puts it in `~/.local/bin`, and gives Claude Code, Codex and pi a skill named `airbridge`. It needs Xcode 27 or later.
2. **Prepare the iPhone.** Pair it with Xcode once, with a cable, and turn on Developer Mode (You probably already have this set up.)
3. **Set up Tailscale**, for the times when the phone is away. Install [Tailscale](https://tailscale.com) on the Mac and on the iPhone, and sign in to both with one account. Turn on HTTPS certificates on the [DNS page](https://login.tailscale.com/admin/dns) of the admin console. (You probably already have this set up.)
4. **Check.** Run `airbridge doctor`, or tell your agent "set up airbridge". It names each thing that is missing and how to fix it.

Then tell your agent: "run it on my iPhone".

You never choose a mode. With the phone on the desk, on a cable or on the same Wi-Fi, `airbridge run` installs and launches like Run in Xcode, and it needs no Tailscale. When the Mac cannot reach the phone, it gives you an install link.

## Use

```sh
cd MyApp
airbridge run       # build, then install and launch, or print an install link
airbridge status    # launched, awaiting_user_install or downloaded
airbridge logs      # the app's output
```

Every command takes `--json`. `run --note "what changed"` puts that line on the install page. `run` gives the words after `--` to `xcodebuild`, for example `airbridge run --scheme App -- -skipMacroValidation`.

With an agent, you only ask. The skill tells the agent the commands.

## How it works

`airbridge run` builds a normal Debug build and then picks one of two paths.

| | Direct | Over the air |
|---|---|---|
| When | The Mac can reach the phone | The Mac cannot reach the phone |
| Where | Same network, or another Wi-Fi with a bridge such as [RoamRun](https://github.com/mh-mobile/RoamRun) | Anywhere, also on cellular |
| Install | By itself | You tap Install on a page |
| Launch | By itself, phone unlocked | You tap Open on the page |
| Logs | From the console | The app sends them |

On cellular, iOS refuses every developer connection, also through a VPN. So `airbridge` packs the same build as an IPA and serves it to your tailnet with `tailscale serve`. Nothing leaves your Mac and your tailnet.

The install page shows what you are about to install: the app's icon, the version, the branch and commit, the size, and how it is signed. It stays with you during the install: an arc fills as the build crosses from the Mac to the phone, and then the button becomes Open. iOS does not let anything start an app after an install without a tap, so this is the shortest way. The button needs a URL scheme in the app (`CFBundleURLTypes`). Without one, you open the app from the Home Screen.

## Logs after an over-the-air install

The app sends its own logs. Add `~/.airbridge/AirBridgeLog.swift` to the app target and call it at launch. `airbridge doctor` prints the line with your Mac's name:

```swift
#if DEBUG
AirBridgeLog.start(server: URL(string: "https://<mac>.<tailnet>.ts.net:47443")!)
#endif
```

It sends stdout, stderr and the app's own `Logger` entries. The file compiles only in Debug builds.

## Limits

- On cellular the install needs a tap on Install and a tap on Open. iOS allows no other way.
- On cellular the download can be slow. When Tailscale has no direct path, it uses a relay: about 0.4 MB per second when measured. `airbridge run` says so with the link.
- Log lines from the last second before a crash can be lost.
- The phone must be in the build's provisioning profile.

## Files

Everything is under `~/.airbridge`: the newest build of each app, the logs, and the server log. The server is a small background process that `run` starts when needed. It stops when the Mac restarts, and the next `run` starts it again.

To remove airbridge:

```sh
tailscale serve --https=47443 off
pkill -f "airbridge server"
rm -rf ~/.airbridge ~/.local/bin/airbridge ~/.local/share/airbridge
rm -rf ~/.claude/skills/airbridge ~/.codex/skills/airbridge ~/.pi/agent/skills/airbridge
```

## Update

```sh
airbridge update
```

## Develop

```sh
swift test
./install.sh --here    # install this checkout
```

`Example/Hello` is a small app for tests on a device. Its `project.yml` says how to generate the project.

`docs/product.md` has the scope, `docs/spec.md` the behavior, `docs/decisions.md` the design decisions, and `docs/research/` the fact check behind them.

## License

[MIT License](LICENSE).
