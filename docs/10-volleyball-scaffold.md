# Volleyball Scaffold

## Scope

Volleyball is planned as low-poly arcade 2v2. The first scaffold is intentionally small:

- primitive court, net, posts, four player markers, and ball marker
- simple arcing ball marker that moves between team receive zones
- state outline for `serve_ready`, `rally`, `team_touch_1`, `team_touch_2`, `team_touch_3`, and `point_ended`
- 2v2 assignment data for one human plus AI teammate against two AI opponents
- same-team two-human assignment for local cooperative volleyball
- gesture entry points that consume the existing Python pose event dictionary
- keyboard fallback actions for serve, bump, set, spike, and block

Full volleyball physics, player movement, rotations, blocking collisions, and scoring rules are left for later gameplay work.

## Godot Files

- `godot/scripts/Volleyball/VolleyballGame.gd` owns the volleyball scaffold.
- `godot/scenes/VolleyballPreview.tscn` opens the scaffold directly without changing the main tennis scene.

`Main.tscn` still starts tennis by default. This keeps tennis stable while volleyball systems are built out.

## Team Assignment Model

Volleyball always creates two teams with two slots each.

Single player:

```text
Team A: human_1, ai_teammate
Team B: ai_opponent_1, ai_opponent_2
```

Two humans on the same volleyball team:

```text
Team A: human_1, human_2
Team B: ai_opponent_1, ai_opponent_2
```

Each slot carries:

- `id`
- `role`
- `human_controlled`
- `spawn`

The next gameplay pass can attach camera ownership, input source, avatar scene, and AI behavior to these slots without changing the basic team contract.

## State Outline

```text
serve_ready
  -> serve gesture or Space
rally
  -> first valid team contact
team_touch_1
  -> second valid team contact
team_touch_2
  -> third valid team contact
team_touch_3
  -> ball crosses net, point ends, or fault occurs
point_ended
  -> reset_for_next_serve()
serve_ready
```

The scaffold tracks `active_team` and `team_touch_count`. A fourth touch awards the point to the opposing team.

The playable placeholder now uses the same states during a rally:

- serve starts from the serving side and sends the marker over the net
- each receiving team starts at touch count 0
- bump/set/spike advance `team_touch_1`, `team_touch_2`, and `team_touch_3`
- spike or a third touch sends the marker across the net
- after a short deterministic rally cap, the last attacking team wins the point and the game returns to `serve_ready`

## Keyboard Controls

The volleyball preview has keyboard fallback controls for local development:

```text
Space  serve
B      bump
S      set
K      spike
L      block
```

`serve` reuses the shared Space action. The other volleyball controls use volleyball-specific input actions so tennis internals can stay unchanged.

## Placeholder Rally AI

The current team model remains:

```text
Team A: human_1, ai_teammate
Team B: ai_opponent_1, ai_opponent_2
```

When the ball reaches Team A, the human can touch it with bump/set/spike/block. If the human does not act, the AI teammate continues with a bump, set, and spike sequence. Team B is fully AI-controlled and responds with the same placeholder sequence.

This is intentionally not volleyball strategy yet. The AI does not position, choose tactical shots, read player intent, or collide with the ball. It only keeps the arcade scaffold moving so bump/set/spike timing and state transitions can be tested.

## Pose Event Reuse

Volleyball reuses the same WebSocket event shape already consumed by `PoseClient.gd`:

```json
{
  "type": "gesture",
  "sport": "volleyball",
  "player_id": 2,
  "gesture": "bump",
  "phase": "completed",
  "hand": "both",
  "power": 0.72,
  "direction": 0.15,
  "confidence": 0.88,
  "timestamp": 14.2
}
```

The Godot side requires the same core fields as tennis:

- `gesture`
- `player_id`
- `power`
- `direction`
- `confidence`

Volleyball-specific gesture names planned for the Python server:

- `serve`
- `bump`
- `set`
- `spike`
- `block`

The Python pose server should continue to emit only completed gameplay gestures and lower-rate debug pose events. Godot owns volleyball state validation, so it can ignore a valid `serve` when the volleyball state is not `serve_ready`.

## Next Gameplay Steps

1. Add a sport selection flow that can instantiate tennis or volleyball without changing `Main.tscn` manually.
2. Replace marker interpolation with a simple physics body once gameplay timing is proven.
3. Add broad intent zones for bump, set, spike, and block timing.
4. Add AI teammate positioning and opponent returns using the team slot data.
5. Add volleyball scoring and serve alternation.
6. Add actual two-human same-team input routing.
