#!/bin/sh
# Builds airbridge and installs the binary, the log drop-in and the agent skill.
set -e
cd "$(dirname "$0")"

swift build -c release
mkdir -p "$HOME/.local/bin" "$HOME/.airbridge"
install -m 755 .build/release/airbridge "$HOME/.local/bin/airbridge"
cp Sources/AirBridgeLog/AirBridgeLog.swift "$HOME/.airbridge/AirBridgeLog.swift"

# Restart a running server with the new binary, so published links keep working.
if pkill -f "airbridge server"; then
    sleep 1
    nohup "$HOME/.local/bin/airbridge" server >> "$HOME/.airbridge/server.log" 2>&1 &
fi

for skills in "$HOME/.claude/skills" "$HOME/.codex/skills" "$HOME/.pi/agent/skills"; do
    if [ -d "$skills" ]; then
        rm -rf "$skills/airbridge"
        cp -R skills/airbridge "$skills/airbridge"
        echo "Skill: $skills/airbridge"
    fi
done

echo "Binary: $HOME/.local/bin/airbridge"
echo "Next: airbridge doctor"
