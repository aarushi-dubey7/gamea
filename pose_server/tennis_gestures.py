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
        self._samples: deque[WristSample] = deque(maxlen=10)
        self._last_emit = 0.0

    def update(self, frame: PoseFrame) -> GestureEvent | None:
        wrist = frame.point("right_wrist")
        elbow = frame.point("right_elbow")
        shoulder = frame.point("right_shoulder")
        left_shoulder = frame.point("left_shoulder")
        hip = frame.point("right_hip")
        if wrist is None or elbow is None or shoulder is None or left_shoulder is None or hip is None:
            return None
        min_visibility = min(
            wrist.visibility,
            elbow.visibility,
            shoulder.visibility,
            left_shoulder.visibility,
            hip.visibility,
        )
        if min_visibility < 0.55:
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

        if speed < 1.15:
            return None

        power = min(1.0, max(0.25, speed / 3.2))
        direction = max(-1.0, min(1.0, normalized_dx))
        now = monotonic()

        # Image coordinates have y increasing downward. A serve is an overhead swing:
        # the wrist is above the shoulder and the recent path has meaningful vertical travel.
        overhead = wrist.y < shoulder.y - 0.10 and elbow.y < shoulder.y + 0.10
        vertical_swing = abs(dy) > 0.08 and abs(dy) > abs(dx) * 0.55
        if overhead and vertical_swing:
            confidence = _gesture_confidence(
                speed=speed,
                min_visibility=min_visibility,
                motion_clarity=abs(dy) / max(abs(dx), 0.01),
            )
            self._last_emit = now
            return GestureEvent.tennis(
                "serve",
                hand="right",
                power=power,
                direction=direction,
                confidence=confidence,
            )

        lower_bound = min(hip.y, shoulder.y + 0.38)
        in_hitting_zone = shoulder.y - 0.02 <= wrist.y <= lower_bound
        horizontal_swing = abs(dx) > shoulder_width * 0.45 and abs(dx) > abs(dy) * 1.25
        if not in_hitting_zone or not horizontal_swing:
            return None

        confidence = _gesture_confidence(
            speed=speed,
            min_visibility=min_visibility,
            motion_clarity=abs(dx) / max(abs(dy), 0.01),
        )
        self._last_emit = now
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


def _gesture_confidence(*, speed: float, min_visibility: float, motion_clarity: float) -> float:
    speed_score = max(0.0, min(1.0, (speed - 1.15) / 2.85))
    visibility_score = max(0.0, min(1.0, (min_visibility - 0.55) / 0.40))
    clarity_score = max(0.0, min(1.0, (motion_clarity - 1.25) / 2.75))
    confidence = (
        0.45
        + (speed_score * 0.30)
        + (visibility_score * 0.15)
        + (clarity_score * 0.10)
    )
    return max(0.45, min(1.0, confidence))
