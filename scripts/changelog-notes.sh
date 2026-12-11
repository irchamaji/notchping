#!/usr/bin/env bash
# Prints cumulative Markdown release notes for the Sparkle appcast: every released section in
# CHANGELOG.md (newest first, capped at MAX_VERSIONS), so users who skipped releases see all of them.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAX_VERSIONS="${MAX_VERSIONS:-10}"

awk -v max="${MAX_VERSIONS}" '
  /^## \[/ {
    in_section = 0
    if ($0 ~ /^## \[Unreleased\]/) next
    if (count >= max) exit
    count++
    in_section = 1
    line = $0
    sub(/^## \[/, "## v", line)
    sub(/\] - /, " (", line)
    if (line ~ / \(/) line = line ")"
    else sub(/\]$/, "", line)
    print line
    next
  }
  in_section { print }
' "${ROOT_DIR}/CHANGELOG.md" | cat -s
