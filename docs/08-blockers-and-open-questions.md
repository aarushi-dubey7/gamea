# Blockers And Open Questions

## Current Blockers

### Camera Permission Is Unknown

The Python pose server will need macOS camera permission. We cannot verify this until implementation starts and the camera process is run.

### Homebrew Python Is Not Usable For This Project Yet

Homebrew Python 3.11 and 3.12 hit a local `libexpat` import failure during `ensurepip`. The project is using a local Conda environment at `.conda-env` instead, and that environment successfully installed the pose-server dependencies.

### Physical Play Space Is Unknown

Gesture thresholds depend on:

- distance from webcam
- lighting
- whether the user is standing or seated
- camera height
- room width
- right-handed or left-handed play

The first implementation should include calibration and keyboard fallback because these variables are unknown.

### Asset Licenses Must Be Checked Before Import

Primitive meshes require no license work. Any downloaded models, sounds, textures, or animations need license notes before they are committed.

## Product Decisions

- Build both tennis and volleyball.
- Expect standing play, but allow seated play.
- Implement right-handed play first.
- Use arcade scoring first.
- Serving should be webcam-controlled.
- Support single-player against AI and two-player modes.
- Use vertical split-screen for two-player mode.
- Volleyball should be 2v2.
- In volleyball, two human players can play on the same team.
- Visual style is low-poly arcade with Wii Sports simplicity.

## Technical Decisions

- Let the user select the camera.
- Target Apple M1 or comparable recent laptop CPU, 8 GB RAM, and a 720p 30 FPS webcam as the minimum practical hardware.
- Stream debug pose data to Godot for the first implementation.
- Use whichever MediaPipe API works best in practice; start with the current Python MediaPipe package already installed in `.conda-env`.
- Store settings in JSON from the start.
- Use Godot built-in physics for the ball, while keeping hit decisions intent-based.

## Recommended Decisions Before Implementation

- Build tennis first.
- Use arcade scoring to 7 for MVP.
- Support keyboard fallback from day one.
- Support dominant-hand calibration from day one.
- Use primitive meshes until the swing-to-shot loop is fun.
- Use WebSocket events only for completed gestures in v1.
- Use the installed Godot 4.7 build.
- Keep `config/game_settings.json` as the source of project defaults.

## Non-Blocking Later Decisions

- Real tennis scoring
- Avatar animation system
- Asset pack selection
- Export targets
- Game title and branding
