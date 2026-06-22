#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${PYTHON_BIN:-python3}"
if [[ -x ".conda-env/bin/python" ]]; then
	PYTHON_BIN=".conda-env/bin/python"
elif [[ -x "/Users/family/Documents/gamea/.conda-env/bin/python" ]]; then
	PYTHON_BIN="/Users/family/Documents/gamea/.conda-env/bin/python"
fi

MAX_CAMERA_INDEX="${MAX_CAMERA_INDEX:-8}"

"$PYTHON_BIN" - "$MAX_CAMERA_INDEX" <<'PY'
from __future__ import annotations

import os
import sys

from pose_server.camera_devices import list_available_cameras

max_index = int(sys.argv[1])

try:
    saved_stderr = os.dup(2)
    devnull = os.open(os.devnull, os.O_WRONLY)
    try:
        os.dup2(devnull, 2)
        cameras = list_available_cameras(max_index=max_index)
    finally:
        os.dup2(saved_stderr, 2)
        os.close(saved_stderr)
        os.close(devnull)
except ModuleNotFoundError as exc:
    print(f"Camera discovery failed: missing Python dependency {exc.name!r}.")
    print("Install dependencies with:")
    print("  conda env update -p .conda-env -f environment.yml")
    print("  .conda-env/bin/python -m pip install -r pose_server/requirements.txt")
    raise SystemExit(2)

if cameras:
    print("Available camera indexes:")
    for camera in cameras:
        print(f"  {camera}")
    print()
    print("Use one camera with:")
    print("  .conda-env/bin/python -m pose_server.main --select-camera")
    print("Use two cameras after routing support is merged with:")
    print("  scripts/run_pose_server_two_player.sh <p1_camera> <p2_camera>")
else:
    print(f"No cameras found in indexes 0..{max_index - 1}.")
    print("Check macOS Camera permission for the terminal app, then restart that app.")
    print("You can also run webcam mode once to trigger the permission prompt:")
    print("  .conda-env/bin/python -m pose_server.main --select-camera")
    raise SystemExit(1)
PY
