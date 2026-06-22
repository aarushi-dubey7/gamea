from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from time import monotonic

from .events import GestureEvent
from .landmarks import LandmarkPoint, PoseFrame


@dataclass(frozen=True)
class WristSample:
    point: LandmarkPoint
    timestamp: float


class RightHandTennisGestureDetector:
    def __init__(self, cooldown_seconds: float = 0.45) -> None:
        self.cooldown_seconds = cooldown_seconds
        self._samples: deque[WristSample] = deque(maxlen=8)
        self._last_emit = 0.0

    def update(self, frame: PoseFrame) -> GestureEvent | None:
        wrist = frame.point("right_wrist")
        shoulder = frame.point("right_shoulder")
        left_shoulder = frame.point("left_shoulder")
        hip = frame.point("right_hip")
        if wrist is None or shoulder is None or left_shoulder is None or hip is None:
            return None
        if min(wrist.visibility, shoulder.visibility, left_shoulder.visibility, hip.visibility) < 0.55:
            return None

        self._samples.append(WristSample(wrist, frame.timestamp))
        if len(self._samples) < 3:
            return None
        if monotonic() - self._last_emit < self.cooldown_seconds:
            return None

        first = self._samples[0]
        last = self._samples[-1]
        elapsed = max(last.timestamp - first.timestamp, 0.0001)
        dx = last.point.x - first.point.x
        dy = last.point.y - first.point.y
        speed = ((dx * dx + dy * dy) ** 0.5) / elapsed
        shoulder_width = max(abs(left_shoulder.x - shoulder.x), 0.08)
        normalized_dx = dx / shoulder_width

        if speed < 1.2:
            return None

        confidence = min(1.0, max(0.55, speed / 4.0))
        power = min(1.0, max(0.25, speed / 3.2))
        direction = max(-1.0, min(1.0, normalized_dx))

        # Image coordinates have y increasing downward. Above shoulder usually means serve intent.
        if wrist.y < shoulder.y - 0.08 and abs(dy) > 0.05:
            self._last_emit = monotonic()
            return GestureEvent.tennis(
                "serve",
                hand="right",
                power=power,
                direction=direction,
                confidence=confidence,
            )

        lower_bound = shoulder.y + 0.35
        if not shoulder.y <= wrist.y <= lower_bound:
            return None

        self._last_emit = monotonic()
        gesture = "forehand" if dx < 0 else "backhand"
        return GestureEvent.tennis(
            gesture,
            hand="right",
            power=power,
            direction=direction,
            confidence=confidence,
        )


def debug_pose_event(frame: PoseFrame) -> dict[str, object]:
    wrist = frame.point("right_wrist")
    elbow = frame.point("right_elbow")
    shoulder = frame.point("right_shoulder")
    return {
        "type": "debug_pose",
        "fps": frame.fps,
        "timestamp": frame.timestamp,
        "right_wrist": _point_dict(wrist),
        "right_elbow": _point_dict(elbow),
        "right_shoulder": _point_dict(shoulder),
    }


def _point_dict(point: LandmarkPoint | None) -> dict[str, float] | None:
    if point is None:
        return None
    return {
        "x": point.x,
        "y": point.y,
        "z": point.z,
        "visibility": point.visibility,
    }

