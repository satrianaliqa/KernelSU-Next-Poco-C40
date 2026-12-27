#!/system/bin/sh
# ==============================================================================
# POCO C40 (frost) Smart Kernel Auto-Updater (Pure /system/bin/sh)
# Repo: satrianaliqa/KernelSU-Next-Poco-C40
# Adaptasi dari ReSukiSU-BakaSU-Samsung-A20s dengan verifikasi SHA-256
# ==============================================================================

export PATH="/system/bin:/data/adb/ksu/bin:$PATH"

REPO="satrianaliqa/KernelSU-Next-Poco-C40"
API_URL="https://api.github.com/repos/$REPO/releases/latest"
UA="POCO-C40-Kernel-AutoUpdater/1.0"

# Paths (semua di /data/adb, tidak menyentuh /sdcard)
MODULE_DIR="/data/adb/modules/pococ40-kernel-updater"
BASE_DIR="/data/adb/kernel-updater"
STATE_DIR="/data/adb/kernel-updater"
ZIP="$BASE_DIR/update.zip"
ZIP_PART="$BASE_DIR/update.zip.part"
DONE_ZIP="$BASE_DIR/update.zip.done"
SUMS_FILE="$STATE_DIR/SHA256SUMS.txt"
ORS="/cache/recovery/openrecoveryscript"

LOG_FILE="$STATE_DIR/updater.log"
PID_FILE="$STATE_DIR/daemon.pid"
LOCK_DIR="$STATE_DIR/daemon.lock"
INSTALLED_FILE="$STATE_DIR/installed_version"
PENDING_FILE="$STATE_DIR/pending_version"
VERIFY_FILE="$STATE_DIR/verifying_version"
ATTEMPTS_FILE="$STATE_DIR/attempts"
FAILED_FILE="$STATE_DIR/failed_versions"
LAST_CHECK_FILE="$STATE_DIR/last_check"
JSON_CACHE="$STATE_DIR/latest_release.json"
AUTO_REBOOT_TWRP_FILE="$STATE_DIR/auto_reboot_twrp"

# Timing & Safety Thresholds
CHECK_INTERVAL=86400          # Cek GitHub API setiap 24 jam (detik)
GATE_INTERVAL=60              # Cek kondisi aman setiap 60 detik saat ada pending update
SCREEN_OFF_MIN_SECONDS=1200   # Layar harus mati terus-menerus minimal 20 menit
BATTERY_MIN_DISCHARGING=50    # Minimal 50% jika tidak sedang charge
BATTERY_MIN_CHARGING=30       # Minimal 30% jika sedang charge
TEMP_MAX_DECIC=380            # Suhu maksimal baterai 38.0°C (380 = 38.0°C)
MAX_ATTEMPTS=2                # Maksimal percobaan flash untuk 1 versi yang sama
LOG_MAX_BYTES=262144          # Rotasi log sederhana (~256 KB)
DEFAULT_AUTO_REBOOT_TWRP=0    # Default 0: TWRP 3.7.0 frost A/B tidak auto-run ORS saat reboot recovery

# ==============================================================================
# Helper Functions
# ==============================================================================

init_dirs() {
    mkdir -p "$BASE_DIR" "$STATE_DIR"
}

log() {
    local ts msg
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown')"
    msg="[$ts] $1"
    echo "$msg"
    mkdir -p "$STATE_DIR"
    echo "$msg" >> "$LOG_FILE"
    if [ -f "$LOG_FILE" ]; then
        local sz
        sz="$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)"
        if [ "$sz" -gt "$LOG_MAX_BYTES" ]; then
            if tail -n 300 "$LOG_FILE" > "${LOG_FILE}.tmp.$$"; then
                mv -f "${LOG_FILE}.tmp.$$" "$LOG_FILE"
            else
                rm -f "${LOG_FILE}.tmp.$$"
            fi
        fi
    fi
}

is_daemon_pid_alive() {
    local pid="$1"
    [ -n "$pid" ] || return 1
    case "$pid" in
        ''|*[!0-9]*) return 1 ;;
    esac
    kill -0 "$pid" 2>/dev/null || return 1
    [ -r "/proc/$pid/cmdline" ] || return 1
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q "kernel-auto-update"
}

cleanup_pid() {
    if [ "$(read_file "$PID_FILE")" = "$$" ]; then
        rm -f "$PID_FILE"
        rmdir "$LOCK_DIR" 2>/dev/null || true
    fi
}

get_uptime_sec() {
    local up
    if [ -r /proc/uptime ]; then
        up="$(awk '{ print int($1) }' /proc/uptime 2>/dev/null)"
        case "$up" in
            ''|*[!0-9]*) date +%s ;;
            *) echo "$up" ;;
        esac
    else
        date +%s
    fi
}

read_file() {
    [ -f "$1" ] && tr -d '\r\n' < "$1" 2>/dev/null
}

write_file() {
    local target="$1" val="$2" tmp
    tmp="${target}.tmp.$$"
    if printf '%s\n' "$val" > "$tmp"; then
        mv -f "$tmp" "$target"
    else
        rm -f "$tmp"
        return 1
    fi
}

is_failed_version() {
    local ver="$1"
    [ -f "$FAILED_FILE" ] && grep -Fxq "$ver" "$FAILED_FILE" 2>/dev/null
}

mark_failed_version() {
    local ver="$1"
    if ! is_failed_version "$ver"; then
        echo "$ver" >> "$FAILED_FILE"
    fi
}

is_frost_device() {
    local dev
    dev="$(getprop ro.product.device 2>/dev/null)"
    case "$dev" in
        frost*|220333*) return 0 ;;
        *) return 1 ;;
    esac
}

calc_sha256() {
    local file="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$file" | awk '{print $1}'
    elif [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox sha256sum "$file" | awk '{print $1}'
    else
        echo ""
    fi
}

verify_zip() {
    local file="$1"
    if [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox unzip -tq "$file" >/dev/null 2>&1
    else
        # Fallback for Android ziptool (which lacks -t)
        unzip -l "$file" >/dev/null 2>&1
    fi
}

# ==============================================================================
# GitHub Release Parser (Pure awk/sed/grep — no jq required)
# ==============================================================================

fetch_latest_release() {
    local tmp
    tmp="${JSON_CACHE}.tmp.$$"
    if curl -fsSL --connect-timeout 15 --max-time 45 \
        -H "User-Agent: $UA" \
        -H "Accept: application/vnd.github+json" \
        "$API_URL" -o "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$JSON_CACHE"
    else
        rm -f "$tmp"
        return 1
    fi
}

# Flatten GitHub Release JSON (works on BOTH compact single-line and pretty multi-line JSON
# across Android one-true-awk / toybox / busybox without requiring jq)
normalize_release_json() {
    tr -d '\r\n' < "$JSON_CACHE" | awk '{
        gsub(/\{/, "\n{\n")
        gsub(/\}/, "\n}\n")
        gsub(/,[[:space:]]*"/, ",\n\"")
        print
    }'
}

parse_tag_name() {
    normalize_release_json | awk -F'"' '
        /"tag_name"[[:space:]]*:/ {
            for (i = 1; i <= NF; i++) {
                if ($i == "tag_name") { print $(i + 2); exit }
            }
        }'
}

# Extract preferred kernel flash zip asset (prioritizes *-flash.zip, skips updater zip)
# Prints: "<name>|<size>|<url>"
parse_flash_asset() {
    normalize_release_json | awk '
    BEGIN {
        in_assets=0; depth=0;
        name=""; size=""; url="";
        best_name=""; best_size=""; best_url="";
        fb_name=""; fb_size=""; fb_url="";
    }
    /"assets"[[:space:]]*:/ { in_assets=1; depth=0; next }
    !in_assets { next }
    depth == 0 && /"tarball_url"[[:space:]]*:/ { in_assets=0; next }
    /^[[:space:]]*\{[[:space:]]*$/ {
        depth++
        if (depth == 1) { name=""; size=""; url="" }
        next
    }
    /^[[:space:]]*\}[[:space:]]*,?[[:space:]]*$/ {
        if (depth == 1) {
            if (name ~ /\.zip$/ && name !~ /Smart-Kernel-Updater/ && url != "") {
                if (name ~ /-flash\.zip$/) {
                    best_name=name; best_size=size; best_url=url
                } else if (fb_name == "") {
                    fb_name=name; fb_size=size; fb_url=url
                }
            }
            name=""; size=""; url=""
        }
        if (depth > 0) depth--
        next
    }
    depth != 1 { next }
    /"name"[[:space:]]*:[[:space:]]*"/ {
        line=$0
        sub(/.*"name"[[:space:]]*:[[:space:]]*"/, "", line)
        sub(/".*/, "", line)
        name=line
        next
    }
    /"size"[[:space:]]*:/ {
        line=$0
        sub(/.*"size"[[:space:]]*:[[:space:]]*/, "", line)
        sub(/[^0-9].*/, "", line)
        size=line
        next
    }
    /"browser_download_url"[[:space:]]*:[[:space:]]*"/ {
        line=$0
        sub(/.*"browser_download_url"[[:space:]]*:[[:space:]]*"/, "", line)
        sub(/".*/, "", line)
        url=line
        next
    }
    END {
        if (best_url != "") {
            print best_name "|" best_size "|" best_url
        } else if (fb_url != "") {
            print fb_name "|" fb_size "|" fb_url
        }
    }'
}

# Extract SHA256SUMS.txt URL if published alongside the release
parse_sums_url() {
    normalize_release_json | awk '
    BEGIN { in_assets=0; depth=0; name=""; url=""; }
    /"assets"[[:space:]]*:/ { in_assets=1; depth=0; next }
    !in_assets { next }
    depth == 0 && /"tarball_url"[[:space:]]*:/ { in_assets=0; next }
    /^[[:space:]]*\{[[:space:]]*$/ {
        depth++
        if (depth == 1) { name=""; url="" }
        next
    }
    /^[[:space:]]*\}[[:space:]]*,?[[:space:]]*$/ {
        if (depth == 1 && name == "SHA256SUMS.txt" && url != "") {
            print url
            exit
        }
        if (depth == 1) { name=""; url="" }
        if (depth > 0) depth--
        next
    }
    depth != 1 { next }
    /"name"[[:space:]]*:[[:space:]]*"/ {
        line=$0
        sub(/.*"name"[[:space:]]*:[[:space:]]*"/, "", line)
        sub(/".*/, "", line)
        name=line
        next
    }
    /"browser_download_url"[[:space:]]*:[[:space:]]*"/ {
        line=$0
        sub(/.*"browser_download_url"[[:space:]]*:[[:space:]]*"/, "", line)
        sub(/".*/, "", line)
        url=line
        next
    }'
}

# Read embedded kernel version & short SHA from /proc/version
# Example: (builder@c40-1.0.001-g01dc44f1) -> "1.0.001 01dc44f1"
get_running_kernel_id() {
    RUNNING_VER=""
    RUNNING_SHA=""
    local parsed
    parsed="$(sed -nE 's/.*c40-([0-9]+\.[0-9]+\.[0-9]+)-g([0-9a-f]{7,}).*/\1 \2/p' /proc/version 2>/dev/null | head -n 1)"
    if [ -n "$parsed" ]; then
        RUNNING_VER="$(echo "$parsed" | awk '{print $1}')"
        RUNNING_SHA="$(echo "$parsed" | awk '{print $2}')"
    fi
}

# ==============================================================================
# Post-Boot Verification
# ==============================================================================

verify_after_boot() {
    local ver tag_ver asset_name matched
    ver="$(read_file "$VERIFY_FILE")"
    [ -z "$ver" ] && return 0

    tag_ver="${ver%%:*}"
    tag_ver="${tag_ver#v}"
    asset_name="${ver#*:}"

    get_running_kernel_id
    matched=0
    if [ -n "$RUNNING_VER" ] && [ -n "$RUNNING_SHA" ] && [ "$RUNNING_VER" = "$tag_ver" ]; then
        case "$asset_name" in
            *"-${RUNNING_SHA}-"*) matched=1 ;;
        esac
    fi

    if [ "$matched" -eq 1 ] && [ ! -f "$ZIP" ] && [ -f "$DONE_ZIP" ]; then
        log "[VERIFY] Sistem berhasil boot ke versi $ver (kernel: $RUNNING_VER/$RUNNING_SHA, slot: $(getprop ro.boot.slot_suffix 2>/dev/null))"
        write_file "$INSTALLED_FILE" "$ver"
        rm -f "$VERIFY_FILE" "$PENDING_FILE" "$ATTEMPTS_FILE"
        log "[VERIFY] Ditandai terpasang: $ver"
    else
        local zip_exists done_exists
        if [ -f "$ZIP" ]; then zip_exists="yes"; else zip_exists="no"; fi
        if [ -f "$DONE_ZIP" ]; then done_exists="yes"; else done_exists="no"; fi
        log "[VERIFY] Verifikasi boot GAGAL untuk $ver (aktif: ${RUNNING_VER:-unknown}/${RUNNING_SHA:-unknown}, zip_exists=$zip_exists, done_exists=$done_exists). PENDING_FILE dipertahankan."
        rm -f "$VERIFY_FILE"
    fi
}

# ==============================================================================
# Checker & Downloader
# ==============================================================================

check_and_download() {
    init_dirs
    local now
    now="$(date +%s)"
    log "[CHECK] Mengecek release terbaru dari $REPO ..."

    if ! fetch_latest_release; then
        log "[CHECK] Gagal menghubungi GitHub API (offline/rate limit)."
        return 1
    fi

    write_file "$LAST_CHECK_FILE" "$now"

    local tag asset_info asset_name asset_size asset_url sums_url version_id
    tag="$(parse_tag_name)"
    asset_info="$(parse_flash_asset)"
    sums_url="$(parse_sums_url)"

    if [ -z "$tag" ] || [ -z "$asset_info" ]; then
        log "[CHECK] Tidak menemukan release tag atau asset .zip flash."
        return 1
    fi

    asset_name="$(echo "$asset_info" | cut -d'|' -f1)"
    asset_size="$(echo "$asset_info" | cut -d'|' -f2)"
    asset_url="$(echo "$asset_info" | cut -d'|' -f3)"
    version_id="${tag}:${asset_name}"

    local installed pending
    installed="$(read_file "$INSTALLED_FILE")"
    pending="$(read_file "$PENDING_FILE")"

    if [ "$version_id" = "$installed" ]; then
        log "[CHECK] Sudah terbaru ($version_id). Skip."
        return 0
    fi

    # Deteksi otomatis dari /proc/version (akurat bahkan saat fresh install!)
    get_running_kernel_id
    local tag_ver="${tag#v}"
    if [ -n "$RUNNING_VER" ] && [ -n "$RUNNING_SHA" ]; then
        if [ "$RUNNING_VER" = "$tag_ver" ]; then
            case "$asset_name" in
                *"-${RUNNING_SHA}-"*)
                    log "[CHECK] Kernel aktif ($RUNNING_VER / $RUNNING_SHA) sudah cocok dengan release terbaru ($version_id). Auto-mark installed & Skip."
                    write_file "$INSTALLED_FILE" "$version_id"
                    rm -f "$PENDING_FILE" "$VERIFY_FILE" "$ATTEMPTS_FILE"
                    return 0
                    ;;
            esac
        fi
    fi

    if is_failed_version "$version_id"; then
        log "[CHECK] Versi $version_id ditandai gagal sebelumnya. Skip auto-update."
        return 0
    fi

    if [ "$version_id" = "$pending" ] && [ -f "$ZIP" ]; then
        log "[CHECK] Versi $version_id sudah terdownload dan menunggu jadwal aman."
        return 0
    fi

    log "[UPDATE] Ditemukan versi baru: $version_id (${asset_size} bytes)"
    log "[DOWNLOAD] Mengunduh $asset_url ..."

    rm -f "$ZIP_PART" "$SUMS_FILE"
    if ! curl -fL --connect-timeout 20 --max-time 300 \
        -H "User-Agent: $UA" \
        "$asset_url" -o "$ZIP_PART"; then
        log "[DOWNLOAD] Gagal mengunduh file."
        rm -f "$ZIP_PART"
        return 1
    fi

    local local_size
    local_size="$(wc -c < "$ZIP_PART" 2>/dev/null || echo 0)"
    if [ -n "$asset_size" ] && [ "$asset_size" -gt 0 ] && [ "$local_size" -ne "$asset_size" ]; then
        log "[VERIFY] Ukuran file tidak cocok! Expected=$asset_size Got=$local_size"
        rm -f "$ZIP_PART"
        return 1
    fi

    # Verifikasi SHA-256 fail-closed terhadap SHA256SUMS.txt
    if [ -z "$sums_url" ]; then
        log "[VERIFY] SHA256SUMS.txt tidak ditemukan pada release; batal (fail-closed)."
        rm -f "$ZIP_PART" "$SUMS_FILE"
        return 1
    fi

    if ! curl -fsSL --connect-timeout 15 --max-time 30 \
        -H "User-Agent: $UA" "$sums_url" -o "$SUMS_FILE" 2>/dev/null; then
        log "[VERIFY] Gagal mengunduh SHA256SUMS.txt; batal (fail-closed)."
        rm -f "$ZIP_PART" "$SUMS_FILE"
        return 1
    fi

    local expected_sha actual_sha
    expected_sha="$(awk -v f="$asset_name" '{ sub(/\r$/, ""); sub(/^\*/, "", $2); if ($2 == f) { print $1; exit } }' "$SUMS_FILE" | tr 'A-F' 'a-f')"
    actual_sha="$(calc_sha256 "$ZIP_PART" | tr 'A-F' 'a-f')"

    if [ -z "$expected_sha" ] || [ "${#expected_sha}" -ne 64 ]; then
        log "[VERIFY] Hash SHA-256 untuk $asset_name tidak valid/tidak ada di SHA256SUMS.txt; batal (fail-closed)."
        rm -f "$ZIP_PART" "$SUMS_FILE"
        return 1
    fi
    case "$expected_sha" in
        *[!0-9a-f]*)
            log "[VERIFY] Format SHA-256 expected tidak valid; batal (fail-closed)."
            rm -f "$ZIP_PART" "$SUMS_FILE"
            return 1
            ;;
    esac

    if [ -z "$actual_sha" ] || [ "${#actual_sha}" -ne 64 ]; then
        log "[VERIFY] Gagal menghitung SHA-256 file unduhan; batal (fail-closed)."
        rm -f "$ZIP_PART" "$SUMS_FILE"
        return 1
    fi
    case "$actual_sha" in
        *[!0-9a-f]*)
            log "[VERIFY] Format SHA-256 actual tidak valid; batal (fail-closed)."
            rm -f "$ZIP_PART" "$SUMS_FILE"
            return 1
            ;;
    esac

    if [ "$expected_sha" != "$actual_sha" ]; then
        log "[VERIFY] SHA-256 TIDAK COCOK! Expected=$expected_sha Got=$actual_sha"
        rm -f "$ZIP_PART" "$SUMS_FILE"
        return 1
    fi
    log "[VERIFY] SHA-256 cocok ($actual_sha)."

    if ! verify_zip "$ZIP_PART"; then
        log "[VERIFY] File zip korup (unzip -t gagal)."
        rm -f "$ZIP_PART"
        return 1
    fi

    mv -f "$ZIP_PART" "$ZIP"
    write_file "$PENDING_FILE" "$version_id"
    write_file "$ATTEMPTS_FILE" "0"
    log "[READY] $version_id lolos verifikasi & siap di-flash saat kondisi aman."
    return 0
}

# ==============================================================================
# Smart Gatekeeper (Safe Conditions Check)
# ==============================================================================

get_battery_info() {
    local dump
    dump="$(dumpsys battery 2>/dev/null)"
    BAT_LEVEL="$(echo "$dump" | awk '/^[[:space:]]*level:/ { print $2; exit }')"
    BAT_TEMP="$(echo "$dump" | awk '/^[[:space:]]*temperature:/ { print $2; exit }')"
    local ac usb wl
    ac="$(echo "$dump" | awk '/AC powered:/ { print $3; exit }')"
    usb="$(echo "$dump" | awk '/USB powered:/ { print $3; exit }')"
    wl="$(echo "$dump" | awk '/Wireless powered:/ { print $3; exit }')"
    if [ "$ac" = "true" ] || [ "$usb" = "true" ] || [ "$wl" = "true" ]; then
        BAT_CHARGING=1
    else
        BAT_CHARGING=0
    fi
    case "$BAT_LEVEL" in
        ''|*[!0-9]*) BAT_LEVEL=0 ;;
    esac
    case "$BAT_TEMP" in
        ''|*[!0-9-]*) BAT_TEMP=999 ;;
    esac
}

is_screen_off() {
    dumpsys power 2>/dev/null | grep -q "Display Power: state=OFF"
}

is_in_call() {
    dumpsys telephony.registry 2>/dev/null | awk '
        /Local Logs:/ { exit }
        /mCallState=/ {
            found = 1
            if ($0 !~ /mCallState=0([^0-9]|$)/) active = 1
        }
        END { exit (active ? 0 : 1) }
    '
}

is_media_playing() {
    dumpsys audio 2>/dev/null | grep "AudioPlaybackConfiguration" | grep -q "state:started"
}

check_gates() {
    get_battery_info

    if ! is_frost_device; then
        GATE_REASON="perangkat bukan POCO C40 (frost)"
        return 1
    fi

    if is_in_call; then
        GATE_REASON="sedang ada panggilan telepon"
        return 1
    fi

    if is_media_playing; then
        GATE_REASON="sedang memutar audio/media"
        return 1
    fi

    if [ "$BAT_CHARGING" -eq 1 ]; then
        if [ "$BAT_LEVEL" -lt "$BATTERY_MIN_CHARGING" ]; then
            GATE_REASON="baterai charging terlalu rendah (${BAT_LEVEL}% < ${BATTERY_MIN_CHARGING}%)"
            return 1
        fi
    else
        if [ "$BAT_LEVEL" -lt "$BATTERY_MIN_DISCHARGING" ]; then
            GATE_REASON="baterai terlalu rendah (${BAT_LEVEL}% < ${BATTERY_MIN_DISCHARGING}%)"
            return 1
        fi
    fi

    if [ "$BAT_TEMP" -ge "$TEMP_MAX_DECIC" ]; then
        GATE_REASON="suhu baterai terlalu tinggi (${BAT_TEMP} >= ${TEMP_MAX_DECIC})"
        return 1
    fi

    if ! is_screen_off; then
        GATE_REASON="layar sedang aktif (ON)"
        return 1
    fi

    GATE_REASON="semua syarat aman terpenuhi"
    return 0
}

# ==============================================================================
# Flash Execution via TWRP OpenRecoveryScript
# ==============================================================================

execute_flash() {
    local mode="$1" # "auto" or "manual"
    if ! is_frost_device; then
        log "[FLASH] Dibatalkan: perangkat bukan POCO C40 (frost)."
        return 1
    fi
    if [ ! -f "$ZIP" ]; then
        log "[FLASH] File tidak ditemukan: $ZIP"
        return 1
    fi

    local pending attempts crypto
    pending="$(read_file "$PENDING_FILE")"
    attempts="$(read_file "$ATTEMPTS_FILE")"
    [ -z "$attempts" ] && attempts=0

    crypto="$(getprop ro.crypto.state 2>/dev/null)"
    if [ "$crypto" = "encrypted" ]; then
        log "[INFO] Data terenkripsi (ro.crypto.state=encrypted); pastikan TWRP dapat auto-decrypt /data agar OpenRecoveryScript berjalan tanpa PIN."
    fi

    if [ "$mode" = "auto" ] && [ -n "$pending" ]; then
        if [ "$attempts" -ge "$MAX_ATTEMPTS" ]; then
            log "[GUARD] Percobaan untuk $pending sudah mencapai batas ($MAX_ATTEMPTS). Tandai gagal."
            mark_failed_version "$pending"
            rm -f "$PENDING_FILE" "$ATTEMPTS_FILE"
            return 1
        fi
    fi

    log "[FLASH] Menyiapkan OpenRecoveryScript ($mode, slot=$(getprop ro.boot.slot_suffix 2>/dev/null)) untuk: ${pending:-manual update.zip}"

    if ! (
        mkdir -p /cache/recovery &&
        cat << EOF > "$ORS" &&
install $ZIP
cmd mv $ZIP $DONE_ZIP
cmd sync
cmd sleep 3
reboot system
EOF
        chmod 644 "$ORS"
    ); then
        log "[FLASH] Gagal menulis $ORS"
        return 1
    fi

    if [ "$mode" = "auto" ] && [ -n "$pending" ]; then
        attempts=$((attempts + 1))
        write_file "$ATTEMPTS_FILE" "$attempts"
        write_file "$VERIFY_FILE" "$pending"
    fi

    sync
    log "[FLASH] Rebooting ke TWRP sekarang..."
    reboot recovery
}

# ==============================================================================
# Commands
# ==============================================================================

show_status() {
    init_dirs
    local installed pending verifying attempts last_check pid
    installed="$(read_file "$INSTALLED_FILE")"
    pending="$(read_file "$PENDING_FILE")"
    verifying="$(read_file "$VERIFY_FILE")"
    attempts="$(read_file "$ATTEMPTS_FILE")"
    last_check="$(read_file "$LAST_CHECK_FILE")"
    pid="$(read_file "$PID_FILE")"

    echo "=== POCO C40 Smart Kernel Auto-Updater ==="
    echo "Repo          : $REPO"
    echo "Device        : $(getprop ro.product.device 2>/dev/null) (slot: $(getprop ro.boot.slot_suffix 2>/dev/null), crypto: $(getprop ro.crypto.state 2>/dev/null))"
    echo "Kernel aktif  : $(uname -r)"
    get_running_kernel_id
    if [ -n "$RUNNING_VER" ]; then
        echo "Kernel ID     : $RUNNING_VER (sha: $RUNNING_SHA)"
    else
        echo "Kernel ID     : <legacy — belum ada ID c40-<ver>-g<sha> di /proc/version>"
    fi
    echo "Installed ver : ${installed:-<belum dicatat>}"
    echo "Pending ver   : ${pending:-<tidak ada>}"
    echo "Verifying ver : ${verifying:-<tidak ada>}"
    echo "Attempts      : ${attempts:-0}/$MAX_ATTEMPTS"
    local auto_reboot
    auto_reboot="$(read_file "$AUTO_REBOOT_TWRP_FILE")"
    [ -z "$auto_reboot" ] && auto_reboot="$DEFAULT_AUTO_REBOOT_TWRP"
    echo "Auto reboot   : $auto_reboot (0=manual TWRP, 1=auto-reboot ORS)"
    echo "Last check    : ${last_check:-<belum pernah>}"
    if is_daemon_pid_alive "$pid"; then
        echo "Daemon        : RUNNING (PID $pid)"
    elif [ -n "$pid" ]; then
        echo "Daemon        : STOPPED (stale PID $pid)"
    else
        echo "Daemon        : STOPPED"
    fi
    echo "Failed list   :"
    if [ -s "$FAILED_FILE" ]; then
        sed 's/^/  - /' "$FAILED_FILE"
    else
        echo "  (kosong)"
    fi

    local gate_label
    if check_gates; then
        gate_label="AMAN"
    else
        gate_label="TUNDA"
    fi
    echo "Battery       : ${BAT_LEVEL}% (charging=$BAT_CHARGING, temp=${BAT_TEMP}/10 C)"
    echo "Gate status   : $gate_label — $GATE_REASON"
    echo "=== 10 Log Terakhir ==="
    if [ -f "$LOG_FILE" ]; then
        tail -n 10 "$LOG_FILE"
    else
        echo "(belum ada log)"
    fi
}

mark_installed_latest() {
    init_dirs
    if ! fetch_latest_release; then
        echo "[ERROR] Gagal mengambil data release terbaru dari GitHub."
        return 1
    fi
    local tag asset_info asset_name version_id
    tag="$(parse_tag_name)"
    asset_info="$(parse_flash_asset)"
    asset_name="$(echo "$asset_info" | cut -d'|' -f1)"
    if [ -z "$tag" ] || [ -z "$asset_name" ]; then
        echo "[ERROR] Gagal parse release terbaru."
        return 1
    fi
    version_id="${tag}:${asset_name}"
    write_file "$INSTALLED_FILE" "$version_id"
    rm -f "$PENDING_FILE" "$VERIFY_FILE" "$ATTEMPTS_FILE"
    log "[MARK] Versi terbaru ditandai sudah terpasang: $version_id"
}

run_daemon() {
    init_dirs

    local old_pid
    if ! mkdir "$LOCK_DIR" 2>/dev/null; then
        old_pid="$(read_file "$PID_FILE")"
        if is_daemon_pid_alive "$old_pid"; then
            echo "[INFO] Daemon sudah berjalan (PID $old_pid)."
            exit 0
        fi
        log "[DAEMON] Lock/PID lama (${old_pid:-kosong}) stale; membersihkan dan mengambil alih."
        rm -f "$PID_FILE"
        rmdir "$LOCK_DIR" 2>/dev/null || true
        if ! mkdir "$LOCK_DIR" 2>/dev/null; then
            echo "[INFO] Daemon lain baru saja mengambil lock. Keluar."
            exit 0
        fi
    fi

    write_file "$PID_FILE" "$$"
    trap 'cleanup_pid' EXIT
    trap 'cleanup_pid; exit 130' INT
    trap 'cleanup_pid; exit 143' TERM

    log "[DAEMON] Dimulai (PID $$)"

    while [ "$(getprop sys.boot_completed)" != "1" ]; do
        sleep 10
    done
    sleep 20

    verify_after_boot

    local screen_off_since=0
    local last_logged_pending=""

    while true; do
        local now up_now last_check elapsed
        now="$(date +%s)"
        last_check="$(read_file "$LAST_CHECK_FILE")"
        [ -z "$last_check" ] && last_check=0
        elapsed=$((now - last_check))

        if [ "$elapsed" -lt 0 ] || [ "$elapsed" -ge "$CHECK_INTERVAL" ]; then
            check_and_download
        fi

        up_now="$(get_uptime_sec)"

        if [ -f "$MODULE_DIR/disable" ]; then
            log "[DAEMON] Modul dinonaktifkan dari manager. Berhenti."
            exit 0
        fi

        if [ -f "$PENDING_FILE" ] && [ -f "$ZIP" ]; then
            local pending_ver auto_reboot
            pending_ver="$(read_file "$PENDING_FILE")"
            auto_reboot="$(read_file "$AUTO_REBOOT_TWRP_FILE")"
            [ -z "$auto_reboot" ] && auto_reboot="$DEFAULT_AUTO_REBOOT_TWRP"

            if [ "$auto_reboot" != "1" ]; then
                screen_off_since=0
                if [ "$pending_ver" != "$last_logged_pending" ]; then
                    log "[READY] Update terverifikasi ($pending_ver) siap di $ZIP. Auto-reboot TWRP dimatikan (default frost); flash manual via TWRP atau aktifkan: echo 1 > $AUTO_REBOOT_TWRP_FILE"
                    last_logged_pending="$pending_ver"
                fi
                sleep 300
                continue
            fi

            if is_screen_off; then
                [ "$screen_off_since" -eq 0 ] && screen_off_since="$up_now"
            else
                screen_off_since=0
            fi

            if check_gates; then
                local off_dur
                off_dur=$((up_now - screen_off_since))
                if [ "$screen_off_since" -gt 0 ] && [ "$off_dur" -ge "$SCREEN_OFF_MIN_SECONDS" ]; then
                    log "[GATE] Semua syarat aman & layar mati selama ${off_dur}s! Menjalankan auto-flash..."
                    execute_flash "auto"
                fi
            fi
            sleep "$GATE_INTERVAL"
        else
            screen_off_since=0
            last_logged_pending=""
            sleep 300
        fi
    done
}

# ==============================================================================
# Entry Point
# ==============================================================================

case "${1:-daemon}" in
    daemon)         run_daemon ;;
    check)          check_and_download ;;
    status)         show_status ;;
    flash-now)      execute_flash "manual" ;;
    mark-installed) mark_installed_latest ;;
    *)
        echo "Penggunaan: $0 {daemon|check|status|flash-now|mark-installed}"
        exit 1
        ;;
esac
