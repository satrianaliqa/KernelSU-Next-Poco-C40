#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${1:-${ROOT_DIR}/out/Image.gz}"
CONFIG="${2:-${ROOT_DIR}/out/.config}"
OUT_DIR="${3:-${ROOT_DIR}/out}"
mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"
AK3_COMMIT="41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1"

bash "${ROOT_DIR}/ci/check-kernel-image.sh" "${IMAGE}"

if [[ ! -f "${ROOT_DIR}/anykernel/anykernel.sh" ]]; then
	echo "AnyKernel3 template is missing: anykernel/anykernel.sh" >&2
	exit 1
fi

SUSFS_VER="$(grep -E '^#define SUSFS_VERSION ' "${ROOT_DIR}/include/linux/susfs.h" | cut -d'"' -f2 || true)"
SUSFS_VER="${SUSFS_VER:-unknown}"

KSU_FLAVOR="${KSU_FLAVOR:-KernelSU-Next}"
KSU_LABEL="${KSU_LABEL:-KernelSU-Next v3.4.2-legacy}"

DEBUG_SUFFIX=""
DEBUG_LABEL=""
if [[ -f "${CONFIG}" ]] && grep -Fxq "CONFIG_KSU_DEBUG=y" "${CONFIG}"; then
	DEBUG_SUFFIX="-debug"
	DEBUG_LABEL=" [DEBUG]"
fi

SHORT_SHA="$(git -C "${ROOT_DIR}" rev-parse --short=8 HEAD 2>/dev/null || echo "local")"
if [[ -n "${RELEASE_VERSION:-}" ]]; then
	APP_VER="${RELEASE_VERSION#v}"
else
	LATEST_TAG="$(git -C "${ROOT_DIR}" tag -l 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname \
		| grep -E '^v[0-9]+\.[0-9]+\.[0-9]{3,}$' | head -n 1 || true)"
	APP_VER="${LATEST_TAG#v}"
	APP_VER="${APP_VER:-1.0.000}"
fi
if [[ "${APP_VER}" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
	APP_VER="$(printf '%d.%d.%03d' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$((10#${BASH_REMATCH[3]}))")"
fi

KERNEL_STRING="${KSU_LABEL} + SUSFS ${SUSFS_VER}${DEBUG_LABEL} (POCO C40 / frost)"
if [[ "${KERNEL_STRING}" == *"'"* ]]; then
	echo "KERNEL_STRING must not contain single quotes: ${KERNEL_STRING}" >&2
	exit 1
fi
ZIP_NAME="POCO-C40-${KSU_FLAVOR}-${APP_VER}${DEBUG_SUFFIX}-${SHORT_SHA}-flash.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

git clone --filter=blob:none --no-checkout \
	https://github.com/osm0sis/AnyKernel3.git "${WORK_DIR}/ak3"
git -C "${WORK_DIR}/ak3" checkout --detach "${AK3_COMMIT}"

# Skip mount_apex to prevent TWRP losetup hang on POCO C40 (frost / JR510)
UPDATE_BINARY="${WORK_DIR}/ak3/META-INF/com/google/android/update-binary"
sed -i 's/^[[:space:]]*mount_apex;$/    : # mount_apex skipped (avoids TWRP losetup hang on frost)/' \
	"${UPDATE_BINARY}"
if grep -Eq '^[[:space:]]*mount_apex;' "${UPDATE_BINARY}"; then
	echo "Failed to disable mount_apex in AnyKernel3 update-binary." >&2
	exit 1
fi
if ! grep -q 'mount_apex skipped' "${UPDATE_BINARY}"; then
	echo "Expected mount_apex skip marker not found in AnyKernel3 update-binary." >&2
	exit 1
fi

rm -rf "${WORK_DIR}/ak3/.git" "${WORK_DIR}/ak3/README.md" "${WORK_DIR}/ak3/LICENSE" \
	"${WORK_DIR}/ak3/.github" "${WORK_DIR}/ak3/modules" "${WORK_DIR}/ak3/patch" \
	"${WORK_DIR}/ak3/ramdisk" "${WORK_DIR}/ak3/Image.gz"

cp -f "${IMAGE}" "${WORK_DIR}/ak3/Image.gz"
awk -v repl="${KERNEL_STRING}" '{
	token = "__KERNEL_STRING__"
	while ((pos = index($0, token)) > 0) {
		$0 = substr($0, 1, pos - 1) repl substr($0, pos + length(token))
	}
	print
}' "${ROOT_DIR}/anykernel/anykernel.sh" > "${WORK_DIR}/ak3/anykernel.sh"
chmod 755 "${WORK_DIR}/ak3/anykernel.sh"
sh -n "${WORK_DIR}/ak3/anykernel.sh"

rm -f "${ZIP_PATH}"
(cd "${WORK_DIR}/ak3" && zip -r9 "${ZIP_PATH}" . -x '*.git*')

unzip -t "${ZIP_PATH}" >/dev/null
for entry in anykernel.sh Image.gz tools/ak3-core.sh tools/busybox tools/magiskboot META-INF/com/google/android/update-binary; do
	if ! unzip -l "${ZIP_PATH}" "${entry}" >/dev/null; then
		echo "Missing required entry in AnyKernel3 zip: ${entry}" >&2
		exit 1
	fi
done

if unzip -p "${ZIP_PATH}" anykernel.sh | grep -q '__KERNEL_STRING__'; then
	echo "Unsubstituted __KERNEL_STRING__ placeholder in packaged anykernel.sh" >&2
	exit 1
fi

echo "Built AnyKernel3 zip: ${ZIP_PATH} ($(stat -c '%s' "${ZIP_PATH}") bytes)"
echo "Kernel string: ${KERNEL_STRING}"
