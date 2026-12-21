# GitHub Copilot Instructions — KernelSU-Next-Poco-C40

This repository maintains a custom Linux **5.4.242** (ARM64, **JLQ JR510**) kernel source tree for **POCO C40 (`frost`)** with **KernelSU-Next (Manual Hook, UAPI v5)** and **SUSFS v2.4.0**.

## Branch Strategy
- **`dev`**: active development & hardware testing branch with debug enabled (`CONFIG_KSU_DEBUG=y`, `CONFIG_KSU_SUSFS_ENABLE_LOG=y`, `# CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS is not set`).
- **`main`**: production release branch with debug disabled (`# CONFIG_KSU_DEBUG is not set`, `# CONFIG_KSU_SUSFS_ENABLE_LOG is not set`, `CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y`).
- Never merge `dev` debug config options directly into `main`. Use `.github/workflows/sync-dev-to-main.yml` for syncing `dev` → `main`.

## Key Files
- Config fragment: `configs/ksu-next.fragment` (source of truth for `dev` vs `main` debug flags and feature defaults)
- Build script: `build_kernel.sh`
- KernelSU-Next compat patch: `patches/kernelsu-next-susfs-v2.4.0-compat.patch`
- CI build & release: `.github/workflows/kernel-build.yml` (pins `KernelSU-Next` commit & `clang-r416183b`)
- Verification & packaging guards: `ci/check-kernel-source.sh`, `ci/check-kernel-config.sh`, `ci/check-kernel-image.sh`, `ci/build-anykernel.sh`
- AnyKernel3 installer: `anykernel/anykernel.sh`

## Safety & Conventions
- Keep all shell scripts POSIX-compliant (`sh -n`) or Bash-compliant (`bash -n` + `shellcheck`).
- Always keep `CONFIG_KSU_MANUAL_HOOK=y` (syscall table hook fails on JLQ JR510).
- Preserve `CONFIG_SHADOW_CALL_STACK=y`, `CONFIG_SHADOW_CALL_STACK_VMAP=y`, and `kernel/module.c` vermagic/CRC compat so stock `5.4.219` `vendor_boot` `*.ko` modules continue to load cleanly.
- Do not change KABI struct layouts used by prebuilt `5.4.219` vendor modules.
- Preserve `mount_apex` skip in `ci/build-anykernel.sh` (avoids TWRP `losetup` hang on `frost`).
- Preserve `CONFIG_DEFAULT_BBR=y`, `CONFIG_NET_SCH_DEFAULT=y`, `CONFIG_DEFAULT_FQ=y`, and `CONFIG_CRYPTO_LZ4HC=y`.
- Do not commit toolchains, `KernelSU-Next/`, build outputs (`out/`, `*.img`, `*.zip`), or per-device identifiers.
- Open pull requests targeting **`dev`** unless fixing a critical CI/release issue on `main`.
