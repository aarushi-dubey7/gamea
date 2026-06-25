#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

OUTPUT_PATH="${1:-preview/current-scene.png}"
shift || true
mkdir -p "$(dirname "$OUTPUT_PATH")"

GODOT_BIN="${GODOT_BIN:-}"
if [[ -z "$GODOT_BIN" ]]; then
	if command -v godot >/dev/null 2>&1; then
		GODOT_BIN="$(command -v godot)"
	elif [[ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
		GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"
	else
		echo "Godot executable not found. Set GODOT_BIN or install Godot." >&2
		exit 127
	fi
fi

"$GODOT_BIN" --path godot --script res://scripts/CapturePreview.gd -- --output="../$OUTPUT_PATH" "$@"

echo "Saved preview screenshot to $OUTPUT_PATH"
