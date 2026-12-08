# XeroD Single-Browser Kiosk OS (`x86_64`)

Minimal bootable `x86_64` Linux + Wayland (`cage`) + `chromium` kiosk image enforcing strict Chromium Managed Policies so **only** `https://xerod.net/*` and `https://*.xerod.net/*` can load.

## Workspace Layout
- `rootfs-overlay/`: Custom system configs, Chromium managed policies ([`xerod-policy.json`](rootfs-overlay/etc/chromium/policies/managed/xerod-policy.json)), Wayland `cage` autostart service ([`xerod-kiosk`](rootfs-overlay/etc/init.d/xerod-kiosk)), offline Wi-Fi switcher ([`xerod-wifi-switcher`](rootfs-overlay/usr/local/bin/xerod-wifi-switcher)), and `wpa_supplicant` / `mkinitfs` config.
- `br2-external-xerod/`: Buildroot external tree (`xerod_x86_64_defconfig` with Mesa Intel/AMD/VirtIO WebGL, Wayland, `cage`, `seatd`, Wi-Fi firmware, and UEFI GRUB2).
- `scripts/`:
  - [`env.sh`](scripts/env.sh): Host paths, `OVMF_CODE`/`OVMF_VARS`, and KVM detection.
  - [`check-deps.sh`](scripts/check-deps.sh): Host dependency audit & installer.
  - [`build-image.sh`](scripts/build-image.sh): Bootable GPT `.img` builder.
  - [`test-qemu.sh`](scripts/test-qemu.sh): Interactive/headless UEFI QEMU launcher.
  - [`verify-qemu.sh`](scripts/verify-qemu.sh): Automated QEMU boot + XeroD allow/block verification.
- `build/`: Git-ignored build artifacts, Buildroot source tree (`build/buildroot`), and output `xerod-kiosk-os.img`.

## Usage
```bash
make check-deps
make build
make verify
```
