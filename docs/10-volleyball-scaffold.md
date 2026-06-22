# Volleyball Scaffold

## Scope

Volleyball is planned as low-poly arcade 2v2. The current placeholder is a playable MVP loop:

- primitive court, net, posts, four player markers, and ball marker
- simple built-in Godot rigid-body ball with arcade trajectories
- state flow for `serve_ready`, `rally`, `team_touch_1`, `team_touch_2`, `team_touch_3`, `point_ended`, and `match_ended`
- 2v2 assignment data for one human plus AI teammate against two AI opponents
- same-team two-human assignment for local cooperative volleyball
- gesture entry points that consume the existing Python pose event dictionary
- keyboard fallback controls for serve, bump, set, spike, block, and aim
- placeholder AI teammate/opponent responses, scoring, and automatic point reset

Full player locomotion, rotations, real blocking collisions, tuned volleyball rules, and polished animation are left for later gameplay work.

## Godot Files

- `godot/scripts/Volleyball/VolleyballGame.gd` owns the volleyball scaffold.
- `godot/scenes/VolleyballPreview.tscn` opens the volleyball loop directly without changing the main tennis scene.
- `godot/scripts/Main.gd` can instantiate volleyball when `sports.default` is set to `volleyball` in `config/game_settings.json`.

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
  -> serve gesture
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

The placeholder also watches for ball crossing, out-of-bounds, and floor-down events. The serving team becomes the point winner, the next serve is prepared after a short reset, and the match ends at the configured `points_to_win`.

## Pose Event Reuse

Volleyball reuses the same WebSocket event shape already consumed by `PoseClient.gd`:

```json
{
  "type": "gesture",
  "sport": "volleyball",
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

## Keyboard Playtest

Open volleyball directly:

```sh
godot --path godot --scene res://scenes/VolleyballPreview.tscn
```

Player one:

```text
Space serve
F bump
S set
E spike
Q block
A/D aim
```

Player two same-team fallback:

```text
Y serve
U bump
I set
O spike
P block
J/L aim
```

To exercise volleyball through the app shell, set `sports.default` to `volleyball` in `config/game_settings.json` and run `scripts/run_godot.sh`. Keep `multiplayer.same_team_volleyball` true to show both local humans assigned to Team A when `multiplayer.two_player` is true.

## Next Gameplay Steps

1. Add a visible sport selection UI instead of editing config.
2. Add broad intent zones for bump, set, spike, and block timing.
3. Add player movement, rotations, and net-front block collision volumes.
4. Tune AI target selection and difficulty.
5. Add volleyball-specific pose classification in the Python server.
