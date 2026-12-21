#!/system/bin/sh
# Bersihkan daemon & state saat modul di-uninstall dari manager
STATE_DIR="/data/adb/kernel-updater"
if [ -f "$STATE_DIR/daemon.pid" ]; then
    kill "$(cat "$STATE_DIR/daemon.pid" 2>/dev/null)" 2>/dev/null
fi
rm -rf "$STATE_DIR"
