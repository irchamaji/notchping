#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/Config/Version.xcconfig"
VERSION="$(awk -F= '/^MARKETING_VERSION/ { gsub(/[[:space:]]/, "", $2); print $2 }' "${VERSION_FILE}")"
TAG="v${VERSION}"

if [[ -n "$(git -C "${ROOT_DIR}" status --porcelain)" ]]; then
  echo "Error: working tree has uncommitted changes. Commit first." >&2
  exit 1
fi

"${ROOT_DIR}/scripts/build-release.sh"

git -C "${ROOT_DIR}" tag -a "${TAG}" -m "Release ${TAG}"
git -C "${ROOT_DIR}" push origin main
git -C "${ROOT_DIR}" push origin "${TAG}"

ASSETS=(
  "${ROOT_DIR}/dist/NotchPing-${VERSION}.dmg"
  "${ROOT_DIR}/dist/NotchPing-${VERSION}.dmg.sha256"
)

if [[ -f "${ROOT_DIR}/dist/appcast.xml" ]]; then
  ASSETS+=("${ROOT_DIR}/dist/appcast.xml")
fi

gh release create "${TAG}" "${ASSETS[@]}" \
  --title "NotchPing ${TAG}" \
  --generate-notes

echo "==> Published GitHub Release ${TAG}"
