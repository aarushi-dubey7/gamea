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

## Recommended First Implementation Target

Build keyboard-driven tennis in Godot before webcam control. That proves the rally loop, shot timing, ball movement, AI return, and scoring without also debugging pose tracking. Once keyboard tennis works, webcam gestures become another input source.

## Current Setup Notes

- Godot 4.7 stable is installed at `/Applications/Godot.app`.
- The `godot` command is linked at `/opt/homebrew/bin/godot`.
- The Python pose-server environment is installed at `.conda-env` using Python 3.12.
- Homebrew Python 3.11/3.12 hit a local `libexpat`/`ensurepip` issue on this machine, so Conda is currently the working Python runtime for this project.

## Run The Prototype Setup

Start the simulated pose server:

```sh
scripts/run_pose_server.sh
```

Open the Godot project:

```sh
scripts/run_godot.sh
```

Capture a preview screenshot without opening the Godot editor:

```sh
scripts/capture_godot_preview.sh
```

Run checks:

```sh
.conda-env/bin/python -m pytest -q
godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1
```

## Tennis MVP Playtest

The current Godot scene loads directly into single-player arcade tennis against an AI opponent. The match uses the arcade scoring values from `config/game_settings.json`; by default it is first to 7 points.

Keyboard fallback controls:

- `Space`: serve from `serve_ready`; after match end, starts a new match.
- `A` / `D`: aim left or right and move the player avatar laterally.
- `F`: forehand return.
- `B`: backhand return.
- `R`: reset the match at any time.

Webcam pose events use the same match loop: `serve`, `forehand`, and `backhand` gestures are accepted from the Python pose server. If the pose server is not connected, the keyboard controls remain fully playable.

Rally rules are intentionally arcade-simple. Serve with `Space`, wait for the AI return to cross onto the player side, then hit with `F` or `B` while the ball is near the baseline hitting zone. The HUD shows pose status, score, current state, aim, target side, bounce count, and timing feedback. A moving target marker, ball trail, and impact pulse provide basic visual feedback for serve, bounce, hit, miss, and point outcomes.
