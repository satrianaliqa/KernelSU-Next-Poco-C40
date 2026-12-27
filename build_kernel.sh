#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-${ROOT_DIR}/toolchain/clang-r416183b}"
OUT_DIR="${OUT_DIR:-${ROOT_DIR}/out}"
JOBS="${JOBS:-$(nproc)}"

KSU_DIR="${ROOT_DIR}/KernelSU-Next"
CONFIG_FRAGMENT="${ROOT_DIR}/configs/ksu-next.fragment"

if [[ ! -x "${TOOLCHAIN_DIR}/bin/clang" ]] || [[ ! -x "${TOOLCHAIN_DIR}/bin/ld.lld" ]]; then
	echo "Required AOSP clang-r416183b toolchain not found at: ${TOOLCHAIN_DIR}" >&2
	echo "See README.md ('Building from Source') to install clang-r416183b." >&2
	exit 1
fi

if [[ ! -d "${KSU_DIR}/kernel" ]] || [[ ! -L "${ROOT_DIR}/drivers/kernelsu" ]]; then
	echo "KernelSU-Next source or drivers/kernelsu symlink is missing." >&2
	echo "Run the setup commands in README.md before running ./build_kernel.sh." >&2
	exit 1
fi

if [[ ! -f "${CONFIG_FRAGMENT}" ]]; then
	echo "Kernel config fragment is missing: ${CONFIG_FRAGMENT}" >&2
	exit 1
fi

bash "${ROOT_DIR}/ci/check-kernel-source.sh"

mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"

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

# Embed neutral version + commit SHA into /proc/version (KBUILD_BUILD_HOST)
# without altering UTS_RELEASE / vermagic or leaking root/KSU keywords.
# Override with KBUILD_BUILD_HOST=mi-server if strict stock banner is preferred.
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-builder}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-c40-${APP_VER}-g${SHORT_SHA}}"

echo "Kernel build identity: ${KBUILD_BUILD_USER}@${KBUILD_BUILD_HOST}"

export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

MAKE_ARGS=(
	-C "${ROOT_DIR}"
	O="${OUT_DIR}"
	ARCH=arm64
	CROSS_COMPILE=aarch64-linux-gnu-
	CC=clang
	LD=ld.lld
	AR=llvm-ar
	NM=llvm-nm
	OBJCOPY=llvm-objcopy
	OBJDUMP=llvm-objdump
	STRIP=llvm-strip
	LLVM=1
	LLVM_IAS=1
	KCFLAGS="-Wno-error -Wno-strict-prototypes -Wno-vla-extension"
)

echo "[1/3] Configuring kernel (gki_defconfig + jr510_JGKI + ksu-next.fragment)..."
make "${MAKE_ARGS[@]}" gki_defconfig
(
	cd "${ROOT_DIR}"
	ARCH=arm64 "${ROOT_DIR}/scripts/kconfig/merge_config.sh" -m -O "${OUT_DIR}" \
		"${OUT_DIR}/.config" \
		arch/arm64/configs/vendor/jr510_JGKI.config \
		arch/arm64/configs/vendor/jr510_JGKI-perfuser.config \
		"${CONFIG_FRAGMENT}"
)
make "${MAKE_ARGS[@]}" olddefconfig

echo "[2/3] Checking resolved kernel configuration..."
bash "${ROOT_DIR}/ci/check-kernel-config.sh" "${OUT_DIR}/.config"

echo "[3/3] Compiling Image.gz (-j${JOBS})..."
make -j"${JOBS}" "${MAKE_ARGS[@]}" Image.gz

IMAGE="${OUT_DIR}/arch/arm64/boot/Image.gz"
if [[ ! -s "${IMAGE}" ]]; then
	echo "Kernel build did not produce ${IMAGE}" >&2
	exit 1
fi

cp -f "${IMAGE}" "${OUT_DIR}/Image.gz"
bash "${ROOT_DIR}/ci/check-kernel-image.sh" "${OUT_DIR}/Image.gz"
echo "Build succeeded: ${OUT_DIR}/Image.gz"
