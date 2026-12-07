#!/bin/sh
# Writes Sources/AirBridgeCore/InstallFonts.swift: the fonts of the install page, as text that the page carries.
# Run it after a change of the fonts in docs/brand/fonts: ./scripts/embed-fonts.sh
set -eu
cd "$(dirname "$0")/.."

out=Sources/AirBridgeCore/InstallFonts.swift
{
  cat <<'EOF'
// Made by scripts/embed-fonts.sh from docs/brand/fonts. Do not edit it by hand.

/// The font of the install page: Allo by Josh Puckett, its round instances, cut down to Latin.
///
/// Each value is a WOFF2 file in Base64. The page carries them, because it loads nothing from outside the Mac.
/// Allo is under the SIL Open Font License: docs/brand/fonts/OFL.txt.
enum InstallFonts {
EOF
  for weight in Black Bold Medium; do
    name=$(echo "$weight" | tr 'A-Z' 'a-z')
    printf '    static let %s = "%s"\n' "$name" "$(base64 -i "docs/brand/fonts/AlloRound-$weight.woff2" | tr -d '\n')"
  done
  echo '}'
} > "$out"
echo "$out: $(wc -c < "$out" | tr -d ' ') bytes"
