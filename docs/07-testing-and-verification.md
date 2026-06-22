# Testing And Verification Plan

The controller direction has pivoted to QR-paired iPhone browser input. Webcam pose tests below describe the existing legacy prototype. Use [QR Phone Controller Design And QA](./12-qr-phone-controller-qa.md) for the phone-controller integration gates, iOS permission checks, LAN/HTTPS caveats, and manual test matrix.

## Main Risk Areas

- Webcam tracking is noisy or delayed.
- Gesture detection fires false positives.
- Godot ball physics feels inconsistent.
- WebSocket messages arrive malformed or late.
- AI becomes either impossible or boring.
- Assets reduce performance or create import churn.

## Python Tests

Use `pytest` for deterministic gesture logic where possible.

Test:

- wrist velocity calculations
- calibration math
- forehand threshold detection
- backhand threshold detection
- debounce cooldown
- event JSON shape
- low-confidence suppression

Use recorded landmark sequences later so tests do not require a webcam.

## Godot Tests

Use manual tests first, then add scripted checks if the project grows.

Test:

- ball serve starts correctly
- ball bounces on court
- ball hits net
- out-of-bounds ends point
- keyboard gestures trigger hit attempts
- invalid hit timing misses
- scoring increments correctly
- AI can return and miss
- WebSocket reconnect works

## Integration Tests

Manual first-pass test:

1. Start Python pose server.
2. Start Godot.
3. Confirm connection status.
4. Serve with keyboard.
5. Hit with keyboard.
6. Hit with webcam forehand.
7. Kill Python server.
8. Confirm Godot keeps running and shows disconnected.
9. Restart Python server.
10. Confirm reconnect.

## Performance Targets

Godot:

- 60 FPS target on development machine
- no frame spikes from WebSocket parsing
- stable ball motion at fixed physics timestep

Python:

- 20+ FPS pose tracking minimum
- under 120 ms perceived swing-to-hit latency
- stable camera feed for 5 minutes

## Playtest Checklist

Run after each milestone:

- Can a new user understand when to swing?
- Does a good swing usually work?
- Does a bad swing fail in a way that feels fair?
- Is the ball easy to see?
- Is the score clear?
- Can the game recover from a missed point?
- Does calibration take less than one minute?

## Definition Of Done For Tennis MVP

- Godot project launches.
- Python server launches.
- Calibration works for at least one player.
- Webcam forehand/backhand can return the ball.
- Keyboard fallback works.
- AI opponent completes rallies.
- Arcade score completes a match.
- Disconnecting Python does not crash Godot.
- README explains how to run both processes.
