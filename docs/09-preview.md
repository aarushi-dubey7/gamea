# Previewing The Current Game

This project is currently previewable as a Godot 4.7 tennis prototype with generated primitive meshes. No third-party art assets are required.

## Quick Preview

From the repository root, start the simulated pose server:

```sh
scripts/run_pose_server.sh
```

For webcam input, start the pose server without simulation:

```sh
scripts/run_pose_server.sh --webcam --select-camera
```

In a second terminal, launch Godot:

```sh
scripts/run_godot.sh
```

The Godot window opens `res://scenes/Main.tscn`. Keyboard controls also work without webcam input:

```text
Space  serve
F      forehand
B      backhand
A/D    aim left/right
```

## Direct Commands

If you do not want to use the helper scripts, run:

```sh
python3 -m pose_server.main --simulate
godot --path godot
```

If `.conda-env/bin/python` exists, prefer it for the pose server:

```sh
.conda-env/bin/python -m pose_server.main --simulate
```

The helper uses simulated gestures by default. Pass `--webcam` before pose-server options to run the camera pipeline:

```sh
scripts/run_pose_server.sh --webcam --select-camera
```

In this delegated worktree, `scripts/run_pose_server.sh` also checks `/Users/family/Documents/gamea/.conda-env/bin/python`, which is the Conda environment from the main checkout on this machine.

## Capture A Screenshot

Capture the current startup scene without opening the Godot editor:

```sh
scripts/capture_godot_preview.sh
```

The default output path is:

```text
preview/current-scene.png
```

The helper prints the absolute path it saved. `preview/` is ignored by Git so local captures are not committed.

You can provide a custom output path:

```sh
scripts/capture_godot_preview.sh preview/tennis-startup.png
```

## Verification

Use these commands to verify the preview path:

```sh
godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1
godot --headless --path godot --scene res://scenes/VolleyballPreview.tscn --quit-after 1
scripts/capture_godot_preview.sh
```

Godot 4.7 headless startup is useful for smoke testing the scene, but screenshot capture needs a normal display driver on this machine. The helper opens Godot briefly, saves the image, and exits without requiring manual editor steps.

The pose server command is long-running by design. Stop it with `Ctrl-C` when finished.

## Asset Policy

The preview scene uses generated Godot primitives and procedural materials only. Keep third-party assets out of the repository unless their source URL, author, license, download date, and notes are recorded in `assets/licenses/README.md`.
