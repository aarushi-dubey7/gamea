from __future__ import annotations

import asyncio
from time import monotonic

from .camera_devices import choose_camera, open_camera
from .pose_tracker import PoseTracker
from .tennis_gestures import RightHandTennisGestureDetector, debug_pose_event


class CameraPoseEventSource:
    def __init__(
        self,
        *,
        default_camera: int,
        select_camera: bool,
        stream_debug_pose: bool,
        debug_pose_hz: float = 8.0,
        camera_max_index: int = 6,
        retry_seconds: float = 2.0,
    ) -> None:
        self.default_camera = default_camera
        self.select_camera = select_camera
        self.stream_debug_pose = stream_debug_pose
        self.debug_pose_interval = 1.0 / max(debug_pose_hz, 0.1)
        self.camera_max_index = camera_max_index
        self.retry_seconds = retry_seconds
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
        prompted = False
        while True:
            try:
                camera_index = choose_camera(
                    self.default_camera,
                    interactive=self.select_camera and not prompted,
                    max_index=self.camera_max_index,
                )
                prompted = True
            except ValueError as exc:
                await self._put_status(str(exc))
                await asyncio.sleep(self.retry_seconds)
                continue

            capture = open_camera(camera_index)
            if not capture.isOpened():
                capture.release()
                await self._put_status(f"camera {camera_index} unavailable; retrying")
                await asyncio.sleep(self.retry_seconds)
                continue

            tracker = PoseTracker()
            detector = RightHandTennisGestureDetector()
            failed_frames = 0
            try:
                await self._put_status(f"camera {camera_index} ready")

                while True:
                    ok, frame = capture.read()
                    if not ok:
                        failed_frames += 1
                        if failed_frames == 1 or failed_frames % 30 == 0:
                            await self._put_status(f"camera {camera_index} frame failed")
                        if failed_frames >= 10:
                            await self._put_status(f"camera {camera_index} reconnecting")
                            break
                        await asyncio.sleep(0.2)
                        continue
                    failed_frames = 0

                    pose_frame = tracker.process(frame)
                    if pose_frame is not None:
                        now = monotonic()
                        if self.stream_debug_pose and now - self._last_debug_emit >= self.debug_pose_interval:
                            await self._put_event(debug_pose_event(pose_frame))
                            self._last_debug_emit = now

                        gesture = detector.update(pose_frame)
                        if gesture is not None:
                            await self._put_event(gesture.to_dict())

                    await asyncio.sleep(0)
            finally:
                tracker.close()
                capture.release()
            await asyncio.sleep(self.retry_seconds)

    async def _put_status(self, status: str) -> None:
        await self._put_event({"type": "status", "status": status, "server_time": monotonic()})

    async def _put_event(self, event: dict[str, object]) -> None:
        if self._queue.full():
            _ = self._queue.get_nowait()
        await self._queue.put(event)
