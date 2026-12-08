#!/bin/sh
set -eu

DISPLAY_CONF="/etc/xerod/display.conf"
RUNTIME_OVERRIDE="/var/lib/xerod/orientation"
TOUCH_ENV="/run/xerod/touch-matrix.env"

matrix_for_mode() {
    case "$1" in
        90)  echo "0 -1 1 1 0 0" ;;
        180) echo "-1 0 1 0 -1 1" ;;
        270) echo "0 1 0 -1 0 1" ;;
        *)   echo "1 0 0 0 1 0" ;;
    esac
}

normalize_mode() {
    case "$1" in
        normal|0) echo "normal" ;;
        90|180|270|auto) echo "$1" ;;
        right-up) echo "90" ;;
        bottom-up) echo "180" ;;
        left-up) echo "270" ;;
        *) echo "normal" ;;
    esac
}

resolve_mode() {
    mode="auto"
    if [ -r "$DISPLAY_CONF" ]; then
        conf_val="$(awk -F= '/^ORIENTATION_MODE=/{print $2; exit}' "$DISPLAY_CONF" | tr -d ' "\r\n')"
        [ -n "$conf_val" ] && mode="$conf_val"
    fi
    if [ -r "$RUNTIME_OVERRIDE" ]; then
        rt_val="$(tr -d ' \r\n' < "$RUNTIME_OVERRIDE")"
        [ -n "$rt_val" ] && mode="$rt_val"
    fi
    if [ -r /proc/cmdline ]; then
        for tok in $(cat /proc/cmdline); do
            case "$tok" in
                xerod.rotate=*)
                    mode="${tok#xerod.rotate=}"
                    ;;
            esac
        done
    fi
    normalize_mode "$mode"
}

active_connector() {
    if command -v wlr-randr >/dev/null 2>&1; then
        wlr-randr 2>/dev/null | awk '/^[^ ]/{print $1; exit}' || true
    fi
}

apply_orientation() {
    deg="$(normalize_mode "$1")"
    [ "$deg" = "auto" ] && deg="normal"
    mat="$(matrix_for_mode "$deg")"

    mkdir -p /run/xerod
    printf 'LIBINPUT_CALIBRATION_MATRIX="%s"\n' "$mat" > "$TOUCH_ENV"

    conn="$(active_connector)"
    if [ -n "$conn" ] && command -v wlr-randr >/dev/null 2>&1; then
        wlr-randr --output "$conn" --transform "$deg" >/dev/null 2>&1 || true
    fi
}

if [ "${1:-}" = "--prepare-only" ]; then
    mode="$(resolve_mode)"
    [ "$mode" = "auto" ] && mode="normal"
    mkdir -p /run/xerod
    printf 'LIBINPUT_CALIBRATION_MATRIX="%s"\n' "$(matrix_for_mode "$mode")" > "$TOUCH_ENV"
    exit 0
fi

if [ "${1:-}" = "--apply" ] && [ -n "${2:-}" ]; then
    req="$(normalize_mode "$2")"
    mkdir -p /var/lib/xerod
    printf '%s\n' "$req" > "$RUNTIME_OVERRIDE"
    if [ "$req" = "auto" ]; then
        apply_orientation "normal"
    else
        apply_orientation "$req"
    fi
    exit 0
fi

MODE="$(resolve_mode)"
if [ "$MODE" != "auto" ]; then
    apply_orientation "$MODE"
    exit 0
fi

# Auto mode: default to normal immediately, then follow iio-sensor-proxy if accelerometer exists
apply_orientation "normal"

if ! command -v monitor-sensor >/dev/null 2>&1; then
    exit 0
fi

# Watch monitor-sensor only if an accelerometer is available; exit cleanly if none (e.g. QEMU)
(
    has_accel=0
    if command -v gdbus >/dev/null 2>&1; then
        if gdbus introspect --system --dest net.hadess.SensorProxy --object-path /net/hadess/SensorProxy 2>/dev/null | grep -q "HasAccelerometer = true"; then
            has_accel=1
        fi
    elif ls /sys/bus/iio/devices/iio:device*/in_accel_* >/dev/null 2>&1; then
        has_accel=1
    fi

    [ "$has_accel" -eq 1 ] || exit 0

    monitor-sensor 2>/dev/null | while IFS= read -r line; do
        case "$line" in
            *"Accelerometer orientation changed:"*)
                orient="$(printf '%s' "$line" | awk -F': ' '{print $NF}' | tr -d ' \r\n')"
                apply_orientation "$orient"
                ;;
        esac
    done
) >/var/lib/xerod/rotate.log 2>&1 &

