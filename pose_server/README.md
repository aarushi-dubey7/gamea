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
# Equivalent explicit form:
.conda-env/bin/python -m pose_server.main --source simulated
```

Run the real webcam pipeline:

```sh
.conda-env/bin/python -m pose_server.main --source camera --camera-index 0
```

Force an interactive camera prompt:

```sh
.conda-env/bin/python -m pose_server.main --select-camera
```

List cameras or print the resolved camera/player routing without opening a stream:

```sh
.conda-env/bin/python -m pose_server.main --list-cameras
.conda-env/bin/python -m pose_server.main --source camera --players p1,p2 --camera-mode auto --print-camera-routing
```

Run a one-shot camera and pose diagnostic before starting Godot:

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
    "pairing": "auto",
    "players": ["p1"],
    "assignments": {},
    "stream_debug_pose_to_godot": true,
    "debug_pose_hz": 8
  }
}
```

`selection: "user_select"` prompts once at startup and then keeps retrying the selected/default camera if it disconnects or fails to deliver frames. Use `"default"` to skip the prompt. `stream_debug_pose_to_godot` enables `debug_pose` WebSocket events, rate-limited by `debug_pose_hz`.

Camera pairing modes:

- `auto`: one configured player uses `default_index`; two configured players use two discovered cameras when available, otherwise share one camera.
- `p1-only`: only the first configured player receives events from `default_index`.
- `shared`: one camera reads the configured `players` in pose-detection order. With `players: ["p1", "p2"]`, pose 0 routes to `p1` and pose 1 routes to `p2` when the MediaPipe backend returns two poses.
- `two-camera`: route `p1` and `p2` from separate cameras, using `--p1-camera` and `--p2-camera` or the first two discovered cameras.
- `assignments`: explicit `{"p1": 0, "p2": 1}` config, or repeated `--camera-assignment p1=0 --camera-assignment p2=1` flags, overrides the mode.

Exact startup examples:

```sh
# One camera shared by two players when multi-pose detection is available.
.conda-env/bin/python -m pose_server.main --source camera --camera-mode shared --camera-index 0 --players p1,p2

# One camera for player 1 only.
.conda-env/bin/python -m pose_server.main --source camera --camera-mode p1-only --camera-index 0 --players p1

# Two cameras, one per player.
.conda-env/bin/python -m pose_server.main --source camera --camera-mode two-camera --players p1,p2 --p1-camera 0 --p2-camera 1

# Equivalent explicit assignment form.
.conda-env/bin/python -m pose_server.main --source camera --camera-assignment p1=0 --camera-assignment p2=1
```

The legacy MediaPipe Solutions backend only returns one pose. MediaPipe Tasks can return multiple poses; in shared mode the server sets `num_poses` to the number of configured players.

## Godot WebSocket Contract

All camera-originated gesture and debug events include routing metadata:

```json
{
  "player_id": "p1",
  "camera_id": "camera_0",
  "camera_index": 0,
  "pose_index": 0,
  "shared_camera": false
}
```

`camera_config` is emitted when the camera source starts:

```json
{
  "type": "camera_config",
  "assignments": [
    {
      "camera_id": "camera_0",
      "camera_index": 0,
      "player_ids": ["p1"],
      "shared": false,
      "max_poses": 1
    }
  ],
  "server_time": 123.45
}
```

Gesture events keep the original tennis fields and add the routing metadata:

```json
{
  "type": "gesture",
  "sport": "tennis",
  "gesture": "forehand",
  "phase": "completed",
  "hand": "right",
  "power": 0.78,
  "direction": -0.22,
  "confidence": 0.91,
  "timestamp": 12.82,
  "player_id": "p1",
  "camera_id": "camera_0",
  "camera_index": 0,
  "pose_index": 0,
  "shared_camera": false
}
```

`debug_pose` events are bounded and rate-limited by `debug_pose_hz`. `landmarks` includes the named points the game uses now: `nose`, shoulders, elbows, wrists, and hips. Coordinates are normalized image coordinates. `world` is `null` unless the active MediaPipe backend provides world landmarks.

```json
{
  "type": "debug_pose",
  "schema_version": 2,
  "timestamp": 12.82,
  "fps": 28.4,
  "player_id": "p1",
  "camera_id": "camera_0",
  "camera_index": 0,
  "pose_index": 0,
  "shared_camera": false,
  "landmarks": {
    "right_wrist": {
      "x": 0.55,
      "y": 0.50,
      "z": -0.10,
      "visibility": 0.95,
      "world": null
    }
  },
  "metrics": {
    "ready": true,
    "min_visibility": 0.95,
    "elapsed": 0.12,
    "dx": -0.30,
    "dy": 0.0,
    "speed": 2.5,
    "shoulder_width": 0.24,
    "normalized_dx": -1.0,
    "power": 0.78,
    "direction": -1.0,
    "cooldown_remaining": 0.0,
    "overhead": false,
    "vertical_swing": false,
    "vertical_clarity": 0.0,
    "in_hitting_zone": true,
    "horizontal_swing": true,
    "horizontal_clarity": 30.0,
    "hitting_zone_top": 0.34,
    "hitting_zone_bottom": 0.70,
    "right_elbow_angle_degrees": 106.2
  }
}
```

For compatibility with the first debug viewer, `debug_pose` also repeats `right_wrist`, `right_elbow`, and `right_shoulder` at the top level.

## macOS Camera Permission

On macOS, the terminal app that launches Python needs Camera permission. If webcam mode reports unavailable cameras or repeated frame failures:

1. Open System Settings > Privacy & Security > Camera.
2. Enable the exact app used to start the server, such as Terminal, iTerm, VS Code, Codex, or another launcher.
3. Fully quit and reopen that app so macOS applies the permission.
4. Run `scripts/test_camera_pose.sh 0` from the repo root.
5. If the diagnostic still fails, close FaceTime, Photo Booth, browsers, and any other app that may already own the camera, then retry.

If permission was denied before the app appeared in the Camera list, start webcam mode once from that app so macOS can show the permission prompt:

```sh
.conda-env/bin/python -m pose_server.main --source camera --camera-index 0 --diagnose-camera
```

Do not treat simulated mode as proof that the real webcam path works. Real webcam verification requires the diagnostic to report successful frame capture.
