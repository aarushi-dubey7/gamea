# QA Smoke Checklist

Last run: June 22, 2026 from `/Users/family/.codex/worktrees/2c70/gamea`.

## Local Play Flows

| Flow | Command | Result |
| --- | --- | --- |
| Simulated pose server help | `scripts/run_pose_server.sh --help` | Pass. Wrapper resolves the Conda Python runtime and exposes pose-server options. |
| Webcam pose server help | `scripts/run_pose_server.sh --webcam --help` | Pass. `--webcam` disables simulation and exposes the same camera options. |
| Godot launch helper syntax | `bash -n scripts/run_godot.sh` | Pass. Helper opens the Godot project with `godot --path godot`. |
| Preview capture helper syntax | `bash -n scripts/capture_godot_preview.sh` | Pass. Helper accepts relative or absolute output paths. |
| Preview capture output | `scripts/capture_godot_preview.sh /Users/family/Documents/gamea/preview/current-scene.png` | Pass. Created a nonblank 1280x720 PNG at the requested path. |
| Preview Git hygiene | `git -C /Users/family/Documents/gamea status --short --ignored=matching preview/current-scene.png` | Pass. Output is ignored as `!! preview/`. |

## Required Smoke Matrix

| Check | Result |
| --- | --- |
| `/Users/family/Documents/gamea/.conda-env/bin/python -m pytest -q` | Pass: `11 passed in 0.03s`. |
| `godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1` | Pass: Godot 4.7 starts and exits cleanly. |
| `godot --headless --path godot --scene res://scenes/VolleyballPreview.tscn --quit-after 1` | Pass: Godot 4.7 starts and exits cleanly. |
| `scripts/capture_godot_preview.sh` | Pass: created `preview/current-scene.png` in this worktree. |

## Notes

- The automated pass verifies webcam launch arguments but does not open a live camera stream, because macOS camera permission and physical camera selection are interactive.
- Tennis is previewable with keyboard fallback controls documented in `docs/09-preview.md`.
- Volleyball scaffold scene loads headlessly; placeholder bump/set/spike playability remains limited to the current scaffold implementation.
