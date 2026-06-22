from __future__ import annotations

import asyncio
import json
from collections.abc import Awaitable, Callable
from typing import Any

from websockets.exceptions import ConnectionClosed
from websockets.asyncio.server import ServerConnection, serve

from .events import status_event

EventFactory = Callable[[], Awaitable[dict[str, Any]]]


class GestureWebSocketServer:
    def __init__(self, host: str, port: int, event_factory: EventFactory) -> None:
        self.host = host
        self.port = port
        self.event_factory = event_factory

    async def _handler(self, websocket: ServerConnection) -> None:
        try:
            await websocket.send(json.dumps(status_event("ready")))
            while True:
                event = await self.event_factory()
                await websocket.send(json.dumps(event))
        except ConnectionClosed:
            return

    async def run(self) -> None:
        async with serve(self._handler, self.host, self.port):
            print(f"Pose server listening on ws://{self.host}:{self.port}")
            await asyncio.Future()
