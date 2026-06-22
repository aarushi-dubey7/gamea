#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

OUTPUT_PATH="${1:-preview/current-scene.png}"
mkdir -p "$(dirname "$OUTPUT_PATH")"
OUTPUT_ABS_PATH="$(cd "$(dirname "$OUTPUT_PATH")" && pwd)/$(basename "$OUTPUT_PATH")"

godot --path godot --script res://scripts/CapturePreview.gd -- --output="$OUTPUT_ABS_PATH"

echo "Saved preview screenshot to $OUTPUT_ABS_PATH"
