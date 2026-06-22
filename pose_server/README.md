# Pose Server

This Python process owns webcam capture, pose tracking, gesture recognition, and the local WebSocket event stream used by Godot.

## Environment

The local Conda environment is installed at:

```sh
/Users/family/Documents/gamea/.conda-env
```

Install or update dependencies from the repo root:

```sh
conda env update -p .conda-env -f environment.yml
.conda-env/bin/python -m pip install -r pose_server/requirements.txt
```

Run the simulated gesture server without a webcam:

```sh
.conda-env/bin/python -m pose_server.main --simulate
```

Or use the repository wrapper, which defaults to simulation:

```sh
scripts/run_pose_server.sh
```

Run the real webcam pipeline:

```sh
.conda-env/bin/python -m pose_server.main
```

Or through the wrapper:

```sh
scripts/run_pose_server.sh --webcam
```

Force an interactive camera prompt:

```sh
.conda-env/bin/python -m pose_server.main --select-camera
scripts/run_pose_server.sh --webcam --select-camera
```

Default WebSocket endpoint:

```text
ws://127.0.0.1:8765
```

## Camera Settings

Camera defaults live in `config/game_settings.json`:

```json
{
  "camera": {
    "selection": "user_select",
    "default_index": 0,
    "stream_debug_pose_to_godot": true,
    "debug_pose_hz": 8
  }
}
```

`selection: "user_select"` prompts once at startup and then keeps retrying the selected/default camera if it disconnects or fails to deliver frames. Use `"default"` to skip the prompt. `stream_debug_pose_to_godot` enables `debug_pose` WebSocket events, rate-limited by `debug_pose_hz`.

## macOS Camera Permission

On macOS, the terminal app that launches Python needs Camera permission. If webcam mode reports unavailable cameras or repeated frame failures:

1. Open System Settings > Privacy & Security > Camera.
2. Enable the app used to start the server, such as Terminal, iTerm, VS Code, or Codex.
3. Restart that app and run the pose server again.

If permission was denied before the app appeared in the Camera list, start webcam mode once from that app so macOS can show the permission prompt.
