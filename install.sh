#!/bin/sh
# Builds airbridge and installs the binary, the log drop-in and the agent skill.
set -e
cd "$(dirname "$0")"

swift build -c release
mkdir -p "$HOME/.local/bin" "$HOME/.airbridge"
install -m 755 .build/release/airbridge "$HOME/.local/bin/airbridge"
cp Sources/AirBridgeLog/AirBridgeLog.swift "$HOME/.airbridge/AirBridgeLog.swift"

# Stop a running server, so the next run starts the new binary.
pkill -f "airbridge server" || true

for skills in "$HOME/.claude/skills" "$HOME/.codex/skills" "$HOME/.pi/agent/skills"; do
    if [ -d "$skills" ]; then
        rm -rf "$skills/airbridge"
        cp -R skills/airbridge "$skills/airbridge"
        echo "Skill: $skills/airbridge"
    fi
done

echo "Binary: $HOME/.local/bin/airbridge"
echo "Next: airbridge doctor"
