# Gameplay Systems Plan

## Design Principle

Use Godot built-in physics for the ball and intent-based arcade decisions for hits. The game should ask:

```text
Did the player swing with plausible timing and direction?
```

It should not ask:

```text
Did the tracked wrist physically collide with the exact ball mesh?
```

This makes the game more playable with consumer webcams and variable room setups while still letting Godot handle rigid body movement, collision, bounces, and net/court contacts.

## Tennis State Machine

Recommended states:

- `boot`
- `menu`
- `calibration_wait`
- `match_intro`
- `serve_ready`
- `serve_in_motion`
- `rally`
- `point_ended`
- `match_ended`
- `paused`

## Point Flow

```text
serve_ready
  -> player serve input
  -> serve_in_motion
  -> rally
  -> player hit window or AI hit window
  -> valid return or miss
  -> point_ended
  -> serve_ready or match_ended
```

## Hit Zones

Use invisible zones instead of exact racket collision:

- Player hit zone: near player's side baseline.
- AI hit zone: near AI side.
- Net zone: middle obstruction.
- Out zones: outside court bounds after bounce or landing.

The ball is hittable when:

- it is on the player's side,
- it is inside a broad hit depth range,
- it is within the expected vertical range,
- it has not already been hit during this pass.

## Shot Resolution

Inputs:

- gesture type
- gesture power
- gesture direction
- confidence
- ball position
- ball velocity
- timing offset
- player assist setting

Outputs:

- shot quality
- impulse or velocity change applied to the physics ball
- target landing point
- visual/audio feedback

## Timing Windows

Example starting values:

- Perfect: within 120 ms of ideal hit moment
- Good: within 250 ms
- Early/late: within 450 ms
- Miss: outside 450 ms or below confidence threshold

These numbers should be tuned by playtesting.

## Power Mapping

Example:

```text
shot_speed = lerp(min_speed, max_speed, power)
```

Clamp power to avoid accidental spikes:

```text
effective_power = clamp(power, 0.2, 0.95)
```

Use confidence as a limiter:

```text
if confidence < 0.55:
  ignore event
if confidence < 0.75:
  reduce accuracy
```

## Direction Mapping

`direction` is normalized:

- `-1.0`: hard left
- `0.0`: center
- `1.0`: hard right

Shot resolver maps direction into a court target, with assist:

- perfect shots can use a wider target range
- late shots drift wide
- early shots float shallow
- low-confidence shots trend safer or weaker

## AI Opponent

AI inputs:

- ball position
- ball velocity
- difficulty
- target rally length
- player score

AI behavior:

- predict landing/intercept point
- move toward that point
- wait until hit window
- return with controlled variance
- miss sometimes

Difficulty knobs:

- movement speed
- reaction delay
- shot speed
- target accuracy
- miss chance

## Scoring

Start with arcade scoring:

- first to 7
- win by 1 for prototype
- win by 2 optional after tuning

Add real tennis scoring later if the arcade loop is fun.

## View And Multiplayer

Single-player:

- One full-screen camera.
- Player vs AI for tennis.
- Player plus AI teammate vs AI team for volleyball.

Two-player:

- Vertical split-screen.
- Each half shows the relevant player/team perspective.
- Tennis supports two human players.
- Volleyball is 2v2 and allows both humans on the same team.

The split-screen scaffold should exist before full two-player gameplay so camera and UI constraints are handled early.

## Volleyball Reuse

Shared systems:

- pose event protocol
- gesture dispatch
- ball movement helpers
- scoring framework
- AI movement helpers
- debug overlay

New volleyball systems:

- team side state
- touch count
- AI teammate setup behavior
- spike/block resolution
- rally rotation
- 2v2 team assignment
- same-team human cooperation

## Accessibility And Fallbacks

Keep keyboard controls available:

- for development
- for demos where webcam fails
- for accessibility
- for automated testing

Add assist settings:

- larger hit window
- lower confidence threshold
- slower ball speed
- simplified serve
- seated play calibration
