# Architecture Plan

## High-Level Flow

```text
Webcam
  -> Python OpenCV capture
  -> MediaPipe pose tracking
  -> gesture detector and calibration
  -> local WebSocket event stream
  -> Godot PoseClient
  -> sport game controller
  -> shot resolver
  -> ball, AI, score, UI, audio
```

## Process Boundary

Run two local processes:

- `pose_server`: Python process that owns webcam and pose inference.
- `godot`: Godot game process that owns gameplay and rendering.

Godot should not import MediaPipe or talk directly to the webcam in the first implementation.

## Repository Structure

```text
motion-sports/
  README.md
  docs/
  pose_server/
    requirements.txt
    main.py
    camera.py
    pose_tracker.py
    gesture_types.py
    gesture_smoother.py
    tennis_gestures.py
    volleyball_gestures.py
    websocket_server.py
    calibration.py
    debug_overlay.py
    tests/
  godot/
    project.godot
    scenes/
      Main.tscn
      Tennis/
        TennisCourt.tscn
        TennisBall.tscn
        TennisGame.tscn
        PlayerAvatar.tscn
        AIPlayer.tscn
      Shared/
        HUD.tscn
        DebugOverlay.tscn
    scripts/
      Shared/
        PoseClient.gd
        GestureEvent.gd
        GameConfig.gd
        SplitScreenManager.gd
      Tennis/
        TennisGame.gd
        TennisBall.gd
        ShotResolver.gd
        TennisAI.gd
        TennisScoring.gd
      Volleyball/
        VolleyballGame.gd
        VolleyballBall.gd
        VolleyballAI.gd
  assets/
    source/
    imported/
    licenses/
```

## WebSocket Protocol

Default local endpoint:

```text
ws://127.0.0.1:8765
```

Python should send high-level events, not raw landmark frames, for gameplay.

Example connection status message:

```json
{
  "type": "status",
  "status": "ready",
  "server_time": 12.45
}
```

Example tennis gesture:

```json
{
  "type": "gesture",
  "sport": "tennis",
  "player_id": 1,
  "gesture": "forehand",
  "phase": "completed",
  "hand": "right",
  "power": 0.78,
  "direction": -0.22,
  "confidence": 0.91,
  "timestamp": 12.82
}
```

Example debug event, optional after gameplay works:

```json
{
  "type": "debug_pose",
  "fps": 28.7,
  "dominant_wrist": {"x": 0.61, "y": 0.47, "z": -0.12},
  "dominant_elbow": {"x": 0.55, "y": 0.51, "z": -0.10}
}
```

## Event Contract

Godot can trust that every gameplay event has:

- `type`
- `sport`
- `player_id` clamped to `1` or `2`
- `gesture`
- `phase`
- `power` from `0.0` to `1.0`
- `direction` from `-1.0` left to `1.0` right
- `confidence` from `0.0` to `1.0`
- `timestamp`

Godot should still validate fields because local development messages may be malformed.

## Settings

Project defaults live in `config/game_settings.json`. Godot and Python should both read from this file instead of duplicating defaults for:

- enabled sports
- scoring mode
- camera selection behavior
- debug pose streaming
- single-player and two-player flags
- split-screen mode
- dominant hand
- seated/standing calibration
- minimum hardware assumptions

## Latency Budget

Target budget for webcam swing to Godot shot:

- Camera frame capture: 10-35 ms
- Pose inference: 10-50 ms depending on model and machine
- Gesture detection and smoothing: under 5 ms
- WebSocket transfer: under 5 ms on localhost
- Godot frame response: 16.7 ms at 60 FPS

The practical target is under 120 ms from visible swing completion to game response.

## Failure Modes

Godot should handle:

- Pose server is not running
- WebSocket disconnects
- Camera permission denied
- No person detected
- Low-confidence tracking
- Duplicate gesture events
- Gesture event arrives outside the tennis hit window
- Split-screen mode with one or two local players
- Physics body sleeping, tunneling, or stale velocities

Python should handle:

- Camera unavailable
- MediaPipe model missing
- User too close or too far from camera
- Low lighting
- Multiple people in frame
- Dropped websocket clients
- User camera selection
- Standing and seated calibration profiles
