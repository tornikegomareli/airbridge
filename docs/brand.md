# AirBridge brand

The brand comes from the name: a bridge through the air, from the Mac to the phone. Its look is that of the landing page, tryairbridge.com: a clear sky, round heavy letters, white cards and one green.

## Mark

An arch between two points. The left point is the Mac and the right point is the phone. The file is `docs/brand/mark.svg`.

The mark is also the progress bar of the install page. The arch starts as a dotted line, and a small package rides it while the build downloads. Behind the package the arch is green on a white band. Use the arch for a real connection or real progress, and for nothing else.

The package is always where the download is. It never moves by itself.

## Color

| Token | Day | Night |
|---|---|---|
| Sky, the page | `#dcefff` | `#17183f` |
| Ink | `#17183f` | `#ffffff` |
| Small words on the sky | `#3a4378` | `#b9c1ee` |
| Small words on a card | `#6874a6` | `#9aa5d6` |
| Card | `#ffffff` | `#23255a` |
| Accent | `#4edb9e` | `#4edb9e` |
| The name | `#009a62` | `#ffffff` |

- The accent marks the one thing to do on a screen, and the path already crossed.
- Words on the accent are the dark blue `#17183f`, by day and by night.
- The green of the name is for large letters only. On the sky it is too weak for small words.
- Yellow `#ffc933` is the face of the phone, and pink `#ff6f9c` is the heart when a build has come. They have no other use.
- The page follows the phone: day when the phone is in light mode, night when it is in dark mode. At night a shadow does not show, so a thin light line stands in for it, and the crossed arch glows.

## Type

- Words and the name `airbridge`: Allo Round, by Josh Puckett, at the weights 900, 700 and 500. The name is lowercase, because it is a command.
- Facts of a build, such as the commit and the bundle ID: the system monospace font.

Allo is under the SIL Open Font License. The files and the license are in `docs/brand/fonts`. The install page loads nothing from outside the Mac, so it carries the font inside itself: `scripts/embed-fonts.sh` writes it into `Sources/AirBridgeCore/InstallFonts.swift`.

## Voice

Say what is true and what to do next. A page shows facts that a developer can check: the branch, the commit, the size, the signing. No slogans, no emoji.
