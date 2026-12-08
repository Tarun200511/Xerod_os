#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=env.sh
source "$SCRIPT_DIR/env.sh"

IMG="${1:-$XEROD_IMAGE}"
TARGET_ARG="${2:-}"

if [ ! -f "$IMG" ]; then
    echo "ERROR: Image not found: $IMG" >&2
    exit 1
fi

echo "Connected block devices:"
lsblk -d -o NAME,SIZE,MODEL,TRAN

if [ -z "$TARGET_ARG" ]; then
    echo ""
    read -r -p "Enter target removable device name (e.g., sdb): " TARGET_ARG
fi

DEV_NAME="${TARGET_ARG#/dev/}"
TARGET_DEV="/dev/${DEV_NAME}"

if [ -z "$DEV_NAME" ] || [ ! -b "$TARGET_DEV" ]; then
    echo "ERROR: $TARGET_DEV is not a valid block device." >&2
    exit 1
fi

if mount | grep -qE "^${TARGET_DEV}([0-9p]|$)"; then
    echo "ERROR: $TARGET_DEV has mounted partitions. Unmount them first." >&2
    exit 1
fi

echo ""
echo "Target device details:"
lsblk -d -o NAME,SIZE,MODEL,TRAN "$TARGET_DEV"
echo ""
echo "WARNING: This will ERASE ALL DATA on $TARGET_DEV and write $IMG."
read -r -p "Type the exact device name '$DEV_NAME' to confirm: " CONFIRM
if [ "$CONFIRM" != "$DEV_NAME" ]; then
    echo "Aborted."
    exit 1
fi

sudo dd if="$IMG" of="$TARGET_DEV" bs=4M status=progress conv=fsync
sync
echo "Flashed $IMG to $TARGET_DEV successfully."
