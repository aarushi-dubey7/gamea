from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class LandmarkPoint:
    x: float
    y: float
    z: float
    visibility: float = 1.0


@dataclass(frozen=True)
class PoseFrame:
    landmarks: dict[str, LandmarkPoint]
    timestamp: float
    fps: float

    def point(self, name: str) -> LandmarkPoint | None:
        return self.landmarks.get(name)

