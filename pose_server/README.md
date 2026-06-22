# Input Server

The primary input path is now a QR-paired iPhone controller. The Python process serves a small mobile web page, receives browser `DeviceOrientation` samples over WebSocket, derives movement and swing events, and forwards those events to Godot over the same local WebSocket port.

The older webcam pose modules remain in the package for compatibility and historical testing, but the recommended playtest path is the phone controller or simulated gestures.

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

Run the phone controller server:

```sh
.conda-env/bin/python -m pose_server.phone_controller
```

or:

```sh
scripts/run_phone_controller_server.sh
```

By default the server binds to `0.0.0.0:8765`, prints player-specific pairing URLs, and serves a pairing dashboard:

```text
http://<lan-ip>:8765/pair
```

Open that dashboard on the game computer and scan the P1 or P2 QR code with an iPhone on the same network. Godot continues to connect to:

```text
ws://127.0.0.1:8765
```

Print fresh pairing URLs without starting the long-running server:

```sh
.conda-env/bin/python -m pose_server.phone_controller --print-pairing
```

Run the simulated gesture server without a phone:

```sh
.conda-env/bin/python -m pose_server.main --simulate
```

For the tennis prototype, `--simulate` emits a repeating serve, forehand, and backhand sequence with delays tuned for short rallies against the default AI. The repository helper `scripts/run_pose_server.sh` runs this mode by default, so it is the safest playtest path when camera permission is unavailable.

The legacy webcam pipeline is still available if needed:

```sh
.conda-env/bin/python -m pose_server.main
```

Force an interactive camera prompt:

```sh
.conda-env/bin/python -m pose_server.main --select-camera
```

Default WebSocket endpoint:

```text
ws://127.0.0.1:8765
```

## Phone Event Schema

Raw phone samples are forwarded to Godot as:

```json
{
  "type": "phone_orientation",
  "source": "phone",
  "player_id": 1,
  "orientation": {
    "alpha": 12.0,
    "beta": -8.0,
    "gamma": 31.0
  },
  "movement": {
    "direction": 0.69,
    "pitch": -0.09,
    "roll": 0.34
  },
  "swing": {
    "detected": false,
    "power": 0.0,
    "angular_velocity": 0.0
  },
  "timestamp": 1782140000.0
}
```

Fast phone motion also emits a compatibility gesture event consumed by the existing tennis prototype:

```json
{
  "type": "gesture",
  "source": "phone",
  "sport": "tennis",
  "player_id": 1,
  "gesture": "forehand",
  "phase": "completed",
  "hand": "right",
  "power": 0.58,
  "direction": -0.42,
  "confidence": 0.55,
  "orientation": {
    "alpha": 12.0,
    "beta": -8.0,
    "gamma": -19.0
  },
  "movement": {
    "direction": -0.42,
    "pitch": -0.09,
    "roll": -0.21
  },
  "swing": {
    "detected": true,
    "gesture": "forehand",
    "power": 0.58,
    "angular_velocity": 418.0
  },
  "timestamp": 1782140000.0
}
```

Pairing status events use:

```json
{
  "type": "controller_status",
  "source": "phone",
  "player_id": 1,
  "status": "connected",
  "timestamp": 1782140000.0
}
```

## iOS HTTPS Constraint

iOS Safari requires the user to tap a button before `DeviceOrientationEvent.requestPermission()` can run. Current iOS versions also restrict motion sensors to secure browser contexts. If the HTTP pairing page opens but motion permission is unavailable, run the server behind HTTPS:

```sh
.conda-env/bin/python -m pose_server.phone_controller --certfile cert.pem --keyfile key.pem
```

Then scan the `https://.../pair` QR page and accept the local certificate trust prompt as needed. A local HTTPS tunnel such as ngrok also works as long as the phone can reach the WebSocket endpoint.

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
