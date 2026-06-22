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


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Motion Sports pose server")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", default=8765, type=int)
    parser.add_argument(
        "--simulate",
        action="store_true",
        help="Emit simulated tennis gestures instead of using the webcam.",
    )
    parser.add_argument(
        "--select-camera",
        action="store_true",
        help="Prompt for a camera index when webcam tracking is enabled.",
    )
    return parser.parse_args()


async def async_main() -> None:
    args = parse_args()
    settings = load_settings()
    source = None

    if args.simulate:
        source = SimulatedGestureSource()
    else:
        from .camera_pose_source import CameraPoseEventSource

        source = CameraPoseEventSource(
            default_camera=camera_default_index(settings),
            select_camera=args.select_camera or camera_selection_is_interactive(settings),
            stream_debug_pose=stream_debug_pose_to_godot(settings),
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


def main() -> None:
    try:
        asyncio.run(async_main())
    except KeyboardInterrupt:
        print("\nPose server stopped.")


if __name__ == "__main__":
    main()
