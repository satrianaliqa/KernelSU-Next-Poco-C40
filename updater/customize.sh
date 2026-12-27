#!/system/bin/sh
# shellcheck shell=sh
# shellcheck disable=SC2154
# Set permission executable untuk script modul POCO C40 Smart Kernel Auto-Updater
DEV="$(getprop ro.product.device 2>/dev/null)"
case "$DEV" in
    frost*|220333*)
        ;;
    *)
        ui_print "! Peringatan: perangkat terdeteksi '$DEV' (modul ini dibuat untuk POCO C40 / frost)."
        ;;
esac

set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/kernel-auto-update.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

ui_print "- POCO C40 Smart Kernel Auto-Updater terpasang!"
ui_print "- Restart HP untuk mengaktifkan background daemon."
ui_print "- Data, cache, & state tersimpan di /data/adb/kernel-updater/"
ui_print "- Cek status: su -c \"/data/adb/modules/pococ40-kernel-updater/kernel-auto-update.sh status\""
