#!/usr/bin/env bash
# Environment & host firmware paths for XeroD Kiosk OS

export XEROD_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export XEROD_BUILD_DIR="${XEROD_ROOT}/build"
export XEROD_OVERLAY_DIR="${XEROD_ROOT}/rootfs-overlay"
export BR2_EXTERNAL_XEROD_PATH="${XEROD_ROOT}/br2-external-xerod"
export BUILDROOT_DIR="${XEROD_BUILD_DIR}/buildroot"
export XEROD_IMAGE="${XEROD_BUILD_DIR}/xerod-kiosk-os.img"

# Locate OVMF_CODE.fd and OVMF_VARS.fd (Ubuntu/Debian standard paths)
export OVMF_CODE=""
for _p in \
    /usr/share/OVMF/OVMF_CODE_4M.fd \
    /usr/share/OVMF/OVMF_CODE.fd \
    /usr/share/ovmf/OVMF.fd; do
    if [ -r "$_p" ]; then
        export OVMF_CODE="$_p"
        break
    fi
done

export OVMF_VARS=""
for _p in \
    /usr/share/OVMF/OVMF_VARS_4M.fd \
    /usr/share/OVMF/OVMF_VARS.fd; do
    if [ -r "$_p" ]; then
        export OVMF_VARS="$_p"
        break
    fi
done

# KVM detection
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    export KVM_AVAILABLE=1
    export QEMU_ACCEL="-enable-kvm -cpu host"
else
    export KVM_AVAILABLE=0
    export QEMU_ACCEL="-cpu max"
fi
