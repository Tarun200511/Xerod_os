#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=env.sh
source "$ROOT_DIR/scripts/env.sh"
BUILD_DIR="$XEROD_BUILD_DIR"
OUT_IMG="$XEROD_IMAGE"
ROOT_UUID="e0a1b2c3-d4e5-4f6a-8b9c-0d1e2f3a4b5c"

# Verify host/container runtime prerequisites
if ! "$ROOT_DIR/scripts/check-deps.sh"; then
    echo "WARN: Some host packages are missing on host; continuing via containerized build/QEMU runner."
fi

mkdir -p "$BUILD_DIR" "$BUILD_DIR/apk-cache"

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker is required for rootless Alpine rootfs assembly." >&2
    exit 1
fi

HOST_UID="$(id -u)"
HOST_GID="$(id -g)"

echo "==> Building XeroD Kiosk OS image ($OUT_IMG)..."

docker run --rm \
    -v "$XEROD_OVERLAY_DIR:/overlay:ro" \
    -v "$BUILD_DIR:/out" \
    -v "$BUILD_DIR/apk-cache:/apk-cache" \
    -e ROOT_UUID="$ROOT_UUID" \
    -e HOST_UID="$HOST_UID" \
    -e HOST_GID="$HOST_GID" \
    alpine:latest /bin/sh -euo pipefail -c '
set -eu

apk --cache-dir /apk-cache add \
    apk-tools \
    build-base \
    dosfstools \
    e2fsprogs \
    grub \
    grub-bios \
    grub-efi \
    gtk+3.0-dev \
    gtk-layer-shell-dev \
    mtools \
    pkgconf \
    sgdisk

ROOTFS=/tmp/rootfs
ESP_DIR=/tmp/esp
mkdir -p "$ROOTFS" "$ESP_DIR/EFI/BOOT" "$ESP_DIR/boot/grub"

# Mirror host Alpine repo config into target rootfs
mkdir -p "$ROOTFS/etc/apk"
cp -a /etc/apk/repositories "$ROOTFS/etc/apk/repositories"
cp -a /etc/apk/keys "$ROOTFS/etc/apk/keys"

# Bootstrap Alpine rootfs with Wayland (cage), Chromium, networking, and kernel
apk --root "$ROOTFS" --cache-dir /apk-cache --initdb add \
    alpine-base \
    linux-lts \
    linux-firmware-intel \
    linux-firmware-amdgpu \
    linux-firmware-i915 \
    linux-firmware-rtw88 \
    linux-firmware-rtw89 \
    linux-firmware-brcm \
    mkinitfs \
    plymouth \
    plymouth-drm \
    plymouth-openrc-plugin \
    eudev \
    eudev-openrc \
    e2fsprogs \
    dbus \
    dbus-openrc \
    elogind \
    elogind-openrc \
    polkit \
    seatd \
    seatd-openrc \
    cage \
    wlr-randr \
    wvkbd-mobintl \
    chromium \
    mesa-dri-gallium \
    mesa-egl \
    mesa-gbm \
    mesa-vulkan-intel \
    mesa-vulkan-ati \
    mesa-vulkan-virtio \
    mesa-vulkan-swrast \
    libinput \
    iio-sensor-proxy \
    iio-sensor-proxy-openrc \
    iio-sensor-proxy-udev \
    xkeyboard-config \
    font-dejavu \
    font-noto \
    adwaita-icon-theme \
    gtk+3.0 \
    gtk-layer-shell \
    python3 \
    ca-certificates \
    curl \
    iproute2 \
    iw \
    wpa_supplicant \
    networkmanager \
    networkmanager-cli \
    networkmanager-wifi \
    networkmanager-openrc

# Copy overlay config & kiosk scripts
cp -a /overlay/. "$ROOTFS/"
rm -f "$ROOTFS/usr/local/bin/xerod-kiosk-inner" "$ROOTFS/usr/local/bin/xerod-wifi-switcher"

# Compile tiny Wayland layer-shell keyboard toggle pill into rootfs
gcc -O2 -Wall -Wextra \
    /overlay/usr/local/src/xerod-kbd-pill.c \
    -o "$ROOTFS/usr/local/bin/xerod-kbd-pill" \
    $(pkg-config --cflags --libs gtk+-3.0 gtk-layer-shell-0)
rm -rf "$ROOTFS/usr/local/src"

# Determine exact Chromium binary path
if [ -x "$ROOTFS/usr/bin/chromium" ]; then
    CHROMIUM_BIN="/usr/bin/chromium"
elif [ -x "$ROOTFS/usr/bin/chromium-browser" ]; then
    CHROMIUM_BIN="/usr/bin/chromium-browser"
else
    echo "ERROR: Chromium binary not found in rootfs!" >&2
    exit 1
fi
sed -i "s|/usr/bin/chromium|$CHROMIUM_BIN|g" "$ROOTFS/usr/local/bin/xerod-kiosk-session.sh"

# Permissions for scripts and Chromium Managed Policies (root-owned, 644)
chown 0:0 "$ROOTFS/etc/chromium" "$ROOTFS/etc/chromium/policies" "$ROOTFS/etc/chromium/policies/managed"
chmod 0755 "$ROOTFS/etc/chromium" "$ROOTFS/etc/chromium/policies" "$ROOTFS/etc/chromium/policies/managed"
chown 0:0 "$ROOTFS/etc/chromium/policies/managed/xerod-policy.json"
chmod 0644 "$ROOTFS/etc/chromium/policies/managed/xerod-policy.json"

chown 0:0 "$ROOTFS/etc/inittab" "$ROOTFS/etc/init.d/xerod-kiosk" "$ROOTFS/etc/init.d/xerod-splash" "$ROOTFS/usr/share/xerod/offline.html"
chmod 0644 "$ROOTFS/etc/inittab" "$ROOTFS/etc/conf.d/udev-settle" "$ROOTFS/usr/share/xerod/offline.html"
chmod 0755 "$ROOTFS/etc/init.d/xerod-kiosk" "$ROOTFS/etc/init.d/xerod-splash"
chmod 0755 "$ROOTFS/usr/local/bin/xerod-kiosk-session" \
           "$ROOTFS/usr/local/bin/xerod-kiosk-session.sh" \
           "$ROOTFS/usr/local/bin/xerod-rotate-helper.sh" \
           "$ROOTFS/usr/local/bin/xerod-offline-server" \
           "$ROOTFS/usr/local/bin/xerod-kbd-toggle" \
           "$ROOTFS/usr/local/bin/xerod-kbd-pill"
chmod 0644 "$ROOTFS/etc/elogind/logind.conf" \
           "$ROOTFS/etc/systemd/logind.conf" \
           "$ROOTFS/etc/xerod/display.conf" \
           "$ROOTFS/etc/udev/rules.d/99-xerod-touch-rotate.rules" \
           "$ROOTFS/etc/polkit-1/rules.d/50-xerod-networkmanager.rules"
chmod 0600 "$ROOTFS/etc/wpa_supplicant/wpa_supplicant.conf"

# Mask sleep/suspend/hibernate targets (for systemd-compatible roots)
mkdir -p "$ROOTFS/etc/systemd/system"
ln -sf /dev/null "$ROOTFS/etc/systemd/system/sleep.target"
ln -sf /dev/null "$ROOTFS/etc/systemd/system/suspend.target"
ln -sf /dev/null "$ROOTFS/etc/systemd/system/hibernate.target"

# Ensure hostname and fstab
echo "xerod-kiosk" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/fstab" <<EOF
UUID=${ROOT_UUID} / ext4 rw,relatime 0 1
EOF

# Kernel modules to preload for tablet touch, HID, and GPU DRM
cat > "$ROOTFS/etc/modules" <<EOF
evdev
usbhid
hid_multitouch
i2c_hid_acpi
virtio_gpu
bochs
EOF

# Create unprivileged kiosk user (locked password, no shell login)
chroot "$ROOTFS" /bin/sh -eu -c "
passwd -l root
addgroup -S seat 2>/dev/null || true
addgroup -S netdev 2>/dev/null || true
adduser -D -s /sbin/nologin -G kiosk kiosk 2>/dev/null || adduser -D -s /sbin/nologin kiosk
addgroup kiosk seat
addgroup kiosk video
addgroup kiosk input
addgroup kiosk audio
addgroup kiosk netdev
mkdir -p /home/kiosk/.config /home/kiosk/.cache /var/lib/xerod /run/xerod
chown -R kiosk:kiosk /home/kiosk /var/lib/xerod /run/xerod
update-ca-certificates
"

# Enable OpenRC services
chroot "$ROOTFS" /bin/sh -eu -c "
rc-update add devfs sysinit
rc-update add dmesg sysinit
rc-update add sysfs sysinit
rc-update add cgroups sysinit
rc-update add udev sysinit
rc-update add udev-trigger sysinit

rc-update add modules boot
rc-update add xerod-splash boot
rc-update add sysctl boot
rc-update add root boot
rc-update add localmount boot
rc-update add hostname boot
rc-update add networking boot
rc-update add bootmisc boot
rc-update add swclock boot

rc-update add dbus default
rc-update add elogind default
rc-update add seatd default
if [ -x /etc/init.d/iio-sensor-proxy ]; then
    rc-update add iio-sensor-proxy default
fi
rc-update add networkmanager default
rc-update add xerod-kiosk default
"

# Build initramfs with mkinitfs
KVER="$(ls "$ROOTFS/lib/modules" | head -n1)"
chroot "$ROOTFS" /sbin/mkinitfs -c /etc/mkinitfs/mkinitfs.conf "$KVER"

# Prepare ESP (FAT32) contents
cp "$ROOTFS/boot/vmlinuz-lts" "$ESP_DIR/boot/vmlinuz-lts"
cp "$ROOTFS/boot/initramfs-lts" "$ESP_DIR/boot/initramfs-lts"

grub-mkimage \
    -O x86_64-efi \
    -o "$ESP_DIR/EFI/BOOT/BOOTX64.EFI" \
    -p /boot/grub \
    part_gpt fat ext2 normal boot linux configfile search search_fs_uuid search_fs_file echo

cat > "$ESP_DIR/boot/grub/grub.cfg" <<EOF
set timeout=0
set default=0

menuentry "XeroD Kiosk OS" {
    search --no-floppy --file --set=root /boot/vmlinuz-lts
    linux /boot/vmlinuz-lts root=UUID=${ROOT_UUID} rw rootwait quiet splash loglevel=0 consoleblank=0 vt.global_cursor_default=0 udev.log_level=0 console=ttyS0,115200
    initrd /boot/initramfs-lts
}
EOF

# Remove apk cache inside rootfs
rm -rf "$ROOTFS/var/cache/apk/"*

# Size calculation for ext4 rootfs (actual size + 512 MiB headroom for Chromium cache/tmp)
ROOTFS_MB="$(du -sm "$ROOTFS" | awk "{print \$1}")"
EXT4_MB=$((ROOTFS_MB + 512))
ESP_MB=128

echo "==> Rootfs size: ${ROOTFS_MB} MiB -> ext4 partition: ${EXT4_MB} MiB, ESP: ${ESP_MB} MiB"

truncate -s "${ESP_MB}M" /tmp/esp.img
mkfs.fat -F 32 -n XEROD_ESP /tmp/esp.img >/dev/null
mcopy -s -i /tmp/esp.img "$ESP_DIR"/* ::/

truncate -s "${EXT4_MB}M" /tmp/rootfs.ext4
mke2fs -t ext4 -d "$ROOTFS" -U "$ROOT_UUID" -L xerod_root /tmp/rootfs.ext4 >/dev/null

# Assemble GPT UEFI + BIOS hybrid disk image
BIOS_MB=1
TOTAL_MB=$((2 + BIOS_MB + ESP_MB + EXT4_MB + 2))
OUT_TMP="/tmp/xerod-kiosk-os.img"
truncate -s "${TOTAL_MB}M" "$OUT_TMP"

sgdisk --clear \
    --new=1:2048:+$((BIOS_MB * 2048)) --typecode=1:EF02 --change-name=1:BIOS_BOOT \
    --new=2:0:+$((ESP_MB * 2048)) --typecode=2:EF00 --change-name=2:XEROD_ESP \
    --new=3:0:+$((EXT4_MB * 2048)) --typecode=3:8300 --change-name=3:XEROD_ROOT \
    "$OUT_TMP" >/dev/null

ESP_START_SEC="$(sgdisk -i 2 "$OUT_TMP" | awk "/First sector:/{print \$3}")"
ROOT_START_SEC="$(sgdisk -i 3 "$OUT_TMP" | awk "/First sector:/{print \$3}")"

dd if=/tmp/esp.img of="$OUT_TMP" bs=512 seek="$ESP_START_SEC" conv=notrunc status=none
dd if=/tmp/rootfs.ext4 of="$OUT_TMP" bs=512 seek="$ROOT_START_SEC" conv=notrunc status=none

# Install GRUB2 BIOS stage (i386-pc) into protective MBR + BIOS_BOOT (EF02)
grub-mkimage \
    -O i386-pc \
    -o /tmp/core.img \
    -p "(hd0,gpt2)/boot/grub" \
    biosdisk part_gpt fat ext2 normal boot linux configfile search search_fs_uuid search_fs_file echo
mkdir -p /tmp/grub-bios
cp /usr/lib/grub/i386-pc/boot.img /tmp/grub-bios/boot.img
cp /tmp/core.img /tmp/grub-bios/core.img
cat > /tmp/grub-bios/device.map <<EOF
(hd0) $OUT_TMP
EOF
grub-bios-setup \
    --directory=/tmp/grub-bios \
    --device-map=/tmp/grub-bios/device.map \
    "$OUT_TMP" || echo "WARN: grub-bios-setup skipped (UEFI boot still intact)"

mv "$OUT_TMP" /out/xerod-kiosk-os.img
chown "${HOST_UID}:${HOST_GID}" /out/xerod-kiosk-os.img
'

ls -lh "$OUT_IMG"
echo "==> Build complete: $OUT_IMG"
