#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

OUTPUT_PATH="${1:-preview/current-scene.png}"
shift || true
mkdir -p "$(dirname "$OUTPUT_PATH")"

godot --path godot --script res://scripts/CapturePreview.gd -- --output="../$OUTPUT_PATH" "$@"

echo "Saved preview screenshot to $OUTPUT_PATH"
