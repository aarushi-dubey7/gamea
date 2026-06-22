# Python Pose Server Plan

## Runtime

Use Python 3.11+.

Initial dependencies:

```text
opencv-python
mediapipe
numpy
websockets
pytest
```

Current local runtime:

```sh
.conda-env/bin/python -m pose_server.main --source simulated
.conda-env/bin/python -m pose_server.main --source camera --camera-index 0
scripts/test_camera_pose.sh 0
```

On macOS, webcam mode depends on Camera permission for the launcher app. If the diagnostic cannot open the device or captures zero frames, enable Camera access for Terminal, iTerm, VS Code, Codex, or whichever app launched Python in System Settings > Privacy & Security > Camera, then fully restart that app and retry.

MediaPipe 0.10.35+ no longer exposes the legacy `mp.solutions.pose` API. The current tracker supports both legacy Solutions and the newer Tasks API. Tasks mode uses `.cache/pose_landmarker_lite.task` by default, or `POSE_LANDMARKER_MODEL=/absolute/path/to/model.task` for an explicit local model.

Optional later dependencies:

```text
pydantic
rich
```

## Process Responsibilities

The Python server owns:

- webcam selection
- camera frame capture
- MediaPipe pose inference
- landmark normalization
- calibration
- gesture recognition
- event smoothing and debouncing
- debug overlay window
- WebSocket server

It should not own game rules, scoring, or ball physics.

## Module Plan

### `camera.py`

- Open camera device.
- Configure resolution and FPS.
- Read frames.
- Handle camera failures.

### `pose_tracker.py`

- Initialize MediaPipe.
- Run inference on frames.
- Return normalized landmark data.
- Track inference FPS and confidence.

### `calibration.py`

- Capture neutral stance.
- Determine dominant hand.
- Estimate shoulder width and usable motion range.
- Store calibration profile in memory first, then JSON later.

### `gesture_types.py`

- Define gesture event names and event dictionary helpers.
- Keep the JSON contract centralized.

### `gesture_smoother.py`

- Keep wrist history.
- Compute velocity and acceleration.
- Debounce repeated gestures.
- Suppress low-confidence noise.

### `tennis_gestures.py`

Detect:

- `forehand`
- `backhand`
- `serve`

Initial heuristics:

- wrist speed exceeds calibrated threshold
- wrist crosses body relative to shoulders
- arm height is in an expected range
- gesture has a clear start and completion phase
- confidence is high enough

### `volleyball_gestures.py`

Later detection:

- `serve`
- `bump`
- `set`
- `spike`
- `block`

### `websocket_server.py`

- Start local server on `127.0.0.1:8765`.
- Broadcast status and gesture messages.
- Handle clients connecting and disconnecting.
- Avoid blocking pose capture.

### `debug_overlay.py`

- Draw webcam feed.
- Draw skeleton.
- Draw wrist trails.
- Draw current gesture and power.
- Draw calibration hints.

## Tennis Gesture Event Shape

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
  "timestamp": 12.82
}
```

## Calibration Requirements

Minimum calibration:

- User stands centered.
- User chooses or confirms dominant hand.
- Server records shoulder positions.
- Server records neutral wrist location.
- User performs two slow practice swings.

Calibration output:

- dominant hand
- body center x
- shoulder width
- neutral wrist height
- baseline wrist speed
- swing speed threshold

## Gesture Detection Strategy

Use simple heuristics first. Do not train a model for v1.

Forehand:

- dominant wrist moves across the body in the forehand direction
- speed exceeds threshold
- wrist is between hip and shoulder height
- shoulder/wrist geometry matches a swing rather than a wave

Backhand:

- dominant wrist starts across the body
- wrist moves outward in the opposite direction
- speed exceeds threshold
- event is not within debounce cooldown

Serve:

- wrist starts above shoulder or rises above shoulder
- upward or downward swing has enough speed
- Godot is currently in serve-ready state, or server emits a generic serve event that Godot can ignore if not valid

## Event Rate Rules

For gameplay:

- Send only completed gesture events.
- Do not stream raw landmarks every frame.
- Debounce repeated swing events for about 300-600 ms.

For debug:

- Optional debug pose events can be sent at lower rate, for example 5-10 Hz.

## Python Milestone Checklist

- [x] Camera diagnostic reports open/frame capture success or permission/device failure.
- [ ] Camera opens on this machine with macOS permission granted.
- [ ] MediaPipe detects one person.
- [ ] Debug overlay draws skeleton.
- [ ] Dominant wrist trail is visible.
- [ ] Forehand prints event.
- [ ] Backhand prints event.
- [ ] Serve prints event.
- [ ] WebSocket client receives events.
- [ ] Low-confidence frames do not emit gameplay events.
