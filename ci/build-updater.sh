#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-${ROOT_DIR}/out}"
mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"
UPDATER_DIR="${ROOT_DIR}/updater"
ZIP_NAME="POCO-C40-Smart-Kernel-Updater.zip"
ZIP_PATH="${OUT_DIR}/${ZIP_NAME}"

required_files=(
	module.prop
	customize.sh
	service.sh
	uninstall.sh
	kernel-auto-update.sh
	README.md
)

for f in "${required_files[@]}"; do
	if [[ ! -s "${UPDATER_DIR}/${f}" ]]; then
		echo "Missing required updater file: updater/${f}" >&2
		exit 1
	fi
done

sh -n "${UPDATER_DIR}/customize.sh" "${UPDATER_DIR}/service.sh" \
	"${UPDATER_DIR}/uninstall.sh" "${UPDATER_DIR}/kernel-auto-update.sh"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

for f in "${required_files[@]}"; do
	cp -f "${UPDATER_DIR}/${f}" "${WORK_DIR}/${f}"
done
chmod 755 "${WORK_DIR}/customize.sh" "${WORK_DIR}/service.sh" \
	"${WORK_DIR}/uninstall.sh" "${WORK_DIR}/kernel-auto-update.sh"

rm -f "${ZIP_PATH}"
(cd "${WORK_DIR}" && zip -r9 "${ZIP_PATH}" "${required_files[@]}")

unzip -t "${ZIP_PATH}" >/dev/null
for f in "${required_files[@]}"; do
	if ! unzip -l "${ZIP_PATH}" "${f}" >/dev/null; then
		echo "Missing required entry in updater zip: ${f}" >&2
		exit 1
	fi
done

echo "Built updater zip: ${ZIP_PATH} ($(stat -c '%s' "${ZIP_PATH}") bytes)"
