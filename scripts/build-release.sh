#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/Config/Version.xcconfig"
DERIVED_DATA="${ROOT_DIR}/build/release"
DIST_DIR="${ROOT_DIR}/dist"
REPO_SLUG="${GITHUB_REPOSITORY:-irchamaji/notchping}"
SPARKLE_ACCOUNT="${SPARKLE_ACCOUNT:-dev.ircham.NotchPing}"

VERSION="$(awk -F= '/^MARKETING_VERSION/ { gsub(/[[:space:]]/, "", $2); print $2 }' "${VERSION_FILE}")"
BUILD_NUMBER="$(awk -F= '/^CURRENT_PROJECT_VERSION/ { gsub(/[[:space:]]/, "", $2); print $2 }' "${VERSION_FILE}")"
MIN_MACOS="15.0"

echo "==> Building NotchPing v${VERSION} (${BUILD_NUMBER})"

# Prefer a stable signing certificate so macOS TCC (Screen & System Audio Recording)
# survives Sparkle updates instead of invalidating on every new ad-hoc CDHash.
SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application:/ { print $2; exit }')"
fi
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ { print $2; exit }')"
fi
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY="-"
fi
echo "==> Signing identity: ${SIGN_IDENTITY}"

rm -rf "${DIST_DIR}"
mkdir -p "${DIST_DIR}"

XCODE_SIGN_ARGS=(
  "CODE_SIGN_IDENTITY=${SIGN_IDENTITY}"
)
if [[ "${SIGN_IDENTITY}" != "-" ]]; then
  XCODE_SIGN_ARGS+=("CODE_SIGN_STYLE=Manual")
fi

xcodebuild \
  -project "${ROOT_DIR}/NotchPing.xcodeproj" \
  -scheme NotchPing \
  -configuration Release \
  -derivedDataPath "${DERIVED_DATA}" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  "${XCODE_SIGN_ARGS[@]}" \
  build

APP_PATH="${DERIVED_DATA}/Build/Products/Release/NotchPing.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "Error: built app not found at ${APP_PATH}" >&2
  exit 1
fi

echo "==> Code signing requirement:"
codesign -dr - "${APP_PATH}" 2>&1 || true

DMG_NAME="NotchPing-${VERSION}.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/notchping-dmg.XXXXXX")"
trap 'rm -rf "${STAGING_DIR}"' EXIT

echo "==> Packaging ${DMG_NAME}"
cp -R "${APP_PATH}" "${STAGING_DIR}/NotchPing.app"
ln -s /Applications "${STAGING_DIR}/Applications"

hdiutil create \
  -volname "NotchPing ${VERSION}" \
  -srcfolder "${STAGING_DIR}" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "${DMG_PATH}"

(
  cd "${DIST_DIR}"
  shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256"
)

DMG_SIZE="$(stat -f%z "${DMG_PATH}")"
DOWNLOAD_URL="https://github.com/${REPO_SLUG}/releases/download/v${VERSION}/${DMG_NAME}"
RELEASE_NOTES_URL="https://github.com/${REPO_SLUG}/releases/tag/v${VERSION}"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

SIGN_UPDATE_BIN="$(find "${DERIVED_DATA}/SourcePackages/artifacts" "${ROOT_DIR}/build/SourcePackages/artifacts" -type f -name sign_update 2>/dev/null | head -n 1 || true)"
ED_SIGNATURE=""

if [[ -n "${SIGN_UPDATE_BIN}" ]]; then
  RAW_SIGNATURE=""
  if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    echo "==> Signing DMG with SPARKLE_PRIVATE_KEY"
    RAW_SIGNATURE="$(printf '%s' "${SPARKLE_PRIVATE_KEY}" | "${SIGN_UPDATE_BIN}" --ed-key-file - -p "${DMG_PATH}" 2>/dev/null || true)"
  else
    echo "==> Signing DMG using macOS Keychain account ${SPARKLE_ACCOUNT}"
    RAW_SIGNATURE="$("${SIGN_UPDATE_BIN}" --account "${SPARKLE_ACCOUNT}" -p "${DMG_PATH}" 2>/dev/null || true)"
  fi

  # sign_update prints error diagnostics to stdout when keys are missing; accept only valid base64 EdDSA output.
  if [[ "${RAW_SIGNATURE}" =~ ^[A-Za-z0-9+/=]{80,}$ ]]; then
    ED_SIGNATURE="${RAW_SIGNATURE}"
  else
    echo "Warning: Sparkle sign_update did not return a valid EdDSA signature." >&2
  fi
fi

if [[ -n "${ED_SIGNATURE}" ]]; then
  APPCAST_PATH="${DIST_DIR}/appcast.xml"
  CHANGELOG_NOTES=""
  if [[ -f "${ROOT_DIR}/CHANGELOG.md" ]]; then
    # Cumulative notes (all recent versions) so users who skipped releases see everything they missed.
    CHANGELOG_NOTES="$("${ROOT_DIR}/scripts/changelog-notes.sh" | sed -e '/./,$!d')"
  fi
  if [[ -z "${CHANGELOG_NOTES}" ]]; then
    CHANGELOG_NOTES="### What's New in v${VERSION}
- Bug fixes and improvements.

[Full release notes](${RELEASE_NOTES_URL})"
  else
    CHANGELOG_NOTES="${CHANGELOG_NOTES}

[View on GitHub](${RELEASE_NOTES_URL})"
  fi

  cat > "${APPCAST_PATH}" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>NotchPing Updates</title>
    <link>https://github.com/${REPO_SLUG}</link>
    <description>Latest releases of NotchPing for macOS.</description>
    <language>en</language>
    <item>
      <title>NotchPing ${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${BUILD_NUMBER}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_MACOS}</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[
${CHANGELOG_NOTES}
]]></description>
      <enclosure
        url="${DOWNLOAD_URL}"
        length="${DMG_SIZE}"
        type="application/octet-stream"
        sparkle:edSignature="${ED_SIGNATURE}" />
    </item>
  </channel>
</rss>
EOF
  echo "==> Generated signed Sparkle appcast at ${APPCAST_PATH}"
else
  echo "Warning: Sparkle EdDSA signature unavailable; skipped appcast.xml generation." >&2
fi

echo "==> Release artifacts ready in ${DIST_DIR}:"
ls -lh "${DIST_DIR}"
