# POCO C40 Smart Kernel Auto-Updater (KernelSU-Next Module)

Modul pure `/system/bin/sh` untuk auto-update custom kernel **POCO C40 (`frost`)** dari GitHub Releases (`satrianaliqa/KernelSU-Next-Poco-C40`).

Diadaptasi dari `A20s-Smart-Kernel-Updater` dengan peningkatan **verifikasi SHA-256 otomatis** (`SHA256SUMS.txt`), validasi perangkat `frost`, dan informasi slot A/B (`boot_a`/`boot_b`).

- **100% di `/data/adb/`** — tidak menyentuh internal storage user (`/sdcard`).
- **Tersinkron dengan KernelSU-Next Manager** — bisa langsung **Enable / Disable / Uninstall**.
- **Tanpa Termux, Python, atau `jq`**.

---

## Cara Kerja

1. **Daily Checker (tiap 24 jam)**: Cek GitHub Releases API → pilih `POCO-C40-*-flash.zip` terbaru → bandingkan dengan:
   - `installed_version` lokal, **DAN**
   - Identitas kernel aktif di `/proc/version` (`builder@c40-<ver>-g<sha>`). Saat fresh install pada versi terbaru, modul otomatis mengenali & **Skip**.
   - Saat ada versi baru: download ke `update.zip.part`, cek **ukuran byte**, **SHA-256** (`SHA256SUMS.txt`), dan **`unzip -tq`**, lalu rename atomic ke `update.zip`.
2. **Smart Gatekeeper**: Baru auto-flash jika **semua** syarat terpenuhi:
   - Perangkat adalah `frost*` / `220333*`
   - Layar mati terus-menerus `>= 20 menit` (`Display Power: state=OFF`)
   - Tidak ada panggilan telepon aktif (`mCallState=0`)
   - Tidak ada media/audio aktif (`AudioPlaybackConfiguration` `state:started`)
   - Baterai `>= 50%` (atau `>= 30%` saat charging)
   - Suhu baterai `< 38.0°C`
   - Percobaan `< 2x` per versi
3. **TWRP OpenRecoveryScript**: Menulis `/cache/recovery/openrecoveryscript` (`install`, `cmd mv ... .done`, `cmd sync`, `cmd sleep 3`, `reboot system`) → `reboot recovery`.
4. **Post-Boot Verification**: Setelah Android boot normal kembali, `verifying_version` otomatis dipindahkan ke `installed_version`.

> [!NOTE]
> Pada real hardware POCO C40 (`frost`, A/B dengan `/cache -> /data/cache`), TWRP 3.7.0 berhasil auto-decrypt `/data`, namun **tidak otomatis mengeksekusi** `/cache/recovery/openrecoveryscript` maupun `/data/recovery/openrecoveryscript` saat `reboot recovery` (karena `recovery.fstab` A/B tidak memiliki partisi `/cache`). Gunakan `check` untuk download + verifikasi SHA-256 otomatis, lalu flash zip di `/data/adb/kernel-updater/update.zip` lewat TWRP (`Install` atau `adb shell twrp install /data/adb/kernel-updater/update.zip`).

---

## Perintah Manual (via ADB / SSH / Root Shell)

```sh
# Cek status lengkap (versi aktif, slot A/B, gatekeeper, baterai, log)
su -c "/data/adb/modules/pococ40-kernel-updater/kernel-auto-update.sh status"

# Paksa cek & download update sekarang
su -c "/data/adb/modules/pococ40-kernel-updater/kernel-auto-update.sh check"

# Tandai release terbaru saat ini sebagai sudah terpasang
su -c "/data/adb/modules/pococ40-kernel-updater/kernel-auto-update.sh mark-installed"

# Lewati gatekeeper & flash sekarang juga
su -c "/data/adb/modules/pococ40-kernel-updater/kernel-auto-update.sh flash-now"
```
