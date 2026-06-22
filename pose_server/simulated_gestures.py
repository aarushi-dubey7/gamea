from __future__ import annotations

import asyncio
from itertools import cycle

from .events import GestureEvent


SIMULATED_TENNIS_SEQUENCE = (
    (0.75, GestureEvent.tennis("serve", power=0.72, direction=0.0)),
    (2.7, GestureEvent.tennis("forehand", power=0.82, direction=-0.25)),
    (2.35, GestureEvent.tennis("backhand", power=0.78, direction=0.25)),
    (2.35, GestureEvent.tennis("forehand", power=0.84, direction=0.0)),
)


class SimulatedGestureSource:
    def __init__(self) -> None:
        self._events = cycle(
            (
                *SIMULATED_TENNIS_SEQUENCE,
                (0.75, GestureEvent.tennis("serve", power=0.72, direction=0.0, player_id=2)),
                (2.7, GestureEvent.tennis("forehand", power=0.82, direction=0.25, player_id=2)),
                (2.35, GestureEvent.tennis("backhand", power=0.78, direction=-0.25, player_id=2)),
            )
        )

    async def next_event(self) -> dict[str, object]:
        delay_seconds, event = next(self._events)
        await asyncio.sleep(delay_seconds)
        return event.to_dict()
