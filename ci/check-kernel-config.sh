#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRAGMENT="${ROOT_DIR}/configs/ksu-next.fragment"
CONFIG="${1:-out/.config}"
if [[ ! -f "${CONFIG}" ]]; then
	echo "Kernel config not found: ${CONFIG}" >&2
	exit 1
fi
if [[ ! -f "${FRAGMENT}" ]]; then
	echo "Kernel config fragment not found: ${FRAGMENT}" >&2
	exit 1
fi

if grep -Fxq "CONFIG_KSU_DEBUG=y" "${FRAGMENT}"; then
	MODE="dev"
else
	MODE="prod"
fi

required=(
	CONFIG_ARM64=y
	CONFIG_KSU=y
	CONFIG_KSU_MANUAL_HOOK=y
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
	CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
	CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
	CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
	CONFIG_KSU_SUSFS_SUS_MAP=y
	CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y
	CONFIG_TCP_CONG_ADVANCED=y
	CONFIG_TCP_CONG_BBR=y
	CONFIG_DEFAULT_BBR=y
	'CONFIG_DEFAULT_TCP_CONG="bbr"'
	CONFIG_NET_SCHED=y
	CONFIG_NET_SCH_DEFAULT=y
	CONFIG_DEFAULT_FQ=y
	'CONFIG_DEFAULT_NET_SCH="fq"'
	CONFIG_NET_SCH_FQ=y
	CONFIG_NET_SCH_FQ_CODEL=y
	CONFIG_CRYPTO_LZ4HC=y
	CONFIG_SECURITY_SELINUX=y
	CONFIG_SECCOMP=y
	CONFIG_MODULES=y
	CONFIG_MODVERSIONS=y
	CONFIG_ZRAM=y
	CONFIG_ZRAM_WRITEBACK=y
	CONFIG_ICNSS2=y
	CONFIG_LOG_BUF_SHIFT=19
	# Required by Android 11 VINTF compatibility_matrix.5.xml (DISALLOW_CONFIG_IKHEADERS_IS_N)
	CONFIG_IKHEADERS=y
)

forbidden=()

if [[ "${MODE}" == "dev" ]]; then
	required+=(
		CONFIG_KSU_DEBUG=y
		CONFIG_KSU_SUSFS_ENABLE_LOG=y
	)
	forbidden+=(
		CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
	)
	MODE_LABEL="development / debug"
else
	required+=(
		CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
	)
	forbidden+=(
		CONFIG_KSU_DEBUG=y
		CONFIG_KSU_SUSFS_ENABLE_LOG=y
	)
	MODE_LABEL="production / non-debug"
fi

for option in "${required[@]}"; do
	if ! grep -Fxq "${option}" "${CONFIG}"; then
		echo "Required kernel config is missing (${MODE}): ${option}" >&2
		exit 1
	fi
done

for option in "${forbidden[@]}"; do
	if grep -Fxq "${option}" "${CONFIG}"; then
		echo "Forbidden kernel config is enabled (${MODE}): ${option}" >&2
		exit 1
	fi
done

echo "Kernel configuration checks passed (${MODE_LABEL})."
