import Foundation

/// The page that the user opens on the phone to install one build.
///
/// It is one file with no outside resource, because the phone reaches only this server. The
/// look follows the name: the arc at the top is the bridge from the Mac to the phone, and it is
/// also the progress bar, which fills as the build crosses. The green is the green of a signal
/// that says "cleared". The look is described in `docs/brand.md`.
struct InstallPage {
    var app: BuiltApp
    var manifestURL: String
    var statePath: String
    /// The path of the app's icon on the server. Without it the page shows the first letter of the name.
    var iconPath: String?
    var built: Date
    var size: Int
    var configuration: String
    var macName: String
    var deviceName: String
    /// The branch and commit of the source, when the project is in a git repository.
    var source: String?
    /// How the build is signed, such as "Development profile, valid until 3 Nov 2027".
    var signing: String?
    /// One line from the caller about what changed in this build.
    var note: String?

    func html() -> String {
        let name = OTA.escapeHTML(app.name)
        let version = OTA.escapeHTML(app.build.isEmpty ? app.version : "\(app.version) (\(app.build))")
        let megabytes = String(format: "%.1f MB", Double(size) / 1_000_000)

        // The pie lies over the icon while the build downloads, as on the Home Screen.
        let pie = #"<div class="pie" id="pie"><i></i></div>"#
        let icon = iconPath.map { #"<div class="icon" id="icon"><img src="\#(OTA.escapeHTML($0))" alt="" width="64" height="64">\#(pie)</div>"# }
            ?? #"<div class="icon monogram" id="icon" aria-hidden="true">\#(OTA.escapeHTML(String(app.name.prefix(1)).uppercased()))\#(pie)</div>"#

        var facts = [("Built", #"<span id="built"></span>"#), ("Size", megabytes)]
        if let source { facts.append(("Source", OTA.escapeHTML(source))) }
        if let signing { facts.append(("Signed", OTA.escapeHTML(signing))) }
        facts.append(("Bundle", OTA.escapeHTML(app.bundleId)))
        let factRows = facts.map { "<div><dt>\($0.0)</dt><dd>\($0.1)</dd></div>" }.joined(separator: "\n")

        let noteSection = note.map {
            #"<section class="note"><h2>What changed</h2><p>\#(OTA.escapeHTML($0))</p></section>"#
        } ?? ""

        // The script gets its values as JSON, so no value can break out of a string.
        let values: [String: Any] = [
            "built": built.timeIntervalSince1970 * 1000,
            "name": app.name,
            "device": deviceName,
            "state": statePath,
            "size": size,
            "open": app.urlScheme.map { "\($0)://" } ?? NSNull(),
        ]
        let json = (try? JSONSerialization.data(withJSONObject: values)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"

        return #"""
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <meta name="color-scheme" content="light dark">
            <title>Install \#(name)</title>
            <style>
            :root {
              color-scheme: light dark;
              --accent: oklch(0.47 0.115 163);
              --on-accent: oklch(0.99 0 0);
              --paper: oklch(0.985 0.003 150);
              --ink: oklch(0.2 0.02 165);
              --muted: oklch(0.5 0.015 165);
              --line: rgb(0 40 20 / 0.1);
              --track: rgb(0 40 20 / 0.2);
              --tile: oklch(0.94 0.006 160);
              --mono: ui-monospace, "SF Mono", Menlo, monospace;
            }
            @media (prefers-color-scheme: dark) {
              :root {
                --accent: oklch(0.8 0.15 161);
                --on-accent: oklch(0.2 0.04 165);
                --paper: oklch(0.16 0.008 165);
                --ink: oklch(0.95 0.005 160);
                --muted: oklch(0.7 0.012 165);
                --line: oklch(0.27 0.008 165);
                --track: oklch(0.38 0.012 165);
                --tile: oklch(0.23 0.008 165);
              }
            }
            * { box-sizing: border-box; }
            html { -webkit-text-size-adjust: 100%; }
            body {
              margin: 0; background: var(--paper); color: var(--ink);
              font: 17px/1.45 -apple-system, system-ui, sans-serif; -webkit-font-smoothing: antialiased;
            }
            main {
              max-width: 440px; margin: 0 auto; display: flex; flex-direction: column; gap: 28px;
              padding: calc(20px + env(safe-area-inset-top)) calc(24px + env(safe-area-inset-right))
                calc(32px + env(safe-area-inset-bottom)) calc(24px + env(safe-area-inset-left));
            }
            h1, h2, p, dl, dd { margin: 0; }
            [hidden] { display: none !important; }

            .brand { display: flex; align-items: center; gap: 8px; color: var(--ink); }
            .brand svg { width: 28px; height: 16px; color: var(--accent); }
            .brand span { font: 600 15px/1 var(--mono); letter-spacing: -0.01em; }

            .label, dt, .note h2 {
              font: 600 11px/1.3 var(--mono); letter-spacing: 0.08em; text-transform: uppercase; color: var(--muted);
            }

            .route svg { display: block; width: 100%; height: auto; overflow: visible; }
            .route path { fill: none; stroke-linecap: round; }
            .route .track { stroke: var(--track); stroke-width: 1.5; stroke-dasharray: 3 6; }
            .route .crossed { stroke: var(--accent); stroke-width: 4; visibility: hidden; }
            .route .crossed.moving { visibility: visible; }
            .route circle { stroke-width: 1.5; }
            .route .ring { fill: none; stroke: var(--accent); opacity: 0; transform-box: fill-box; transform-origin: center; }
            .route .ring.pulse { animation: pulse 0.55s cubic-bezier(0.32, 0.72, 0, 1); }
            @keyframes pulse { from { opacity: 0.6; scale: 1; } to { opacity: 0; scale: 2.4; } }
            /* The package. The script moves the outer group; this inner one fades and shrinks. */
            #package { transform-box: fill-box; transform-origin: center; opacity: 0; scale: 0.9; transition: opacity 0.2s ease-out, scale 0.2s ease-out; }
            #package.out { opacity: 1; scale: 1; }
            #package.landed { opacity: 0; scale: 0.5; transition: opacity 0.24s ease-in, scale 0.24s ease-in; }
            #package .top { fill: color-mix(in oklch, var(--accent) 78%, white); }
            #package .left { fill: var(--accent); }
            #package .right { fill: color-mix(in oklch, var(--accent) 82%, black); }
            #package .tape { stroke: var(--on-accent); stroke-width: 2.5; stroke-linejoin: round; }
            .route .from { fill: var(--accent); stroke: var(--accent); }
            .route .to { fill: var(--paper); stroke: var(--track); transition: fill 0.2s ease-out, stroke 0.2s ease-out; }
            .route .to.arrived { fill: var(--accent); stroke: var(--accent); }
            .ends { display: flex; justify-content: space-between; gap: 16px; margin-top: 10px; }
            .ends div { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
            .ends div:last-child { text-align: right; }
            .ends strong { font: 500 14px/1.3 var(--mono); overflow-wrap: anywhere; }

            .app { display: flex; align-items: center; gap: 16px; }
            .icon { position: relative; flex: none; width: 64px; height: 64px; border-radius: 14.5px; overflow: hidden; box-shadow: 0 0 0 1px var(--line); }
            .icon img { display: block; width: 100%; height: 100%; }
            .icon.settle { animation: settle 0.42s cubic-bezier(0.32, 0.72, 0, 1); }
            @keyframes settle { 0% { scale: 0.92; } 60% { scale: 1.03; } 100% { scale: 1; } }
            /* The dim layer and the round progress of an app that installs. */
            .pie { position: absolute; inset: 0; display: grid; place-items: center; background: rgb(0 0 0 / 0.5); opacity: 0; transition: opacity 0.2s ease-out; }
            .pie.on { opacity: 1; }
            /* After the download iOS still installs. The round progress turns until it can be done. */
            .pie.installing i { background: conic-gradient(rgb(255 255 255 / 0.9) 90deg, transparent 0); background-clip: content-box; animation: turn 0.9s linear infinite; }
            @keyframes turn { to { rotate: 1turn; } }
            .pie i {
              width: 30px; height: 30px; padding: 2px; border-radius: 50%; border: 2px solid rgb(255 255 255 / 0.9);
              background: conic-gradient(rgb(255 255 255 / 0.9) calc(var(--share, 0) * 360deg), transparent 0); background-clip: content-box;
            }
            .monogram {
              display: grid; place-items: center; background: var(--tile); box-shadow: none;
              font-size: 28px; font-weight: 600; color: var(--muted);
            }
            h1 { font-size: 26px; line-height: 1.15; font-weight: 700; letter-spacing: -0.02em; text-wrap: balance; }
            .version { margin-top: 4px; font: 14px/1.3 var(--mono); color: var(--muted); }

            .action { display: flex; flex-direction: column; gap: 12px; }
            .button {
              display: block; height: 54px; border-radius: 14px; background: var(--accent); color: var(--on-accent);
              font-size: 17px; line-height: 54px; font-weight: 650; text-align: center; text-decoration: none;
              -webkit-tap-highlight-color: transparent; touch-action: manipulation; user-select: none;
              transition: transform 0.12s ease-out, background-color 0.15s ease-out;
            }
            .button:active { transform: scale(0.98); background: color-mix(in oklch, var(--accent) 88%, black); }
            .button:focus-visible { outline: 2px solid var(--ink); outline-offset: 3px; }
            .button.resting { background: var(--tile); color: var(--muted); pointer-events: none; }
            .status { min-height: 1.45em; font-size: 15px; color: var(--muted); font-variant-numeric: tabular-nums; }

            .note { display: flex; flex-direction: column; gap: 6px; }
            .note p { text-wrap: pretty; }

            .facts > div {
              display: grid; grid-template-columns: 72px 1fr; gap: 12px; align-items: baseline;
              padding: 11px 0; border-top: 1px solid var(--line);
            }
            .facts > div:last-child { border-bottom: 1px solid var(--line); }
            dd { font: 14px/1.4 var(--mono); font-variant-numeric: tabular-nums; overflow-wrap: anywhere; }

            footer { font: 12px/1.3 var(--mono); color: var(--muted); }

            @media (prefers-reduced-motion: reduce) {
              .button, .route .to, #package, #package.landed, .pie { transition: none; }
              .route .ring.pulse, .icon.settle, .pie.installing i { animation: none; }
            }
            </style>
            </head>
            <body>
            <main>
              <header class="brand">
                <svg viewBox="0 0 28 16" aria-hidden="true">
                  <path d="M3 13 Q14 -4 25 13" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>
                  <circle cx="3" cy="13" r="2.6" fill="currentColor"/><circle cx="25" cy="13" r="2.6" fill="currentColor"/>
                </svg>
                <span>airbridge</span>
              </header>

              <section class="route" aria-label="From \#(OTA.escapeHTML(macName)) to \#(OTA.escapeHTML(deviceName))">
                <svg viewBox="0 -1 320 99" aria-hidden="true">
                  <path class="track" id="track" d="M8 86 Q160 12 312 86"/>
                  <path class="crossed" id="crossed" d="M8 86 Q160 12 312 86"/>
                  <circle class="ring" id="ring" cx="312" cy="86" r="5"/>
                  <circle class="from" cx="8" cy="86" r="5"/>
                  <circle class="to" id="to" cx="312" cy="86" r="5"/>
                  <g id="carrier"><g id="package"><g transform="translate(0 -28.5)">
                    <path class="top" d="M0 -12.9 L11.5 -6.7 L0 0 L-11.5 -6.7 Z"/>
                    <path class="left" d="M-11.5 -6.7 L0 0 L0 12.9 L-11.5 6.7 Z"/>
                    <path class="right" d="M11.5 -6.7 L11.5 6.7 L0 12.9 L0 0 Z"/>
                    <path class="tape" d="M-5.75 -9.8 L5.75 -3.35 L5.75 2.3"/>
                  </g></g></g>
                </svg>
                <div class="ends">
                  <div><span class="label">From</span><strong>\#(OTA.escapeHTML(macName))</strong></div>
                  <div><span class="label">To</span><strong>\#(OTA.escapeHTML(deviceName))</strong></div>
                </div>
              </section>

              <section class="app">
                \#(icon)
                <div>
                  <h1>\#(name)</h1>
                  <p class="version">Version \#(version) · \#(OTA.escapeHTML(configuration))</p>
                </div>
              </section>

              <section class="action">
                <a id="action" class="button" href="itms-services://?action=download-manifest&amp;url=\#(OTA.escapeHTML(manifestURL))">Install</a>
                <p id="status" class="status" role="status">iOS asks you to confirm.</p>
              </section>

              \#(noteSection)

              <dl class="facts">
              \#(factRows)
              </dl>

              <footer>airbridge \#(Release.version)</footer>
            </main>
            <script>
            (() => {
              const build = \#(json);
              const action = document.getElementById("action");
              const status = document.getElementById("status");
              const crossed = document.getElementById("crossed");
              const megabytes = bytes => (bytes / 1e6).toFixed(1) + " MB";

              // The arc is the progress bar, and a package flies along it. The numbers of the flight
              // (height above the line, bob, smoothing) were chosen in lab/route and are in its chosen.json.
              const track = document.getElementById("track");
              const carrier = document.getElementById("carrier");
              const parcel = document.getElementById("package");
              const pie = document.getElementById("pie");
              const span = track.getTotalLength();
              const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
              crossed.style.strokeDasharray = span;
              crossed.style.strokeDashoffset = span;
              // reported: the share that the server has sent. shown: where the package is.
              let reported = 0, shown = 0, flying = false, last = 0;

              const place = now => {
                const point = track.getPointAtLength(shown * span);
                const ahead = track.getPointAtLength(Math.min(span, shown * span + 1));
                const slope = Math.atan2(ahead.y - point.y, ahead.x - point.x) * 180 / Math.PI;
                const bob = still ? 0 : Math.sin(now / 260) * 2;
                crossed.classList.toggle("moving", shown > 0.002);
                crossed.style.strokeDashoffset = span * (1 - shown);
                carrier.setAttribute("transform",
                  "translate(" + point.x.toFixed(2) + " " + (point.y + bob).toFixed(2) + ") rotate(" + slope.toFixed(2) + ")");
                pie.style.setProperty("--share", shown.toFixed(3));
              };

              // The time before which iOS is surely still installing. Open comes after it.
              let openAfter = 0;
              const land = () => {
                parcel.classList.add("landed");
                document.getElementById("to").classList.add("arrived");
                document.getElementById("ring").classList.add("pulse");
                pie.classList.add("installing");
                // One thing at a time: the package lands first, and then the button changes.
                setTimeout(() => ready(), Math.max(0, openAfter - Date.now()));
              };

              const fly = now => {
                const seconds = Math.max(0, Math.min(0.05, (now - last) / 1000));
                last = now;
                // The server reports once a second, in uneven steps. The package follows smoothly.
                shown += (reported - shown) * (still ? 1 : 1 - Math.exp(-seconds / 0.65));
                if (reported === 1 && 1 - shown < 0.004) shown = 1;
                place(now);
                if (shown >= 1) return land();
                requestAnimationFrame(fly);
              };

              const send = share => {
                reported = Math.max(reported, share);
                if (flying) return;
                flying = true;
                parcel.classList.add("out");
                pie.classList.add("on");
                last = performance.now();
                requestAnimationFrame(fly);
              };
              place(0);

              // When the build was made, in words that stay true while the page is open.
              const built = document.getElementById("built");
              const showBuilt = () => {
                const seconds = (Date.now() - build.built) / 1000;
                const ago = seconds < 45 ? "just now"
                  : seconds < 3600 ? Math.round(seconds / 60) + " min ago"
                  : seconds < 86400 ? Math.round(seconds / 3600) + " h ago"
                  : Math.round(seconds / 86400) + " d ago";
                const clock = new Date(build.built).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
                built.textContent = ago + ", " + clock;
              };
              showBuilt();
              setInterval(showBuilt, 30000);

              // idle, asked, downloading, done
              let phase = "idle";
              let asking;

              // The speed of the download, from the last two answers of the server.
              let before = null, speed = 0;
              const measure = sent => {
                const now = Date.now();
                if (before && now > before.time && sent > before.sent) {
                  const latest = (sent - before.sent) / ((now - before.time) / 1000);
                  speed = speed ? (speed + latest) / 2 : latest;
                }
                if (!before || sent > before.sent) before = { time: now, sent };
                return speed ? " · " + megabytes(speed) + "/s" : "";
              };

              const ready = () => {
                pie.classList.remove("on", "installing");
                document.getElementById("icon").classList.add("settle");
                if (build.open) {
                  action.href = build.open;
                  action.textContent = "Open " + build.name;
                  action.classList.remove("resting");
                  status.textContent = "Installed on " + build.device + ".";
                } else {
                  action.hidden = true;
                  status.textContent = "Installed. Open " + build.name + " from the Home Screen.";
                }
              };

              const arrived = wait => {
                clearInterval(asking);
                const again = phase === "idle";
                phase = "done";
                action.classList.add("resting");
                action.textContent = "Installing…";
                status.textContent = "Downloaded. iOS is installing it on " + build.device + ".";
                if (again) {
                  // The page was opened again after the download: show the end, with no flight.
                  shown = 1;
                  place(0);
                  document.getElementById("to").classList.add("arrived");
                  ready();
                } else {
                  openAfter = Date.now() + wait;
                  send(1);
                }
              };

              const ask = async () => {
                let reply;
                try {
                  const response = await fetch(build.state + "?" + Date.now(), { cache: "no-store" });
                  if (response.status === 404) {
                    clearInterval(asking);
                    action.hidden = true;
                    status.textContent = "A newer build replaced this one. Ask your agent for the new link.";
                    return;
                  }
                  reply = await response.json();
                } catch { return; }
                if (reply.state === "downloading" && phase !== "done") {
                  phase = "downloading";
                  action.textContent = "Downloading…";
                  send(reply.sent / reply.size);
                  status.textContent = "Downloading, " + megabytes(reply.sent) + " of " + megabytes(reply.size) + measure(reply.sent);
                } else if (reply.state === "downloaded" && phase !== "done") {
                  // A page that is opened again after the download goes straight to Open.
                  // The page gets no sign when iOS has finished. A tap on Open before that fails, so the
                  // wait is long: 10 seconds, and more for a large app.
                  arrived(Math.min(30000, 10000 + build.size / 1e6 * 300));
                }
              };

              action.addEventListener("click", () => {
                if (phase === "done") {
                  // The page cannot ask iOS if the install is done. When the app did not open, say why.
                  setTimeout(() => {
                    if (!document.hidden) status.textContent = "iOS has not finished the install yet. Tap Open again in a few seconds.";
                  }, 1500);
                  return;
                }
                phase = "asked";
                // A second tap would install again and close the app, so the button rests.
                setTimeout(() => action.classList.add("resting"), 50);
                setTimeout(() => { if (phase === "asked") { action.classList.remove("resting"); phase = "idle"; } }, 20000);
                status.textContent = "Confirm the install, and stay on this page.";
                clearInterval(asking);
                asking = setInterval(ask, 1000);
              });

              ask();
            })();
            </script>
            </body>
            </html>
            """#
    }
}
