#!/system/bin/sh
# Bersihkan daemon & state saat modul di-uninstall dari manager
STATE_DIR="/data/adb/kernel-updater"
PID_FILE="$STATE_DIR/daemon.pid"
if [ -f "$PID_FILE" ]; then
    pid="$(tr -d '\r\n' < "$PID_FILE" 2>/dev/null)"
    case "$pid" in
        ''|*[!0-9]*)
            ;;
        *)
            if [ -r "/proc/$pid/cmdline" ] && tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q "kernel-auto-update"; then
                kill "$pid" 2>/dev/null || true
            fi
            ;;
    esac
fi
rm -rf "$STATE_DIR"
