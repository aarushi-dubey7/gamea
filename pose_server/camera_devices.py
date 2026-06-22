from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass


CaptureFactory = Callable[[int], object]
FrameConsumer = Callable[[object], None]


@dataclass(frozen=True)
class CameraDiagnosticResult:
    camera_index: int
    opened: bool
    frames_requested: int
    frames_captured: int
    frame_shape: tuple[int, ...] | None = None
    failure: str | None = None

    @property
    def captured_frames(self) -> bool:
        return self.opened and self.frames_captured > 0


def _cv2():
    import cv2

    return cv2


def list_available_cameras(
    max_index: int = 6,
    *,
    capture_factory: CaptureFactory | None = None,
) -> list[int]:
    factory = capture_factory or _cv2().VideoCapture
    available: list[int] = []
    for index in range(max_index):
        capture = factory(index)
        try:
            if capture.isOpened():
                available.append(index)
        finally:
            capture.release()
    return available


def choose_camera(
    default_index: int,
    interactive: bool = False,
    *,
    max_index: int = 6,
    capture_factory: CaptureFactory | None = None,
) -> int:
    available = list_available_cameras(max_index=max_index, capture_factory=capture_factory)
    if not available:
        return default_index
    if not interactive:
        return default_index if default_index in available else available[0]

    print("Available cameras:")
    for index in available:
        print(f"  {index}")
    raw = input(f"Camera index [{default_index}]: ").strip()
    if raw == "":
        return default_index if default_index in available else available[0]
    selected = int(raw)
    if selected not in available:
        raise ValueError(f"Camera {selected} is not available")
    return selected


def open_camera(index: int, *, width: int = 1280, height: int = 720, fps: int = 30):
    cv2 = _cv2()
    capture = cv2.VideoCapture(index)
    capture.set(cv2.CAP_PROP_FRAME_WIDTH, width)
    capture.set(cv2.CAP_PROP_FRAME_HEIGHT, height)
    capture.set(cv2.CAP_PROP_FPS, fps)
    return capture


def diagnose_camera_capture(
    index: int,
    *,
    frame_count: int = 30,
    capture_factory: CaptureFactory | None = None,
    frame_consumer: FrameConsumer | None = None,
) -> CameraDiagnosticResult:
    capture = capture_factory(index) if capture_factory is not None else open_camera(index)
    try:
        if not capture.isOpened():
            return CameraDiagnosticResult(
                camera_index=index,
                opened=False,
                frames_requested=frame_count,
                frames_captured=0,
                failure="camera_open_failed",
            )

        frames_captured = 0
        last_shape: tuple[int, ...] | None = None
        for _ in range(max(1, frame_count)):
            ok, frame = capture.read()
            if not ok:
                continue
            frames_captured += 1
            raw_shape = getattr(frame, "shape", None)
            if raw_shape is not None:
                last_shape = tuple(int(value) for value in raw_shape)
            if frame_consumer is not None:
                frame_consumer(frame)

        failure = None if frames_captured > 0 else "frame_read_failed"
        return CameraDiagnosticResult(
            camera_index=index,
            opened=True,
            frames_requested=max(1, frame_count),
            frames_captured=frames_captured,
            frame_shape=last_shape,
            failure=failure,
        )
    finally:
        capture.release()
