#!/usr/bin/env bash
set -euo pipefail

APP_NAME="TinyMonitor"
LABEL="com.user.tinymonitor"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_FILE="$SCRIPT_DIR/$APP_NAME.swift"
BIN_DIR="$HOME/.local/bin"
BIN_PATH="$BIN_DIR/$APP_NAME"
AGENT_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$AGENT_DIR/$LABEL.plist"
GUI_DOMAIN="gui/$(id -u)"

if [[ "${1:-}" == "--uninstall" ]]; then
    echo "Stopping and removing $APP_NAME..."
    launchctl bootout "$GUI_DOMAIN/$LABEL" 2>/dev/null || true
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -f "$PLIST_PATH" "$BIN_PATH"
    echo "Uninstalled $APP_NAME."
    exit 0
fi

if [[ ! -f "$SRC_FILE" ]]; then
    echo "Error: Could not find $SRC_FILE" >&2
    exit 1
fi

echo "1/3 Compiling $APP_NAME..."
mkdir -p "$BIN_DIR"
swiftc -O "$SRC_FILE" -o "$BIN_PATH"
chmod +x "$BIN_PATH"

echo "2/3 Writing LaunchAgent plist..."
mkdir -p "$AGENT_DIR"
cat <<EOF > "$PLIST_PATH"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$BIN_PATH</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
EOF
plutil -lint "$PLIST_PATH" >/dev/null

echo "3/3 Starting $APP_NAME service..."
pkill -x "$APP_NAME" 2>/dev/null || true
if launchctl print "$GUI_DOMAIN/$LABEL" &>/dev/null; then
    launchctl kickstart -k "$GUI_DOMAIN/$LABEL"
else
    launchctl bootstrap "$GUI_DOMAIN" "$PLIST_PATH"
fi

echo "Done. $APP_NAME is running and configured to launch at login."