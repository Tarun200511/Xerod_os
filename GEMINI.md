# Project Rules: XeroD Production Single-Browser Kiosk OS

## Core Architecture & Lockdown Invariants
- Build a standalone, bootable `x86_64` UEFI + BIOS hybrid disk image (`build/xerod-kiosk-os.img`) running minimal Linux + Mesa WebGL drivers + `cage` (Wayland kiosk compositor) + `wvkbd` (on-screen keyboard) + `chromium`.
- Boot automatically on `tty1` directly into the `cage` kiosk session with zero desktop manager, zero window decorations, and zero visible shell prompt.
- Enforce Chromium Managed Policies (`/etc/chromium/policies/managed/xerod-policy.json`, `root:root`, `chmod 644`) with:
  - `URLBlocklist`: `["*", "chrome://*"]`
  - `URLAllowlist`: `["https://xerod.net/*", "https://*.xerod.net/*", "https://accounts.google.com/*", "https://oauth2.googleapis.com/*", "https://www.googleapis.com/*", "https://*.gstatic.com/*", "https://*.googleusercontent.com/*", "https://*.auth0.com/*", "https://cdn.auth0.com/*", "http://127.0.0.1:8765/*", "blob:*", "data:*"]`
  - `DeveloperToolsAvailability`: `2`
  - `PasswordManagerEnabled`: `false`, `AutofillAddressEnabled`: `false`, `AutofillCreditCardEnabled`: `false`
  - `DownloadRestrictions`: `3`
  - `BrowserAddPersonEnabled`: `false`, `IncognitoModeAvailability`: `1`
  - `HomepageLocation`: `"https://xerod.net"`, `RestoreOnStartup`: `4`, `RestoreOnStartupURLs`: `["https://xerod.net"]`

## Kiosk Hardware & UX Requirements
- **Display & Touch Rotation:** Support fixed portrait/landscape (`normal`, `90`, `180`, `270`) and accelerometer `auto` rotation via `/etc/xerod/display.conf` (`ORIENTATION_MODE`), kernel cmdline override (`xerod.rotate=...`), `iio-sensor-proxy`, `wlr-randr`, `xerod-rotate-helper.sh`, and `/etc/udev/rules.d/99-xerod-touch-rotate.rules` keeping `LIBINPUT_CALIBRATION_MATRIX` synced with display orientation.
- **Virtual Keyboard:** Launch `wvkbd-mobintl` (hidden by default, toggled via `SIGUSR1`/`SIGUSR2` via the corner floating touch pill) alongside Chromium inside `cage` for full touchscreen text entry.
- **Always-On Display & Power:** Disable console blanking (`consoleblank=0`), disable Wayland idle/DPMS blanking, mask `sleep.target`, `suspend.target`, `hibernate.target`, and set `HandlePowerKey=ignore` and `HandleLidSwitch=ignore` in `logind.conf`.
- **Zero Credentials Baked In:** Never hardcode XeroD user logins, API tokens, or Wi-Fi credentials into the OS image.
- **Watchdog & Offline Wi-Fi Fallback:** Wrap Chromium in an auto-restart watchdog loop; if `xerod.net` is unreachable on boot, serve `/usr/share/xerod/offline.html` on `127.0.0.1:8765` allowing a technician to scan and connect to local Wi-Fi via `nmcli` and toggle screen orientation without leaving kiosk mode.

## Tooling & Self-Verification Rules
- Automatically check and install any missing host packages (`sudo apt-get update && sudo apt-get install -y ...`) before executing build steps.
- Never mark a phase complete until validated in `qemu-system-x86_64` with OVMF.
