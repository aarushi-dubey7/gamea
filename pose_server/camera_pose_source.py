from __future__ import annotations

import asyncio
from time import monotonic

from .camera_devices import choose_camera, open_camera
from .camera_pairing import CameraAssignment
from .pose_tracker import PoseTracker
from .tennis_gestures import RightHandTennisGestureDetector, debug_pose_event


class CameraPoseEventSource:
    def __init__(
        self,
        *,
        default_camera: int,
        select_camera: bool,
        stream_debug_pose: bool,
        camera_assignments: tuple[CameraAssignment, ...] | None = None,
        debug_pose_hz: float = 8.0,
        camera_max_index: int = 6,
        retry_seconds: float = 2.0,
    ) -> None:
        self.default_camera = default_camera
        self.select_camera = select_camera
        self.stream_debug_pose = stream_debug_pose
        self.camera_assignments = camera_assignments or (
            CameraAssignment(default_camera, ("p1",), shared=False),
        )
        self.debug_pose_interval = 1.0 / max(debug_pose_hz, 0.1)
        self.camera_max_index = camera_max_index
        self.retry_seconds = retry_seconds
        self._queue: asyncio.Queue[dict[str, object]] = asyncio.Queue(maxsize=32)
        self._tasks: list[asyncio.Task[None]] = []
        self._last_debug_emit: dict[tuple[str, str], float] = {}

    async def start(self) -> None:
        if not self._tasks:
            await self._put_event(
                {
                    "type": "camera_config",
                    "assignments": [assignment.to_dict() for assignment in self.camera_assignments],
                    "server_time": monotonic(),
                }
            )
            for assignment in self.camera_assignments:
                self._tasks.append(asyncio.create_task(self._run_camera_loop(assignment)))

    async def stop(self) -> None:
        for task in self._tasks:
            task.cancel()
        for task in self._tasks:
            try:
                await task
            except asyncio.CancelledError:
                pass
        self._tasks.clear()

    async def next_event(self) -> dict[str, object]:
        return await self._queue.get()

    async def _run_camera_loop(self, assignment: CameraAssignment) -> None:
        prompted = False
        while True:
            try:
                camera_index = assignment.camera_index
                if self.select_camera and len(self.camera_assignments) == 1:
                    camera_index = choose_camera(
                        assignment.camera_index,
                        interactive=not prompted,
                        max_index=self.camera_max_index,
                    )
                    prompted = True
            except ValueError as exc:
                await self._put_status(str(exc), assignment=assignment)
                await asyncio.sleep(self.retry_seconds)
                continue

            capture = open_camera(camera_index)
            if not capture.isOpened():
                capture.release()
                await self._put_status(
                    f"camera {camera_index} unavailable; retrying",
                    assignment=assignment,
                    camera_index=camera_index,
                )
                await asyncio.sleep(self.retry_seconds)
                continue

            active_assignment = CameraAssignment(
                camera_index=camera_index,
                player_ids=assignment.player_ids,
                shared=assignment.shared,
            )
            tracker = PoseTracker(max_poses=active_assignment.max_poses)
            detectors = {
                player_id: RightHandTennisGestureDetector()
                for player_id in active_assignment.player_ids
            }
            failed_frames = 0
            try:
                await self._put_status(
                    f"camera {camera_index} ready",
                    assignment=active_assignment,
                    camera_index=camera_index,
                )

                while True:
                    ok, frame = capture.read()
                    if not ok:
                        failed_frames += 1
                        if failed_frames == 1 or failed_frames % 30 == 0:
                            await self._put_status(
                                f"camera {camera_index} frame failed",
                                assignment=active_assignment,
                                camera_index=camera_index,
                            )
                        if failed_frames >= 10:
                            await self._put_status(
                                f"camera {camera_index} reconnecting",
                                assignment=active_assignment,
                                camera_index=camera_index,
                            )
                            break
                        await asyncio.sleep(0.2)
                        continue
                    failed_frames = 0

                    pose_frames = tracker.process_all(frame)
                    await self._route_pose_frames(active_assignment, pose_frames, detectors)

                    await asyncio.sleep(0)
            finally:
                tracker.close()
                capture.release()
            await asyncio.sleep(self.retry_seconds)

    async def _route_pose_frames(
        self,
        assignment: CameraAssignment,
        pose_frames: list[object],
        detectors: dict[str, RightHandTennisGestureDetector],
    ) -> None:
        for pose_index, pose_frame in enumerate(pose_frames[: assignment.max_poses]):
            if pose_index >= len(assignment.player_ids):
                break
            player_id = assignment.player_ids[pose_index]
            detector = detectors[player_id]
            gesture = detector.update(pose_frame)

            now = monotonic()
            debug_key = (assignment.camera_id, player_id)
            last_debug_emit = self._last_debug_emit.get(debug_key, 0.0)
            if self.stream_debug_pose and now - last_debug_emit >= self.debug_pose_interval:
                await self._put_event(
                    debug_pose_event(
                        pose_frame,
                        player_id=player_id,
                        camera_id=assignment.camera_id,
                        camera_index=assignment.camera_index,
                        pose_index=pose_index,
                        shared_camera=assignment.shared,
                        metrics=detector.debug_metrics(),
                    )
                )
                self._last_debug_emit[debug_key] = now

            if gesture is not None:
                await self._put_event(
                    _with_routing_context(
                        gesture.to_dict(),
                        assignment=assignment,
                        player_id=player_id,
                        pose_index=pose_index,
                    )
                )

    async def _put_status(
        self,
        status: str,
        *,
        assignment: CameraAssignment | None = None,
        camera_index: int | None = None,
    ) -> None:
        event: dict[str, object] = {
            "type": "status",
            "status": status,
            "server_time": monotonic(),
        }
        if assignment is not None:
            event["camera_id"] = f"camera_{camera_index if camera_index is not None else assignment.camera_index}"
            event["camera_index"] = camera_index if camera_index is not None else assignment.camera_index
            event["player_ids"] = list(assignment.player_ids)
            event["shared_camera"] = assignment.shared
        await self._put_event(event)

    async def _put_event(self, event: dict[str, object]) -> None:
        if self._queue.full():
            _ = self._queue.get_nowait()
        await self._queue.put(event)


def _with_routing_context(
    event: dict[str, object],
    *,
    assignment: CameraAssignment,
    player_id: str,
    pose_index: int,
) -> dict[str, object]:
    event["player_id"] = player_id
    event["camera_id"] = assignment.camera_id
    event["camera_index"] = assignment.camera_index
    event["pose_index"] = pose_index
    event["shared_camera"] = assignment.shared
    return event
