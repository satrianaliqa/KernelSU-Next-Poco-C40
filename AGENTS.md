# AGENTS.md — KernelSU-Next-Poco-C40

Comprehensive guide for AI coding agents working on **`satrianaliqa/KernelSU-Next-Poco-C40`**. Read this before making edits, opening PRs, or merging between branches.

---

## 1. Project Identity & Target Hardware
- **Repository**: `https://github.com/satrianaliqa/KernelSU-Next-Poco-C40`
- **Device**: POCO C40 (`frost`, `frost_id`, `frost_global`, `220333QPG`, `220333QPI`, `220333QL`, `frost_{eea,in,ru,tr,tw}`)
- **SoC / Platform**: JLQ JR510 (ARM64)
- **Base Kernel**: `MiCode/Xiaomi_Kernel_OpenSource` branch `frost-r-oss` @ `47cd8bd80c2c910ed35feadf16e41785fd114603` (Linux **5.4.242**)
- **Root Stack**: **KernelSU-Next** (`KernelSU-Next/KernelSU-Next`, pinned commit `e3292239f3b8384cc52bdc6f23995d643271a7ce`, `33313`, **UAPI v5**, Manual Hook) + **SUSFS v2.4.0**
- **Toolchain**: AOSP `clang-r416183b` (Clang 12.0.5 + LLD 12.0.5, `LLVM=1 LLVM_IAS=1`, commit `54220fd601050b350b2af7adc913089ebf0e7aed`)
- **Legacy History**: Old build-kit releases (`r1`–`r11`) are marked as Pre-release and archived at git tag `archive/build-kit-r11`.

---

## 2. Branch Strategy & Release Pipeline

| Branch | Role | Required Config Flags (`configs/ksu-next.fragment`) |
| --- | --- | --- |
| `dev` | Active development, debugging, hardware testing | `CONFIG_KSU_DEBUG=y`<br>`CONFIG_KSU_SUSFS_ENABLE_LOG=y`<br>`# CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS is not set` |
| `main` | Production builds & autonomous GitHub Releases | `# CONFIG_KSU_DEBUG is not set`<br>`# CONFIG_KSU_SUSFS_ENABLE_LOG is not set`<br>`CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y` |

### Rules for Syncing & Releases
1. Always implement fixes and features on **`dev`** first, verify CI passes, and test on real hardware when possible.
2. Never merge `dev`'s debug config flags into `main`.
3. Use `.github/workflows/sync-dev-to-main.yml` (manual `workflow_dispatch`, **`Sync dev → main & Release`**) to merge `dev` → `main` while automatically enforcing `main`'s non-debug config.
4. Pushing to `main` triggers `.github/workflows/kernel-build.yml`, which:
   - Compiles the kernel (`JOBS=4`) and verifies `out/Image.gz` + built-in objects.
   - Packages AnyKernel3 zip (`POCO-C40-KernelSU-Next-<ver>-<sha>-flash.zip`).
   - Fetches official **`KernelSU-Next`** Manager APKs (standard + spoofed).
   - Generates SLSA build provenance attestation (`release-attestation.json`).
   - Publishes a clean SemVer GitHub Release (`v1.0.xxx`) with `SHA256SUMS.txt` and `RELEASE_NOTES.md`.
5. **Version Tagging Rule**: SemVer tags strictly match `^v[0-9]+\.[0-9]+\.[0-9]{3}$` (e.g. `v1.0.000`, `v1.0.001`). Legacy `v3.4.0-legacy-33313-*` tags are intentionally ignored by the version calculator.

---

## 3. Repository Layout & Key Files

| Path | Purpose |
| --- | --- |
| `configs/ksu-next.fragment` | Kernel config overrides (source of truth for `dev` vs `main` flags, BBR/FQ, SUSFS, OverlayFS, LZ4HC) |
| `build_kernel.sh` | Top-level kernel build script (neutral `KBUILD_BUILD_HOST=c40-<ver>-g<sha>`, overridable to `mi-server`) |
| `patches/kernelsu-next-susfs-v2.4.0-compat.patch` | Compatibility patch applied to pinned `KernelSU-Next` at CI/local build time |
| `ci/check-kernel-source.sh` | Pre-build KSU-Next commit pin, SUSFS version, symlink, and manual hook checks |
| `ci/check-kernel-config.sh` | Enforces required/forbidden resolved `.config` options |
| `ci/check-kernel-image.sh` | Verifies compiled `out/Image.gz` (size bounds, gzip magic, `gzip -t`) |
| `ci/build-anykernel.sh` | Packages AnyKernel3 zip (skips `mount_apex` for `frost` TWRP compatibility) |
| `ci/build-updater.sh` | Packages `updater/` into `POCO-C40-Smart-Kernel-Updater.zip` |
| `updater/` | Pure `/system/bin/sh` KernelSU-Next smart auto-updater module (`SHA256SUMS.txt` + TWRP ORS) |
| `anykernel/anykernel.sh` | AnyKernel3 template for POCO C40 (`frost` Header v3 A/B boot install) |
| `.github/workflows/kernel-build.yml` | Main CI build, attestation, and autonomous release workflow |
| `.github/workflows/sync-dev-to-main.yml` | Manual `dev` → `main` merge & release trigger |
| `.github/workflows/daily-upstream-check.yml` | Daily cron (09:00 WIB) checking `KernelSU-Next`, `susfs4ksu`, and `frost-r-oss` |
| `.github/workflows/weekly-code-audit.yml` | Weekly read-only 4-stage AI code audit targeting `dev` |
| `.github/dependabot.yml` | Daily automated PRs for `github-actions` updates |

---

## 4. Critical Engineering Invariants (Do Not Regress!)
1. **Manual Hook Only**: `CONFIG_KSU_MANUAL_HOOK=y` must stay enabled (`KSU_SYSCALL_TABLE_HOOK` fails on JR510).
2. **Stock `5.4.219` Module Compat**: Keep `CONFIG_SHADOW_CALL_STACK=y`, `CONFIG_SHADOW_CALL_STACK_VMAP=y`, `kernel/module.c` vermagic/CRC compat, and do not alter KABI struct layouts used by `vendor_boot` `*.ko` modules (`mali_kbase`, `wlan`, `camera`, `jlq_ion_heaps_dlkm`).
3. **Wi-Fi Auto-Retry**: Keep delayed retry probe in `drivers/soc/qcom/icnss2/` for stock `qca_cld3_wlan.ko`.
4. **TWRP `frost` Safety**: `ci/build-anykernel.sh` must skip `mount_apex` inside AnyKernel3's `update-binary` to avoid TWRP `losetup` hang.
5. **LOOKUP_RCU & SUSFS Safety**: Maintain single `d_inode_rcu()` read and NULL guards in `fs/namei.c`, hot-path gating in `fs/readdir.c`, and single-pass `packages.list` parsing in `fs/susfs.c`.
6. **Build Identity & Stealth**: Keep `KBUILD_BUILD_USER` / `KBUILD_BUILD_HOST` free of root/KSU/SUSFS keywords. Users needing strict stock banner can build with `KBUILD_BUILD_HOST=mi-server ./build_kernel.sh`.
