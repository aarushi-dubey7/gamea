# Motion Sports

Motion Sports is a planned Godot 4 + Python phone-controller sports game inspired by the intent-based feel of Wii Sports. The controller direction has pivoted from webcam pose tracking to iPhone browser controllers joined by pairing URL/QR code and driven by device-orientation data.

The existing webcam/MediaPipe pose server remains in the repository as a legacy prototype and regression path, but the primary MVP input path is now phone motion over WebSocket.

## Core Direction

- Godot 4.7 handles the 3D game, physics, UI, audio, scoring, AI, and exports.
- Python hosts the phone pairing page, receives device orientation and motion events, normalizes them into controller-like events, and streams them to Godot.
- Python sends high-level gesture events to Godot over a local WebSocket connection.
- Keyboard input remains the development fallback.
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
- [QR Phone Controller Design And QA](./docs/12-qr-phone-controller-qa.md)

## Recommended First Implementation Target

Build and preserve keyboard-driven tennis in Godot while the QR phone controller lands. That keeps the rally loop, shot timing, ball movement, AI return, scoring, and two-player routing testable without depending on iOS permission, LAN reachability, or phone WebSocket setup. Keyboard input remains the fallback while phone gestures become the primary input.

## Current Setup Notes

- Godot 4.7 stable is installed at `/Applications/Godot.app`.
- The `godot` command is linked at `/opt/homebrew/bin/godot`.
- The Python input-server environment is installed at `.conda-env` using Python 3.12.
- Homebrew Python 3.11/3.12 hit a local `libexpat`/`ensurepip` issue on this machine, so Conda is currently the working Python runtime for this project.
- `scripts/run_pose_server.sh` now starts the phone pairing and motion input server by default. Webcam mode is legacy and must be requested explicitly with `--webcam`.

## Run The Prototype Setup

Start the phone input server. It prints LAN pairing URLs and serves player pages at `/p1` and `/p2`:

```sh
scripts/run_pose_server.sh
```

Open the Player 1 or Player 2 URL on each phone, tap **Enable Motion**, then swing the phone or use the on-phone gesture buttons. Godot mirrors the P1/P2 URLs in the setup screen and shows connection status plus the last alpha/beta/gamma values. The QR panel is currently a documented placeholder; use the visible URL until a QR image endpoint or Godot QR dependency is added.

Legacy webcam testing remains available when needed:

```sh
scripts/test_camera_pose.sh 0
.conda-env/bin/python -m pose_server.main --webcam --camera-index 0
```

Open the Godot project:

```sh
scripts/run_godot.sh
```

The app opens to a procedural low-poly mode selector and phone pairing panel. Choose Tennis or Volleyball, select single-player vs AI or local two-player, optionally enable vertical split-screen for two-player, pair phones if desired, then press Launch. Tennis starts the existing rally prototype; Volleyball starts the current 2v2 scaffold.

Capture a preview screenshot without opening the Godot editor:

```sh
scripts/capture_godot_preview.sh
```

Run checks:

```sh
.conda-env/bin/python -m pytest -q
godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1
godot --headless --path godot --scene res://scenes/VolleyballPreview.tscn --quit-after 1
bash -n scripts/run_pose_server.sh
```

## Tennis Playtest Controls

- `Space`: serve when the HUD says `serve_ready`.
- `F`: forehand swing.
- `B`: backhand swing.
- `A` / `D`: aim left or right before serving or swinging.
- `scripts/run_pose_server.sh`: phone pairing and motion input server.

The HUD shows the last gesture, phone orientation summary, timing feedback, ball position, score, and the reason a swing was accepted or missed. The legacy webcam path is still available with `.conda-env/bin/python -m pose_server.main --webcam`, but the default path no longer depends on a camera.
