from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class LandmarkPoint:
    x: float
    y: float
    z: float
    visibility: float = 1.0
    world_x: float | None = None
    world_y: float | None = None
    world_z: float | None = None


@dataclass(frozen=True)
class PoseFrame:
    landmarks: dict[str, LandmarkPoint]
    timestamp: float
    fps: float

    def point(self, name: str) -> LandmarkPoint | None:
        return self.landmarks.get(name)
