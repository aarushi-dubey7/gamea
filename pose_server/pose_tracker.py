from __future__ import annotations

import os
from pathlib import Path
from time import monotonic
from urllib.error import URLError
from urllib.request import urlopen

import cv2

from .landmarks import LandmarkPoint, PoseFrame

POSE_LANDMARKER_MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
    "pose_landmarker_lite/float16/latest/pose_landmarker_lite.task"
)
POSE_LANDMARKER_MODEL_ENV = "POSE_LANDMARKER_MODEL"
POSE_LANDMARKER_MODEL_URL_ENV = "POSE_LANDMARKER_MODEL_URL"
POSE_LANDMARKER_MODEL_PATH = Path(__file__).resolve().parents[1] / ".cache" / "pose_landmarker_lite.task"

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
        import mediapipe as mp

        self._mp = mp
        self._legacy_pose = None
        self._task_landmarker = None
        self._last_timestamp: float | None = None
        self._last_video_timestamp_ms = 0

        if hasattr(mp, "solutions") and hasattr(mp.solutions, "pose"):
            self._legacy_pose = mp.solutions.pose.Pose(
                model_complexity=model_complexity,
                enable_segmentation=False,
                min_detection_confidence=min_detection_confidence,
                min_tracking_confidence=min_tracking_confidence,
            )
            return

        from mediapipe.tasks.python import vision
        from mediapipe.tasks.python.core.base_options import BaseOptions

        model_path = _ensure_pose_landmarker_model()
        options = vision.PoseLandmarkerOptions(
            base_options=BaseOptions(model_asset_path=str(model_path)),
            running_mode=vision.RunningMode.VIDEO,
            num_poses=1,
            min_pose_detection_confidence=min_detection_confidence,
            min_pose_presence_confidence=min_detection_confidence,
            min_tracking_confidence=min_tracking_confidence,
            output_segmentation_masks=False,
        )
        self._task_landmarker = vision.PoseLandmarker.create_from_options(options)

    def process(self, frame_bgr) -> PoseFrame | None:
        rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
        rgb.flags.writeable = False
        now = monotonic()

        if self._legacy_pose is not None:
            result = self._legacy_pose.process(rgb)
            if not result.pose_landmarks:
                return None
            source = result.pose_landmarks.landmark
        else:
            timestamp_ms = max(int(now * 1000), self._last_video_timestamp_ms + 1)
            self._last_video_timestamp_ms = timestamp_ms
            image = self._mp.Image(image_format=self._mp.ImageFormat.SRGB, data=rgb)
            result = self._task_landmarker.detect_for_video(image, timestamp_ms)
            if not result.pose_landmarks:
                return None
            source = result.pose_landmarks[0]

        pose_frame = self._pose_frame(source, now)
        return pose_frame

    def _pose_frame(self, source, now: float) -> PoseFrame:
        fps = 0.0
        if self._last_timestamp is not None:
            elapsed = max(now - self._last_timestamp, 0.0001)
            fps = 1.0 / elapsed
        self._last_timestamp = now

        landmarks = {
            name: LandmarkPoint(
                x=source[index].x,
                y=source[index].y,
                z=source[index].z,
                visibility=float(getattr(source[index], "visibility", 1.0) or 0.0),
            )
            for name, index in LANDMARK_NAMES.items()
        }
        return PoseFrame(landmarks=landmarks, timestamp=now, fps=fps)

    def close(self) -> None:
        if self._legacy_pose is not None:
            self._legacy_pose.close()
        if self._task_landmarker is not None:
            self._task_landmarker.close()


def _ensure_pose_landmarker_model() -> Path:
    configured_path = os.environ.get(POSE_LANDMARKER_MODEL_ENV)
    if configured_path:
        path = Path(configured_path).expanduser()
        if not path.exists():
            raise FileNotFoundError(
                f"{POSE_LANDMARKER_MODEL_ENV} points to missing model file: {path}"
            )
        return path

    path = POSE_LANDMARKER_MODEL_PATH
    if path.exists():
        return path

    url = os.environ.get(POSE_LANDMARKER_MODEL_URL_ENV, POSE_LANDMARKER_MODEL_URL)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with urlopen(url, timeout=30) as response:
            path.write_bytes(response.read())
    except (OSError, URLError) as exc:
        raise RuntimeError(
            "MediaPipe Tasks requires a pose landmarker model. Set "
            f"{POSE_LANDMARKER_MODEL_ENV} to a local .task file, or allow "
            f"download from {url}."
        ) from exc

    if not path.exists() or path.stat().st_size == 0:
        raise RuntimeError(f"Downloaded pose landmarker model is empty: {path}")

    return path
