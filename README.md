# Motion Sports

Motion Sports is a planned Godot 4 + Python sports game inspired by the intent-based feel of Wii Sports. The primary controller path is now a QR-paired iPhone browser that streams gyro/device-orientation data for movement and swing input.

## Core Direction

- Godot 4.7 handles the 3D game, physics, UI, audio, scoring, AI, and exports.
- Python serves the phone controller page, validates P1/P2 pairing tokens, receives iPhone orientation samples, and sends input events to Godot over a local WebSocket connection.
- Keyboard input and simulated gesture events remain available for fallback testing.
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

Build keyboard-driven tennis in Godot before phone control. That proves the rally loop, shot timing, ball movement, AI return, and scoring without also debugging sensor permissions. Phone orientation gestures then become another input source.

## Current Setup Notes

- Godot 4.7 stable is installed at `/Applications/Godot.app`.
- The `godot` command is linked at `/opt/homebrew/bin/godot`.
- The Python pose-server environment is installed at `.conda-env` using Python 3.12.
- Homebrew Python 3.11/3.12 hit a local `libexpat`/`ensurepip` issue on this machine, so Conda is currently the working Python runtime for this project.

## Run The Prototype Setup

Start the phone controller server:

```sh
scripts/run_phone_controller_server.sh
```

Open the printed pairing dashboard, usually `http://<lan-ip>:8765/pair`, and scan the P1 or P2 QR code with an iPhone on the same network. Keep that server running while Godot is open.

iOS may require HTTPS before motion permission is available. If the phone page cannot start sensors, rerun the server with `--certfile` and `--keyfile`, or use a local HTTPS tunnel.

For fallback testing, start the simulated server instead. It emits timed tennis serve, forehand, and backhand gestures over the same WebSocket path:

```sh
scripts/run_pose_server.sh
```

Open the Godot project:

```sh
scripts/run_godot.sh
```

The app opens to a procedural low-poly mode selector. Choose Tennis or Volleyball, select single-player vs AI or local two-player, optionally enable vertical split-screen for two-player, then press Launch. Tennis starts the existing rally prototype; Volleyball starts the current 2v2 scaffold.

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
- `scripts/run_phone_controller_server.sh`: QR-paired iPhone controller path.
- `scripts/run_pose_server.sh`: simulated gesture playtest path for no-phone testing.

The HUD shows the last gesture, phone orientation summary, timing feedback, ball position, score, and the reason a swing was accepted or missed.
