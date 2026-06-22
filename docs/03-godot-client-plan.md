# Godot Client Plan

## Engine Version

Use Godot 4.7 stable. It is installed locally and linked as `godot`.

```sh
godot --version
```

Use standard GDScript first. Do not use Godot .NET unless a later feature truly requires C#.

## Scene Strategy

Keep scenes small and composable.

Core scenes:

- `Main.tscn`: root scene and mode switching
- `TennisGame.tscn`: tennis state machine
- `TennisCourt.tscn`: court, net, bounds, player zones
- `TennisBall.tscn`: ball mesh, collision, movement script
- `PlayerAvatar.tscn`: player visual proxy and racket
- `AIPlayer.tscn`: opponent visual proxy and AI target
- `HUD.tscn`: score, connection state, debug labels

## Script Responsibilities

### `PoseClient.gd`

- Connect to Python WebSocket.
- Poll in `_process`.
- Parse text packets as JSON.
- Validate event fields.
- Emit `gesture_received(event)`.
- Emit `connection_changed(status)`.
- Attempt reconnect with backoff.

### `TennisGame.gd`

- Own match state.
- Start and reset points.
- Handle keyboard fallback input.
- Subscribe to `PoseClient.gd`.
- Pass valid gesture attempts to `ShotResolver.gd`.
- Notify scoring when a point ends.

### `ShotResolver.gd`

- Decide whether a swing can hit the ball.
- Grade timing.
- Convert gesture power and direction into ball velocity.
- Apply difficulty and assist rules.
- Return deterministic shot result objects.

### `TennisBall.gd`

- Own velocity, gravity, bounce, net collision, and bounds checks.
- Emit events for bounce, net hit, out, and point end.
- Keep physics arcade-readable, not fully realistic.

### `TennisAI.gd`

- Predict ball intercept.
- Move AI proxy.
- Decide return quality.
- Miss sometimes based on difficulty.

### `TennisScoring.gd`

- Track arcade score first.
- Provide a later path to real tennis scoring.

## Input Abstraction

Normalize keyboard and webcam inputs into the same internal shape:

```gdscript
{
  "gesture": "forehand",
  "phase": "completed",
  "player_id": 1,
  "power": 0.8,
  "direction": -0.2,
  "confidence": 1.0,
  "source": "keyboard"
}
```

This keeps game logic independent from input source.
`player_id` defaults to player 1 and is clamped to player 1 or player 2 at the Godot event boundary.

## Physics Approach

Use arcade kinematics first:

- Track position and velocity explicitly in `TennisBall.gd`.
- Apply gravity each physics frame.
- Resolve court/net/bounds with simple rules.
- Avoid exact rigid-body tennis simulation until game feel is proven.

Godot physics can still provide collision detection for court/net zones, but shot behavior should be authored through the shot resolver.

## Debug UI

Initial debug overlay:

- WebSocket status
- Latest gesture
- Power
- Direction
- Confidence
- Hit timing result
- Ball state
- AI state

Debug overlay should be toggled with a key, for example `F3`.

## First Godot Milestone Checklist

- [ ] Project opens in Godot 4.7.
- [ ] Main scene runs.
- [ ] Court appears.
- [ ] Ball serves and moves.
- [ ] Keyboard forehand/backhand triggers hit attempts.
- [ ] AI returns the ball.
- [ ] Score updates.
- [ ] Python status messages show in debug overlay.
