#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KSU_DIR="${ROOT_DIR}/KernelSU-Next"
KSU_COMMIT="aff55cb161b41be6668079b32db9b8609c7640fa"

if [[ ! -d "${KSU_DIR}/.git" ]]; then
	echo "KernelSU-Next git checkout not found at ${KSU_DIR}." >&2
	exit 1
fi

actual_commit="$(git -C "${KSU_DIR}" rev-parse HEAD)"
if [[ "${actual_commit}" != "${KSU_COMMIT}" ]]; then
	echo "KernelSU-Next is not pinned to tested commit ${KSU_COMMIT} (got ${actual_commit})." >&2
	exit 1
fi

if ! grep -Fxq '#define SUSFS_VERSION "v2.4.0"' \
	"${ROOT_DIR}/include/linux/susfs.h"; then
	echo "Expected SUSFS v2.4.0 header not found in include/linux/susfs.h." >&2
	exit 1
fi

if [[ ! -L "${ROOT_DIR}/drivers/kernelsu" ]] || \
	[[ "$(readlink "${ROOT_DIR}/drivers/kernelsu")" != "../KernelSU-Next/kernel" ]]; then
	echo "drivers/kernelsu symlink does not point to ../KernelSU-Next/kernel." >&2
	exit 1
fi

if ! grep -rq 'CONFIG_KSU_SUSFS' "${KSU_DIR}/kernel/"; then
	echo "KernelSU-Next SUSFS v2.4.0 compat patch appears missing (no CONFIG_KSU_SUSFS references)." >&2
	exit 1
fi

PATCH_FILE="${ROOT_DIR}/patches/kernelsu-next-susfs-v2.4.0-compat.patch"
if [[ ! -s "${PATCH_FILE}" ]] || ! git -C "${KSU_DIR}" apply --reverse --check "${PATCH_FILE}"; then
	echo "KernelSU-Next SUSFS v2.4.0 compat patch is not cleanly applied." >&2
	exit 1
fi

required_hooks=(
	"kernel/reboot.c:ksu_handle_sys_reboot"
	"fs/exec.c:ksu_handle_execveat"
	"fs/open.c:ksu_handle_faccessat"
	"fs/stat.c:ksu_handle_stat"
	"fs/read_write.c:ksu_handle_sys_read"
	"security/selinux/avc.c:ksu_handle_slow_avc_audit"
	"fs/namei.c:susfs_is_inode_sus_path"
	"fs/proc/version.c:susfs_spoof_uname"
)

for entry in "${required_hooks[@]}"; do
	file="${entry%%:*}"
	symbol="${entry#*:}"
	if ! grep -q "${symbol}" "${ROOT_DIR}/${file}"; then
		echo "Missing required kernel hook '${symbol}' in ${file}." >&2
		exit 1
	fi
done

echo "KernelSU-Next pin, SUSFS v2.4.0 patch, symlink, and manual hook checks passed."
