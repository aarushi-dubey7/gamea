from __future__ import annotations

import cv2


def list_available_cameras(max_index: int = 6) -> list[int]:
    available: list[int] = []
    for index in range(max_index):
        capture = cv2.VideoCapture(index)
        try:
            if capture.isOpened():
                available.append(index)
        finally:
            capture.release()
    return available


def choose_camera(default_index: int, interactive: bool = False) -> int:
    available = list_available_cameras()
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

