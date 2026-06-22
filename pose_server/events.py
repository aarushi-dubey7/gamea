from __future__ import annotations

from dataclasses import asdict, dataclass
from time import monotonic


@dataclass(frozen=True)
class GestureEvent:
    type: str
    sport: str
    player_id: int
    gesture: str
    phase: str
    hand: str
    power: float
    direction: float
    confidence: float
    timestamp: float

    @classmethod
    def tennis(
        cls,
        gesture: str,
        *,
        hand: str = "right",
        power: float = 0.75,
        direction: float = 0.0,
        confidence: float = 1.0,
        player_id: int = 1,
    ) -> "GestureEvent":
        return cls(
            type="gesture",
            sport="tennis",
            player_id=max(1, min(2, player_id)),
            gesture=gesture,
            phase="completed",
            hand=hand,
            power=max(0.0, min(1.0, power)),
            direction=max(-1.0, min(1.0, direction)),
            confidence=max(0.0, min(1.0, confidence)),
            timestamp=monotonic(),
        )

    def to_dict(self) -> dict[str, object]:
        return asdict(self)


def status_event(status: str, **extra: object) -> dict[str, object]:
    event: dict[str, object] = {
        "type": "status",
        "status": status,
        "server_time": monotonic(),
    }
    event.update(extra)
    return event
