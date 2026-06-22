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
        max_poses: int = 1,
    ) -> None:
        import mediapipe as mp

        self._mp = mp
        self._legacy_pose = None
        self._task_landmarker = None
        self._last_timestamp: float | None = None
        self._last_video_timestamp_ms = 0
        self.max_poses = max(1, int(max_poses))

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
            num_poses=self.max_poses,
            min_pose_detection_confidence=min_detection_confidence,
            min_pose_presence_confidence=min_detection_confidence,
            min_tracking_confidence=min_tracking_confidence,
            output_segmentation_masks=False,
        )
        self._task_landmarker = vision.PoseLandmarker.create_from_options(options)

    def process(self, frame_bgr) -> PoseFrame | None:
        pose_frames = self.process_all(frame_bgr)
        if not pose_frames:
            return None
        return pose_frames[0]

    def process_all(self, frame_bgr) -> list[PoseFrame]:
        rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
        rgb.flags.writeable = False
        now = monotonic()
        fps = self._frame_fps(now)

        if self._legacy_pose is not None:
            result = self._legacy_pose.process(rgb)
            if not result.pose_landmarks:
                return []
            source = result.pose_landmarks.landmark
            world_source = None
            if getattr(result, "pose_world_landmarks", None):
                world_source = result.pose_world_landmarks.landmark
            return [self._pose_frame(source, now, fps=fps, world_source=world_source)]
        else:
            timestamp_ms = max(int(now * 1000), self._last_video_timestamp_ms + 1)
            self._last_video_timestamp_ms = timestamp_ms
            image = self._mp.Image(image_format=self._mp.ImageFormat.SRGB, data=rgb)
            result = self._task_landmarker.detect_for_video(image, timestamp_ms)
            if not result.pose_landmarks:
                return []
            world_sources = getattr(result, "pose_world_landmarks", None) or []
            pose_frames: list[PoseFrame] = []
            for index, source in enumerate(result.pose_landmarks[: self.max_poses]):
                world_source = world_sources[index] if index < len(world_sources) else None
                pose_frames.append(self._pose_frame(source, now, fps=fps, world_source=world_source))
            return pose_frames

    def _frame_fps(self, now: float) -> float:
        fps = 0.0
        if self._last_timestamp is not None:
            elapsed = max(now - self._last_timestamp, 0.0001)
            fps = 1.0 / elapsed
        self._last_timestamp = now
        return fps

    def _pose_frame(self, source, now: float, *, fps: float, world_source=None) -> PoseFrame:
        landmarks = {}
        for name, index in LANDMARK_NAMES.items():
            world = world_source[index] if world_source is not None and index < len(world_source) else None
            landmarks[name] = LandmarkPoint(
                x=source[index].x,
                y=source[index].y,
                z=source[index].z,
                visibility=float(getattr(source[index], "visibility", 1.0) or 0.0),
                world_x=float(world.x) if world is not None else None,
                world_y=float(world.y) if world is not None else None,
                world_z=float(world.z) if world is not None else None,
            )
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
