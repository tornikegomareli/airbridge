import Foundation

/// The page that the user opens on the phone to install one build.
///
/// It is one file with no outside resource, because the phone reaches only this server. The font is inside it.
/// The look is that of the landing page: a clear sky, round heavy letters, white cards and one green. The arch
/// between the Mac and the phone is the mark of the brand, and it is also the progress bar: a package rides it
/// while the build crosses. At night the sky is the dark blue of the brand. The look is described in `docs/brand.md`.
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
        let mac = OTA.escapeHTML(macName)
        let device = OTA.escapeHTML(deviceName)
        let letter = OTA.escapeHTML(String(app.name.prefix(1)).uppercased())

        // The pie lies over the icon while the build downloads, as on the Home Screen.
        let pie = #"<div class="pie" id="pie"><i></i></div>"#
        let icon = iconPath.map { #"<div class="icon" id="icon"><img src="\#(OTA.escapeHTML($0))" alt="" width="84" height="84">\#(pie)</div>"# }
            ?? #"<div class="icon monogram" id="icon" aria-hidden="true">\#(letter)\#(pie)</div>"#
        // When the build is there, the face of the phone shows the app.
        let arrived = iconPath.map { #"<img class="arrived" src="\#(OTA.escapeHTML($0))" alt="" width="44" height="44">"# }
            ?? #"<span class="arrived">\#(letter)</span>"#
        // A long name of an app does not go under the name of the phone.
        let has = app.name.count > 14 ? "has the app" : "has \(name)"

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
            <html lang="en" data-phase="idle">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <meta name="color-scheme" content="light dark">
            <meta name="theme-color" content="#dcefff" media="(prefers-color-scheme: light)">
            <meta name="theme-color" content="#22255c" media="(prefers-color-scheme: dark)">
            <title>Install \#(name)</title>
            <style>
            /* Allo is by Josh Puckett, under the SIL Open Font License. The page waits for it, so no word changes its shape. */
            @font-face { font-family: "Allo Round"; src: url("data:font/woff2;base64,\#(InstallFonts.black)") format("woff2"); font-weight: 900; font-display: block; }
            @font-face { font-family: "Allo Round"; src: url("data:font/woff2;base64,\#(InstallFonts.bold)") format("woff2"); font-weight: 700; font-display: block; }
            @font-face { font-family: "Allo Round"; src: url("data:font/woff2;base64,\#(InstallFonts.medium)") format("woff2"); font-weight: 500; font-display: block; }
            :root {
              color-scheme: light dark;
              --sky: #dcefff;
              --ink: #17183f;
              --soft: #3a4378;      /* small words on the sky */
              --muted: #6874a6;     /* small words on the card */
              --card: #ffffff;
              --name: #009a62;      /* the green of the name: large letters only */
              --line: #e9edf6;
              --said: #dff8ec;
              --rest: #c9dff2;
              --tile: #eef3fb;
              --clouds: 1;
              --band: #ffffff;
              --dots: rgb(23 24 63 / 0.6);
              --glow: none;
              --card-shadow: 0 40px 80px -36px rgb(30 70 170 / 0.4), 0 0 0 1px rgb(23 24 63 / 0.04);
              --disc-shadow: 0 14px 30px -12px rgb(23 24 63 / 0.45), 0 2px 0 rgb(23 24 63 / 0.06);
              /* The same by day and by night: the green, and the dark blue of the words on it. */
              --accent: #4edb9e;
              --accent-deep: #009a62;
              --deep: #17183f;
              --yellow: #ffc933;
              --pink: #ff6f9c;
              --round: "Allo Round", ui-rounded, system-ui, sans-serif;
              --mono: ui-monospace, "SF Mono", SFMono-Regular, Menlo, monospace;
              --spring: cubic-bezier(0.34, 1.56, 0.64, 1);
              --out: cubic-bezier(0.32, 0.72, 0, 1);
            }
            @media (prefers-color-scheme: dark) {
              /* Night: the sky is the dark blue of the brand, and the crossed arch glows. A shadow does not show
                 on the dark, so a thin light line stands in for it. */
              :root {
                --sky: #17183f;
                --ink: #ffffff;
                --soft: #b9c1ee;
                --muted: #9aa5d6;
                --card: #23255a;
                --name: #ffffff;
                --line: rgb(255 255 255 / 0.1);
                --said: rgb(78 219 158 / 0.16);
                --rest: rgb(255 255 255 / 0.1);
                --tile: #2e3170;
                --clouds: 0.06;
                --band: transparent;
                --dots: rgb(255 255 255 / 0.45);
                --glow: drop-shadow(0 0 5px rgb(78 219 158 / 0.55));
                --card-shadow: 0 0 0 1px rgb(255 255 255 / 0.09);
                --disc-shadow: 0 0 0 1px rgb(255 255 255 / 0.12);
              }
              body { background-image: radial-gradient(130% 440px at 50% 0, #2a2e6e, transparent); background-repeat: no-repeat; }
            }
            * { box-sizing: border-box; }
            html { -webkit-text-size-adjust: 100%; }
            body {
              margin: 0; overflow-x: clip; background-color: var(--sky); color: var(--ink);
              font: 700 17px/1.4 var(--round); font-feature-settings: "ss01"; font-synthesis: none; -webkit-font-smoothing: antialiased;
            }
            main {
              max-width: 460px; margin: 0 auto;
              padding: calc(16px + env(safe-area-inset-top)) calc(20px + env(safe-area-inset-right))
                calc(40px + env(safe-area-inset-bottom)) calc(20px + env(safe-area-inset-left));
            }
            h1, h2, p, dl, dd { margin: 0; }
            [hidden] { display: none !important; }
            ::selection { background: var(--accent); color: var(--deep); }

            /* The name of the brand. It is small here, because the page is about the app. */
            .brand { font: 900 32px/1 var(--round); letter-spacing: -0.04em; text-align: center; color: var(--name); user-select: none; -webkit-user-select: none; }

            /* The arch stands in the sky between the Mac and the phone. The crossed part is green on a white band. */
            .bridge { margin-top: 6px; user-select: none; -webkit-user-select: none; }
            .air { position: relative; aspect-ratio: 320 / 140; }
            .air > svg { position: absolute; inset: 0; width: 100%; height: 100%; overflow: visible; pointer-events: none; }
            .clouds use { fill: #fff; opacity: var(--clouds); filter: drop-shadow(0 4px 7px rgb(23 24 63 / 0.07)); }
            .span path { fill: none; stroke-linecap: round; }
            .span .track { stroke: var(--dots); stroke-width: 3.2; stroke-dasharray: 0.1 8.6; }
            .span .band { stroke: var(--band); stroke-width: 9.5; visibility: hidden; }
            .span .crossed { stroke: var(--accent); stroke-width: 5.5; filter: var(--glow); visibility: hidden; }
            .span .moving { visibility: visible; }
            .span .ring { fill: none; stroke: var(--accent); stroke-width: 2.4; opacity: 0; transform-box: fill-box; transform-origin: center; }
            .span .ring.pulse { animation: pulse 0.8s ease-out; }
            @keyframes pulse { from { opacity: 0.9; scale: 1; } to { opacity: 0; scale: 3.2; } }
            /* The package. The script moves the outer group; this inner one comes and goes. */
            #package { transform-box: fill-box; transform-origin: center; opacity: 0; scale: 0.3; transition: opacity 0.2s ease-out, scale 0.35s var(--spring); }
            #package.out { opacity: 1; scale: 1; }
            #package .top { fill: #b4f5d6; }
            #package .left { fill: var(--accent); }
            #package .right { fill: #2fae78; }
            #package .tape { fill: none; stroke: #fff; stroke-width: 2.2; stroke-linejoin: round; stroke-linecap: round; }

            /* The Mac and the phone stand at the feet of the arch, each as a face on a disc. */
            .end { position: absolute; top: 80%; padding: 4px; border-radius: 50%; background: var(--card); box-shadow: var(--disc-shadow); translate: -50% -50%; }
            .end.mac { left: 10.625%; }
            .end.phone { left: 89.375%; }
            .face { position: relative; display: grid; place-items: center; width: 44px; height: 44px; border-radius: 50%; overflow: hidden; }
            .face svg { width: 26px; height: 26px; }
            .mac .face { background: var(--accent); }
            .mac .face rect, .mac .face path { fill: none; stroke: var(--deep); stroke-width: 2.2; stroke-linecap: round; stroke-linejoin: round; }
            .phone .face { background: var(--yellow); }
            .smile circle { fill: var(--deep); }
            .smile path { fill: none; stroke: var(--deep); stroke-width: 2.2; stroke-linecap: round; }
            .smile { transition: opacity 0.2s ease, scale 0.3s ease; }
            /* When the build has come, the face of the phone shows the app, and a heart goes up. */
            .arrived { position: absolute; inset: 0; display: grid; place-items: center; width: 100%; height: 100%; opacity: 0; scale: 0.4; transition: opacity 0.2s ease, scale 0.45s var(--spring); }
            span.arrived { background: var(--tile); font: 900 20px/1 var(--round); color: var(--soft); }
            .landed .arrived { opacity: 1; scale: 1; }
            .landed .smile { opacity: 0; scale: 0.4; }
            .end.landed { animation: boing 0.55s var(--spring); }
            @keyframes boing { 30% { scale: 1.14; } }
            .heart { position: absolute; left: 50%; top: -6px; width: 30px; translate: -50% 0; opacity: 0; pointer-events: none; }
            .heart svg { display: block; width: 100%; fill: var(--pink); filter: drop-shadow(0 4px 6px rgb(255 111 156 / 0.5)); }
            .landed .heart { animation: float 1.5s ease-out 0.25s both; }
            @keyframes float { 0% { opacity: 0; translate: -50% 10px; scale: 0.3; } 25% { opacity: 1; scale: 1.15; } 70% { opacity: 1; } 100% { opacity: 0; translate: -50% -46px; scale: 1; } }

            /* The names of the two, under their faces. */
            .ends { display: flex; justify-content: space-between; gap: 20px; margin-top: 2px; padding: 0 2.5%; }
            .ends div { display: flex; flex-direction: column; gap: 1px; min-width: 0; max-width: 50%; }
            .ends div:last-child { text-align: right; }
            .ends strong { font-size: 15px; font-weight: 900; line-height: 1.2; overflow-wrap: anywhere; }
            .ends small { font: 500 13px/1.3 var(--round); color: var(--soft); }
            /* The script writes when the build was made. The line is there before that, so nothing moves. */
            #ago:empty::before { content: "\00a0"; }
            /* What the phone does. All the lines lie on each other and one shows, so the place keeps its width. */
            .doing { display: grid; justify-items: end; }
            .doing span { grid-area: 1 / 1; visibility: hidden; }
            [data-phase="idle"] .when-idle, [data-phase="asked"] .when-asked, [data-phase="downloading"] .when-downloading,
            [data-phase="installing"] .when-installing, [data-phase="ready"] .when-ready, [data-phase="replaced"] .when-replaced { visibility: visible; }

            /* The app, in the middle. */
            .app { display: flex; flex-direction: column; align-items: center; gap: 12px; margin-top: 18px; text-align: center; }
            .app > div:last-child { min-width: 0; max-width: 100%; }
            .icon {
              position: relative; flex: none; width: 84px; height: 84px; border-radius: 22.5%; overflow: hidden; isolation: isolate;
              box-shadow: 0 0 0 1px rgb(23 24 63 / 0.08), 0 12px 22px -12px rgb(23 24 63 / 0.5);
            }
            .icon img { display: block; width: 100%; height: 100%; }
            .icon.settle { animation: settle 0.42s var(--out); }
            @keyframes settle { 0% { scale: 0.92; } 60% { scale: 1.03; } 100% { scale: 1; } }
            .monogram { display: grid; place-items: center; background: var(--tile); font: 900 40px/1 var(--round); color: var(--soft); }
            /* The dim layer and the round progress of an app that installs. */
            .pie { position: absolute; inset: 0; display: grid; place-items: center; background: rgb(0 0 0 / 0.5); opacity: 0; transition: opacity 0.2s ease-out; }
            .pie.on { opacity: 1; }
            .pie i {
              width: 46.875%; aspect-ratio: 1; padding: 2px; border-radius: 50%; border: 2px solid rgb(255 255 255 / 0.9);
              background: conic-gradient(rgb(255 255 255 / 0.9) calc(var(--share, 0) * 360deg), transparent 0); background-clip: content-box;
            }
            /* After the download iOS still installs. The round progress turns until it can be done. */
            .pie.installing i { background: conic-gradient(rgb(255 255 255 / 0.9) 90deg, transparent 0); background-clip: content-box; animation: turn 0.9s linear infinite; }
            @keyframes turn { to { rotate: 1turn; } }
            h1 { font: 900 31px/1.08 var(--round); letter-spacing: -0.025em; text-wrap: balance; overflow-wrap: anywhere; }
            .version { margin-top: 4px; font: 500 15px/1.3 var(--round); color: var(--soft); font-variant-numeric: tabular-nums; overflow-wrap: anywhere; }

            /* The one thing to do: a round, heavy button that sinks when pressed. */
            .action { margin-top: 20px; }
            .button {
              display: flex; align-items: center; justify-content: center; min-height: 60px; margin-bottom: 5px; padding: 0 24px;
              border-radius: 999px; background: var(--accent); color: var(--deep); font: 900 21px/1 var(--round); letter-spacing: -0.01em;
              text-align: center; text-decoration: none; box-shadow: 0 5px 0 var(--accent-deep), 0 18px 28px -14px rgb(0 110 72 / 0.5);
              transition: translate 0.12s ease-out, box-shadow 0.12s ease-out, background-color 0.2s ease-out, color 0.2s ease-out;
              -webkit-tap-highlight-color: transparent; touch-action: manipulation; user-select: none; -webkit-user-select: none;
            }
            .button:active { translate: 0 4px; box-shadow: 0 1px 0 var(--accent-deep), 0 10px 18px -12px rgb(0 110 72 / 0.5); }
            .button:focus-visible { outline: 3px solid var(--ink); outline-offset: 3px; }
            /* While the build is on its way the button rests: it is down, and it takes no tap. */
            .button.resting { pointer-events: none; translate: 0 4px; background: var(--rest); color: var(--soft); box-shadow: 0 1px 0 rgb(23 24 63 / 0.14); }
            /* The line about now keeps the room of two lines, so nothing under it moves when a long line comes. */
            .status { min-height: 2.8em; margin-top: 10px; font: 500 15.5px/1.4 var(--round); color: var(--soft); text-align: center; font-variant-numeric: tabular-nums; text-wrap: balance; }

            /* The note about this build, and its facts: plain, on a white card. A developer checks them. */
            .card { margin-top: 16px; padding: 18px 20px 8px; border-radius: 24px; background: var(--card); box-shadow: var(--card-shadow); }
            .note h2, dt { font: 500 14px/1.4 var(--round); color: var(--muted); }
            .note p { display: inline-block; margin-top: 6px; padding: 10px 15px 11px; border-radius: 6px 18px 18px 18px; background: var(--said); font: 700 16px/1.35 var(--round); text-wrap: pretty; overflow-wrap: anywhere; }
            .note + .facts { margin-top: 16px; }
            .facts > div { display: grid; grid-template-columns: 68px minmax(0, 1fr); gap: 12px; align-items: baseline; padding: 10px 0; border-top: 1px solid var(--line); }
            .facts:first-child > div:first-child { border-top: 0; }
            dd { font: 500 13.5px/1.45 var(--mono); font-variant-numeric: tabular-nums; overflow-wrap: anywhere; }

            footer { margin-top: 22px; font: 500 12.5px/1.4 var(--round); color: var(--soft); text-align: center; }

            /* A page that was opened again after the install shows its end at once: nothing moves to its place,
               and the show of the arrival does not play. */
            [data-settling] *, [data-settling] *::before { transition: none !important; }
            [data-again] *, [data-again] *::before { animation: none !important; }
            @media (prefers-reduced-motion: reduce) {
              *, *::before, *::after { transition: none !important; animation: none !important; }
            }
            </style>
            </head>
            <body>
            <svg width="0" height="0" style="position:absolute" aria-hidden="true">
              <symbol id="cloud" viewBox="0 0 200 90"><circle cx="52" cy="58" r="30"/><circle cx="96" cy="40" r="38"/><circle cx="142" cy="54" r="30"/><rect x="22" y="56" width="156" height="32" rx="16"/></symbol>
            </svg>
            <main>
              <header class="brand">airbridge</header>

              <section class="bridge" aria-label="From \#(mac) to \#(device)">
                <div class="air">
                  <svg class="clouds" viewBox="0 0 320 140" aria-hidden="true">
                    <use href="#cloud" x="-6" y="18" width="62" height="28"/>
                    <use href="#cloud" x="252" y="2" width="78" height="35"/>
                  </svg>
                  <svg class="span" viewBox="0 0 320 140" aria-hidden="true">
                    <defs><filter id="lift" x="-10%" y="-20%" width="120%" height="150%"><feDropShadow dx="0" dy="2" stdDeviation="2.5" flood-color="#17183f" flood-opacity="0.22"/></filter></defs>
                    <path class="track" id="track" d="M34 112 Q160 -34 286 112"/>
                    <path class="band" id="band" d="M34 112 Q160 -34 286 112" filter="url(#lift)"/>
                    <path class="crossed" id="crossed" d="M34 112 Q160 -34 286 112"/>
                    <circle class="ring" id="ring" cx="286" cy="112" r="12"/>
                    <g id="carrier"><g id="package"><g transform="translate(0 -23) scale(1.45)">
                      <path class="top" d="M0 -12.9 L11.5 -6.7 L0 0 L-11.5 -6.7 Z"/>
                      <path class="left" d="M-11.5 -6.7 L0 0 L0 12.9 L-11.5 6.7 Z"/>
                      <path class="right" d="M11.5 -6.7 L11.5 6.7 L0 12.9 L0 0 Z"/>
                      <path class="tape" d="M-5.75 -9.8 L5.75 -3.35 L5.75 2.3"/>
                    </g></g></g>
                  </svg>
                  <span class="end mac" aria-hidden="true">
                    <span class="face"><svg viewBox="0 0 24 24"><rect x="4.5" y="5" width="15" height="10.5" rx="2"/><path d="M2.5 18.5h19"/></svg></span>
                  </span>
                  <span class="end phone" id="to" aria-hidden="true">
                    <i class="heart"><svg viewBox="0 0 24 24"><path d="M12 20.3 4.6 13a4.6 4.6 0 0 1 6.5-6.6l.9.9.9-.9A4.6 4.6 0 0 1 19.4 13Z"/></svg></i>
                    <span class="face">
                      <svg class="smile" viewBox="0 0 24 24"><circle cx="8.6" cy="10" r="1.6"/><circle cx="15.4" cy="10" r="1.6"/><path d="M7.6 14.2c2.4 2.6 6.4 2.6 8.8 0"/></svg>
                      \#(arrived)
                    </span>
                  </span>
                </div>
                <div class="ends">
                  <div><strong>\#(mac)</strong><small>built it <span id="ago"></span></small></div>
                  <div><strong>\#(device)</strong><small class="doing"><span class="when-idle">waits for the build</span><span class="when-asked">asks you to confirm</span><span class="when-downloading">gets the build</span><span class="when-installing">installs it</span><span class="when-ready">\#(has)</span><span class="when-replaced">waits for the new build</span></small></div>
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

              <section class="card">
                \#(noteSection)
                <dl class="facts">
                \#(factRows)
                </dl>
              </section>

              <footer>airbridge \#(Release.version)</footer>
            </main>
            <script>
            (() => {
              const build = \#(json);
              const root = document.documentElement;
              const action = document.getElementById("action");
              const status = document.getElementById("status");
              const megabytes = bytes => (bytes / 1e6).toFixed(1) + " MB";

              // The phase of the page: idle, asked, downloading, installing, ready or replaced.
              // The styles read it from <html>, to say what the phone does.
              let phase = "";
              const enter = next => { phase = next; root.dataset.phase = next; };

              // The arch is the progress bar, and a package rides it. The numbers of the ride
              // (height above the line, bob, smoothing) were chosen in lab/route and are in its chosen.json.
              const track = document.getElementById("track");
              const crossed = [document.getElementById("band"), document.getElementById("crossed")];
              const carrier = document.getElementById("carrier");
              const parcel = document.getElementById("package");
              const pie = document.getElementById("pie");
              const span = track.getTotalLength();
              const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
              for (const line of crossed) line.style.strokeDasharray = span + " " + span;
              // reported: the share that the server has sent. shown: where the package is.
              let reported = 0, shown = 0, flying = false, last = 0;

              const place = now => {
                const point = track.getPointAtLength(shown * span);
                const ahead = track.getPointAtLength(Math.min(span, shown * span + 1));
                const slope = Math.atan2(ahead.y - point.y, ahead.x - point.x) * 180 / Math.PI;
                const bob = still ? 0 : Math.sin(now / 260) * 1.6;
                for (const line of crossed) {
                  line.classList.toggle("moving", shown > 0.002);
                  line.style.strokeDashoffset = span * (1 - shown);
                }
                // The arch is steep at its feet, so the package leans only a little into the slope.
                carrier.setAttribute("transform",
                  "translate(" + point.x.toFixed(2) + " " + (point.y + bob).toFixed(2) + ") rotate(" + (slope * 0.35).toFixed(2) + ")");
                pie.style.setProperty("--share", shown.toFixed(3));
              };

              // The time before which iOS is surely still installing. Open comes after it.
              let openAfter = 0;
              const land = () => {
                enter("installing");
                parcel.classList.remove("out");
                document.getElementById("to").classList.add("landed");
                document.getElementById("ring").classList.add("pulse");
                pie.classList.add("installing");
                action.textContent = "Installing…";
                status.textContent = "Downloaded. iOS is installing it on " + build.device + ".";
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
              const built = document.getElementById("built"), ago = document.getElementById("ago");
              const showBuilt = () => {
                const seconds = (Date.now() - build.built) / 1000;
                const words = seconds < 45 ? "just now"
                  : seconds < 3600 ? Math.round(seconds / 60) + " min ago"
                  : seconds < 86400 ? Math.round(seconds / 3600) + " h ago"
                  : Math.round(seconds / 86400) + " d ago";
                const clock = new Date(build.built).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
                built.textContent = words + ", " + clock;
                ago.textContent = words;
              };
              showBuilt();
              setInterval(showBuilt, 30000);

              // done: the server has sent the whole build.
              let done = false;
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
                enter("ready");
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
                done = true;
                action.classList.add("resting");
                if (again) {
                  // The page was opened again after the download: show the end, with no flight and no show.
                  root.dataset.again = "";
                  root.dataset.settling = "";
                  reported = shown = 1;
                  place(0);
                  document.getElementById("to").classList.add("landed");
                  ready();
                  requestAnimationFrame(() => requestAnimationFrame(() => delete root.dataset.settling));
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
                    enter("replaced");
                    action.hidden = true;
                    status.textContent = "A newer build replaced this one. Ask your agent for the new link.";
                    return;
                  }
                  reply = await response.json();
                } catch { return; }
                if (done) return;
                if (reply.state === "downloading") {
                  enter("downloading");
                  action.classList.add("resting");
                  action.textContent = "Downloading…";
                  send(reply.sent / reply.size);
                  status.textContent = "Downloading, " + megabytes(reply.sent) + " of " + megabytes(reply.size) + measure(reply.sent);
                } else if (reply.state === "downloaded") {
                  // A page that is opened again after the download goes straight to Open.
                  // The page gets no sign when iOS has finished. A tap on Open before that fails, so the
                  // wait is long: 10 seconds, and more for a large app.
                  arrived(Math.min(30000, 10000 + build.size / 1e6 * 300));
                }
              };

              // The page cannot ask iOS if the install is done. When a tap on Open did not open the app,
              // the page says why. When the app opened, Safari went to the back, and iOS holds the timer
              // until the person comes back: then the page must say nothing.
              let unopened = 0;
              document.addEventListener("visibilitychange", () => { if (document.hidden) clearTimeout(unopened); });
              action.addEventListener("click", () => {
                if (done) {
                  const tapped = Date.now();
                  clearTimeout(unopened);
                  unopened = setTimeout(() => {
                    // A timer that is this late was held: the app did open.
                    if (document.hidden || Date.now() - tapped > 4000) return;
                    status.textContent = "iOS has not finished the install yet. Tap Open again in a few seconds.";
                  }, 1500);
                  return;
                }
                enter("asked");
                // A second tap would install again and close the app, so the button rests.
                setTimeout(() => action.classList.add("resting"), 50);
                setTimeout(() => { if (phase === "asked") { action.classList.remove("resting"); enter("idle"); } }, 20000);
                status.textContent = "Confirm the install, and stay on this page.";
                clearInterval(asking);
                asking = setInterval(ask, 1000);
              });

              enter("idle");
              ask();
            })();
            </script>
            </body>
            </html>
            """#
    }
}
