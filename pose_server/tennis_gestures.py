from __future__ import annotations

from collections import deque
from dataclasses import asdict, dataclass
from time import monotonic

from .events import GestureEvent
from .landmarks import LandmarkPoint, PoseFrame


@dataclass(frozen=True)
class WristSample:
    point: LandmarkPoint
    timestamp: float


@dataclass(frozen=True)
class TennisPoseMetrics:
    ready: bool
    min_visibility: float
    elapsed: float
    dx: float
    dy: float
    speed: float
    shoulder_width: float
    normalized_dx: float
    power: float
    direction: float
    cooldown_remaining: float
    overhead: bool
    vertical_swing: bool
    vertical_clarity: float
    in_hitting_zone: bool
    horizontal_swing: bool
    horizontal_clarity: float
    hitting_zone_top: float | None
    hitting_zone_bottom: float | None
    right_elbow_angle_degrees: float | None

    def to_dict(self) -> dict[str, object]:
        return asdict(self)


class RightHandTennisGestureDetector:
    def __init__(self, cooldown_seconds: float = 0.45) -> None:
        self.cooldown_seconds = cooldown_seconds
        self._samples: deque[WristSample] = deque(maxlen=10)
        self._last_emit = 0.0
        self._last_metrics: TennisPoseMetrics | None = None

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

        self._samples.append(WristSample(wrist, frame.timestamp))
        metrics = self._calculate_metrics(
            wrist=wrist,
            elbow=elbow,
            shoulder=shoulder,
            left_shoulder=left_shoulder,
            hip=hip,
            min_visibility=min_visibility,
        )
        self._last_metrics = metrics

        if min_visibility < 0.55:
            return None
        if len(self._samples) < 3:
            return None
        if metrics.cooldown_remaining > 0.0:
            return None

        if metrics.speed < 1.15:
            return None

        now = monotonic()

        if metrics.overhead and metrics.vertical_swing:
            confidence = _gesture_confidence(
                speed=metrics.speed,
                min_visibility=metrics.min_visibility,
                motion_clarity=metrics.vertical_clarity,
            )
            self._last_emit = now
            return GestureEvent.tennis(
                "serve",
                hand="right",
                power=metrics.power,
                direction=metrics.direction,
                confidence=confidence,
            )

        if not metrics.in_hitting_zone or not metrics.horizontal_swing:
            return None

        confidence = _gesture_confidence(
            speed=metrics.speed,
            min_visibility=metrics.min_visibility,
            motion_clarity=metrics.horizontal_clarity,
        )
        self._last_emit = now
        gesture = "forehand" if metrics.dx < 0 else "backhand"
        return GestureEvent.tennis(
            gesture,
            hand="right",
            power=metrics.power,
            direction=metrics.direction,
            confidence=confidence,
        )

    def debug_metrics(self) -> dict[str, object] | None:
        if self._last_metrics is None:
            return None
        return self._last_metrics.to_dict()

    def _calculate_metrics(
        self,
        *,
        wrist: LandmarkPoint,
        elbow: LandmarkPoint,
        shoulder: LandmarkPoint,
        left_shoulder: LandmarkPoint,
        hip: LandmarkPoint,
        min_visibility: float,
    ) -> TennisPoseMetrics:
        first = self._samples[0]
        last = self._samples[-1]
        elapsed = max(last.timestamp - first.timestamp, 0.0001)
        dx = last.point.x - first.point.x
        dy = last.point.y - first.point.y
        speed = ((dx * dx + dy * dy) ** 0.5) / elapsed
        shoulder_width = max(abs(left_shoulder.x - shoulder.x), 0.08)
        normalized_dx = dx / shoulder_width
        lower_bound = min(hip.y, shoulder.y + 0.38)

        return TennisPoseMetrics(
            ready=len(self._samples) >= 3 and min_visibility >= 0.55,
            min_visibility=min_visibility,
            elapsed=elapsed,
            dx=dx,
            dy=dy,
            speed=speed,
            shoulder_width=shoulder_width,
            normalized_dx=normalized_dx,
            power=min(1.0, max(0.25, speed / 3.2)),
            direction=max(-1.0, min(1.0, normalized_dx)),
            cooldown_remaining=max(0.0, self.cooldown_seconds - (monotonic() - self._last_emit)),
            # Image coordinates have y increasing downward. A serve is an overhead swing:
            # the wrist is above the shoulder and the recent path has meaningful vertical travel.
            overhead=wrist.y < shoulder.y - 0.10 and elbow.y < shoulder.y + 0.10,
            vertical_swing=abs(dy) > 0.08 and abs(dy) > abs(dx) * 0.55,
            vertical_clarity=abs(dy) / max(abs(dx), 0.01),
            in_hitting_zone=shoulder.y - 0.02 <= wrist.y <= lower_bound,
            horizontal_swing=abs(dx) > shoulder_width * 0.45 and abs(dx) > abs(dy) * 1.25,
            horizontal_clarity=abs(dx) / max(abs(dy), 0.01),
            hitting_zone_top=shoulder.y - 0.02,
            hitting_zone_bottom=lower_bound,
            right_elbow_angle_degrees=_angle_degrees(shoulder, elbow, wrist),
        )


def debug_pose_event(
    frame: PoseFrame,
    *,
    player_id: str | None = None,
    camera_id: str | None = None,
    camera_index: int | None = None,
    pose_index: int | None = None,
    shared_camera: bool | None = None,
    metrics: dict[str, object] | None = None,
) -> dict[str, object]:
    landmarks = {
        name: _point_dict(point)
        for name, point in frame.landmarks.items()
    }
    event: dict[str, object] = {
        "type": "debug_pose",
        "schema_version": 2,
        "fps": frame.fps,
        "timestamp": frame.timestamp,
        "landmarks": landmarks,
        "metrics": metrics or {},
    }
    if player_id is not None:
        event["player_id"] = player_id
    if camera_id is not None:
        event["camera_id"] = camera_id
    if camera_index is not None:
        event["camera_index"] = camera_index
    if pose_index is not None:
        event["pose_index"] = pose_index
    if shared_camera is not None:
        event["shared_camera"] = shared_camera
    # Backward-compatible aliases for the first debug viewer pass.
    event["right_wrist"] = _point_dict(frame.point("right_wrist"))
    event["right_elbow"] = _point_dict(frame.point("right_elbow"))
    event["right_shoulder"] = _point_dict(frame.point("right_shoulder"))
    return {
        key: value
        for key, value in event.items()
        if value is not None
    }


def _point_dict(point: LandmarkPoint | None) -> dict[str, float] | None:
    if point is None:
        return None
    return {
        "x": point.x,
        "y": point.y,
        "z": point.z,
        "visibility": point.visibility,
        "world": _world_point_dict(point),
    }


def _world_point_dict(point: LandmarkPoint) -> dict[str, float] | None:
    if point.world_x is None or point.world_y is None or point.world_z is None:
        return None
    return {
        "x": point.world_x,
        "y": point.world_y,
        "z": point.world_z,
    }


def _angle_degrees(a: LandmarkPoint, b: LandmarkPoint, c: LandmarkPoint) -> float | None:
    ab = (a.x - b.x, a.y - b.y)
    cb = (c.x - b.x, c.y - b.y)
    ab_length = (ab[0] * ab[0] + ab[1] * ab[1]) ** 0.5
    cb_length = (cb[0] * cb[0] + cb[1] * cb[1]) ** 0.5
    if ab_length <= 0.0001 or cb_length <= 0.0001:
        return None
    cosine = (ab[0] * cb[0] + ab[1] * cb[1]) / (ab_length * cb_length)
    cosine = max(-1.0, min(1.0, cosine))
    import math

    return math.degrees(math.acos(cosine))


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
