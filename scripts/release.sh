#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/Config/Version.xcconfig"
VERSION="$(awk -F= '/^MARKETING_VERSION/ { gsub(/[[:space:]]/, "", $2); print $2 }' "${VERSION_FILE}")"
TAG="v${VERSION}"
REPO_SLUG="${GITHUB_REPOSITORY:-irchamaji/notchping}"

if [[ -n "$(git -C "${ROOT_DIR}" status --porcelain)" ]]; then
  echo "Error: working tree has uncommitted changes. Commit first." >&2
  exit 1
fi

echo "==> Running unit tests"
xcodebuild \
  -project "${ROOT_DIR}/NotchPing.xcodeproj" \
  -scheme NotchPing \
  -configuration Debug \
  test

"${ROOT_DIR}/scripts/build-release.sh"

if ! git -C "${ROOT_DIR}" rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
  git -C "${ROOT_DIR}" tag -a "${TAG}" -m "Release ${TAG}"
fi

push_refs() {
  if git -C "${ROOT_DIR}" push origin main "${TAG}" 2>/dev/null; then
    return 0
  fi
  echo "==> SSH push failed; retrying over HTTPS via gh"
  git -C "${ROOT_DIR}" -c 'credential.helper=!gh auth git-credential' \
    push "https://github.com/${REPO_SLUG}.git" main "${TAG}"
}

push_refs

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
