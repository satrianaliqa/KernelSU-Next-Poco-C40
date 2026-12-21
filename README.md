# POCO C40 (`frost`) — KernelSU-Next (Linux 5.4.242)

[![Kernel Version](https://img.shields.io/badge/Kernel-5.4.242-blue.svg)](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/tree/frost-r-oss)
[![KernelSU-Next](https://img.shields.io/badge/KernelSU--Next-v3.4.0--legacy%20(33313)-success.svg)](https://github.com/KernelSU-Next/KernelSU-Next)
[![SUSFS](https://img.shields.io/badge/SUSFS-v2.4.0-purple.svg)](https://gitlab.com/simonpunk/susfs4ksu)
[![SELinux](https://img.shields.io/badge/SELinux-Enforcing-brightgreen.svg)]()
[![Device](https://img.shields.io/badge/Device-POCO%20C40%20(frost)-orange.svg)]()

Full Linux **5.4.242** kernel source tree untuk **POCO C40 (`frost` / JLQ JR510, ARM64)** dengan built-in **KernelSU-Next (Manual Hook, UAPI v5)**, **SUSFS v2.4.0**, kompatibilitas modul vendor stock `5.4.219`, serta CI/CD rilis otomatis bergaya [ReSukiSU-BakaSU-Samsung-A20s](https://github.com/satrianaliqa/ReSukiSU-BakaSU-Samsung-A20s).

> [!NOTE]
> Rilis lama format build-kit (`r1`–`r11`) tetap disimpan sebagai **Pre-release** dan diarsipkan di git tag `archive/build-kit-r11`. Mulai `v1.0.000`, repo ini menggunakan **full kernel source tree**, SemVer 3-digit (`v1.0.xxx`), serta alur branch `dev` → `main`.

---

## 📱 Supported Devices

| Device | Codename / Model | SoC | Target OS |
| --- | --- | --- | --- |
| **POCO C40** (Global / ID / Regional) | `frost`, `frost_id`, `frost_global`, `frost_eea`, `frost_in`, `frost_ru`, `frost_tr`, `frost_tw` | JLQ JR510 (`aarch64`) | Android 11 (MIUI) & Custom ROMs/GSIs |
| **POCO C40** (Model Numbers) | `220333QPG`, `220333QPI`, `220333QL` | JLQ JR510 (`aarch64`) | Android 11 (MIUI) & Custom ROMs/GSIs |

---

## ✨ Key Features

| Komponen | Detail |
| --- | --- |
| **Base Kernel** | `MiCode/Xiaomi_Kernel_OpenSource` branch `frost-r-oss` @ `47cd8bd8` (`Linux 5.4.242`) |
| **Toolchain** | AOSP `clang-r416183b` (Clang 12.0.5 + LLD 12.0.5, `LLVM=1 LLVM_IAS=1`) |
| **Root Solution** | `KernelSU-Next` commit `e3292239` (`33313`, **UAPI v5**, `CONFIG_KSU_MANUAL_HOOK=y`) |
| **Root Hiding** | **SUSFS v2.4.0** (`SUS_PATH`, `SUS_MOUNT`, `SUS_KSTAT`, `SPOOF_UNAME`, `SPOOF_CMDLINE_OR_BOOTCONFIG`, `HIDE_KSU_SUSFS_SYMBOLS`, `OPEN_REDIRECT`, `SUS_MAP`, `PRIORITY_UID_FILTER`) |
| **Vendor Compat** | `CONFIG_SHADOW_CALL_STACK=y` + `vermagic`/CRC compat agar modul prebuilt `5.4.219` (`mali_kbase`, `wlan`, `camera`, dll.) tetap termuat |
| **Wi-Fi Fix** | Delayed auto-retry probe pada `drivers/soc/qcom/icnss2/` untuk `qca_cld3_wlan.ko` |
| **Metamodule** | `CONFIG_OVERLAY_FS=y`, `CONFIG_TMPFS_XATTR=y`, `CONFIG_TMPFS_POSIX_ACL=y` |
| **Network & ZRAM** | Default **TCP BBR** + **FQ** qdisc pacing (`CONFIG_NET_SCH_DEFAULT=y`, `CONFIG_DEFAULT_FQ=y`), `CONFIG_CRYPTO_LZ4HC=y` |
| **Stability** | 25+ fix stabilitas/concurrency/leak pada `drivers/soc/jlq/`, fix race `LOOKUP_RCU` & optimasi hot-path `readdir`/`packages.list` |
| **Production Logging** | `CONFIG_KSU_DEBUG=n` & `CONFIG_KSU_SUSFS_ENABLE_LOG=n` di branch `main` (bebas spam `dmesg`) |

---

## 📦 Downloads & Releases

Setiap rilis di halaman [Releases](../../releases) dibuat otomatis oleh GitHub Actions dari branch `main` dan berisi:
- **`POCO-C40-KernelSU-Next-<ver>-<sha>-flash.zip`** — AnyKernel3 flashable zip *(direkomendasikan)*
- **`Image.gz`** — Raw compressed kernel image untuk repack manual via `magiskboot`
- **`POCO-C40-Smart-Kernel-Updater.zip`** — Modul KernelSU-Next auto-updater pintar (cek harian + SHA-256 + gatekeeper + TWRP OpenRecoveryScript, deteksi otomatis `/proc/version`)
- **`KernelSU_Next_*_release.apk`** — Official Manager APK (standard)
- **`KernelSU_Next_*-spoofed_*-release.apk`** — Official Manager APK (spoofed package name)
- **`SHA256SUMS.txt`** — Checksum SHA-256 semua asset
- **`release-attestation.json`** — SLSA build provenance attestation (`gh attestation verify`)

---

## 🚀 Installation Guide

> [!WARNING]
> **Selalu backup partisi `boot` Anda terlebih dahulu!**
> Boot image POCO C40 menggunakan Android Boot Header v3. **Jangan** gunakan `fastboot boot` karena tidak didukung bootloader JR510.

### Cara 1: TWRP + AnyKernel3 (Direkomendasikan)
1. Unduh **`POCO-C40-KernelSU-Next-<ver>-<sha>-flash.zip`** dari halaman [Releases](../../releases).
2. Reboot ke **TWRP** → **Backup** partisi `Boot`.
3. Pilih **Install** → pilih zip → swipe untuk flash.
   - Installer otomatis mengganti `Image.gz` pada slot aktif tanpa menyentuh ramdisk & sudah melewati `mount_apex` agar tidak hang di TWRP `frost`.
4. **Reboot System**.
5. Install **KernelSU-Next Manager APK** (standard atau spoofed) dari release yang sama.

### Cara 2: Manual via `magiskboot`
```bash
# Backup boot aktif (sesuaikan boot_a / boot_b)
adb shell "dd if=/dev/block/by-name/boot_a of=/tmp/boot_orig.img bs=4096"
adb pull /tmp/boot_orig.img ./boot_backup.img

# Repack Image.gz & flash
adb push Image.gz /tmp/Image.gz
adb shell "
  mkdir -p /tmp/repack && cd /tmp/repack &&
  magiskboot unpack /tmp/boot_orig.img &&
  cp /tmp/Image.gz kernel &&
  magiskboot repack /tmp/boot_orig.img new_boot.img &&
  dd if=new_boot.img of=/dev/block/by-name/boot_a bs=4096 &&
  sync
"
adb reboot
```

---

## 🛠️ Building from Source

### Requirements
- Linux (Ubuntu 22.04 / Debian 12 / WSL2)
- Paket: `bc bison build-essential cpio curl flex git jq libelf-dev libssl-dev python-is-python3 python3 shellcheck tar unzip xz-utils zip zlib1g-dev`
- Toolchain: AOSP `clang-r416183b` di `toolchain/clang-r416183b`

### Build Steps
```bash
# 1. Clone repo (pilih dev atau main)
git clone https://github.com/satrianaliqa/KernelSU-Next-Poco-C40.git -b main
cd KernelSU-Next-Poco-C40

# 2. Clone pinned AOSP clang-r416183b
mkdir -p toolchain
git init toolchain/clang-r416183b
git -C toolchain/clang-r416183b remote add origin \
  https://github.com/LineageOS/android_prebuilts_clang_kernel_linux-x86_clang-r416183b.git
git -C toolchain/clang-r416183b fetch --depth=1 origin 54220fd601050b350b2af7adc913089ebf0e7aed
git -C toolchain/clang-r416183b checkout --detach 54220fd601050b350b2af7adc913089ebf0e7aed

# 3. Siapkan pinned KernelSU-Next & SUSFS v2.4.0 compat patch
git init KernelSU-Next
git -C KernelSU-Next remote add origin https://github.com/KernelSU-Next/KernelSU-Next.git
git -C KernelSU-Next fetch --depth=1 origin e3292239f3b8384cc52bdc6f23995d643271a7ce
git -C KernelSU-Next checkout --detach e3292239f3b8384cc52bdc6f23995d643271a7ce
git -C KernelSU-Next apply patches/kernelsu-next-susfs-v2.4.0-compat.patch
ln -sfn ../KernelSU-Next/kernel drivers/kernelsu

# 4. Compile & verifikasi
JOBS=$(nproc) ./build_kernel.sh

# 5. (Opsional) Build flashable AnyKernel3 zip
bash ci/build-anykernel.sh out/Image.gz out/.config out
```

> [!TIP]
> Secara default `build_kernel.sh` menyematkan identitas netral `builder@c40-<ver>-g<sha>` di `/proc/version` (tanpa keyword root/KSU). Jika ingin banner stock persis `mi-server`, jalankan:
> `KBUILD_BUILD_HOST=mi-server ./build_kernel.sh`

---

## 🔀 Branch Workflow & CI/CD

| Branch | Fungsi | Flags (`configs/ksu-next.fragment`) |
| --- | --- | --- |
| **`dev`** | Development, bug fix driver/C/H, hardware test | `CONFIG_KSU_DEBUG=y`, `CONFIG_KSU_SUSFS_ENABLE_LOG=y` |
| **`main`** | Production & autonomous GitHub Releases | Non-debug, logging mati, `HIDE_KSU_SUSFS_SYMBOLS=y` |

- **`kernel-build.yml`**: Lint (`sh -n`, `bash -n`, `shellcheck`), pin check, config check, build, image check, AnyKernel3 zip, artifact upload, dan autonomous release di `main` (beserta APK Manager & SLSA attestation).
- **`sync-dev-to-main.yml`**: Workflow manual untuk merge `dev` → `main` (termasuk opsi `dry_run`) sambil mengunci flag non-debug `main`.
- **`daily-upstream-check.yml`**: Cek otomatis setiap hari (09:00 WIB) untuk update `KernelSU-Next`, `susfs4ksu`, dan `frost-r-oss`.
- **`weekly-code-audit.yml`**: Audit AI read-only 4-stage setiap Senin (09:00 WIB) ke branch `dev`.
- **`dependabot.yml`**: Update harian otomatis untuk `github-actions`.

---

## ❓ Troubleshooting & FAQ

- **Q: `adb shell su` tidak langsung jalan?**  
  **A:** Pada build production (`main`), `CONFIG_KSU_DEBUG=n` sehingga Shell tidak otomatis diberi akses root. Buka **KernelSU-Next Manager → Superuser** dan aktifkan toggle **Shell (UID 2000)**.
- **Q: TWRP hang saat flash AnyKernel3?**  
  **A:** Pastikan memakai zip rilis dari repo ini (`ci/build-anykernel.sh` otomatis men-skip `mount_apex` untuk mencegah hang `losetup` di `frost`).
- **Q: Wi-Fi tidak menyala setelah boot?**  
  **A:** Kernel sudah memuat patch `icnss2` auto-retry probe untuk `qca_cld3_wlan.ko`. Pastikan Anda menggunakan ROM/vendor yang sesuai (`5.4.219` stock-based).

---

## 📜 Credits & License

- [MiCode/Xiaomi_Kernel_OpenSource (`frost-r-oss`)](https://github.com/MiCode/Xiaomi_Kernel_OpenSource/tree/frost-r-oss)
- [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next)
- [susfs4ksu](https://gitlab.com/simonpunk/susfs4ksu)
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3) by **osm0sis**
- Struktur CI/CD & engineering diadaptasi dari [satrianaliqa/ReSukiSU-BakaSU-Samsung-A20s](https://github.com/satrianaliqa/ReSukiSU-BakaSU-Samsung-A20s)

Lisensi mengikuti kernel Linux ([GPL-2.0](COPYING)).
