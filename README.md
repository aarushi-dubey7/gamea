# Motion Sports

Motion Sports is a planned Godot 4 + Python webcam sports game inspired by the intent-based feel of Wii Sports. The first target is a one-player tennis prototype controlled by webcam swing gestures, followed by volleyball using the same pose-input pipeline.

## Core Direction

- Godot 4.7 handles the 3D game, physics, UI, audio, scoring, AI, and exports.
- Python handles webcam capture, MediaPipe pose tracking, gesture detection, calibration, and debug overlays.
- Python sends high-level gesture events to Godot over a local WebSocket connection.
- The first playable version uses primitive Godot meshes before downloading or integrating polished assets.
- Tennis and 2v2 volleyball are both planned sports.
- Single-player vs AI and local two-player are both target modes.
- Two-player uses vertical split-screen.
- Visual style target is low-poly arcade with Wii Sports simplicity.
- Game defaults live in [config/game_settings.json](./config/game_settings.json).

## Planning Docs

- [Project Overview](./docs/00-project-overview.md)
- [Architecture Plan](./docs/01-architecture.md)
- [Build Phases](./docs/02-build-phases.md)
- [Godot Client Plan](./docs/03-godot-client-plan.md)
- [Python Pose Server Plan](./docs/04-python-pose-server-plan.md)
- [Gameplay Systems Plan](./docs/05-gameplay-systems.md)
- [Assets Plan](./docs/06-assets-plan.md)
- [Testing And Verification Plan](./docs/07-testing-and-verification.md)
- [Blockers And Open Questions](./docs/08-blockers-and-open-questions.md)
- [Preview Instructions](./docs/09-preview.md)
- [Volleyball Scaffold](./docs/10-volleyball-scaffold.md)
- [Two-Player Input and Split-Screen State](./docs/11-two-player-state.md)

## Recommended First Implementation Target

Build keyboard-driven tennis in Godot before webcam control. That proves the rally loop, shot timing, ball movement, AI return, and scoring without also debugging pose tracking. Once keyboard tennis works, webcam gestures become another input source.

## Current Setup Notes

- Godot 4.7 stable is installed at `/Applications/Godot.app`.
- The `godot` command is linked at `/opt/homebrew/bin/godot`.
- The Python pose-server environment is installed at `.conda-env` using Python 3.12.
- Homebrew Python 3.11/3.12 hit a local `libexpat`/`ensurepip` issue on this machine, so Conda is currently the working Python runtime for this project.

## Run The Prototype Setup

Start the simulated pose server. This does not request webcam permission; it emits a timed tennis serve, forehand, and backhand sequence over the same WebSocket path used by webcam gestures:

```sh
scripts/run_pose_server.sh
```

Open the Godot project:

```sh
scripts/run_godot.sh
```

The app opens to a procedural low-poly mode selector. When `camera.stream_debug_pose_to_godot` is enabled, the Camera Setup view appears after loading so you can check framing before gameplay. Choose Tennis or Volleyball, select single-player vs AI or local two-player, optionally enable vertical split-screen for two-player, then press Launch. Tennis starts the existing rally prototype; Volleyball starts the current 2v2 scaffold.

The Camera Setup view can also be opened from the mode selector. It shows the latest `debug_pose` frame per player, camera/player assignment selectors, pose landmarks when available, normalized center and height, confidence/visibility, and readiness checks for centered body, enough visible landmarks, right hand visibility, and stance bounds. Enable the bypass checkbox for keyboard-only or simulated pose-server testing.

Capture a preview screenshot without opening the Godot editor:

```sh
scripts/capture_godot_preview.sh
```

Run checks:

```sh
.conda-env/bin/python -m pytest -q
godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1
godot --headless --path godot --scene res://scenes/VolleyballPreview.tscn --quit-after 1
```

## Tennis Playtest Controls

- `Space`: serve when the HUD says `serve_ready`.
- `F`: forehand swing.
- `B`: backhand swing.
- `A` / `D`: aim left or right before serving or swinging.
- `scripts/run_pose_server.sh`: simulated gesture playtest path for no-webcam testing.

The HUD shows the last gesture, pose FPS, timing feedback, ball position, score, and the reason a swing was accepted or missed. For webcam testing, run `.conda-env/bin/python -m pose_server.main`; if macOS blocks camera access, grant permission to the terminal app used to launch the server and restart that app. For an interactive camera prompt, run `.conda-env/bin/python -m pose_server.main --select-camera`.
