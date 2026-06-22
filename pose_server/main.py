from __future__ import annotations

import argparse
import asyncio
import json

from .simulated_gestures import SimulatedGestureSource
from .settings import (
    camera_pairing_mode,
    camera_default_index,
    camera_player_ids,
    camera_selection_is_interactive,
    configured_camera_assignments,
    debug_pose_hz,
    load_settings,
    stream_debug_pose_to_godot,
)
from .websocket_server import GestureWebSocketServer


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Motion Sports pose server")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", default=8765, type=int)
    parser.add_argument(
        "--source",
        choices=("camera", "simulated"),
        default=None,
        help="Select the event source. Defaults to camera unless --simulate is used.",
    )
    parser.add_argument(
        "--simulate",
        action="store_true",
        help="Emit simulated tennis gestures instead of using the webcam.",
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
    parser.add_argument(
        "--list-cameras",
        action="store_true",
        help="List available OpenCV camera indexes and exit.",
    )
    parser.add_argument(
        "--camera-mode",
        choices=("auto", "shared", "p1-only", "two-camera"),
        default=None,
        help=(
            "Camera/player routing mode. auto uses two cameras for two players when "
            "available, otherwise a shared camera."
        ),
    )
    parser.add_argument(
        "--players",
        default=None,
        help="Comma-separated player ids to route from cameras, for example p1,p2.",
    )
    parser.add_argument(
        "--p1-camera",
        type=int,
        default=None,
        help="Camera index for p1 in --camera-mode two-camera.",
    )
    parser.add_argument(
        "--p2-camera",
        type=int,
        default=None,
        help="Camera index for p2 in --camera-mode two-camera.",
    )
    parser.add_argument(
        "--camera-assignment",
        action="append",
        default=[],
        metavar="PLAYER=INDEX",
        help=(
            "Explicit player-to-camera assignment. May be repeated, for example "
            "--camera-assignment p1=0 --camera-assignment p2=1."
        ),
    )
    parser.add_argument(
        "--print-camera-routing",
        action="store_true",
        help="Print the resolved camera/player assignments and exit without starting camera streams.",
    )
    return parser.parse_args()


async def async_main() -> int:
    args = parse_args()
    settings = load_settings()
    source_name = args.source or ("simulated" if args.simulate else "camera")
    camera_index = args.camera_index
    if camera_index is None:
        camera_index = camera_default_index(settings)

    if args.list_cameras:
        from .camera_devices import list_available_cameras

        print(json.dumps({"available_cameras": list_available_cameras()}, indent=2))
        return 0

    if args.diagnose_camera:
        return _run_camera_diagnostic(camera_index, args.diagnostic_frames)

    source = None

    if source_name == "simulated":
        source = SimulatedGestureSource()
    else:
        from .camera_devices import list_available_cameras
        from .camera_pairing import build_camera_assignments, parse_players
        from .camera_pose_source import CameraPoseEventSource

        players = parse_players(args.players or camera_player_ids(settings))
        pairing_mode = args.camera_mode or camera_pairing_mode(settings)
        assignment_args = tuple(args.camera_assignment) or configured_camera_assignments(settings)
        available_cameras = tuple(list_available_cameras())
        try:
            camera_assignments = build_camera_assignments(
                mode=pairing_mode,
                default_camera=camera_index,
                players=players,
                available_cameras=available_cameras,
                assignment_args=assignment_args,
                p1_camera=args.p1_camera,
                p2_camera=args.p2_camera,
            )
        except ValueError as exc:
            print(f"ERROR: {exc}")
            return 2

        if args.print_camera_routing:
            print(
                json.dumps(
                    {
                        "mode": pairing_mode,
                        "available_cameras": list(available_cameras),
                        "assignments": [
                            assignment.to_dict() for assignment in camera_assignments
                        ],
                    },
                    indent=2,
                )
            )
            return 0

        source = CameraPoseEventSource(
            default_camera=camera_index,
            select_camera=args.select_camera or camera_selection_is_interactive(settings),
            stream_debug_pose=stream_debug_pose_to_godot(settings),
            camera_assignments=camera_assignments,
            debug_pose_hz=debug_pose_hz(settings),
        )
        await source.start()

    server = GestureWebSocketServer(args.host, args.port, source.next_event)
    try:
        await server.run()
    finally:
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
        print("\nPose server stopped.")
        raise SystemExit(130)


if __name__ == "__main__":
    main()
