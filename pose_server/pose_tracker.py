from __future__ import annotations

from time import monotonic

import cv2
import mediapipe as mp

from .landmarks import LandmarkPoint, PoseFrame

LANDMARK_NAMES = {
    "nose": 0,
    "left_shoulder": 11,
    "right_shoulder": 12,
    "left_elbow": 13,
    "right_elbow": 14,
    "left_wrist": 15,
    "right_wrist": 16,
    "left_hip": 23,
    "right_hip": 24,
}


class PoseTracker:
    def __init__(
        self,
        *,
        model_complexity: int = 1,
        min_detection_confidence: float = 0.55,
        min_tracking_confidence: float = 0.55,
    ) -> None:
        self._pose = mp.solutions.pose.Pose(
            model_complexity=model_complexity,
            enable_segmentation=False,
            min_detection_confidence=min_detection_confidence,
            min_tracking_confidence=min_tracking_confidence,
        )
        self._last_timestamp: float | None = None

    def process(self, frame_bgr) -> PoseFrame | None:
        rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
        rgb.flags.writeable = False
        result = self._pose.process(rgb)
        if not result.pose_landmarks:
            return None

        now = monotonic()
        fps = 0.0
        if self._last_timestamp is not None:
            elapsed = max(now - self._last_timestamp, 0.0001)
            fps = 1.0 / elapsed
        self._last_timestamp = now

        source = result.pose_landmarks.landmark
        landmarks = {
            name: LandmarkPoint(
                x=source[index].x,
                y=source[index].y,
                z=source[index].z,
                visibility=source[index].visibility,
            )
            for name, index in LANDMARK_NAMES.items()
        }
        return PoseFrame(landmarks=landmarks, timestamp=now, fps=fps)

    def close(self) -> None:
        self._pose.close()

