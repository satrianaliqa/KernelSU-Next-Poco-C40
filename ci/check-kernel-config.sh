#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-out/.config}"
if [[ ! -f "${CONFIG}" ]]; then
	echo "Kernel config not found: ${CONFIG}" >&2
	exit 1
fi

required=(
	CONFIG_ARM64=y
	CONFIG_KSU=y
	CONFIG_KSU_MANUAL_HOOK=y
	CONFIG_KSU_DEBUG=y
	CONFIG_KSU_SUSFS_ENABLE_LOG=y
	CONFIG_SHADOW_CALL_STACK=y
	CONFIG_SHADOW_CALL_STACK_VMAP=y
	CONFIG_OVERLAY_FS=y
	CONFIG_TMPFS_XATTR=y
	CONFIG_TMPFS_POSIX_ACL=y
	CONFIG_KSU_SUSFS=y
	CONFIG_KSU_SUSFS_SUS_PATH=y
	CONFIG_KSU_SUSFS_SUS_MOUNT=y
	CONFIG_KSU_SUSFS_SUS_KSTAT=y
	CONFIG_KSU_SUSFS_SPOOF_UNAME=y
	CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
	CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
	CONFIG_KSU_SUSFS_SUS_MAP=y
	CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y
	CONFIG_TCP_CONG_ADVANCED=y
	CONFIG_TCP_CONG_BBR=y
	CONFIG_DEFAULT_BBR=y
	CONFIG_NET_SCHED=y
	CONFIG_NET_SCH_DEFAULT=y
	CONFIG_DEFAULT_FQ=y
	CONFIG_NET_SCH_FQ=y
	CONFIG_NET_SCH_FQ_CODEL=y
	CONFIG_CRYPTO_LZ4HC=y
	CONFIG_LOG_BUF_SHIFT=19
)

forbidden=(
	CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
)

for option in "${required[@]}"; do
	if ! grep -Fxq "${option}" "${CONFIG}"; then
		echo "Required kernel config is missing: ${option}" >&2
		exit 1
	fi
done

for option in "${forbidden[@]}"; do
	if grep -Fxq "${option}" "${CONFIG}"; then
		echo "Forbidden kernel config is enabled: ${option}" >&2
		exit 1
	fi
done

echo "Kernel configuration checks passed (development / debug)."
