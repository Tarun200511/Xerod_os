#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=env.sh
source "$ROOT_DIR/scripts/env.sh"
BUILD_DIR="$XEROD_BUILD_DIR"
IMG="$XEROD_IMAGE"
VERIFY_DIR="$BUILD_DIR/verify"
OVMF_CODE="${OVMF_CODE:-}"

# If qemu-system-x86_64 or OVMF is missing on the host, delegate cleanly to xerod-qemu-runner
if { ! command -v qemu-system-x86_64 >/dev/null 2>&1 || [ -z "$OVMF_CODE" ] || [ ! -r "$OVMF_CODE" ]; } && [ "${IN_QEMU_RUNNER:-0}" != "1" ]; then
    if ! command -v docker >/dev/null 2>&1; then
        echo "ERROR: qemu-system-x86_64/OVMF missing and Docker is unavailable." >&2
        exit 1
    fi
    if ! docker image inspect xerod-qemu-runner >/dev/null 2>&1; then
        echo "==> Building xerod-qemu-runner container..."
        docker build -t xerod-qemu-runner -f "$ROOT_DIR/docker/Dockerfile.qemu-runner" "$ROOT_DIR/docker"
    fi
    echo "==> Running QEMU OVMF verification inside xerod-qemu-runner..."
    exec docker run --rm \
        -v "$ROOT_DIR:/work" \
        -e IN_QEMU_RUNNER=1 \
        -e HOST_UID="$(id -u)" \
        -e HOST_GID="$(id -g)" \
        xerod-qemu-runner /work/scripts/verify-qemu.sh
fi

for candidate in \
    "${OVMF_CODE}" \
    /usr/share/OVMF/OVMF_CODE_4M.fd \
    /usr/share/OVMF/OVMF_CODE.fd \
    /usr/share/ovmf/OVMF.fd; do
    if [ -n "$candidate" ] && [ -r "$candidate" ]; then
        OVMF_CODE="$candidate"
        break
    fi
done

OVMF_VARS="${OVMF_VARS:-}"
for candidate in \
    "${OVMF_VARS}" \
    /usr/share/OVMF/OVMF_VARS_4M.fd \
    /usr/share/OVMF/OVMF_VARS.fd; do
    if [ -n "$candidate" ] && [ -r "$candidate" ]; then
        OVMF_VARS="$candidate"
        break
    fi
done

if [ -z "$OVMF_CODE" ] || [ ! -r "$OVMF_CODE" ]; then
    echo "ERROR: OVMF firmware not found." >&2
    exit 1
fi

if [ ! -f "$IMG" ]; then
    echo "ERROR: Image not found at $IMG. Build it first." >&2
    exit 1
fi

rm -rf "$VERIFY_DIR"
mkdir -p "$VERIFY_DIR"

cleanup_verify() {
    for pidf in "$VERIFY_DIR"/*.pid; do
        [ -f "$pidf" ] && kill "$(cat "$pidf")" 2>/dev/null || true
    done
    if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
        chown -R "${HOST_UID}:${HOST_GID}" "$VERIFY_DIR" 2>/dev/null || true
    fi
}
trap cleanup_verify EXIT

qmp_or_mon() {
    local sock="$1"
    local cmd="$2"
    python3 - "$sock" "$cmd" <<'PY'
import socket, sys, time
sock_path, cmd = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sock_path)
time.sleep(0.2)
s.sendall((cmd + "\n").encode())
time.sleep(1.5)
s.close()
PY
}

capture_screen() {
    local sock="$1"
    local ppm_out="$2"
    local png_out="$3"
    qmp_or_mon "$sock" "screendump $ppm_out"
    if [ ! -s "$ppm_out" ]; then
        echo "ERROR: Failed to capture QEMU screendump $ppm_out" >&2
        return 1
    fi
    python3 -c "
from PIL import Image
im = Image.open('$ppm_out')
im.save('$png_out')
print('Captured:', '$png_out', im.size)
" 2>/dev/null || cp "$ppm_out" "$png_out"
}

start_vm() {
    local test_name="$1"
    local disk_img="$2"
    local net_mode="${3:-online}"
    local serial_log="$VERIFY_DIR/${test_name}-serial.log"
    local mon_sock="/tmp/${test_name}-mon.sock"
    rm -f "$mon_sock"
    local net_args=(-netdev user,id=net0 -device virtio-net-pci,netdev=net0,id=nic0)
    if [ "$net_mode" = "offline" ]; then
        net_args=(-nic none)
    fi

    local pf_args=(-bios "$OVMF_CODE")
    if [ -n "$OVMF_VARS" ] && [ -r "$OVMF_VARS" ]; then
        cp -f "$OVMF_VARS" "/tmp/${test_name}-OVMF_VARS.fd"
        pf_args=(
            -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
            -drive "if=pflash,format=raw,file=/tmp/${test_name}-OVMF_VARS.fd"
        )
    fi

    echo "==> Booting QEMU ($test_name, net=$net_mode)..."
    qemu-system-x86_64 \
        -machine q35 \
        -cpu max \
        -m 1536 \
        -smp 2 \
        "${pf_args[@]}" \
        -drive "file=$disk_img,format=raw,if=virtio" \
        -vga virtio \
        -device qemu-xhci \
        -device usb-tablet \
        "${net_args[@]}" \
        -display none \
        -serial "file:$serial_log" \
        -monitor "unix:$mon_sock,server,nowait" \
        -daemonize \
        -pidfile "$VERIFY_DIR/${test_name}.pid"

    if [ "$net_mode" = "down-at-boot" ]; then
        sleep 1
        qmp_or_mon "$mon_sock" "set_link nic0 off" || true
    fi

    local elapsed=0
    while [ "$elapsed" -lt 300 ]; do
        if grep -q "Starting XeroD Kiosk" "$serial_log" 2>/dev/null; then
            return 0
        fi
        sleep 2
        elapsed=$((elapsed + 2))
    done

    echo "ERROR: $test_name did not reach 'Starting XeroD Kiosk' within 300s" >&2
    tail -n 40 "$serial_log" || true
    return 1
}

stop_vm() {
    local test_name="$1"
    local mon_sock="/tmp/${test_name}-mon.sock"
    local pid_file="$VERIFY_DIR/${test_name}.pid"
    qmp_or_mon "$mon_sock" "quit" 2>/dev/null || true
    if [ -f "$pid_file" ]; then
        kill "$(cat "$pid_file")" 2>/dev/null || true
    fi
}

make_url_override_img() {
    local target_img="$1"
    local override_url="$2"
    cp "$IMG" "$target_img"
    local root_start root_size
    root_start="$(sgdisk -i 3 "$target_img" | awk '/First sector:/{print $3}')"
    root_size="$(sgdisk -i 3 "$target_img" | awk '/Partition size:/{print $3}')"

    dd if="$target_img" of=/tmp/root.ext4 bs=512 skip="$root_start" count="$root_size" status=none
    printf "%s\n" "$override_url" > /tmp/kiosk-url
    debugfs -w /tmp/root.ext4 -R "rm /etc/xerod/kiosk-url" >/dev/null
    debugfs -w /tmp/root.ext4 -R "write /tmp/kiosk-url /etc/xerod/kiosk-url" >/dev/null
    dd if=/tmp/root.ext4 of="$target_img" bs=512 seek="$root_start" conv=notrunc status=none
    rm -f /tmp/root.ext4 /tmp/kiosk-url
}

# 1. Boot untouched production image and verify XeroD loads
cp "$IMG" "$VERIFY_DIR/prod-copy.img"
start_vm "xerod-load" "$VERIFY_DIR/prod-copy.img" "online"
sleep 40
capture_screen "/tmp/xerod-load-mon.sock" "$VERIFY_DIR/xerod-load.ppm" "$VERIFY_DIR/xerod-load.png"
stop_vm "xerod-load"

# 2. Verify external URL (https://google.com) is blocked by managed policy
make_url_override_img "$VERIFY_DIR/block-google.img" "https://google.com/"
start_vm "block-google" "$VERIFY_DIR/block-google.img" "online"
sleep 35
capture_screen "/tmp/block-google-mon.sock" "$VERIFY_DIR/block-google.ppm" "$VERIFY_DIR/block-google.png"
stop_vm "block-google"

# 3. Verify chrome://settings is blocked by managed policy
make_url_override_img "$VERIFY_DIR/block-settings.img" "chrome://settings"
start_vm "block-settings" "$VERIFY_DIR/block-settings.img" "online"
sleep 35
capture_screen "/tmp/block-settings-mon.sock" "$VERIFY_DIR/block-settings.ppm" "$VERIFY_DIR/block-settings.png"
stop_vm "block-settings"

# 4. Verify offline fallback UI triggers when network is disconnected, then redirects online
cp "$IMG" "$VERIFY_DIR/offline-copy.img"
start_vm "offline-fallback" "$VERIFY_DIR/offline-copy.img" "down-at-boot"
sleep 35
capture_screen "/tmp/offline-fallback-mon.sock" "$VERIFY_DIR/offline-ui.ppm" "$VERIFY_DIR/offline-ui.png"
qmp_or_mon "/tmp/offline-fallback-mon.sock" "set_link nic0 on" || true
sleep 25
capture_screen "/tmp/offline-fallback-mon.sock" "$VERIFY_DIR/offline-recovered.ppm" "$VERIFY_DIR/offline-recovered.png"
stop_vm "offline-fallback"

if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
    chown -R "${HOST_UID}:${HOST_GID}" "$VERIFY_DIR"
fi

echo "==> Verification artifacts generated in $VERIFY_DIR"
ls -lh "$VERIFY_DIR"
