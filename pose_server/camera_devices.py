from __future__ import annotations

from collections.abc import Callable


CaptureFactory = Callable[[int], object]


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
