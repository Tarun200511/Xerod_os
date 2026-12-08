#!/bin/sh
set -eu

TARGET_URL="https://xerod.net"
if [ -r /etc/xerod/kiosk-url ]; then
    TARGET_URL="$(tr -d '\r\n' < /etc/xerod/kiosk-url)"
fi

# Apply configured orientation & start accelerometer rotation listener if present
if [ -x /usr/local/bin/xerod-rotate-helper.sh ]; then
    /usr/local/bin/xerod-rotate-helper.sh || true
fi

# Auto-scale high-DPI tablet displays via wlr-randr when physical dimensions indicate HiDPI
if command -v wlr-randr >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    wlr-randr 2>/dev/null | python3 -c '
import re, subprocess, sys
out, phys_w = None, 0
for line in sys.stdin:
    if line and not line[0].isspace():
        out = line.split()[0]
        phys_w = 0
    m = re.search(r"Physical size:\s*(\d+)x(\d+)\s*mm", line)
    if m:
        phys_w = int(m.group(1))
    m2 = re.search(r"^\s*(\d+)x(\d+)\s*px.*\(current\)", line)
    if m2 and out:
        px_w = int(m2.group(1))
        scale = None
        if px_w >= 2560:
            scale = "2"
        elif px_w >= 1920 and 0 < phys_w <= 340:
            scale = "1.5"
        if scale:
            subprocess.run(["wlr-randr", "--output", out, "--scale", scale], check=False)
' || true
fi

is_online() {
    if command -v curl >/dev/null 2>&1; then
        curl -sI --max-time 4 --connect-timeout 3 "$TARGET_URL" >/dev/null 2>&1 && return 0
    fi
    return 1
}

WVKBD_PID=""
PILL_PID=""
OFFLINE_PID=""

if command -v wvkbd-mobintl >/dev/null 2>&1; then
    wvkbd-mobintl --hidden >/var/lib/xerod/wvkbd.log 2>&1 &
    WVKBD_PID="$!"
fi

if [ -x /usr/local/bin/xerod-kbd-pill ]; then
    /usr/local/bin/xerod-kbd-pill >/var/lib/xerod/pill.log 2>&1 &
    PILL_PID="$!"
fi

stop_offline_server() {
    if [ -n "$OFFLINE_PID" ]; then
        kill "$OFFLINE_PID" 2>/dev/null || true
        OFFLINE_PID=""
    fi
}

cleanup() {
    stop_offline_server
    [ -n "$PILL_PID" ] && kill "$PILL_PID" 2>/dev/null || true
    [ -n "$WVKBD_PID" ] && kill "$WVKBD_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# Self-healing Chromium watchdog loop
while true; do
    LAUNCH_URL="$TARGET_URL"

    # Wait briefly for DHCP/network on boot before deciding online vs offline helper
    tries=0
    while [ "$tries" -lt 8 ]; do
        if is_online; then
            break
        fi
        tries=$((tries + 1))
        sleep 0.5
    done

    if ! is_online; then
        if [ -z "$OFFLINE_PID" ] && [ -x /usr/local/bin/xerod-offline-server ]; then
            /usr/local/bin/xerod-offline-server >/var/lib/xerod/offline-server.log 2>&1 &
            OFFLINE_PID="$!"
            sleep 0.5
        fi
        LAUNCH_URL="http://127.0.0.1:8765/"
    else
        stop_offline_server
    fi

    /usr/bin/chromium \
        --kiosk \
        --no-first-run \
        --no-default-browser-check \
        --disable-infobars \
        --disable-session-crashed-bubble \
        --disable-features=Translate \
        --enable-webgl \
        --ignore-gpu-blocklist \
        --ozone-platform=wayland \
        --user-data-dir=/home/kiosk/.config/chromium \
        "$LAUNCH_URL" || true

    sleep 1
done
