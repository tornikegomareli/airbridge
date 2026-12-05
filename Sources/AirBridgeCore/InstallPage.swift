import Foundation

/// The page that the user opens on the phone to install one build.
///
/// It is one file with no outside resource, because the phone reaches only this server. The
/// look follows the name: the orange is International Orange, the color of flight test and of
/// the Golden Gate Bridge, and the arc at the top is the bridge from the Mac to the phone. The
/// arc is also the progress bar: it fills as the build crosses.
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

        let icon = iconPath.map { #"<img class="icon" src="\#(OTA.escapeHTML($0))" alt="" width="64" height="64">"# }
            ?? #"<div class="icon monogram" aria-hidden="true">\#(OTA.escapeHTML(String(app.name.prefix(1)).uppercased()))</div>"#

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
              --orange: oklch(0.68 0.21 40);
              --on-orange: oklch(0.2 0.03 40);
              --paper: oklch(0.985 0.004 70);
              --ink: oklch(0.22 0.01 70);
              --muted: oklch(0.5 0.012 70);
              --line: rgb(0 0 0 / 0.09);
              --track: rgb(0 0 0 / 0.16);
              --tile: oklch(0.935 0.006 70);
              --mono: ui-monospace, "SF Mono", Menlo, monospace;
            }
            @media (prefers-color-scheme: dark) {
              :root {
                --orange: oklch(0.72 0.18 42);
                --paper: oklch(0.17 0.005 70);
                --ink: oklch(0.95 0.004 70);
                --muted: oklch(0.68 0.01 70);
                --line: oklch(0.27 0.006 70);
                --track: oklch(0.36 0.006 70);
                --tile: oklch(0.24 0.006 70);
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
            .brand svg { width: 28px; height: 16px; color: var(--orange); }
            .brand span { font: 600 15px/1 var(--mono); letter-spacing: -0.01em; }

            .label, dt, .note h2 {
              font: 600 11px/1.3 var(--mono); letter-spacing: 0.08em; text-transform: uppercase; color: var(--muted);
            }

            .route svg { display: block; width: 100%; height: auto; overflow: visible; }
            .route path { fill: none; stroke-linecap: round; }
            .route .track { stroke: var(--track); stroke-width: 1.5; stroke-dasharray: 3 6; }
            .route .crossed { stroke: var(--orange); stroke-width: 3; visibility: hidden; transition: stroke-dashoffset 0.9s linear; }
            .route .crossed.moving { visibility: visible; }
            .route circle { stroke-width: 1.5; }
            .route .from { fill: var(--orange); stroke: var(--orange); }
            .route .to { fill: var(--paper); stroke: var(--track); transition: fill 0.2s ease-out, stroke 0.2s ease-out; }
            .route .to.arrived { fill: var(--orange); stroke: var(--orange); }
            .ends { display: flex; justify-content: space-between; gap: 16px; margin-top: 10px; }
            .ends div { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
            .ends div:last-child { text-align: right; }
            .ends strong { font: 500 14px/1.3 var(--mono); overflow-wrap: anywhere; }

            .app { display: flex; align-items: center; gap: 16px; }
            .icon { flex: none; width: 64px; height: 64px; border-radius: 14.5px; box-shadow: 0 0 0 1px var(--line); }
            .monogram {
              display: grid; place-items: center; background: var(--tile); box-shadow: none;
              font-size: 28px; font-weight: 600; color: var(--muted);
            }
            h1 { font-size: 26px; line-height: 1.15; font-weight: 700; letter-spacing: -0.02em; text-wrap: balance; }
            .version { margin-top: 4px; font: 14px/1.3 var(--mono); color: var(--muted); }

            .action { display: flex; flex-direction: column; gap: 12px; }
            .button {
              display: block; height: 54px; border-radius: 14px; background: var(--orange); color: var(--on-orange);
              font-size: 17px; line-height: 54px; font-weight: 650; text-align: center; text-decoration: none;
              -webkit-tap-highlight-color: transparent; touch-action: manipulation; user-select: none;
              transition: transform 0.12s ease-out, background-color 0.15s ease-out;
            }
            .button:active { transform: scale(0.98); background: color-mix(in oklch, var(--orange) 88%, black); }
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

            footer { font-size: 13px; line-height: 1.45; color: var(--muted); text-wrap: pretty; }

            @media (prefers-reduced-motion: reduce) {
              .button, .route .crossed, .route .to { transition: none; }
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
                <svg viewBox="0 0 320 50" aria-hidden="true">
                  <path class="track" d="M8 42 Q160 -26 312 42"/>
                  <path class="crossed" id="crossed" d="M8 42 Q160 -26 312 42"/>
                  <circle class="from" cx="8" cy="42" r="5"/>
                  <circle class="to" id="to" cx="312" cy="42" r="5"/>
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

              <footer>airbridge \#(Release.version). Served over your tailnet. The build stays on your own devices.</footer>
            </main>
            <script>
            (() => {
              const build = \#(json);
              const action = document.getElementById("action");
              const status = document.getElementById("status");
              const crossed = document.getElementById("crossed");
              const megabytes = bytes => (bytes / 1e6).toFixed(1) + " MB";

              // The arc is the progress bar: the orange line grows from the Mac to the phone.
              const span = crossed.getTotalLength();
              crossed.style.strokeDasharray = span;
              crossed.style.strokeDashoffset = span;
              const cross = part => {
                crossed.classList.add("moving");
                crossed.style.strokeDashoffset = span * (1 - part);
              };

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

              const ready = () => {
                if (build.open) {
                  action.href = build.open;
                  action.textContent = "Open " + build.name;
                  action.classList.remove("resting");
                  status.textContent = "If it does not open, wait a moment and tap again.";
                } else {
                  action.hidden = true;
                  status.textContent = "Installed. Open " + build.name + " from the Home Screen.";
                }
              };

              const arrived = wait => {
                phase = "done";
                clearInterval(asking);
                cross(1);
                document.getElementById("to").classList.add("arrived");
                action.classList.add("resting");
                action.textContent = "Installing…";
                status.textContent = "Downloaded. iOS is installing it on " + build.device + ".";
                setTimeout(ready, wait);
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
                  cross(reply.sent / reply.size);
                  status.textContent = "Downloading, " + megabytes(reply.sent) + " of " + megabytes(reply.size);
                } else if (reply.state === "downloaded" && phase !== "done") {
                  // A page that is opened again after the download goes straight to Open.
                  arrived(phase === "idle" ? 0 : 4000);
                }
              };

              action.addEventListener("click", () => {
                if (phase === "done") return;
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
