# AirBridge brand

The brand comes from the name: a bridge through the air, from the Mac to the phone.

## Mark

An arc between two points. The left point is the Mac and the right point is the phone. The file is `docs/brand/mark.svg`.

The mark is also the progress bar of the install page. The arc starts as a dashed line, and a small package flies along it while the build downloads. The arc fills with the accent behind the package. Use the arc for a real connection or real progress, and for nothing else.

The package is always where the download is. It never moves by itself.

## Color

One color: emerald, the green of a signal that says "cleared". A control tower shows a steady green light to an aircraft that may land. Here it marks the build that may cross.

| Token | Light | Dark |
|---|---|---|
| Accent | `oklch(0.47 0.115 163)` | `oklch(0.8 0.15 161)` |
| Text on accent | `oklch(0.99 0 0)` | `oklch(0.2 0.04 165)` |
| Paper | `oklch(0.985 0.003 150)` | `oklch(0.16 0.008 165)` |
| Ink | `oklch(0.2 0.02 165)` | `oklch(0.95 0.005 160)` |
| Muted | `oklch(0.5 0.015 165)` | `oklch(0.7 0.012 165)` |

- The accent marks the one thing to do on a screen, and the path already crossed.
- In light mode the accent is deep, with white text. In dark mode it is bright, with dark text.
- The neutral colors lean slightly to green, so they agree with the accent.
- No orange. It reads as the color of another product.

## Type

- Words: the system font.
- Facts and the name `airbridge`: the system monospace font. The name is lowercase, because it is a command.
- Labels: monospace, uppercase, 11 px, wide letter spacing.

No web font, because the install page loads nothing from outside the Mac.

## Voice

Say what is true and what to do next. A page shows facts that a developer can check: the branch, the commit, the size, the signing. No slogans, no emoji.
