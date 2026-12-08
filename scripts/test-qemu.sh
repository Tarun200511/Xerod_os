#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "$SCRIPT_DIR/env.sh"

IMG="${1:-$XEROD_IMAGE}"
HEADLESS="${XEROD_QEMU_HEADLESS:-0}"

if [ ! -f "$IMG" ]; then
    echo "ERROR: Image not found at $IMG. Build it first via scripts/build-image.sh." >&2
    exit 1
fi

if [ -z "$OVMF_CODE" ] || [ ! -r "$OVMF_CODE" ]; then
    echo "ERROR: OVMF_CODE firmware not found. Install 'ovmf' first." >&2
    exit 1
fi

VARS_COPY="$XEROD_BUILD_DIR/OVMF_VARS_test.fd"
if [ -n "$OVMF_VARS" ] && [ -r "$OVMF_VARS" ]; then
    cp -f "$OVMF_VARS" "$VARS_COPY"
    PF_ARGS=(
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
        -drive "if=pflash,format=raw,file=$VARS_COPY"
    )
else
    PF_ARGS=(-bios "$OVMF_CODE")
fi

if [ "$HEADLESS" = "1" ]; then
    GPU_ARGS=(-vga virtio)
    DISPLAY_ARGS=(-display none)
elif qemu-system-x86_64 -device help 2>/dev/null | grep -q 'virtio-vga-gl'; then
    GPU_ARGS=(-device virtio-vga-gl)
    DISPLAY_ARGS=(-display gtk,gl=on)
else
    GPU_ARGS=(-vga virtio)
    DISPLAY_ARGS=(-display gtk,gl=off)
fi

# shellcheck disable=SC2086
exec qemu-system-x86_64 \
    -machine q35 \
    $QEMU_ACCEL \
    -m 2048 \
    -smp 2 \
    "${PF_ARGS[@]}" \
    -drive "file=$IMG,format=raw,if=virtio" \
    "${GPU_ARGS[@]}" \
    -device qemu-xhci \
    -device usb-tablet \
    -nic user,model=virtio-net-pci \
    -serial stdio \
    "${DISPLAY_ARGS[@]}"
