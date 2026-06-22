# Previewing The Current Game

This project is currently previewable as a Godot 4.7 app shell with a tennis prototype and volleyball scaffold. Gameplay uses generated primitive courts plus imported CC0 Kenney ball textures and a primitive avatar factory prepared under the Quaternius asset folder.

## Quick Preview

From the repository root, start the simulated pose server:

```sh
scripts/run_pose_server.sh
```

This helper runs `pose_server.main --simulate`, so it never asks macOS for camera permission. The simulated source sends a quick serve and then timed forehand/backhand swings intended to line up with the AI return window.

In a second terminal, launch Godot:

```sh
scripts/run_godot.sh
```

The Godot window opens `res://scenes/Main.tscn` to a low-poly mode selector. If `camera.stream_debug_pose_to_godot` is enabled in `config/game_settings.json`, Camera Setup opens after the loading screen and before gameplay. You can also open it from the mode selector with the Camera Setup button.

Choose Tennis or Volleyball, select single-player vs local two-player, optionally enable vertical split-screen for two-player, then press Launch. If Camera Setup has not been completed yet, Launch opens that view first.

## Camera Setup And Debug Pose View

Camera Setup consumes the same WebSocket stream as gameplay. It keeps forwarding `gesture` and `debug_pose` events to active tennis/volleyball code, so leaving the view open for inspection does not change the event contract.

The right side shows one debug panel per player:

- landmark dots and limb lines when `landmarks` are available
- dominant/right wrist, elbow, shoulder points from the current debug event shape
- player center crosshair and acceptable framing bounds
- camera id, pose FPS, confidence, normalized center, normalized body height, key positions, and angles when the Python server sends them

Readiness turns ready only when the active player is centered, enough body landmarks are visible, the right hand is visible, and body height is within basic stance bounds. Current Python debug events only include right arm points, so body visibility and stance may wait until richer telemetry lands. Use "Bypass for keyboard or simulated input" when testing without a full webcam pose frame.

The Camera Assignment selectors show `auto` plus any `camera_id` values seen in `debug_pose` events. This is currently a Godot-side selected mapping for debugging and verification. Backend-controlled assignment still depends on the Python pose server emitting stable `player_id`/`camera_id` pairs or adding a command/control channel; until then, select the physical camera before startup with:

```sh
.conda-env/bin/python -m pose_server.main --select-camera
```

Keyboard controls work in the launched tennis prototype without webcam input:

```text
Space  serve
F      forehand
B      backhand
A/D    aim left/right
```

The tennis HUD reports whether each swing was early, late, ignored for low confidence, or accepted as a valid hit. It also shows pose FPS, last gesture, ball velocity, score, and state.

## Troubleshooting Tennis Input

- If the HUD says `Pose server: connecting`, start `scripts/run_pose_server.sh` before launching Godot or wait for reconnect.
- If simulated swings miss repeatedly, reset the scene and leave the keyboard untouched for one full simulated cycle; the sequence is timed for the default AI return.
- If webcam mode cannot open the camera, grant camera permission to the terminal app used to start `.conda-env/bin/python -m pose_server.main`, then restart that app.
- If keyboard input works but webcam gestures do not, confirm the HUD pose FPS is nonzero and the last gesture changes to `serve`, `forehand`, or `backhand`.
- If Camera Setup never becomes ready, confirm the debug panel is receiving landmarks. The bypass checkbox is expected for simulated input and for older debug events that do not include full-body landmarks.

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

## Visual Asset Notes

Imported Kenney files live under `godot/assets/kenney/sports_pack/`; the source archive is under `assets/source/kenney/sports_pack/`. License/source notes are in `assets/licenses/kenney-sports-pack.md`.

Quaternius folders are prepared under `assets/source/quaternius/` and `godot/assets/quaternius/`. No Quaternius `.glb`, `.gltf`, or animation files are imported yet; the current low-poly avatars are generated by `godot/assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd`.
