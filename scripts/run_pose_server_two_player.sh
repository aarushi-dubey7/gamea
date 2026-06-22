#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${PYTHON_BIN:-python3}"
if [[ -x ".conda-env/bin/python" ]]; then
	PYTHON_BIN=".conda-env/bin/python"
elif [[ -x "/Users/family/Documents/gamea/.conda-env/bin/python" ]]; then
	PYTHON_BIN="/Users/family/Documents/gamea/.conda-env/bin/python"
fi

P1_CAMERA="${1:-0}"
P2_CAMERA="${2:-1}"

if [[ -n "${POSE_SERVER_TWO_PLAYER_FLAGS:-}" ]]; then
	# shellcheck disable=SC2086
	exec "$PYTHON_BIN" -m pose_server.main $POSE_SERVER_TWO_PLAYER_FLAGS
fi

HELP="$("$PYTHON_BIN" -m pose_server.main --help 2>&1 || true)"

if [[ "$HELP" == *"--camera-p1"* && "$HELP" == *"--camera-p2"* ]]; then
	exec "$PYTHON_BIN" -m pose_server.main --camera-p1 "$P1_CAMERA" --camera-p2 "$P2_CAMERA"
fi

if [[ "$HELP" == *"--player-camera-map"* ]]; then
	exec "$PYTHON_BIN" -m pose_server.main --player-camera-map "1:$P1_CAMERA,2:$P2_CAMERA"
fi

if [[ "$HELP" == *"--camera-map"* ]]; then
	exec "$PYTHON_BIN" -m pose_server.main --camera-map "1:$P1_CAMERA,2:$P2_CAMERA"
fi

if [[ "$HELP" == *"--two-player"* && "$HELP" == *"--camera-indexes"* ]]; then
	exec "$PYTHON_BIN" -m pose_server.main --two-player --camera-indexes "$P1_CAMERA,$P2_CAMERA"
fi

cat >&2 <<EOF
Two-player camera routing flags are not available in this branch yet.

Detected pose_server.main options:
$HELP

After the Python routing branch is integrated, either:
  scripts/run_pose_server_two_player.sh <p1_camera> <p2_camera>

or pass the exact branch-specific flags through:
  POSE_SERVER_TWO_PLAYER_FLAGS='--two-player --camera-indexes 0,1' scripts/run_pose_server_two_player.sh

Use current one-camera webcam mode with:
  .conda-env/bin/python -m pose_server.main --select-camera
EOF

exit 2
