from __future__ import annotations

import argparse
import asyncio
import html
import io
import json
import math
import secrets
import socket
import ssl
from collections.abc import Iterable
from dataclasses import dataclass, field
from time import monotonic, time
from typing import Any
from urllib.parse import parse_qs, urlencode, urlparse

from websockets.asyncio.server import ServerConnection, serve
from websockets.datastructures import Headers
from websockets.exceptions import ConnectionClosed
from websockets.http11 import Request, Response

from .events import status_event

MAX_PLAYERS = 2


def clamp(value: float, minimum: float, maximum: float) -> float:
    return max(minimum, min(maximum, value))


def _float_or_default(value: Any, default: float = 0.0) -> float:
    try:
        result = float(value)
    except (TypeError, ValueError):
        return default
    if not math.isfinite(result):
        return default
    return result


def _angle_delta_degrees(current: float, previous: float) -> float:
    delta = (current - previous + 180.0) % 360.0 - 180.0
    return delta


def _parse_player_id(value: str | None) -> int | None:
    try:
        player_id = int(value or "")
    except ValueError:
        return None
    if 1 <= player_id <= MAX_PLAYERS:
        return player_id
    return None


def normalize_orientation_message(payload: dict[str, Any]) -> dict[str, float]:
    data = payload.get("data") if isinstance(payload.get("data"), dict) else payload
    alpha = _float_or_default(data.get("alpha"))
    beta = _float_or_default(data.get("beta"))
    gamma = _float_or_default(data.get("gamma"))
    client_timestamp = _float_or_default(
        data.get("client_timestamp", data.get("timestamp", 0.0)),
        0.0,
    )

    return {
        "alpha": alpha % 360.0,
        "beta": clamp(beta, -180.0, 180.0),
        "gamma": clamp(gamma, -90.0, 90.0),
        "client_timestamp": client_timestamp,
    }


@dataclass
class PlayerPairing:
    player_id: int
    token: str
    connected: bool = False
    last_seen: float | None = None


@dataclass
class PlayerMotionState:
    previous_orientation: dict[str, float] | None = None
    previous_timestamp: float | None = None
    last_gesture_timestamp: float = 0.0


@dataclass
class PhoneControllerSession:
    session_id: str = field(default_factory=lambda: secrets.token_urlsafe(8))
    players: dict[int, PlayerPairing] = field(
        default_factory=lambda: {
            player_id: PlayerPairing(player_id, secrets.token_urlsafe(12))
            for player_id in range(1, MAX_PLAYERS + 1)
        }
    )
    _listeners: set[asyncio.Queue[dict[str, Any]]] = field(default_factory=set)
    _motion: dict[int, PlayerMotionState] = field(
        default_factory=lambda: {player_id: PlayerMotionState() for player_id in range(1, MAX_PLAYERS + 1)}
    )

    def validate(self, player_id: int, token: str) -> bool:
        pairing = self.players.get(player_id)
        return pairing is not None and secrets.compare_digest(pairing.token, token)

    def controller_url(self, base_url: str, player_id: int) -> str:
        pairing = self.players[player_id]
        query = urlencode(
            {
                "session_id": self.session_id,
                "player_id": player_id,
                "token": pairing.token,
            }
        )
        return f"{base_url.rstrip('/')}/controller?{query}"

    def pairing_summary(self, base_url: str) -> list[dict[str, Any]]:
        return [
            {
                "player_id": player_id,
                "connected": pairing.connected,
                "url": self.controller_url(base_url, player_id),
            }
            for player_id, pairing in sorted(self.players.items())
        ]

    def add_listener(self) -> asyncio.Queue[dict[str, Any]]:
        queue: asyncio.Queue[dict[str, Any]] = asyncio.Queue()
        self._listeners.add(queue)
        return queue

    def remove_listener(self, queue: asyncio.Queue[dict[str, Any]]) -> None:
        self._listeners.discard(queue)

    async def broadcast(self, event: dict[str, Any]) -> None:
        for queue in tuple(self._listeners):
            await queue.put(event)

    async def mark_connected(self, player_id: int) -> None:
        pairing = self.players[player_id]
        pairing.connected = True
        pairing.last_seen = monotonic()
        await self.broadcast(
            {
                "type": "controller_status",
                "source": "phone",
                "player_id": player_id,
                "status": "connected",
                "timestamp": time(),
            }
        )

    async def mark_disconnected(self, player_id: int) -> None:
        pairing = self.players[player_id]
        pairing.connected = False
        await self.broadcast(
            {
                "type": "controller_status",
                "source": "phone",
                "player_id": player_id,
                "status": "disconnected",
                "timestamp": time(),
            }
        )

    async def accept_orientation(self, player_id: int, payload: dict[str, Any]) -> list[dict[str, Any]]:
        now = time()
        self.players[player_id].last_seen = monotonic()
        orientation = normalize_orientation_message(payload)
        events = shape_phone_events(player_id, orientation, self._motion[player_id], now)
        for event in events:
            await self.broadcast(event)
        return events


def shape_phone_events(
    player_id: int,
    orientation: dict[str, float],
    state: PlayerMotionState | None = None,
    timestamp: float | None = None,
) -> list[dict[str, Any]]:
    now = time() if timestamp is None else timestamp
    if state is None:
        state = PlayerMotionState()

    previous = state.previous_orientation
    previous_timestamp = state.previous_timestamp
    dt = max(0.001, now - previous_timestamp) if previous_timestamp is not None else 0.0

    if previous is None:
        velocity = {"alpha": 0.0, "beta": 0.0, "gamma": 0.0, "magnitude": 0.0}
    else:
        alpha_rate = _angle_delta_degrees(orientation["alpha"], previous["alpha"]) / dt
        beta_rate = (orientation["beta"] - previous["beta"]) / dt
        gamma_rate = (orientation["gamma"] - previous["gamma"]) / dt
        velocity = {
            "alpha": alpha_rate,
            "beta": beta_rate,
            "gamma": gamma_rate,
            "magnitude": math.sqrt(alpha_rate**2 + beta_rate**2 + gamma_rate**2),
        }

    movement = {
        "direction": clamp(orientation["gamma"] / 45.0, -1.0, 1.0),
        "pitch": clamp(orientation["beta"] / 90.0, -1.0, 1.0),
        "roll": clamp(orientation["gamma"] / 90.0, -1.0, 1.0),
    }
    swing_power = clamp(velocity["magnitude"] / 720.0, 0.0, 1.0)
    swing = {
        "detected": False,
        "power": swing_power,
        "angular_velocity": velocity["magnitude"],
    }

    orientation_event: dict[str, Any] = {
        "type": "phone_orientation",
        "source": "phone",
        "player_id": max(1, min(MAX_PLAYERS, player_id)),
        "orientation": {
            "alpha": orientation["alpha"],
            "beta": orientation["beta"],
            "gamma": orientation["gamma"],
        },
        "movement": movement,
        "swing": swing,
        "timestamp": now,
    }
    if orientation.get("client_timestamp", 0.0):
        orientation_event["client_timestamp"] = orientation["client_timestamp"]

    events = [orientation_event]
    cooldown_elapsed = now - state.last_gesture_timestamp >= 0.45
    if previous is not None and cooldown_elapsed and velocity["magnitude"] >= 260.0:
        gesture = _classify_phone_gesture(orientation, velocity)
        swing["detected"] = True
        swing["gesture"] = gesture
        gesture_event = {
            "type": "gesture",
            "source": "phone",
            "sport": "tennis",
            "player_id": orientation_event["player_id"],
            "gesture": gesture,
            "phase": "completed",
            "hand": "right",
            "power": max(0.25, swing_power),
            "direction": movement["direction"],
            "confidence": clamp((velocity["magnitude"] - 180.0) / 540.0, 0.0, 1.0),
            "orientation": orientation_event["orientation"],
            "movement": movement,
            "swing": swing,
            "timestamp": now,
        }
        events.append(gesture_event)
        state.last_gesture_timestamp = now

    state.previous_orientation = orientation
    state.previous_timestamp = now
    return events


def _classify_phone_gesture(orientation: dict[str, float], velocity: dict[str, float]) -> str:
    if orientation["beta"] < -35.0 and velocity["beta"] < -120.0:
        return "serve"
    return "forehand" if velocity["gamma"] <= 0.0 else "backhand"


class PhoneControllerServer:
    def __init__(
        self,
        host: str,
        port: int,
        *,
        public_host: str | None = None,
        ssl_context: ssl.SSLContext | None = None,
    ) -> None:
        self.host = host
        self.port = port
        self.public_host = public_host or public_pairing_host(host)
        self.ssl_context = ssl_context
        self.session = PhoneControllerSession()

    @property
    def scheme(self) -> str:
        return "https" if self.ssl_context is not None else "http"

    @property
    def ws_scheme(self) -> str:
        return "wss" if self.ssl_context is not None else "ws"

    @property
    def base_url(self) -> str:
        return f"{self.scheme}://{self.public_host}:{self.port}"

    async def _process_request(self, connection: ServerConnection, request: Request) -> Response | None:
        if request.headers.get("Upgrade", "").lower() == "websocket":
            return None

        parsed = urlparse(request.path)
        if parsed.path in ("", "/", "/pair"):
            return html_response(self._pairing_page())
        if parsed.path == "/controller":
            return html_response(controller_page())
        if parsed.path == "/session.json":
            return json_response(
                {
                    "session_id": self.session.session_id,
                    "players": self.session.pairing_summary(self.base_url),
                }
            )
        if parsed.path == "/qr":
            params = parse_qs(parsed.query)
            player_id = _parse_player_id(params.get("player_id", ["1"])[0])
            if player_id is None:
                return text_response(404, "Not Found", "Unknown player_id")
            return qr_response(self.session.controller_url(self.base_url, player_id))

        return text_response(404, "Not Found", "Not found")

    async def _handler(self, websocket: ServerConnection) -> None:
        path = getattr(getattr(websocket, "request", None), "path", "/")
        parsed = urlparse(path)
        if parsed.path == "/controller":
            await self._handle_controller(websocket, parsed.query)
        else:
            await self._handle_godot(websocket)

    async def _handle_godot(self, websocket: ServerConnection) -> None:
        queue = self.session.add_listener()
        try:
            await websocket.send(json.dumps(status_event("ready")))
            await websocket.send(
                json.dumps(
                    {
                        "type": "session",
                        "source": "phone_server",
                        "session_id": self.session.session_id,
                        "players": [
                            {
                                "player_id": pairing.player_id,
                                "connected": pairing.connected,
                            }
                            for pairing in self.session.players.values()
                        ],
                        "timestamp": time(),
                    }
                )
            )
            while True:
                event = await queue.get()
                await websocket.send(json.dumps(event))
        except ConnectionClosed:
            return
        finally:
            self.session.remove_listener(queue)

    async def _handle_controller(self, websocket: ServerConnection, query: str) -> None:
        params = parse_qs(query)
        player_id = _parse_player_id(params.get("player_id", ["0"])[0])
        token = params.get("token", [""])[0]
        session_id = params.get("session_id", [""])[0]

        if player_id is None or session_id != self.session.session_id or not self.session.validate(player_id, token):
            await websocket.close(code=1008, reason="Invalid pairing token")
            return

        await self.session.mark_connected(player_id)
        await websocket.send(json.dumps({"type": "paired", "player_id": player_id, "timestamp": time()}))
        try:
            async for message in websocket:
                try:
                    payload = json.loads(message)
                except json.JSONDecodeError:
                    continue
                message_type = str(payload.get("type", "orientation")).lower()
                if message_type in {"orientation", "phone_orientation"}:
                    await self.session.accept_orientation(player_id, payload)
        except ConnectionClosed:
            return
        finally:
            await self.session.mark_disconnected(player_id)

    def _pairing_page(self) -> str:
        players = self.session.pairing_summary(self.base_url)
        rows = "\n".join(
            f"""
            <section class="player">
              <h2>Player {player["player_id"]}</h2>
              <img alt="Player {player["player_id"]} pairing QR" src="/qr?player_id={player["player_id"]}">
              <p class="status">Status: {"connected" if player["connected"] else "waiting"}</p>
              <p><a href="{html.escape(player["url"])}">{html.escape(player["url"])}</a></p>
            </section>
            """
            for player in players
        )
        secure_note = (
            ""
            if self.scheme == "https"
            else "<p class=\"warning\">iOS motion sensors usually require HTTPS. Use --certfile/--keyfile or a local HTTPS tunnel for real iPhone testing.</p>"
        )
        return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Motion Sports Phone Pairing</title>
  <style>
    body {{ margin: 0; font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #101418; color: #f5f7fa; }}
    main {{ max-width: 980px; margin: 0 auto; padding: 32px; }}
    h1 {{ margin: 0 0 8px; font-size: 32px; }}
    .grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 20px; margin-top: 24px; }}
    .player {{ background: #18212b; border: 1px solid #2b3846; border-radius: 8px; padding: 20px; }}
    img {{ width: 220px; height: 220px; background: white; display: block; margin: 12px 0; }}
    a {{ color: #8fd0ff; overflow-wrap: anywhere; }}
    .status {{ color: #b8c7d8; }}
    .warning {{ color: #ffd48a; background: #2a2110; border: 1px solid #6d5218; border-radius: 8px; padding: 12px; }}
  </style>
</head>
<body>
  <main>
    <h1>Phone Controller Pairing</h1>
    <p>Open this page on the game computer and scan a player QR with an iPhone on the same network.</p>
    {secure_note}
    <div class="grid">{rows}</div>
  </main>
</body>
</html>"""

    async def run(self) -> None:
        print(f"Phone controller server listening on {self.base_url}")
        print(f"Godot WebSocket endpoint: {self.ws_scheme}://127.0.0.1:{self.port}")
        print(f"Pairing dashboard: {self.base_url}/pair")
        for player in self.session.pairing_summary(self.base_url):
            print(f"P{player['player_id']} controller URL: {player['url']}")

        async with serve(
            self._handler,
            self.host,
            self.port,
            process_request=self._process_request,
            ssl=self.ssl_context,
        ):
            await asyncio.Future()


def public_pairing_host(bind_host: str) -> str:
    if bind_host not in {"", "0.0.0.0", "::"}:
        return bind_host
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            udp.connect(("8.8.8.8", 80))
            return udp.getsockname()[0]
    except OSError:
        return socket.gethostbyname(socket.gethostname())


def controller_page() -> str:
    return """<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no">
  <title>Motion Sports Controller</title>
  <style>
    :root { color-scheme: dark; }
    body { margin: 0; min-height: 100vh; font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #0b1117; color: #f8fafc; display: grid; place-items: center; }
    main { width: min(100% - 32px, 420px); }
    h1 { font-size: 28px; margin: 0 0 8px; }
    button { width: 100%; border: 0; border-radius: 8px; padding: 16px; background: #2f8cff; color: white; font-weight: 700; font-size: 18px; }
    .panel { border: 1px solid #263544; border-radius: 8px; background: #121b24; padding: 20px; }
    .metrics { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; margin: 20px 0; }
    .metric { background: #0b1117; border-radius: 8px; padding: 12px 8px; text-align: center; }
    .label { display: block; color: #90a4b8; font-size: 12px; text-transform: uppercase; letter-spacing: .08em; }
    .value { display: block; font-size: 24px; font-variant-numeric: tabular-nums; margin-top: 6px; }
    .status { color: #b8c7d8; min-height: 24px; }
    .warning { color: #ffd48a; }
  </style>
</head>
<body>
  <main>
    <div class="panel">
      <h1>Motion Sports</h1>
      <p id="playerLabel">Phone controller</p>
      <p id="secureWarning" class="warning"></p>
      <button id="startButton">Connect Motion Controller</button>
      <div class="metrics">
        <div class="metric"><span class="label">Alpha</span><span id="alpha" class="value">0</span></div>
        <div class="metric"><span class="label">Beta</span><span id="beta" class="value">0</span></div>
        <div class="metric"><span class="label">Gamma</span><span id="gamma" class="value">0</span></div>
      </div>
      <p id="status" class="status">Tap connect, allow motion access, then swing the phone like a racket.</p>
    </div>
  </main>
  <script>
    const params = new URLSearchParams(window.location.search);
    const playerId = params.get("player_id") || "1";
    const statusEl = document.getElementById("status");
    const startButton = document.getElementById("startButton");
    const playerLabel = document.getElementById("playerLabel");
    const secureWarning = document.getElementById("secureWarning");
    const fields = {
      alpha: document.getElementById("alpha"),
      beta: document.getElementById("beta"),
      gamma: document.getElementById("gamma")
    };
    let socket = null;
    let lastSent = 0;

    playerLabel.textContent = `Player ${playerId} controller`;
    if (window.location.protocol !== "https:" && window.location.hostname !== "localhost") {
      secureWarning.textContent = "iOS Safari may block motion sensors over plain HTTP. Use HTTPS if permission is unavailable.";
    }

    function setStatus(text) {
      statusEl.textContent = text;
    }

    function connectSocket() {
      const scheme = window.location.protocol === "https:" ? "wss" : "ws";
      socket = new WebSocket(`${scheme}://${window.location.host}/controller${window.location.search}`);
      socket.addEventListener("open", () => setStatus("Connected. Swing or tilt the phone."));
      socket.addEventListener("close", () => setStatus("Disconnected. Reload the QR page to reconnect."));
      socket.addEventListener("error", () => setStatus("Connection error."));
    }

    function sendOrientation(event) {
      const now = performance.now();
      if (!socket || socket.readyState !== WebSocket.OPEN || now - lastSent < 33) {
        return;
      }
      lastSent = now;
      const payload = {
        type: "orientation",
        alpha: event.alpha || 0,
        beta: event.beta || 0,
        gamma: event.gamma || 0,
        client_timestamp: Date.now() / 1000
      };
      fields.alpha.textContent = Math.round(payload.alpha);
      fields.beta.textContent = Math.round(payload.beta);
      fields.gamma.textContent = Math.round(payload.gamma);
      socket.send(JSON.stringify(payload));
    }

    async function startSensors() {
      try {
        if (typeof DeviceOrientationEvent === "undefined") {
          setStatus("Device orientation is not available in this browser.");
          return;
        }
        if (typeof DeviceOrientationEvent.requestPermission === "function") {
          const response = await DeviceOrientationEvent.requestPermission();
          if (response !== "granted") {
            setStatus("Motion permission was denied.");
            return;
          }
        }
        window.addEventListener("deviceorientation", sendOrientation);
        connectSocket();
        startButton.disabled = true;
        startButton.textContent = "Controller Active";
      } catch (error) {
        setStatus("Could not start motion sensors.");
      }
    }

    startButton.addEventListener("click", startSensors);
  </script>
</body>
</html>"""


def html_response(body: str) -> Response:
    return Response(
        200,
        "OK",
        Headers([("Content-Type", "text/html; charset=utf-8"), ("Content-Length", str(len(body.encode("utf-8"))))]),
        body.encode("utf-8"),
    )


def json_response(payload: dict[str, Any]) -> Response:
    body = json.dumps(payload).encode("utf-8")
    return Response(
        200,
        "OK",
        Headers([("Content-Type", "application/json"), ("Content-Length", str(len(body)))]),
        body,
    )


def text_response(status_code: int, reason: str, body: str) -> Response:
    encoded = body.encode("utf-8")
    return Response(
        status_code,
        reason,
        Headers([("Content-Type", "text/plain; charset=utf-8"), ("Content-Length", str(len(encoded)))]),
        encoded,
    )


def qr_response(url: str) -> Response:
    try:
        import qrcode
    except ImportError:
        return text_response(503, "Service Unavailable", f"Install qrcode to render QR images. Pairing URL: {url}")

    image = qrcode.make(url)
    output = io.BytesIO()
    image.save(output, format="PNG")
    body = output.getvalue()
    return Response(
        200,
        "OK",
        Headers([("Content-Type", "image/png"), ("Content-Length", str(len(body)))]),
        body,
    )


def build_ssl_context(certfile: str | None, keyfile: str | None) -> ssl.SSLContext | None:
    if not certfile:
        return None
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certfile, keyfile)
    return context


def parse_args(argv: Iterable[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Motion Sports iPhone controller server")
    parser.add_argument("--host", default="0.0.0.0", help="Bind host. Use 0.0.0.0 for phones on the LAN.")
    parser.add_argument("--port", default=8765, type=int)
    parser.add_argument("--public-host", help="Host or IP address to print in pairing URLs.")
    parser.add_argument("--certfile", help="TLS certificate file for HTTPS/WSS.")
    parser.add_argument("--keyfile", help="TLS private key file for HTTPS/WSS.")
    parser.add_argument(
        "--print-pairing",
        action="store_true",
        help="Print pairing URLs and exit without starting the server.",
    )
    return parser.parse_args(argv)


async def async_main(argv: Iterable[str] | None = None) -> None:
    args = parse_args(argv)
    server = PhoneControllerServer(
        args.host,
        args.port,
        public_host=args.public_host,
        ssl_context=build_ssl_context(args.certfile, args.keyfile),
    )
    if args.print_pairing:
        print(f"Pairing dashboard: {server.base_url}/pair")
        for player in server.session.pairing_summary(server.base_url):
            print(f"P{player['player_id']} controller URL: {player['url']}")
        return
    await server.run()


def main() -> None:
    try:
        asyncio.run(async_main())
    except KeyboardInterrupt:
        print("\nPhone controller server stopped.")


if __name__ == "__main__":
    main()
