# Two-Player Input and Split-Screen State

## Current Scope

Two-player mode is structural plumbing only. It routes local input events with `player_id` values of `1` or `2`, exposes a vertical split-screen preview, and lets tennis or the volleyball scaffold receive player-tagged gesture dictionaries.

It does not implement complete two-human tennis or volleyball rules yet.

## Event Contract

Keyboard, simulated, and webcam gesture events use the same core shape:

```json
{
  "type": "gesture",
  "sport": "tennis",
  "player_id": 2,
  "gesture": "forehand",
  "phase": "completed",
  "hand": "right",
  "power": 0.8,
  "direction": 0.25,
  "confidence": 1.0,
  "source": "keyboard"
}
```

`player_id` is clamped to `1` or `2`. Missing `player_id` defaults to player 1 so existing webcam and older simulated events still work.

## Keyboard Fallbacks

Player 1:

- `Space`: serve
- `F`: tennis forehand or volleyball bump
- `B`: tennis backhand or volleyball set
- `A` / `D`: tennis aim left/right

Player 2:

- `U`: serve
- `I`: tennis forehand or volleyball bump
- `O`: tennis backhand or volleyball set
- `J` / `L`: tennis aim left/right

Volleyball `spike` and `block` remain pose/server-only placeholders until the volleyball gameplay pass defines practical keyboard mappings.

## Settings

`config/game_settings.json` controls the default runtime mode:

```json
{
  "sports": {"default": "tennis"},
  "multiplayer": {
    "two_player": true,
    "split_screen": "vertical",
    "same_team_volleyball": true
  }
}
```

`sports.default` can be set to `tennis` or `volleyball`. `multiplayer.two_player` plus `multiplayer.split_screen: "vertical"` enables the split-screen preview. Other split modes fall back to normal single-camera rendering.

## Split-Screen Preview

`SplitScreenManager.gd` owns the vertical preview. It creates two `SubViewportContainer` halves, shares the main 3D world, and reparents the two cameras into separate subviewports. Disabling two-player mode tears the preview down and restores the player-one camera to normal single-player rendering.

The preview is meant to verify camera ownership and readability. It is not final couch co-op UI.

## Camera Setup State

`CalibrationDebugView.gd` is the Godot-side camera setup and debug pose view. It is shown automatically after loading when `camera.stream_debug_pose_to_godot` is enabled, and it can be opened manually from the mode selector. It supports one-player and two-player selection, shows the selected P1/P2 camera mapping, and keeps a live pose panel for each player.

The view accepts sparse current debug events and richer future telemetry:

```json
{
  "type": "debug_pose",
  "player_id": 1,
  "camera_id": "0",
  "fps": 28.7,
  "right_wrist": {"x": 0.54, "y": 0.45, "z": -0.1, "visibility": 0.9},
  "landmarks": {
    "right_shoulder": {"x": 0.50, "y": 0.35, "visibility": 0.96}
  },
  "angles": {"right_elbow": 142.0}
}
```

Missing `player_id` still defaults to player 1. Missing `camera_id` displays as `auto`. Readiness checks are intentionally conservative: player centered, enough body visible, right hand visible, and stance/body-height bounds. The bypass checkbox allows keyboard and simulated testing without full-body webcam telemetry.

The camera assignment controls do not yet send commands to Python. They are a Godot-side view of the selected mapping plus observed camera IDs. Real assignment requires the Python server to emit stable `camera_id` and `player_id` values for each pose stream, or to expose a command channel for reassignment. For current webcam testing, choose the camera before startup with `.conda-env/bin/python -m pose_server.main --select-camera`.

## Remaining Gaps

- Tennis still scores as player 1 versus AI; player 2 input is tagged and visible but does not own separate gameplay rules.
- Volleyball still has placeholder state transitions and markers rather than full ball physics, rotations, or 2v2 rules.
- Webcam capture currently emits player 1 events unless a future multi-camera or multi-person tracker assigns player IDs.
- Camera Setup has player-specific debug panels, but no persisted calibration profiles or backend reassignment command yet.
- No per-player gameplay HUD panels or per-player camera follow behavior exist yet.
