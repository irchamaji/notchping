#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/Config/Version.xcconfig"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <new-version> [build-number]" >&2
  echo "Example: $0 1.0.1" >&2
  exit 1
fi

NEW_VERSION="$1"
if [[ ! "${NEW_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: version must match semver X.Y.Z (got '${NEW_VERSION}')" >&2
  exit 1
fi

CURRENT_BUILD="$(awk -F= '/^CURRENT_PROJECT_VERSION/ { gsub(/[[:space:]]/, "", $2); print $2 }' "${VERSION_FILE}")"
NEW_BUILD="${2:-$((CURRENT_BUILD + 1))}"

cat > "${VERSION_FILE}" <<EOF
MARKETING_VERSION = ${NEW_VERSION}
CURRENT_PROJECT_VERSION = ${NEW_BUILD}
EOF

echo "Updated ${VERSION_FILE}: v${NEW_VERSION} (build ${NEW_BUILD})"
