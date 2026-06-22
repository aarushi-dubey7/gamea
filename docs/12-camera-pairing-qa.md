# Camera Pairing QA

This checklist verifies the camera-to-player path after the Python telemetry/routing and Godot calibration UI branches are integrated. It is also useful on the current branch for one-camera webcam checks, simulated input, and keyboard fallback.

## Entry Points

- Simulated server, no camera permission required: `scripts/run_pose_server.sh`
- Camera discovery: `scripts/list_cameras.sh`
- Webcam server with camera prompt: `.conda-env/bin/python -m pose_server.main --select-camera`
- Two-camera integration helper: `scripts/run_pose_server_two_player.sh 0 1`
- Godot app: `scripts/run_godot.sh`
- Headless preview capture: `scripts/capture_godot_preview.sh`

`scripts/run_pose_server_two_player.sh` intentionally fails with guidance until the pose server exposes merged two-player camera flags. It also accepts `POSE_SERVER_TWO_PLAYER_FLAGS` so an integration branch can pass its exact flags without changing this helper.

## Camera Discovery

1. Grant Camera permission to the app that launches Python: Terminal, iTerm, VS Code, or Codex.
2. Restart that app after granting permission.
3. Run `scripts/list_cameras.sh`.
4. Confirm at least one expected camera index is listed.
5. For two physical cameras, confirm two distinct indexes are listed before testing P1/P2 mapping.

If no cameras are listed, run `.conda-env/bin/python -m pose_server.main --select-camera` once to trigger the macOS prompt, then re-run discovery after restarting the terminal app.

## Smoke-Test Matrix

| Path | Server | Godot mode | Expected result |
| --- | --- | --- | --- |
| Simulated fallback | `scripts/run_pose_server.sh` | Tennis single-player | Godot connects to `ws://127.0.0.1:8765`; serve, forehand, and backhand events drive player 1. |
| Keyboard fallback | no server required | Tennis single-player or two-player | P1 keys `Space/F/B/A/D` and P2 keys `U/I/O/J/L` emit local player-tagged input without crashing when WebSocket is disconnected. |
| One camera, one player | `.conda-env/bin/python -m pose_server.main --select-camera` | Tennis single-player | Camera status reaches ready; debug pose updates show tracked landmarks; gestures default to `player_id: 1`. |
| One camera, two players shared | integrated routing branch | Tennis or volleyball two-player | Shared camera can assign or select `player_id: 1` and `player_id: 2` when both players are visible, or fails visibly to single-player/P1 if only one body can be tracked. |
| Two cameras, P1/P2 | `scripts/run_pose_server_two_player.sh 0 1` after routing flags exist | Two-player with split-screen/calibration UI | Camera 0 maps to player 1 and camera 1 maps to player 2; swapping script arguments swaps emitted player IDs. |
| Camera loss/reconnect | webcam or two-camera server | Any connected mode | Disconnecting or covering a camera produces status/readiness degradation without Godot crashing; reconnect restores events. |

## Expected WebSocket Events

Gesture events should preserve the existing core contract and add camera metadata when routing is active:

```json
{
  "type": "gesture",
  "sport": "tennis",
  "player_id": 1,
  "camera_id": 0,
  "gesture": "forehand",
  "phase": "completed",
  "hand": "right",
  "power": 0.8,
  "direction": 0.25,
  "confidence": 0.95,
  "timestamp": 123.45
}
```

`player_id` must be `1` or `2`. Current Godot code defaults missing values to player 1, but two-player camera routing should emit it explicitly.

`camera_id` should be the physical camera index or stable logical camera identifier. It is optional on the current one-camera branch and required for two-camera pairing verification.

Debug pose/readiness events should include enough data to calibrate and diagnose routing:

```json
{
  "type": "debug_pose",
  "player_id": 1,
  "camera_id": 0,
  "fps": 27.5,
  "timestamp": 123.40,
  "right_wrist": {"x": 0.52, "y": 0.48, "z": -0.1, "visibility": 0.91},
  "right_elbow": {"x": 0.58, "y": 0.42, "z": -0.1, "visibility": 0.88},
  "right_shoulder": {"x": 0.60, "y": 0.33, "z": -0.1, "visibility": 0.94}
}
```

Calibration/readiness events may use a dedicated type or status event, but should expose:

- `player_id`
- `camera_id`
- readiness state such as `not_visible`, `visible`, `calibrating`, or `ready`
- landmark visibility or angles used by the calibration UI
- a timestamp or server time

## Manual Integration Steps

1. Run `scripts/list_cameras.sh` and write down the indexes for the built-in camera and any USB/Continuity cameras.
2. Start simulated input with `scripts/run_pose_server.sh`, launch Godot with `scripts/run_godot.sh`, and verify single-player tennis receives P1 gestures.
3. Stop the server, leave Godot open, and verify keyboard controls still work for P1 and P2.
4. Start webcam mode with `.conda-env/bin/python -m pose_server.main --select-camera`; select one camera and verify status, debug pose, and P1 gestures.
5. In the integrated calibration UI, switch to two-player shared-camera mode with one camera. Confirm the UI either tracks both players distinctly or shows a clear fallback/readiness state when it cannot.
6. Connect two cameras and run `scripts/run_pose_server_two_player.sh <p1_camera> <p2_camera>`. Verify P1 movement emits `player_id: 1` with P1 `camera_id`, and P2 movement emits `player_id: 2` with P2 `camera_id`.
7. Swap the two arguments and repeat. The player IDs should swap with the camera mapping, not with screen position or detection order.
8. Cover or unplug one camera. Godot should remain running, the affected player should show not-ready/disconnected, and the unaffected player should keep routing.
9. Reconnect the camera and confirm readiness returns without restarting Godot.
