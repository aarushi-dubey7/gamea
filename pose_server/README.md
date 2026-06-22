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

Run a one-shot camera and pose diagnostic before starting webcam mode:

```sh
scripts/test_camera_pose.sh 0
# or:
.conda-env/bin/python -m pose_server.main --source camera --camera-index 0 --diagnose-camera
```

The diagnostic exits non-zero when OpenCV cannot open the camera or cannot capture frames. A successful camera capture can still warn that no pose was detected if no person is fully visible.

MediaPipe 0.10.35+ uses the Tasks API instead of the legacy `mp.solutions.pose` API. On first Tasks-based run, the pose server downloads the lite pose landmarker model to `.cache/pose_landmarker_lite.task`. To use a pre-downloaded model instead, set:

```sh
export POSE_LANDMARKER_MODEL=/absolute/path/to/pose_landmarker_lite.task
```

Default WebSocket binding:

```text
0.0.0.0:8765
```

Godot can keep using `ws://127.0.0.1:8765` on the desktop. Phones connect to the same port through the LAN host printed in the pairing URL.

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

On macOS, the terminal app that launches Python needs Camera permission for legacy webcam mode. If webcam mode reports unavailable cameras or repeated frame failures:

1. Open System Settings > Privacy & Security > Camera.
2. Enable the exact app used to start the server, such as Terminal, iTerm, VS Code, Codex, or another launcher.
3. Fully quit and reopen that app so macOS applies the permission.
4. Run `scripts/test_camera_pose.sh 0` from the repo root.
5. If the diagnostic still fails, close FaceTime, Photo Booth, browsers, and any other app that may already own the camera, then retry.

If permission was denied before the app appeared in the Camera list, start webcam mode once from that app so macOS can show the permission prompt:

```sh
.conda-env/bin/python -m pose_server.main --source camera --camera-index 0 --diagnose-camera
```

Do not treat simulated or phone-input mode as proof that the real webcam path works. Real webcam verification requires the diagnostic to report successful frame capture.
