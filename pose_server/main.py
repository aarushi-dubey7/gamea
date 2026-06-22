from __future__ import annotations

import argparse
import asyncio

from .simulated_gestures import SimulatedGestureSource
from .settings import (
    camera_default_index,
    camera_selection_is_interactive,
    debug_pose_hz,
    load_settings,
    stream_debug_pose_to_godot,
)
from .websocket_server import GestureWebSocketServer
from .phone_motion import MotionInputHub, PhonePageServer, local_network_host


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Motion Sports phone input server")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", default=8765, type=int)
    parser.add_argument("--phone-host", default="0.0.0.0")
    parser.add_argument("--phone-port", default=8766, type=int)
    parser.add_argument("--pairing-host", default=None)
    parser.add_argument("--disable-phone-page", action="store_true")
    parser.add_argument(
        "--source",
        choices=("camera", "simulated"),
        default=None,
        help="Select the event source. Defaults to camera unless --simulate is used.",
    )
    parser.add_argument(
        "--simulate",
        action="store_true",
        help="Also emit simulated tennis gestures.",
    )
    parser.add_argument(
        "--webcam",
        action="store_true",
        help="Use the legacy webcam pose source instead of phone-only input.",
    )
    parser.add_argument(
        "--camera-index",
        type=int,
        default=None,
        help="Camera index to use for webcam tracking or diagnostics.",
    )
    parser.add_argument(
        "--select-camera",
        action="store_true",
        help="Prompt for a camera index when webcam tracking is enabled.",
    )
    parser.add_argument(
        "--diagnose-camera",
        action="store_true",
        help="Open the selected camera, capture test frames, and report permission/device failures.",
    )
    parser.add_argument(
        "--diagnostic-frames",
        type=int,
        default=30,
        help="Number of frames to attempt during --diagnose-camera.",
    )
    return parser.parse_args()


async def async_main() -> int:
    args = parse_args()
    settings = load_settings()
    source_name = args.source or ("simulated" if args.simulate else "camera")
    camera_index = args.camera_index
    if camera_index is None:
        camera_index = camera_default_index(settings)

    if args.diagnose_camera:
        return _run_camera_diagnostic(camera_index, args.diagnostic_frames)

    source = None

    if source_name == "simulated":
        source = SimulatedGestureSource()
    elif args.webcam:
        from .camera_pose_source import CameraPoseEventSource

        source = CameraPoseEventSource(
            default_camera=camera_index,
            select_camera=args.select_camera or camera_selection_is_interactive(settings),
            stream_debug_pose=stream_debug_pose_to_godot(settings),
            debug_pose_hz=debug_pose_hz(settings),
        )
        await source.start()

    pairing_host = args.pairing_host or local_network_host()
    hub = MotionInputHub(
        source.next_event if source is not None else None,
        pairing_host=pairing_host,
        phone_port=args.phone_port,
    )
    phone_page_server = None
    if not args.disable_phone_page:
        phone_page_server = PhonePageServer(
            args.phone_host,
            args.phone_port,
            pairing_host=pairing_host,
            websocket_port=args.port,
        )
        phone_page_server.start()

    server = GestureWebSocketServer(args.host, args.port, hub)
    try:
        await server.run()
    finally:
        if phone_page_server is not None:
            phone_page_server.stop()
        stop = getattr(source, "stop", None)
        if stop is not None:
            await stop()
    return 0


def _run_camera_diagnostic(camera_index: int, diagnostic_frames: int) -> int:
    from .camera_devices import diagnose_camera_capture, list_available_cameras
    from .pose_tracker import PoseTracker

    print("Camera diagnostic")
    print(f"- Camera index: {camera_index}")
    print(f"- Available indexes: {list_available_cameras()}")

    pose_frames = 0
    pose_error: str | None = None
    tracker: PoseTracker | None = None

    try:
        tracker = PoseTracker()

        def consume_frame(frame: object) -> None:
            nonlocal pose_frames
            if tracker is not None and tracker.process(frame) is not None:
                pose_frames += 1

        result = diagnose_camera_capture(
            camera_index,
            frame_count=diagnostic_frames,
            frame_consumer=consume_frame,
        )
    except Exception as exc:
        pose_error = f"{type(exc).__name__}: {exc}"
        result = diagnose_camera_capture(camera_index, frame_count=diagnostic_frames)
    finally:
        if tracker is not None:
            tracker.close()

    print(f"- Opened: {'yes' if result.opened else 'no'}")
    print(f"- Frames captured: {result.frames_captured}/{result.frames_requested}")
    if result.frame_shape is not None:
        print(f"- Last frame shape: {result.frame_shape}")
    if pose_error is not None:
        print(f"- Pose tracking: failed to initialize/process ({pose_error})")
    elif result.captured_frames:
        print(f"- Pose frames detected: {pose_frames}/{result.frames_captured}")

    if not result.opened:
        print(
            "ERROR: camera could not be opened. On macOS this usually means the launcher "
            "app lacks Camera permission, the device is missing, or another app is using it."
        )
        return 2
    if not result.captured_frames:
        print(
            "ERROR: camera opened but returned no frames. Check macOS Camera permission, "
            "close other camera apps, then retry."
        )
        return 3
    if pose_error is not None:
        print("ERROR: frame capture worked, but MediaPipe pose processing failed.")
        return 4
    if pose_frames == 0:
        print(
            "WARNING: frame capture worked, but no pose was detected. "
            "Stand fully in view and retry."
        )

    print("OK: camera frame capture succeeded.")
    return 0


def main() -> None:
    try:
        raise SystemExit(asyncio.run(async_main()))
    except KeyboardInterrupt:
        print("\nMotion input server stopped.")
        raise SystemExit(130)


if __name__ == "__main__":
    main()
