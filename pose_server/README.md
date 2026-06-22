# Motion Input Server

This Python process hosts phone pairing pages, receives browser device-orientation/device-motion events, normalizes them into game input, and streams events to Godot over WebSocket.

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

Run the phone input server:

```sh
.conda-env/bin/python -m pose_server.main
```

Open the printed `http://<lan-ip>:8766/p1` or `/p2` URL on a phone. The page connects back to `ws://<same-host>:8765/phone?player=N` and sends `phone_motion` events plus gesture events such as `serve`, `forehand`, and `backhand`.

Run the simulated gesture source:

```sh
.conda-env/bin/python -m pose_server.main --simulate
```

Run the legacy webcam pipeline:

```sh
.conda-env/bin/python -m pose_server.main --webcam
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

Camera settings only apply to the explicit `--webcam` legacy path. `selection: "user_select"` prompts once at startup and then keeps retrying the selected/default camera if it disconnects or fails to deliver frames. Use `"default"` to skip the prompt. `stream_debug_pose_to_godot` enables `debug_pose` WebSocket events, rate-limited by `debug_pose_hz`.

## macOS Camera Permission

On macOS, the terminal app that launches Python needs Camera permission. If webcam mode reports unavailable cameras or repeated frame failures:

1. Open System Settings > Privacy & Security > Camera.
2. Enable the app used to start the server, such as Terminal, iTerm, VS Code, or Codex.
3. Restart that app and run the pose server again.

If permission was denied before the app appeared in the Camera list, start webcam mode once from that app so macOS can show the permission prompt.
