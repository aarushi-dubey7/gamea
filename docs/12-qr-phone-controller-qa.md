# QR Phone Controller Design And QA

## Scope

The controller pivot is to replace webcam pose tracking and camera pairing with an iPhone browser controller. Players join from a QR code shown by the desktop app or local server. The phone page requests iOS motion permission, reads `DeviceOrientation` alpha, beta, and gamma values, and streams normalized controller events to the same gameplay boundary Godot already uses for keyboard and WebSocket gesture events.

Use molymove only as a reference for these concepts:

- QR code opens a remote controller URL on the phone.
- iOS requires a user gesture before `DeviceOrientationEvent.requestPermission()`.
- `alpha`, `beta`, and `gamma` are streamed continuously and converted into game intent.

Do not carry over webcam pose tracking, camera-pairing, MediaPipe landmark streaming, or same-camera multiplayer assumptions into the new controller path.

## Process Model

Target local development processes:

```text
phone input server
  -> serves QR landing page and phone controller page
  -> owns static /p1 and /p2 development routes and WebSocket routing
  -> receives phone orientation samples
  -> emits normalized gameplay events
  -> Godot MotionInputClient
  -> sport game controller
```

The current repository uses `pose_server.main` as the integrated phone input server. Legacy webcam diagnostics remain available through explicit `--webcam` and `scripts/test_camera_pose.sh` paths.

## Server Startup

Phone input helper:

```sh
scripts/run_phone_input_server.sh
```

The helper starts `pose_server.main`, which serves phone pages, QR PNG endpoints, and the gameplay WebSocket. Startup should print:

- desktop URL for Godot or local browser preview
- phone URL that can be encoded as QR
- WebSocket endpoint
- LAN host/IP being advertised
- whether HTTPS is enabled

Recommended defaults:

- HTTP host: `0.0.0.0`
- phone page port: `8766`
- gameplay WebSocket host/port: `0.0.0.0:8765` so Godot can connect locally and phones can connect through the LAN host

## Pairing Flow

1. Start the phone input server.
2. Start Godot.
3. Godot or the server displays QR codes for `http://<lan-host>:8766/p1` and `http://<lan-host>:8766/p2`.
4. Player scans the QR code with iPhone Camera.
5. Phone page opens and shows a single permission/start control.
6. User taps the control; the page calls `DeviceOrientationEvent.requestPermission()` when the API exists.
7. After permission is granted, the phone opens `ws://<lan-host>:8765/phone?player=N`.
8. Server maps the static player route/query to a stable `player_id`.
9. Godot receives a status update and then normalized gameplay events.

Tokenized, expiring QR links are future hardening. The current development build intentionally uses static `/p1` and `/p2` routes; invalid player routes should redirect to player 1 or clamp to player ids 1-2.

## One And Two Player Flow

Single player:

- `/p1` binds to `player_id: 1`.
- Keyboard fallback remains active for local development.
- Reloading `/p1` should reconnect player 1 without requiring a scene restart.

Two player:

- The desktop app or server shows two QR codes, one per player.
- Player 1 and player 2 must receive distinct `/p1` and `/p2` routes.
- The server emits `player_id: 1` or `player_id: 2` on every routed event.
- Godot clamps and validates `player_id` at the input boundary, matching the existing two-player event contract.
- If one phone disconnects, the other player should remain connected and keyboard fallback should still work.

## iOS Permission Requirements

iOS Safari requires motion permission to be requested from a user gesture. The phone page must not start streaming until the player taps a visible control.

Implementation expectations:

- Check for `window.DeviceOrientationEvent`.
- If `DeviceOrientationEvent.requestPermission` exists, call it from the tap handler.
- Treat any result other than `granted` as unavailable.
- If the API is missing or denied, show a local fallback state rather than pairing successfully.
- Do not require camera permission.

## LAN And HTTPS Caveats

Phone and desktop must be on the same LAN unless a tunnel is deliberately configured. The QR URL must use a host reachable from the phone; `127.0.0.1` and `localhost` only work on the desktop itself.

Modern iOS motion APIs and WebSocket security can be sensitive to origin security. Prefer HTTPS for phone testing when possible. If development uses HTTP, document the exact iOS/browser version tested and verify that permission and orientation events still fire.

Expected failure cases to surface clearly:

- phone cannot reach desktop host
- certificate warning or invalid local HTTPS certificate
- mixed `https://` page with `ws://` socket instead of `wss://`
- firewall blocks the port
- VPN or guest Wi-Fi isolates clients
- QR contains a stale IP after changing networks

## Expected Event Fields

Raw phone sample sent from browser to server:

```json
{
  "type": "phone_motion",
  "player_id": 1,
  "alpha": 12.4,
  "beta": -18.7,
  "gamma": 42.1,
  "direction": 0.42,
  "power": 0.65,
  "confidence": 0.8
}
```

Normalized gameplay event sent toward Godot:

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
  "timestamp": 12.82,
  "source": "phone"
}
```

Additional status events should include:

- `status` with `pairing_urls`, `qr_image_urls`, and per-player readiness
- `phone_status` with `player_id`, `status`, `pairing_url`, and `qr_image_url`
- Future hardening can add explicit `controller_permission_denied`, `controller_reconnected`, and `pairing_expired` states when tokenized links land.

## Integration Event Field Checklist

| Route | Required fields | Notes |
| --- | --- | --- |
| Phone motion | `type: "phone_motion"`, `player_id`, `alpha`, `beta`, `gamma`, `direction`, `power`, `confidence`, `source: "phone"`, `timestamp` | `player_id` must clamp to `1` or `2`. Alpha/beta/gamma are the phone angle readout shown in Godot. |
| Phone gesture | `type: "gesture"`, `sport`, `player_id`, `gesture`, `phase`, `hand`, `power`, `direction`, `confidence`, `source: "phone"`, `timestamp` | Tennis gestures use `serve`, `forehand`, `backhand`; volleyball gestures use `serve`, `bump`, `set`, `spike`, `block`. |
| Keyboard gesture | Same normalized gesture fields with `source: "keyboard"` | Keyboard remains valid when zero phones are connected. |
| Pairing readiness | `type: "status"` or `type: "phone_status"`, `player_id` when player-specific, `status`, `pairing_url`, `qr_image_url` | Status values expected today are `ready`, `waiting`, `connected`, and `disconnected`. |
| Legacy webcam debug | `type: "debug_pose"`, `fps`, `timestamp`, `right_wrist`, `right_elbow`, `right_shoulder` | Landmark entries contain `x`, `y`, `z`, and `visibility`. `camera_id` is not emitted by the current legacy path; a two-camera branch should add it before QA depends on camera-specific routing. |

## Keyboard Fallback

Keep the current keyboard controls active while phone input is developed:

- Player 1: `Space`, `F`, `B`, `A`, `D`
- Player 2: `U`, `I`, `O`, `J`, `L`

Keyboard input must continue to use `source: "keyboard"` so QA can distinguish fallback events from `source: "phone"`.

## Manual Test Matrix

| Area | Scenario | Expected result |
| --- | --- | --- |
| Server startup | Run `scripts/run_phone_input_server.sh` | Prints phone page URL, QR source URL via status payload, WebSocket endpoint, and LAN host |
| QR pairing | Scan player 1 QR on iPhone | Phone page opens the player 1 route |
| QR pairing | Scan player 2 QR on iPhone | Phone page opens the player 2 route |
| iOS permission | Tap start and grant motion permission | Orientation stream begins and player status becomes connected |
| iOS permission | Deny motion permission | Phone page reports denial; on-phone gesture buttons and keyboard fallback still work |
| LAN reachability | Phone on same Wi-Fi | Phone page and socket connect |
| LAN reachability | Phone on isolated network | Phone page or socket fails with visible diagnostic |
| HTTPS | HTTPS page with secure socket | Permission and streaming work over `wss://` |
| HTTPS | HTTPS page tries `ws://` | Connection fails visibly; server logs mixed socket configuration |
| Single player | Player 1 swings phone | Godot receives `player_id: 1`, `source: "phone"` |
| Two player | Two iPhones scan distinct QR codes | Events route to player 1 and player 2 independently |
| Two player | Player 2 disconnects | Player 1 remains playable; player 2 status shows disconnected |
| Event shape | Send malformed sample | Server rejects or logs validation failure without crashing |
| Fallback | Use keyboard while phone is disconnected | Existing tennis and volleyball fallback controls still work |
| Reconnect | Reload `/p1` or `/p2` | Matching player status reconnects without restarting Godot |

## Integration Gates

Run these before considering the phone controller branch integrated:

```sh
.conda-env/bin/python -m pytest -q
godot --headless --path godot --scene res://scenes/Main.tscn --quit-after 1
scripts/capture_godot_preview.sh
bash -n scripts/run_phone_input_server.sh
```

Phone-specific gates once the implementation exists:

- Phone page is served at the QR URL from a LAN-reachable host.
- QR URL contains an explicit player assignment through `/p1` or `/p2`.
- WebSocket local test can send one `phone_motion` message and observe one normalized server-side event.
- iOS permission flow is verified on a real iPhone, not only desktop Safari.
- Two-player routing sanity test proves simultaneous player 1 and player 2 samples reach Godot with distinct `player_id` values.
- Keyboard fallback still works with zero phones connected.
- Godot handles phone server disconnect and reconnect without scene restart.

## Stale Webcam Pose Cleanup Audit

These files currently contain webcam-pose instructions that should be replaced or marked legacy after the phone-controller implementation lands:

| File | Stale topic | Recommended cleanup |
| --- | --- | --- |
| `README.md` | Webcam/MediaPipe described as the main direction | Keep only as legacy prototype notes; make QR phone controller the primary run path |
| `docs/00-project-overview.md` | Webcam controller goals, same-camera tracking, MediaPipe references | Rewrite project overview around phone browser controller and keep webcam as historical context |
| `docs/01-architecture.md` | Webcam-to-MediaPipe flow and pose server process boundary | Replace with phone input server, QR pairing, orientation stream, and routing boundary |
| `docs/02-build-phases.md` | Phase 3/4 webcam implementation milestones | Replace with phone server, QR UI, iOS permission, orientation classifier, and Godot integration phases |
| `docs/03-godot-client-plan.md` | Normalizes keyboard and webcam input | Rename boundary to generic controller input; add `source: "phone"` |
| `docs/04-python-pose-server-plan.md` | Detailed MediaPipe/camera implementation plan | Mark legacy or move under `docs/legacy/`; create a phone input server plan instead |
| `docs/07-testing-and-verification.md` | Webcam-specific risk, integration, and performance tests | Replace with the integration gates and manual test matrix in this document |
| `docs/08-blockers-and-open-questions.md` | Camera permission, lighting, room setup, MediaPipe API questions | Replace with LAN, HTTPS, iOS permission, QR expiry, and orientation calibration questions |
| `docs/09-preview.md` | Simulated pose server as the default preview input | Keep until phone server exists, then switch preview setup to phone server plus keyboard fallback |
| `docs/10-volleyball-scaffold.md` | Pose/server-only volleyball placeholders | Reword around generic controller events and phone orientation source |
| `docs/11-two-player-state.md` | Webcam emits player 1 only and future camera tracker assigns IDs | Replace with static phone player routes, plus tokenized links when hardening lands |
| `pose_server/README.md` | Webcam pipeline instructions | Mark legacy once replacement server is available |
| `scripts/run_pose_server.sh` | Default simulated pose server | Keep as legacy regression helper or remove after phone preview reaches parity |
| `config/README.md` and `config/game_settings.json` | Camera/debug pose settings | Add phone controller settings and deprecate camera keys |
