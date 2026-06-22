# Build Phases

## Phase 0: Tooling And Skeleton

Goal: create the repo structure, install tools, and prove Godot and Python can communicate.

Use:

- Godot 4.7 stable
- Python 3.11+
- `opencv-python`
- `mediapipe`
- `numpy`
- `websockets`
- `pytest`
- settings in `config/game_settings.json`

Deliverables:

- Godot opens the project.
- Python server starts without crashing.
- Godot connects to `ws://127.0.0.1:8765`.
- Godot prints a received status message.

Acceptance test:

- Start Python server.
- Start Godot scene.
- Confirm the game displays `Pose server connected`.

## Phase 1: Shared Game Shell And Tennis Playground

Goal: build the shared game shell and the tennis game without webcam input.

Build:

- sport selection between tennis and volleyball placeholder entries
- single-player and two-player mode flags
- vertical split-screen camera layout scaffold
- 3D court from primitive meshes
- Net from simple geometry
- Ball as a Godot physics body with a sphere mesh
- Player and AI as capsules
- Racket as a box or capsule
- Keyboard controls for serve, forehand, backhand, and aim

Controls:

- `Space`: serve or start point
- `F`: forehand
- `B`: backhand
- Arrow keys or `A/D`: aim left/right
- `R`: reset point

Deliverables:

- Serve starts a rally.
- Player can return the ball with keyboard timing.
- AI can return the ball.
- Score updates on misses and out-of-bounds.
- Two-player vertical split-screen can be toggled even before full two-player gameplay is complete.

Acceptance test:

- A complete point can be played with only the keyboard.

## Phase 2: Tennis Shot Resolver

Goal: make hits feel like Wii Sports-style intent mapping.

Build:

- `ShotResolver.gd`
- hit-zone checks
- timing grades
- power-to-speed mapping
- direction-to-angle mapping
- confidence gate

Timing grades:

- `perfect`: strong, accurate return
- `good`: normal return
- `early`: higher, weaker return
- `late`: wider, weaker return
- `miss`: no valid contact

Deliverables:

- Player can feel early/good/perfect/late windows.
- Same input values produce deterministic ball velocities.
- Debug overlay shows timing result.

Acceptance test:

- Keyboard gesture events can produce all timing grades in predictable scenarios.

## Phase 3: Python Pose Tracking Sandbox

Goal: prove motion input before connecting it to gameplay.

Build:

- webcam capture
- MediaPipe pose tracking
- skeleton overlay
- wrist trails
- wrist speed display
- forehand, backhand, and serve detection
- right-handed calibration and neutral stance
- standing/seated calibration mode
- camera selection prompt or menu

Deliverables:

- Python debug window shows pose and wrist trails.
- Python prints gesture events with power, direction, and confidence.

Acceptance test:

- A right-handed swing can be detected after calibration.
- User can choose a camera if multiple are available.

## Phase 4: Python To Godot Input Integration

Goal: replace keyboard swing events with webcam gesture events.

Build:

- Godot `PoseClient.gd`
- gesture event parsing
- event signal dispatch
- reconnect logic
- optional keyboard fallback when disconnected

Deliverables:

- Webcam forehand/backhand can trigger tennis hit attempts.
- Webcam serve can start a point.
- Keyboard fallback remains available.
- Bad or malformed JSON does not crash the game.
- Debug pose data can be streamed to Godot for overlay work.

Acceptance test:

- Swinging during the hit window returns the ball.
- Swinging outside the hit window misses or is ignored.

## Phase 5: AI Opponent And Scoring

Goal: complete the one-player tennis loop.

Build:

- ball landing prediction
- AI movement toward intercept position
- AI return timing
- difficulty tuning
- arcade scoring
- point reset
- simple start/restart UI

Deliverables:

- First-to-7 arcade match.
- AI can miss based on difficulty.
- Player can restart match.

Acceptance test:

- A full match can be completed without developer intervention.

## Phase 6: Presentation Polish

Goal: make the tennis prototype presentable without overinvesting in assets.

Build:

- simple menu
- pause state
- audio feedback
- trail or impact effects
- better court materials
- improved racket and player proxy
- optional low-poly avatar import

Deliverables:

- Demo can be played by someone who did not build it.
- Visuals clearly communicate player zone, ball path, and score.

Acceptance test:

- New player can complete a match after one calibration pass.

## Phase 7: Volleyball Prototype

Goal: reuse the pose server and Godot framework for 2v2 volleyball.

Build:

- volleyball court
- volleyball ball rules
- gestures: serve, bump, set, spike, block
- AI teammate
- AI opponent team
- same-team two-human mode path

First volleyball flow:

```text
User bumps
  -> AI teammate sets
  -> User spikes
  -> AI opponent receives
```

Deliverables:

- One-player plus AI teammate volleyball rally.

Acceptance test:

- User can serve, bump, and spike in a complete rally.

## Phase 8: Multiplayer Implementation

Goal: implement local two-player modes after one-player games are stable.

Options:

- Same-camera two-player mode
- Two-camera local multiplayer
- Keyboard plus webcam hybrid
- Vertical split-screen rendering

Recommendation:

- Prototype two-camera local multiplayer before same-camera tracking, because same-camera player identity swapping is harder.

Deliverables:

- Two-player tennis prototype.
- Two-player 2v2 volleyball with both humans allowed on the same team.
- Vertical split-screen view that keeps both players oriented.
