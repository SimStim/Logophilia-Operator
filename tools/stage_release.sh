#!/usr/bin/env bash
# Stage signed Operator release artifacts into the shared Apps folder.
#
# Usage: tools/stage_release.sh <version>
#
# Copies the free/paid release APKs and AABs to:
#   ../Apps/Logophilia-Operator/LogophiliaOperator[-paid]-<version>.{apk,aab}
#
# Native debug symbols are the official Godot Android release symbols, so they
# are identical across app releases until the Godot engine version changes.
# This script compares them with every debug-symbols archive already present in
# the destination and only writes new copies when the contents actually differ.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  echo "usage: $0 <version>" >&2
  exit 2
fi

BUILD_DIR="${OPERATOR_BUILD_DIR:-$ROOT/build}"
APPS_DIR="${OPERATOR_APPS_DIR:-$ROOT/../../Apps/Logophilia-Operator}"

FREE_APK="$BUILD_DIR/operator-free-release.apk"
FREE_AAB="$BUILD_DIR/operator-free-release.aab"
PAID_APK="$BUILD_DIR/operator-paid-release.apk"
PAID_AAB="$BUILD_DIR/operator-paid-release.aab"
SYMBOLS_FREE="$BUILD_DIR/operator-free-release-debug-symbols.zip"
SYMBOLS_PAID="$BUILD_DIR/operator-paid-release-debug-symbols.zip"

for src in "$FREE_APK" "$FREE_AAB" "$PAID_APK" "$PAID_AAB" "$SYMBOLS_FREE" "$SYMBOLS_PAID"; do
  if [ ! -s "$src" ]; then
    echo "error: missing release artifact: $src (build release APKs and AABs first)" >&2
    exit 1
  fi
done

mkdir -p "$APPS_DIR"

copy_artifact() {
  local src="$1"
  local dst="$2"
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    echo "Unchanged $dst"
  else
    cp -f "$src" "$dst"
    echo "Staged $dst"
  fi
}

copy_artifact "$FREE_APK" "$APPS_DIR/LogophiliaOperator-$VERSION.apk"
copy_artifact "$FREE_AAB" "$APPS_DIR/LogophiliaOperator-$VERSION.aab"
copy_artifact "$PAID_APK" "$APPS_DIR/LogophiliaOperator-paid-$VERSION.apk"
copy_artifact "$PAID_AAB" "$APPS_DIR/LogophiliaOperator-paid-$VERSION.aab"

if ! cmp -s "$SYMBOLS_FREE" "$SYMBOLS_PAID"; then
  echo "error: free and paid debug-symbols archives differ" >&2
  exit 1
fi

existing_match=""
shopt -s nullglob
for existing in "$APPS_DIR"/*debug-symbols.zip; do
  if cmp -s "$SYMBOLS_FREE" "$existing"; then
    existing_match="$existing"
    break
  fi
done
shopt -u nullglob

if [ -n "$existing_match" ]; then
  echo "Debug symbols unchanged; reusing $(basename "$existing_match") (not copying)"
else
  for dst in \
    "$APPS_DIR/LogophiliaOperator-$VERSION-debug-symbols.zip" \
    "$APPS_DIR/LogophiliaOperator-paid-$VERSION-debug-symbols.zip"
  do
    copy_artifact "$SYMBOLS_FREE" "$dst"
  done
fi
