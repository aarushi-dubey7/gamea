#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
.conda-env/bin/python -m pose_server.main --simulate

