#!/usr/bin/env bash
# M1 differential verification: run the Rust core and the fresh GDScript oracle
# on the same levels, then compare their JSON reports exactly.
#
# Usage:
#   tools/levelgen_rs/run_differential.sh [--cap N] [--state-digest] \
#       <level.json-or-dir>...
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

CAP=5000
STATE_DIGEST=0
INPUTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --cap)
      shift
      CAP="${1:?--cap needs a value}"
      ;;
    --cap=*)
      CAP="${1#--cap=}"
      ;;
    --state-digest)
      STATE_DIGEST=1
      ;;
    *)
      INPUTS+=("$1")
      ;;
  esac
  shift
done
if [ ${#INPUTS[@]} -eq 0 ]; then
  echo "usage: $0 [--cap N] [--state-digest] <level.json-or-dir>..." >&2
  exit 2
fi

GODOT="${GODOT:-$HOME/.local/share/logophilia-operator/godot/Godot_v4.8-stable_linux.x86_64}"
if [ ! -x "$GODOT" ]; then
  GODOT="$(command -v godot || true)"
fi
if [ -z "$GODOT" ] || [ ! -x "$GODOT" ]; then
  echo "error: Godot binary not found (set GODOT)" >&2
  exit 1
fi

LEVEL_FILES=()
for input in "${INPUTS[@]}"; do
  if [ -d "$input" ]; then
    while IFS= read -r file; do
      LEVEL_FILES+=("$file")
    done < <(find "$input" -maxdepth 1 -type f -name '*.json' | sort)
  else
    LEVEL_FILES+=("$input")
  fi
done

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp/opencode}/levelgen_rs_diff.XXXXXX")"
RUST_REPORT="$TMP_DIR/rust.json"
GD_REPORT="$TMP_DIR/gdscript.json"

cargo build --release --manifest-path tools/levelgen_rs/Cargo.toml >/dev/null
RUST_ARGS=(report "--cap-solutions" "$CAP")
GD_ARGS=(--out "$GD_REPORT" "--cap" "$CAP")
if [ "$STATE_DIGEST" = "1" ]; then
  RUST_ARGS+=(--state-digest)
  GD_ARGS+=(--state-digest)
fi

tools/levelgen_rs/target/release/levelgen_rs "${RUST_ARGS[@]}" "${LEVEL_FILES[@]}" > "$RUST_REPORT"
"$GODOT" --headless --path . --script res://tools/levelgen_rs/diff_oracle.gd -- \
  "${GD_ARGS[@]}" "${LEVEL_FILES[@]}" >/dev/null
python3 tools/levelgen_rs/compare_reports.py "$RUST_REPORT" "$GD_REPORT"
