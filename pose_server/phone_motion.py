from __future__ import annotations

import asyncio
import io
import json
import socket
import threading
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from time import monotonic
from typing import Any
from urllib.parse import parse_qs, urlparse

from .events import GestureEvent, status_event

EventFactory = Callable[[], Awaitable[dict[str, Any]]]


def local_network_host() -> str:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect(("8.8.8.8", 80))
            return str(probe.getsockname()[0])
    except OSError:
        return "127.0.0.1"


@dataclass
class PhonePlayerState:
    status: str = "waiting"
    alpha: float = 0.0
    beta: float = 0.0
    gamma: float = 0.0
    updated_at: float = 0.0

    def to_dict(self) -> dict[str, object]:
        return {
            "status": self.status,
            "alpha": round(self.alpha, 2),
            "beta": round(self.beta, 2),
            "gamma": round(self.gamma, 2),
            "updated_at": self.updated_at,
        }


class MotionInputHub:
    def __init__(
        self,
        source_event_factory: EventFactory | None,
        *,
        pairing_host: str,
        phone_port: int,
    ) -> None:
        self.source_event_factory = source_event_factory
        self.pairing_host = pairing_host
        self.phone_port = phone_port
        self.players = {1: PhonePlayerState(), 2: PhonePlayerState()}
        self._queue: asyncio.Queue[dict[str, Any]] = asyncio.Queue()

    def pairing_urls(self) -> dict[str, str]:
        return {
            str(player_id): f"http://{self.pairing_host}:{self.phone_port}/p{player_id}"
            for player_id in (1, 2)
        }

    def qr_image_urls(self) -> dict[str, str]:
        return {
            str(player_id): f"http://{self.pairing_host}:{self.phone_port}/qr/p{player_id}.png"
            for player_id in (1, 2)
        }

    def status_payload(self, status: str) -> dict[str, object]:
        return status_event(
            status,
            pairing_urls=self.pairing_urls(),
            qr_image_urls=self.qr_image_urls(),
            players={str(player_id): state.to_dict() for player_id, state in self.players.items()},
        )

    async def next_event(self) -> dict[str, Any]:
        if self.source_event_factory is None:
            return await self._queue.get()

        queue_task = asyncio.create_task(self._queue.get())
        source_task = asyncio.create_task(self.source_event_factory())
        done, pending = await asyncio.wait(
            {queue_task, source_task},
            return_when=asyncio.FIRST_COMPLETED,
        )
        for task in pending:
            task.cancel()
        return done.pop().result()

    async def phone_connected(self, player_id: int) -> None:
        player_id = normalized_player_id(player_id)
        self.players[player_id].status = "connected"
        self.players[player_id].updated_at = monotonic()
        await self._queue.put(self._phone_status_event(player_id))

    async def phone_disconnected(self, player_id: int) -> None:
        player_id = normalized_player_id(player_id)
        self.players[player_id].status = "disconnected"
        self.players[player_id].updated_at = monotonic()
        await self._queue.put(self._phone_status_event(player_id))

    async def receive_phone_message(self, player_id: int, payload: dict[str, Any]) -> None:
        player_id = normalized_player_id(int(payload.get("player_id", player_id)))
        motion_event = self._motion_event(player_id, payload)
        await self._queue.put(motion_event)
        gesture = str(payload.get("gesture", ""))
        if gesture:
            await self._queue.put(self._gesture_event(player_id, gesture, motion_event, payload))

    def _motion_event(self, player_id: int, payload: dict[str, Any]) -> dict[str, Any]:
        alpha = float_value(payload.get("alpha", 0.0))
        beta = float_value(payload.get("beta", 0.0))
        gamma = float_value(payload.get("gamma", 0.0))
        direction_source = payload.get("direction", payload.get("aim", gamma / 35.0))
        direction = clamp(float_value(direction_source), -1.0, 1.0)
        state = self.players[player_id]
        state.status = "connected"
        state.alpha = alpha
        state.beta = beta
        state.gamma = gamma
        state.updated_at = monotonic()
        return {
            "type": "phone_motion",
            "sport": str(payload.get("sport", "tennis")),
            "player_id": player_id,
            "alpha": alpha,
            "beta": beta,
            "gamma": gamma,
            "direction": direction,
            "power": clamp(float_value(payload.get("power", 0.65)), 0.0, 1.0),
            "confidence": clamp(float_value(payload.get("confidence", 0.85)), 0.0, 1.0),
            "accel_strength": max(0.0, float_value(payload.get("accel_strength", 0.0))),
            "rotation_speed": max(0.0, float_value(payload.get("rotation_speed", 0.0))),
            "tilt_x": float_value(payload.get("tilt_x", gamma)),
            "tilt_y": float_value(payload.get("tilt_y", beta)),
            "source": "phone",
            "timestamp": monotonic(),
        }

    def _gesture_event(
        self,
        player_id: int,
        gesture: str,
        motion_event: dict[str, Any],
        payload: dict[str, Any],
    ) -> dict[str, object]:
        sport = str(payload.get("sport", "tennis"))
        if sport == "tennis":
            return GestureEvent.tennis(
                gesture,
                player_id=player_id,
                power=float(motion_event["power"]),
                direction=float(motion_event["direction"]),
                confidence=float(motion_event["confidence"]),
            ).to_dict() | {
                "source": "phone",
                "accel_strength": float(motion_event["accel_strength"]),
                "rotation_speed": float(motion_event["rotation_speed"]),
            }
        return {
            "type": "gesture",
            "sport": sport,
            "player_id": player_id,
            "gesture": gesture,
            "phase": "completed",
            "hand": str(payload.get("hand", "right")),
            "power": float(motion_event["power"]),
            "direction": float(motion_event["direction"]),
            "confidence": float(motion_event["confidence"]),
            "source": "phone",
            "accel_strength": float(motion_event["accel_strength"]),
            "rotation_speed": float(motion_event["rotation_speed"]),
            "timestamp": monotonic(),
        }

    def _phone_status_event(self, player_id: int) -> dict[str, object]:
        return {
            "type": "phone_status",
            "player_id": player_id,
            "status": self.players[player_id].status,
            "pairing_url": self.pairing_urls()[str(player_id)],
            "qr_image_url": self.qr_image_urls()[str(player_id)],
            "timestamp": monotonic(),
        }


class PhonePageServer:
    def __init__(self, host: str, port: int, *, pairing_host: str, websocket_port: int) -> None:
        self.host = host
        self.port = port
        self.pairing_host = pairing_host
        self.websocket_port = websocket_port
        self._httpd: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        handler = self._handler_type()
        self._httpd = ThreadingHTTPServer((self.host, self.port), handler)
        self._thread = threading.Thread(target=self._httpd.serve_forever, daemon=True)
        self._thread.start()
        print(f"Phone pairing page listening on http://{self.pairing_host}:{self.port}/p1")

    def stop(self) -> None:
        if self._httpd is not None:
            self._httpd.shutdown()
            self._httpd.server_close()

    def _handler_type(self) -> type[BaseHTTPRequestHandler]:
        websocket_port = self.websocket_port
        pairing_host = self.pairing_host
        phone_port = self.port

        class PhoneRequestHandler(BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                if parsed.path == "/health":
                    self._send_text("ok", "text/plain")
                    return
                qr_player_id = player_from_qr_path(parsed.path)
                if qr_player_id is not None:
                    pairing_url = f"http://{pairing_host}:{phone_port}/p{qr_player_id}"
                    self._send_bytes(qr_png_bytes(pairing_url), "image/png")
                    return
                player_id = player_from_path(parsed.path, parse_qs(parsed.query))
                if player_id is None:
                    self.send_response(302)
                    self.send_header("Location", "/p1")
                    self.end_headers()
                    return
                self._send_text(phone_page_html(player_id, websocket_port), "text/html")

            def log_message(self, _format: str, *_args: object) -> None:
                return

            def _send_text(self, body: str, content_type: str) -> None:
                encoded = body.encode("utf-8")
                self._send_bytes(encoded, f"{content_type}; charset=utf-8")

            def _send_bytes(self, body: bytes, content_type: str) -> None:
                self.send_response(200)
                self.send_header("Content-Type", content_type)
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        return PhoneRequestHandler


def phone_page_html(player_id: int, websocket_port: int) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Motion Sports P{player_id}</title>
<style>
body {{ margin: 0; font-family: system-ui, sans-serif; background: #101820; color: #f4f7ee; touch-action: manipulation; }}
main {{ min-height: 100vh; display: grid; gap: 18px; align-content: center; padding: 24px; }}
h1 {{ margin: 0; font-size: 34px; }}
.panel {{ border: 1px solid #9fd7ff; border-radius: 8px; padding: 18px; background: #17242d; }}
.readout {{ font-size: 22px; line-height: 1.5; }}
button {{ border: 0; border-radius: 8px; padding: 16px; font-size: 18px; font-weight: 700; }}
.buttons {{ display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }}
#permission {{ background: #c8f56f; color: #101820; }}
#calibrate {{ background: #9fd7ff; color: #101820; }}
.hint {{ margin: 8px 0 0; color: #b9c8d0; }}
.meter {{ height: 12px; border-radius: 999px; background: #0d151b; overflow: hidden; border: 1px solid #38586a; }}
.meter > span {{ display: block; height: 100%; width: 0%; background: #c8f56f; transition: width .08s linear; }}
</style>
</head>
<body>
<main>
<h1>Player {player_id}</h1>
<section class="panel">
<p id="status">Tap Enable Motion to connect.</p>
<button id="permission">Enable Motion</button>
<button id="calibrate" type="button">Calibrate</button>
<p class="hint">Hold the phone like a racket, point the top forward, then calibrate.</p>
</section>
<section class="panel readout">
<div>Alpha <span id="alpha">0</span></div>
<div>Beta <span id="beta">0</span></div>
<div>Gamma <span id="gamma">0</span></div>
<div>Aim <span id="aim">0</span></div>
<div>Swing <span id="swing">0</span></div>
<div class="meter"><span id="swingMeter"></span></div>
</section>
<section class="buttons">
<button data-gesture="serve">Serve</button>
<button data-gesture="forehand">Forehand</button>
<button data-gesture="backhand">Backhand</button>
<button data-gesture="spike" data-sport="volleyball">Spike</button>
</section>
</main>
<script>
const playerId = {player_id};
const wsUrl = `${{location.protocol === "https:" ? "wss" : "ws"}}://${{location.hostname}}:{websocket_port}/phone?player=${{playerId}}`;
let socket;
let reconnectTimer = 0;
let reconnectEnabled = false;
let motionDenied = false;
let lastSend = 0;
let lastSwing = 0;
let orientationSamples = 0;
let sensorTimer = 0;
let neutral = null;
let latest = {{alpha: 0, beta: 0, gamma: 0}};
let gravity = {{x: 0, y: 0, z: 0}};
let lastMotionSample = {{
  aim: 0,
  accelStrength: 0,
  rotationSpeed: 0,
  ax: 0,
  ay: 0,
  az: 0,
  rot: {{alpha: 0, beta: 0, gamma: 0}}
}};
const SMOOTHING = 0.82;
const STATE_SEND_MS = 55;
const SWING_COOLDOWN_MS = 550;
const ACCEL_SWING_THRESHOLD = 8.5;
const ROTATION_SWING_THRESHOLD = 220;
function connect() {{
  if (socket && (socket.readyState === WebSocket.OPEN || socket.readyState === WebSocket.CONNECTING)) return;
  reconnectEnabled = true;
  clearTimeout(reconnectTimer);
  document.getElementById("status").textContent = "Connecting...";
  socket = new WebSocket(wsUrl);
  socket.onopen = () => {{
    document.getElementById("status").textContent = motionDenied ? "Motion denied; gesture buttons connected." : "Connected";
  }};
  socket.onclose = () => {{
    if (!reconnectEnabled) return;
    document.getElementById("status").textContent = "Disconnected, retrying...";
    reconnectTimer = setTimeout(connect, 1000);
  }};
  socket.onerror = () => document.getElementById("status").textContent = "Connection failed. Check server and Wi-Fi.";
}}
function send(payload) {{
  if (!socket || socket.readyState !== WebSocket.OPEN) return;
  socket.send(JSON.stringify(Object.assign({{type: "phone_motion", player_id: playerId}}, latest, payload)));
}}
function updateReadout() {{
  const relative = relativeOrientation();
  document.getElementById("alpha").textContent = latest.alpha.toFixed(1);
  document.getElementById("beta").textContent = relative.beta.toFixed(1);
  document.getElementById("gamma").textContent = relative.gamma.toFixed(1);
  document.getElementById("aim").textContent = lastMotionSample.aim.toFixed(2);
  document.getElementById("swing").textContent = lastMotionSample.accelStrength.toFixed(1);
  document.getElementById("swingMeter").style.width = `${{Math.max(0, Math.min(100, lastMotionSample.accelStrength * 6))}}%`;
}}
function motionPayload(extra = {{}}) {{
  const relative = relativeOrientation();
  return Object.assign({{
    alpha: relative.alpha,
    beta: relative.beta,
    gamma: relative.gamma,
    aim: lastMotionSample.aim,
    direction: lastMotionSample.aim,
    tilt_x: relative.gamma,
    tilt_y: relative.beta,
    accel_strength: lastMotionSample.accelStrength,
    rotation_speed: lastMotionSample.rotationSpeed,
    power: 0.65,
    confidence: 0.8
  }}, extra);
}}
function sendGesture(gesture, sport = "tennis", power = 0.78) {{
  send(motionPayload({{gesture, sport, power, confidence: 0.92}}));
}}
function relativeOrientation() {{
  if (!neutral) return latest;
  return {{
    alpha: normalizeDegrees(latest.alpha - neutral.alpha),
    beta: latest.beta - neutral.beta,
    gamma: latest.gamma - neutral.gamma
  }};
}}
function updateAimFromOrientation() {{
  const relative = relativeOrientation();
  lastMotionSample.aim = clamp(relative.gamma / 35, -1, 1);
}}
window.addEventListener("deviceorientation", event => {{
  orientationSamples += 1;
  latest = {{alpha: event.alpha || 0, beta: event.beta || 0, gamma: event.gamma || 0}};
  updateAimFromOrientation();
  updateReadout();
  const now = Date.now();
  if (now - lastSend > STATE_SEND_MS) {{
    lastSend = now;
    send(motionPayload());
  }}
}});
window.addEventListener("devicemotion", event => {{
  const raw = event.accelerationIncludingGravity || event.acceleration || {{}};
  const rr = event.rotationRate || {{}};
  gravity.x = SMOOTHING * gravity.x + (1 - SMOOTHING) * (raw.x || 0);
  gravity.y = SMOOTHING * gravity.y + (1 - SMOOTHING) * (raw.y || 0);
  gravity.z = SMOOTHING * gravity.z + (1 - SMOOTHING) * (raw.z || 0);
  const ax = (raw.x || 0) - gravity.x;
  const ay = (raw.y || 0) - gravity.y;
  const az = (raw.z || 0) - gravity.z;
  const accelStrength = Math.sqrt(ax * ax + ay * ay + az * az);
  const rotationSpeed = Math.sqrt(
    (rr.alpha || 0) ** 2 +
    (rr.beta || 0) ** 2 +
    (rr.gamma || 0) ** 2
  );
  lastMotionSample = {{
    aim: lastMotionSample.aim,
    accelStrength,
    rotationSpeed,
    ax,
    ay,
    az,
    rot: {{alpha: rr.alpha || 0, beta: rr.beta || 0, gamma: rr.gamma || 0}}
  }};
  updateReadout();
  const now = Date.now();
  if ((accelStrength > ACCEL_SWING_THRESHOLD || rotationSpeed > ROTATION_SWING_THRESHOLD) && now - lastSwing > SWING_COOLDOWN_MS) {{
    lastSwing = now;
    const classified = classifyTennisSwing(lastMotionSample);
    send(motionPayload({{
      gesture: classified.type,
      sport: "tennis",
      power: classified.power,
      confidence: classified.confidence
    }}));
  }}
}});
document.getElementById("permission").addEventListener("click", async () => {{
  connect();
  try {{
    await requestMotionPermission();
  }} catch (error) {{
    motionDenied = true;
    document.getElementById("status").textContent = "Motion permission denied. Gesture buttons can still connect.";
    return;
  }}
  neutral = {{...latest}};
  gravity = {{x: 0, y: 0, z: 0}};
  motionDenied = false;
  document.getElementById("status").textContent = "Motion enabled, connecting...";
  clearTimeout(sensorTimer);
  sensorTimer = setTimeout(() => {{
    if (orientationSamples === 0) {{
      document.getElementById("status").textContent = "Connected. Motion sensors are blocked; use gesture buttons.";
    }}
  }}, 1800);
}});
document.getElementById("calibrate").addEventListener("click", () => {{
  neutral = {{...latest}};
  gravity = {{x: 0, y: 0, z: 0}};
  updateAimFromOrientation();
  updateReadout();
  send(motionPayload({{confidence: 0.9}}));
  document.getElementById("status").textContent = "Calibrated";
}});
async function requestMotionPermission() {{
  if (window.DeviceMotionEvent && typeof DeviceMotionEvent.requestPermission === "function") {{
    const result = await DeviceMotionEvent.requestPermission();
    if (result !== "granted") throw new Error("Motion permission denied");
  }}
  if (window.DeviceOrientationEvent && typeof DeviceOrientationEvent.requestPermission === "function") {{
    const result = await DeviceOrientationEvent.requestPermission();
    if (result !== "granted") throw new Error("Orientation permission denied");
  }}
}}
function classifyTennisSwing(sample) {{
  const power = clamp(sample.accelStrength / 18 + sample.rotationSpeed / 800, 0, 1);
  const relative = relativeOrientation();
  if (relative.beta < -38 && sample.ay < -2) {{
    return {{type: "serve", power: Math.max(0.5, power), confidence: 0.75}};
  }}
  if (sample.rot.gamma > 80 || sample.ax > 4) {{
    return {{type: "forehand", power, confidence: 0.85}};
  }}
  if (sample.rot.gamma < -80 || sample.ax < -4) {{
    return {{type: "backhand", power, confidence: 0.85}};
  }}
  return {{type: relative.gamma >= 0 ? "forehand" : "backhand", power, confidence: 0.65}};
}}
document.querySelectorAll("[data-gesture]").forEach(button => {{
  button.addEventListener("click", () => sendGesture(button.dataset.gesture, button.dataset.sport || "tennis"));
}});
function clamp(value, min, max) {{
  return Math.max(min, Math.min(max, value));
}}
function normalizeDegrees(value) {{
  let result = value;
  while (result > 180) result -= 360;
  while (result < -180) result += 360;
  return result;
}}
</script>
</body>
</html>"""


def player_from_qr_path(path: str) -> int | None:
    if path in ("/qr/p1.png", "/qr/player1.png"):
        return 1
    if path in ("/qr/p2.png", "/qr/player2.png"):
        return 2
    return None


def qr_png_bytes(data: str) -> bytes:
    import qrcode

    qr = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_M, box_size=8, border=3)
    qr.add_data(data)
    qr.make(fit=True)
    image = qr.make_image(fill_color="black", back_color="white").convert("RGB")
    output = io.BytesIO()
    image.save(output, format="PNG")
    return output.getvalue()


def player_from_path(path: str, query: dict[str, list[str]]) -> int | None:
    if path in ("/p1", "/player1"):
        return 1
    if path in ("/p2", "/player2"):
        return 2
    if "player" in query:
        return normalized_player_id(int(query["player"][0]))
    return None


def normalized_player_id(player_id: int) -> int:
    return max(1, min(2, int(player_id)))


def float_value(value: object) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))
