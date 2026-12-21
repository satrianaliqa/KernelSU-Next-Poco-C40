#!/system/bin/sh
# KernelSU-Next Module service.sh
# Hanya dijalankan saat modul ENABLED di aplikasi KernelSU-Next Manager.

export PATH="/system/bin:/data/adb/ksu/bin:$PATH"

MODDIR="${0%/*}"
UPDATER="$MODDIR/kernel-auto-update.sh"

if [ -x "$UPDATER" ]; then
    nohup /system/bin/sh "$UPDATER" daemon >/dev/null 2>&1 &
fi
