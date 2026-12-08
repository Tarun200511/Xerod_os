#!/usr/bin/env bash
set -euo pipefail

REQUIRED_PKGS=(
    build-essential
    qemu-system-x86
    ovmf
    xorriso
    mtools
    dosfstools
    parted
    wget
    curl
    git
    unzip
    cpio
    bc
    rsync
    python3
    libncurses-dev
)

MISSING=()
for pkg in "${REQUIRED_PKGS[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
        MISSING+=("$pkg")
    fi
done

if [ "${#MISSING[@]}" -eq 0 ]; then
    echo "All required host packages are installed."
    exit 0
fi

echo "Missing required packages: ${MISSING[*]}"
if sudo -n true 2>/dev/null; then
    sudo apt-get update
    sudo apt-get install -y "${MISSING[@]}"
else
    echo "Passwordless sudo is not available. Please run:"
    echo "  sudo apt-get update && sudo apt-get install -y ${MISSING[*]}"
    exit 1
fi
