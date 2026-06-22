from __future__ import annotations

import asyncio
from itertools import cycle

from .events import GestureEvent


class SimulatedGestureSource:
    def __init__(self, interval_seconds: float = 1.25) -> None:
        self.interval_seconds = interval_seconds
        self._events = cycle(
            (
                GestureEvent.tennis("serve", power=0.65, direction=0.0),
                GestureEvent.tennis("forehand", power=0.82, direction=-0.25),
                GestureEvent.tennis("backhand", power=0.72, direction=0.25),
                GestureEvent.tennis("serve", power=0.65, direction=0.0, player_id=2),
                GestureEvent.tennis("forehand", power=0.82, direction=0.25, player_id=2),
                GestureEvent.tennis("backhand", power=0.72, direction=-0.25, player_id=2),
            )
        )

    async def next_event(self) -> dict[str, object]:
        await asyncio.sleep(self.interval_seconds)
        return next(self._events).to_dict()
