#!/usr/bin/env bash
# Build an Operator edition flavor and scan its artifact for compile-time
# free/paid isolation. Requires a Godot 4.8 binary and Android templates for
# Android exports; AAB builds also require the Android build template
# (android_source.zip in the Godot export templates directory), enable R8
# minification, and copy the generated R8 mapping beside the AAB.
# Release/APK/AAB builds also place the matching official Godot Android native
# debug symbols zip beside the artifact for Play Console upload (cached under
# build/debug-symbols; override with OPERATOR_DEBUG_SYMBOLS_PATH). The zip is
# only rewritten when its contents change (i.e. when the Godot version changes).
#
# Usage:
#   GODOT=/path/to/godot tools/build_release.sh android-free [debug|release|aab] [output]
#   GODOT=/path/to/godot tools/build_release.sh android-paid [debug|release|aab] [output]
#
# Release signing credentials are read by tools/generate_export_presets.py from
# environment variables or the git-ignored keystore.properties at the repo root:
#   OPERATOR_KEYSTORE_RELEASE, OPERATOR_KEYSTORE_RELEASE_USER,
#   OPERATOR_KEYSTORE_RELEASE_PASSWORD (override keystore.properties).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-godot}"
FLAVOR="${1:-}"
BUILD_KIND="${2:-debug}"
OUTPUT_PATH="${3:-}"

if [ "$FLAVOR" != "android-free" ] && [ "$FLAVOR" != "android-paid" ]; then
  echo "usage: $0 <android-free|android-paid> [debug|release|aab] [output]" >&2
  exit 2
fi
if [ "$BUILD_KIND" != "debug" ] && [ "$BUILD_KIND" != "release" ] && [ "$BUILD_KIND" != "aab" ]; then
  echo "build kind must be debug, release or aab" >&2
  exit 2
fi

if [ "$FLAVOR" = "android-free" ]; then
  EDITION="free"
  case "$BUILD_KIND" in
    debug) PRESET="Android Free Debug"; DEFAULT_OUT="build/operator-free-debug.apk" ;;
    release) PRESET="Android Free Release"; DEFAULT_OUT="build/operator-free-release.apk" ;;
    aab) PRESET="Android Free AAB"; DEFAULT_OUT="build/operator-free-release.aab" ;;
  esac
else
  EDITION="paid"
  case "$BUILD_KIND" in
    debug) PRESET="Android Paid Debug"; DEFAULT_OUT="build/operator-paid-debug.apk" ;;
    release) PRESET="Android Paid Release"; DEFAULT_OUT="build/operator-paid-release.apk" ;;
    aab) PRESET="Android Paid AAB"; DEFAULT_OUT="build/operator-paid-release.aab" ;;
  esac
fi
OUT="${OUTPUT_PATH:-$DEFAULT_OUT}"

python3 tools/generate_export_presets.py
# Reimport textures/scripts so tracked .import sidecar changes (for example the
# lossy WebP quality settings) are always reflected in release artifacts.
"$GODOT" --headless --path . --import

if [ "$BUILD_KIND" = "release" ] || [ "$BUILD_KIND" = "aab" ]; then
  for key in keystore/release keystore/release_user keystore/release_password; do
    if ! grep -Eq "^${key}=\"[^\"]+\"" export_presets.cfg; then
      echo "error: release signing is not configured ($key missing); add keystore.properties (git-ignored) or set OPERATOR_KEYSTORE_RELEASE* env vars" >&2
      exit 1
    fi
  done
fi

mkdir -p "$(dirname "$OUT")"

if [ "$BUILD_KIND" = "debug" ]; then
  "$GODOT" --headless --path . --export-debug "$PRESET" "$OUT"
else
  "$GODOT" --headless --path . --export-release "$PRESET" "$OUT"
fi

if [ "$BUILD_KIND" = "aab" ]; then
  MAPPING_SRC="android/build/build/outputs/mapping/standardRelease/mapping.txt"
  if [ -s "$MAPPING_SRC" ]; then
    MAPPING_OUT="${OUT%.aab}-mapping.txt"
    cp "$MAPPING_SRC" "$MAPPING_OUT"
    echo "Copied R8 mapping -> $MAPPING_OUT"
  else
    echo "warning: R8 mapping not found at $MAPPING_SRC" >&2
  fi
fi

if [ "$BUILD_KIND" = "release" ] || [ "$BUILD_KIND" = "aab" ]; then
  GODOT_VERSION="$("$GODOT" --version | head -n 1)"
  if [[ "$GODOT_VERSION" =~ ^([0-9]+\.[0-9]+(\.[0-9]+)?)\.(stable|rc[0-9]+|beta[0-9]+|dev[0-9]+)\. ]]; then
    GODOT_TAG="${BASH_REMATCH[1]}-${BASH_REMATCH[3]}"
  else
    echo "error: cannot derive Godot release tag from version '$GODOT_VERSION'" >&2
    exit 1
  fi
  if [ -n "${OPERATOR_DEBUG_SYMBOLS_PATH:-}" ]; then
    SYMBOLS_CACHE="$OPERATOR_DEBUG_SYMBOLS_PATH"
    if [ ! -s "$SYMBOLS_CACHE" ]; then
      echo "error: OPERATOR_DEBUG_SYMBOLS_PATH is missing or empty: $SYMBOLS_CACHE" >&2
      exit 1
    fi
  else
    SYMBOLS_ASSET="Godot_v${GODOT_TAG}_debugsymbols_android_release.zip"
    SYMBOLS_CACHE_DIR="${OPERATOR_DEBUG_SYMBOLS_CACHE:-$ROOT/build/debug-symbols}"
    SYMBOLS_CACHE="$SYMBOLS_CACHE_DIR/$SYMBOLS_ASSET"
    if [ ! -s "$SYMBOLS_CACHE" ]; then
      SYMBOLS_URL="${OPERATOR_DEBUG_SYMBOLS_URL:-https://github.com/godotengine/godot-builds/releases/download/${GODOT_TAG}/${SYMBOLS_ASSET}}"
      mkdir -p "$SYMBOLS_CACHE_DIR"
      echo "Downloading Godot ${GODOT_TAG} Android release debug symbols -> $SYMBOLS_CACHE"
      SYMBOLS_TMP="${SYMBOLS_CACHE}.part"
      rm -f "$SYMBOLS_TMP"
      curl -fL --retry 3 --retry-delay 2 -o "$SYMBOLS_TMP" "$SYMBOLS_URL"
      python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1]); bad = z.testzip(); sys.exit(1 if bad else 0)' "$SYMBOLS_TMP"
      mv "$SYMBOLS_TMP" "$SYMBOLS_CACHE"
    fi
  fi
  case "$OUT" in
    *.aab) SYMBOLS_OUT="${OUT%.aab}-debug-symbols.zip" ;;
    *.apk) SYMBOLS_OUT="${OUT%.apk}-debug-symbols.zip" ;;
    *) SYMBOLS_OUT="${OUT}-debug-symbols.zip" ;;
  esac
  if [ -f "$SYMBOLS_OUT" ] && cmp -s "$SYMBOLS_CACHE" "$SYMBOLS_OUT"; then
    echo "Godot ${GODOT_TAG} native debug symbols unchanged -> $SYMBOLS_OUT"
  else
    cp -f "$SYMBOLS_CACHE" "$SYMBOLS_OUT"
    echo "Copied Godot ${GODOT_TAG} native debug symbols -> $SYMBOLS_OUT"
  fi
fi

python3 tools/scan_artifact.py "$OUT" --edition "$EDITION"
echo "Built $FLAVOR $BUILD_KIND -> $OUT"
