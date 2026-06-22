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
    elif args.webcam:
        from .camera_pose_source import CameraPoseEventSource

        source = CameraPoseEventSource(
            default_camera=camera_default_index(settings),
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


def main() -> None:
    try:
        asyncio.run(async_main())
    except KeyboardInterrupt:
        print("\nMotion input server stopped.")


if __name__ == "__main__":
    main()
