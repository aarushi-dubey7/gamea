from __future__ import annotations

import asyncio
from time import monotonic

import cv2

from .camera_devices import choose_camera
from .pose_tracker import PoseTracker
from .tennis_gestures import RightHandTennisGestureDetector, debug_pose_event


class CameraPoseEventSource:
    def __init__(
        self,
        *,
        default_camera: int,
        select_camera: bool,
        stream_debug_pose: bool,
    ) -> None:
        self.default_camera = default_camera
        self.select_camera = select_camera
        self.stream_debug_pose = stream_debug_pose
        self._queue: asyncio.Queue[dict[str, object]] = asyncio.Queue(maxsize=32)
        self._task: asyncio.Task[None] | None = None
        self._last_debug_emit = 0.0

    async def start(self) -> None:
        if self._task is None:
            self._task = asyncio.create_task(self._run_camera_loop())

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass

    async def next_event(self) -> dict[str, object]:
        return await self._queue.get()

    async def _run_camera_loop(self) -> None:
        camera_index = choose_camera(self.default_camera, interactive=self.select_camera)
        capture = cv2.VideoCapture(camera_index)
        tracker = PoseTracker()
        detector = RightHandTennisGestureDetector()
        try:
            if not capture.isOpened():
                await self._put_status(f"camera {camera_index} unavailable")
                return
            await self._put_status(f"camera {camera_index} ready")

            while True:
                ok, frame = capture.read()
                if not ok:
                    await self._put_status("camera frame failed")
                    await asyncio.sleep(0.2)
                    continue

                pose_frame = tracker.process(frame)
                if pose_frame is not None:
                    now = monotonic()
                    if self.stream_debug_pose and now - self._last_debug_emit > 0.12:
                        await self._put_event(debug_pose_event(pose_frame))
                        self._last_debug_emit = now

                    gesture = detector.update(pose_frame)
                    if gesture is not None:
                        await self._put_event(gesture.to_dict())

                await asyncio.sleep(0)
        finally:
            tracker.close()
            capture.release()

    async def _put_status(self, status: str) -> None:
        await self._put_event({"type": "status", "status": status, "server_time": monotonic()})

    async def _put_event(self, event: dict[str, object]) -> None:
        if self._queue.full():
            _ = self._queue.get_nowait()
        await self._queue.put(event)

