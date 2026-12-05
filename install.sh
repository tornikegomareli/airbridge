#!/bin/sh
# Installs or updates airbridge. It builds the newest release from source and puts it on your PATH.
#
#   curl -fsSL https://raw.githubusercontent.com/tornikegomareli/airbridge/main/install.sh | sh
#
# Run it again, or run `airbridge update`, to update.
# In a checkout, `./install.sh --here` installs that checkout as it is.
set -eu

# The whole script is one function, so the shell reads it all before it runs any of it.
# That keeps a half-downloaded script, or one replaced by its own update, from running.
main() {
  repo="${AIRBRIDGE_REPO:-https://github.com/tornikegomareli/airbridge.git}"
  src="${AIRBRIDGE_SRC:-$HOME/.local/share/airbridge/src}"
  bin="${AIRBRIDGE_BIN:-$HOME/.local/bin}"
  home="${AIRBRIDGE_HOME:-$HOME/.airbridge}"

  [ "$(uname -s)" = Darwin ] || fail "airbridge runs on macOS only."
  # /usr/bin/swift always exists: it is a stand-in that asks Xcode for the tool.
  xcrun --find swift >/dev/null 2>&1 || fail "Swift is missing. Install Xcode 27 or later."

  if [ "${1:-}" = "--here" ]; then
    src=$(cd "$(dirname "$0")" && pwd)
    what="this checkout"
  else
    fetch_release
  fi

  echo "Building airbridge from $what. This takes about a minute."
  if ! output=$(swift build --package-path "$src" --configuration release 2>&1); then
    echo "$output" >&2
    fail "the build failed. airbridge needs Xcode 27 or later."
  fi

  # Replace the binary in one step, so an airbridge that is running keeps working.
  mkdir -p "$bin" "$home"
  cp "$src/.build/release/airbridge" "$bin/airbridge.new"
  mv -f "$bin/airbridge.new" "$bin/airbridge"
  cp "$src/Sources/AirBridgeLog/AirBridgeLog.swift" "$home/AirBridgeLog.swift"
  [ "${1:-}" = "--here" ] || echo "$target" > "$src/../installed"
  install_skill
  restart_server

  echo "Installed airbridge $("$bin/airbridge" version) to $bin/airbridge.${skill_note:-}"
  case ":$PATH:" in
    *":$bin:"*) ;;
    *) echo "Add $bin to your PATH to run it as \`airbridge\`." ;;
  esac
  echo "Next: airbridge doctor"
}

# Gets the source of the newest release into $src, and stops when that release is installed.
fetch_release() {
  if [ -d "$src/.git" ]; then
    # Forced, so a release tag that moved upstream cannot stop every later update.
    git -C "$src" fetch --quiet --force --tags --prune --prune-tags origin
  else
    mkdir -p "$(dirname "$src")"
    git clone --quiet "$repo" "$src"
  fi

  # The newest release, or the main branch before the first release. Only tags of the form
  # v1.2.3 are releases.
  tag=$(git -C "$src" tag --list 'v*' --sort=-version:refname | grep -Ex 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
  target=$(git -C "$src" rev-parse "${tag:-origin/main}^{commit}")
  what="${tag:-the main branch}"

  # `airbridge update` runs the installer of the release before. The new release's own installer
  # takes over, once, so that its changes count in this update too.
  if [ -z "${AIRBRIDGE_FRESH_INSTALLER:-}" ] && ! git -C "$src" diff --quiet "$target" -- install.sh 2>/dev/null; then
    git -C "$src" checkout --quiet --force --detach "$target"
    AIRBRIDGE_FRESH_INSTALLER=1 exec sh "$src/install.sh"
  fi
  if [ -x "$bin/airbridge" ] && [ "$(cat "$src/../installed" 2>/dev/null)" = "$target" ]; then
    install_skill
    echo "airbridge $("$bin/airbridge" version) is up to date.${skill_note:-}"
    exit 0
  fi
  # Forced, because the checkout is the installer's own: an edit in it must not block an update.
  git -C "$src" checkout --quiet --force --detach "$target"
}

# Gives each agent on this Mac the skill that tells it how to use airbridge. An agent counts as
# present when its folder exists.
install_skill() {
  skill_note=
  for agent in "$HOME/.claude" "$HOME/.codex" "$HOME/.pi/agent"; do
    [ -d "$agent" ] || continue
    if ! diff -rq "$src/skills/airbridge" "$agent/skills/airbridge" >/dev/null 2>&1; then
      mkdir -p "$agent/skills/airbridge"
      cp -R "$src/skills/airbridge/." "$agent/skills/airbridge/"
      skill_note="$skill_note
Skill: $agent/skills/airbridge"
    fi
  done
}

# Restarts this install's running server with the new binary, so published links keep working.
# A server of another install, such as a test in another folder, is left alone.
restart_server() {
  if pkill -f "$bin/airbridge server"; then
    sleep 1
    nohup "$bin/airbridge" server >> "$home/server.log" 2>&1 &
  fi
}

fail() {
  echo "airbridge: $*" >&2
  exit 1
}

main "$@"
