from __future__ import annotations

import asyncio
import json
from typing import Any
from urllib.parse import parse_qs, urlparse

from websockets.exceptions import ConnectionClosed
from websockets.asyncio.server import ServerConnection, serve

from .phone_motion import MotionInputHub, normalized_player_id


class GestureWebSocketServer:
    def __init__(self, host: str, port: int, input_hub: MotionInputHub) -> None:
        self.host = host
        self.port = port
        self.input_hub = input_hub

    async def _handler(self, websocket: ServerConnection) -> None:
        path = request_path(websocket)
        if path.startswith("/phone"):
            await self._phone_handler(websocket, path)
            return
        await self._godot_handler(websocket)

    async def _godot_handler(self, websocket: ServerConnection) -> None:
        try:
            await websocket.send(json.dumps(self.input_hub.status_payload("ready")))
            while True:
                event = await self.input_hub.next_event()
                await websocket.send(json.dumps(event))
        except ConnectionClosed:
            return

    async def _phone_handler(self, websocket: ServerConnection, path: str) -> None:
        player_id = phone_player_id(path)
        await self.input_hub.phone_connected(player_id)
        try:
            async for raw_message in websocket:
                parsed: Any = json.loads(raw_message)
                if isinstance(parsed, dict):
                    await self.input_hub.receive_phone_message(player_id, parsed)
        except (ConnectionClosed, json.JSONDecodeError):
            return
        finally:
            await self.input_hub.phone_disconnected(player_id)

    async def run(self) -> None:
        async with serve(self._handler, self.host, self.port):
            print(f"Motion input server listening on ws://{self.host}:{self.port}")
            await asyncio.Future()


def request_path(websocket: ServerConnection) -> str:
    request = getattr(websocket, "request", None)
    if request is None:
        return "/"
    return str(getattr(request, "path", "/"))


def phone_player_id(path: str) -> int:
    parsed = urlparse(path)
    query = parse_qs(parsed.query)
    if "player" not in query:
        return 1
    return normalized_player_id(int(query["player"][0]))
