#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${PYTHON_BIN:-python3}"
if [[ -x ".conda-env/bin/python" ]]; then
	PYTHON_BIN=".conda-env/bin/python"
elif [[ -x "/Users/family/Documents/gamea/.conda-env/bin/python" ]]; then
	PYTHON_BIN="/Users/family/Documents/gamea/.conda-env/bin/python"
fi

"$PYTHON_BIN" -m pose_server.phone_controller "$@"
