from __future__ import annotations

import asyncio
import io
import json
import os
import socket
import threading
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from time import monotonic
from typing import Any
from urllib.parse import parse_qs, urlparse

from .events import GestureEvent, status_event

EventFactory = Callable[[], Awaitable[dict[str, Any]]]
POSTER_IMAGE_PATH = Path(os.environ.get("MOTION_SPORTS_POSTER_PATH", "/Users/family/Downloads/Wii Poster.jpeg"))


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
            "motion_x": float_value(payload.get("motion_x", 0.0)),
            "motion_y": float_value(payload.get("motion_y", 0.0)),
            "motion_z": float_value(payload.get("motion_z", 0.0)),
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
                "motion_x": float(motion_event["motion_x"]),
                "motion_y": float(motion_event["motion_y"]),
                "motion_z": float(motion_event["motion_z"]),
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
            "motion_x": float(motion_event["motion_x"]),
            "motion_y": float(motion_event["motion_y"]),
            "motion_z": float(motion_event["motion_z"]),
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
                if parsed.path == "/assets/controller-poster.jpeg" and POSTER_IMAGE_PATH.exists():
                    self._send_bytes(POSTER_IMAGE_PATH.read_bytes(), "image/jpeg")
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
* {{ box-sizing: border-box; }}
:root {{
  --bg-main: #0d1711;
  --bg-deep: #07100c;
  --panel: rgba(10, 25, 18, .88);
  --panel-soft: rgba(16, 40, 30, .74);
  --line: rgba(152, 255, 213, .24);
  --tennis: #c8f56f;
  --tennis-deep: #48d675;
  --volley: #66d8ff;
  --volley-deep: #1f8fff;
  --text: #f6f8ef;
  --muted: #bed0c6;
}}
body {{ margin: 0; font-family: system-ui, sans-serif; background: var(--bg-main); color: var(--text); touch-action: none; overscroll-behavior: none; }}
main {{ min-height: 100vh; position: relative; overflow: hidden; background:
  radial-gradient(circle at 78% 18%, rgba(102, 216, 255, .12), transparent 22rem),
  radial-gradient(circle at 20% 78%, rgba(200, 245, 111, .14), transparent 20rem),
  linear-gradient(145deg, #123626 0%, var(--bg-main) 48%, var(--bg-deep) 100%);
}}
h1 {{ margin: 0; font-size: clamp(32px, 7vw, 70px); line-height: .95; letter-spacing: 0; }}
h2 {{ margin: 0; font-size: clamp(28px, 5vw, 54px); letter-spacing: 0; }}
button {{ border: 0; border-radius: 14px; padding: 14px; font-size: 18px; font-weight: 850; min-height: 56px; letter-spacing: 0; box-shadow: 0 16px 34px rgba(0, 0, 0, .22); }}
.primary, .tennis-button {{ background: linear-gradient(135deg, var(--tennis), var(--tennis-deep)); color: #07100c; }}
.secondary, .volley-button {{ background: linear-gradient(135deg, var(--volley), var(--volley-deep)); color: #06111f; }}
.ghost {{ background: rgba(244,247,238,.08); color: var(--text); border: 1px solid rgba(244,247,238,.25); }}
.screen {{ min-height: 100vh; display: grid; grid-template-columns: 1fr 1fr; gap: 18px; padding: 18px; align-items: stretch; }}
.poster-screen {{ background: linear-gradient(135deg, rgba(8,18,13,.24), rgba(8,18,13,.38)), url('/assets/controller-poster.jpeg'), radial-gradient(circle at 18% 36%, rgba(208, 245, 111, .22), transparent 22rem), var(--bg-main); background-size: cover; background-position: center; padding: 0; }}
.poster-actions {{ position: absolute; left: 32px; right: 32px; bottom: 28px; display: grid; grid-template-columns: 1fr 1fr; gap: 14px; z-index: 2; }}
.poster-welcome {{ position: absolute; right: 7vw; top: 13vh; z-index: 2; text-align: right; text-shadow: 0 2px 16px rgba(0,0,0,.35); }}
.poster-welcome p {{ margin: 8px 0 0; font-size: clamp(18px, 3vw, 30px); }}
.poster-shade {{ position: absolute; inset: 0; background: linear-gradient(to bottom, rgba(0,0,0,.06), rgba(0,0,0,.18)); pointer-events: none; }}
.welcome-copy, .sport-copy, .motion-copy {{ display: grid; align-content: center; gap: 16px; min-height: calc(100vh - 36px); }}
.actions {{ display: grid; grid-template-columns: 1fr 1fr; gap: 12px; align-items: end; }}
.actions .primary {{ justify-self: stretch; }}
.guide-text {{ display: none; color: #cfdbd4; line-height: 1.45; max-width: 560px; }}
.guide-text.visible {{ display: block; }}
.sport-grid {{ display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }}
.sport-screen {{ background:
  radial-gradient(circle at 22% 18%, rgba(200, 245, 111, .18), transparent 18rem),
  radial-gradient(circle at 78% 74%, rgba(102, 216, 255, .16), transparent 20rem),
  linear-gradient(145deg, #143d2c, #0d1711 62%, #07100c); }}
.sport-copy {{ min-height: calc(100vh - 36px); padding: clamp(18px, 5vw, 56px); border: 1px solid var(--line); border-radius: 18px; background: var(--panel); box-shadow: 0 24px 60px rgba(0,0,0,.32); }}
.sport-grid button {{ min-height: 120px; font-size: clamp(22px, 5vw, 40px); }}
.top-left {{ position: fixed; top: 12px; left: 12px; z-index: 8; min-height: 42px; padding: 10px 12px; font-size: 14px; }}
.motion-screen {{ grid-template-columns: minmax(270px, 34vw) 1fr; }}
.setup-panel {{ display: grid; align-content: center; gap: 12px; }}
.setup-buttons {{ display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }}
.setup-buttons .primary {{ grid-column: 1 / -1; }}
.toggle {{ display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }}
.toggle button {{ background: #101820; color: #b9c8d0; border: 1px solid #38586a; }}
.toggle button.active {{ background: #c8f56f; color: #101820; border-color: #c8f56f; }}
.fallback-left {{ display: grid; gap: 12px; align-content: stretch; }}
.move-toggle {{ display: grid; gap: 14px; align-content: center; justify-items: center; min-height: calc(100vh - 96px); padding: 18px; border: 1px solid var(--line); border-radius: 18px; background: var(--panel); }}
.move-toggle label {{ color: var(--text); font-size: 18px; font-weight: 850; }}
.move-value {{ color: #b9c8d0; font-size: 14px; }}
.joystick {{ width: min(54vw, 260px); aspect-ratio: 1; position: relative; border-radius: 999px; background:
  radial-gradient(circle at 50% 50%, rgba(200,245,111,.12), transparent 26%),
  linear-gradient(145deg, rgba(102,216,255,.12), rgba(200,245,111,.10));
  border: 1px solid rgba(200,245,111,.42); box-shadow: inset 0 0 40px rgba(0,0,0,.28), 0 20px 50px rgba(0,0,0,.25); touch-action: none; }}
.joystick::before, .joystick::after {{ content: ""; position: absolute; background: rgba(246,248,239,.18); }}
.joystick::before {{ left: 50%; top: 12%; bottom: 12%; width: 2px; transform: translateX(-50%); }}
.joystick::after {{ top: 50%; left: 12%; right: 12%; height: 2px; transform: translateY(-50%); }}
.joystick-knob {{ position: absolute; width: 36%; aspect-ratio: 1; left: 32%; top: 32%; border-radius: 999px; background: linear-gradient(145deg, var(--tennis), var(--volley)); box-shadow: 0 16px 34px rgba(0,0,0,.36); pointer-events: none; }}
.buttons {{ display: grid; grid-template-columns: 1fr 1fr; gap: 12px; height: 100%; align-content: stretch; }}
.buttons button {{ min-height: 96px; font-size: clamp(20px, 5vw, 34px); background: linear-gradient(145deg, rgba(15, 35, 27, .96), rgba(6, 18, 14, .96)); color: var(--text); border: 1px solid var(--line); }}
.buttons button[data-gesture="serve"] {{ border-color: rgba(200,245,111,.66); color: var(--tennis); }}
.buttons button[data-gesture="forehand"], .buttons button[data-gesture="backhand"] {{ border-color: rgba(102,216,255,.62); color: var(--volley); }}
.buttons button[data-gesture="spike"] {{ border-color: rgba(255,211,61,.62); color: #ffd33d; }}
.hint {{ margin: 8px 0 0; color: #b9c8d0; font-size: 14px; }}
.warning {{ color: #ffd479; }}
.hidden {{ display: none !important; }}
.motion-pad {{ display: grid; align-content: center; justify-items: center; min-height: calc(100vh - 36px); border: 1px solid #38586a; border-radius: 8px; background: rgba(13,21,27,.88); color: #b9c8d0; text-align: center; padding: 24px; }}
.motion-pad strong {{ display: block; color: #f4f7ee; font-size: clamp(30px, 8vw, 76px); line-height: 1; margin-bottom: 10px; }}
.portrait-shade {{ display: none; position: fixed; inset: 0; z-index: 20; background: rgba(4,8,10,.72); color: #f6f8ef; place-items: center; text-align: center; padding: 28px; }}
.portrait-shade strong {{ display: block; font-size: 32px; margin-bottom: 8px; }}
@media (orientation: portrait) {{
  .screen {{ grid-template-columns: 1fr; }}
  .buttons button {{ min-height: 74px; }}
  .poster-welcome {{ display: none; }}
  .poster-screen {{ background: linear-gradient(145deg, #143d2c, #0d1711 62%, #07100c); }}
  .portrait-shade {{ display: grid; }}
}}
</style>
</head>
<body>
<main>
<button id="retryMotion" class="top-left secondary hidden" type="button">Retry Motion</button>
<button id="fullscreenFloat" class="top-left secondary hidden" style="left: 122px;" type="button">Full Screen</button>
<section id="welcomeScreen" class="screen poster-screen">
  <div class="poster-shade"></div>
  <div class="poster-welcome">
    <h1>Welcome, Player {player_id}</h1>
    <p id="status">Controller ready</p>
  </div>
  <div id="guideText" class="guide-text poster-welcome" style="top: auto; bottom: 104px;">Controls: tilt to aim, swing to hit, Serve starts the point, Forehand and Backhand are backup stroke buttons, and the joystick moves your character when sensors are unavailable.</div>
  <div class="poster-actions">
    <button id="guide" class="ghost" type="button">Guide</button>
    <button id="continue" class="primary" type="button">Continue</button>
  </div>
</section>
<section id="sportScreen" class="screen sport-screen hidden">
  <div class="sport-copy">
    <h2>Choose Sport</h2>
    <div class="sport-grid">
      <button id="chooseTennis" class="tennis-button" type="button">Tennis</button>
      <button id="chooseVolley" class="volley-button" type="button">Volleyball</button>
    </div>
  </div>
</section>
<section id="motionScreen" class="screen motion-screen hidden">
  <div id="motionSetup" class="setup-panel">
    <h2 id="motionTitle">Motion Ready</h2>
    <p id="motionHelp">Allow motion access, calibrate, and swing the phone.</p>
    <div id="setupButtons" class="setup-buttons">
      <button id="permission" class="primary" type="button">Enable Motion</button>
      <button id="fullscreen" class="secondary" type="button">Full Screen</button>
      <button id="calibrate" class="secondary" type="button">Calibrate</button>
    </div>
    <section id="fallbackPanel" class="hidden">
      <div class="move-toggle" aria-label="Move character">
        <label for="joystick">Move Character</label>
        <div id="joystick" class="joystick" role="application" aria-label="Movement joystick">
          <div id="joystickKnob" class="joystick-knob"></div>
        </div>
        <div id="moveValue" class="move-value">Center</div>
      </div>
    </section>
  </div>
  <section id="motionPad" class="motion-pad">
    <div><strong>Motion Ready</strong><span>Swing when the ball reaches you.</span></div>
  </section>
  <section id="backupButtons" class="buttons hidden">
    <button type="button" data-gesture="serve">Serve</button>
    <button type="button" data-gesture="forehand">Forehand</button>
    <button type="button" data-gesture="backhand">Backhand</button>
    <button type="button" data-gesture="spike">Spike</button>
  </section>
</section>
<div class="portrait-shade"><div><strong>Turn Landscape</strong><span>Rotate your phone to play.</span></div></div>
</main>
<script>
const playerId = {player_id};
const wsUrl = `${{location.protocol === "https:" ? "wss" : "ws"}}://${{location.hostname}}:{websocket_port}/phone?player=${{playerId}}`;
let socket;
let reconnectTimer = 0;
let reconnectEnabled = false;
let motionDenied = false;
let motionEnabled = false;
let lastSend = 0;
let lastSwing = 0;
let orientationSamples = 0;
let motionSamples = 0;
let sensorTimer = 0;
let neutral = null;
let activeSport = "tennis";
let fallbackX = 0;
let fallbackY = 0;
let pendingMessages = [];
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
const ACCEL_SWING_THRESHOLD = 5.8;
const ROTATION_SWING_THRESHOLD = 150;
function connect() {{
  if (socket && (socket.readyState === WebSocket.OPEN || socket.readyState === WebSocket.CONNECTING)) return;
  reconnectEnabled = true;
  clearTimeout(reconnectTimer);
  document.getElementById("status").textContent = "Connecting...";
  socket = new WebSocket(wsUrl);
  socket.onopen = () => {{
    document.getElementById("status").textContent = motionDenied ? "Motion denied; backup buttons connected." : "Connected. Move the phone to play.";
    flushPendingMessages();
  }};
  socket.onclose = () => {{
    if (!reconnectEnabled) return;
    document.getElementById("status").textContent = "Disconnected, retrying...";
    reconnectTimer = setTimeout(connect, 1000);
  }};
  socket.onerror = () => document.getElementById("status").textContent = "Connection failed. Check server and Wi-Fi.";
}}
function send(payload) {{
  const message = JSON.stringify(Object.assign({{type: "phone_motion", player_id: playerId}}, latest, payload));
  if (!socket || socket.readyState === WebSocket.CLOSED || socket.readyState === WebSocket.CLOSING) connect();
  if (!socket || socket.readyState !== WebSocket.OPEN) {{
    pendingMessages.push(message);
    pendingMessages = pendingMessages.slice(-8);
    return;
  }}
  socket.send(message);
}}
function flushPendingMessages() {{
  if (!socket || socket.readyState !== WebSocket.OPEN) return;
  const messages = pendingMessages;
  pendingMessages = [];
  messages.forEach(message => socket.send(message));
}}
function updateReadout() {{
  if (motionSamples > 0 && motionEnabled && !motionDenied) {{
    showFallbackControls(false);
    document.getElementById("retryMotion").classList.add("hidden");
    document.getElementById("motionTitle").textContent = "Motion Live";
    document.getElementById("motionHelp").textContent = "Swing when the ball reaches you.";
  }}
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
    motion_x: lastMotionSample.ax,
    motion_y: lastMotionSample.ay,
    motion_z: lastMotionSample.az,
    power: 0.65,
    confidence: 0.8
  }}, extra);
}}
function sendGesture(gesture, sport = "tennis", power = 0.78) {{
  connect();
  send(motionPayload({{gesture, sport, power, confidence: 0.92}}));
}}
function sendFallbackMove(x, y) {{
  fallbackX = x;
  fallbackY = y;
  lastMotionSample.aim = clamp(x, -1, 1);
  send(motionPayload({{
    beta: y * 24,
    gamma: x * 35,
    aim: x,
    direction: x,
    tilt_x: x * 35,
    tilt_y: y * 24,
    confidence: 0.9
  }}));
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
  motionSamples += 1;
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
  if (now - lastSend > STATE_SEND_MS) {{
    lastSend = now;
    send(motionPayload());
  }}
  if ((accelStrength > ACCEL_SWING_THRESHOLD || rotationSpeed > ROTATION_SWING_THRESHOLD) && now - lastSwing > SWING_COOLDOWN_MS) {{
    lastSwing = now;
    const classified = activeSport === "volleyball" ? classifyVolleyballSwing(lastMotionSample) : classifyTennisSwing(lastMotionSample);
    send(motionPayload({{
      gesture: classified.type,
      sport: activeSport,
      power: classified.power,
      confidence: classified.confidence
    }}));
  }}
}});
document.getElementById("permission").addEventListener("click", async () => {{
  await beginMotionSetup();
}});
document.getElementById("calibrate").addEventListener("click", () => {{
  neutral = {{...latest}};
  gravity = {{x: 0, y: 0, z: 0}};
  updateAimFromOrientation();
  updateReadout();
  send(motionPayload({{confidence: 0.9}}));
  document.getElementById("status").textContent = "Calibrated";
}});
document.getElementById("fullscreen").addEventListener("click", async () => {{
  await toggleFullscreen();
}});
document.getElementById("fullscreenFloat").addEventListener("click", async () => {{
  await toggleFullscreen();
}});
async function toggleFullscreen() {{
  try {{
    if (!document.fullscreenElement && document.documentElement.requestFullscreen) {{
      await document.documentElement.requestFullscreen();
      if (screen.orientation && screen.orientation.lock) {{
        await screen.orientation.lock("landscape").catch(() => {{}});
      }}
      document.getElementById("status").textContent = "Full screen enabled.";
    }} else if (document.exitFullscreen) {{
      await document.exitFullscreen();
      document.getElementById("status").textContent = "Full screen exited.";
    }}
  }} catch (error) {{
    document.getElementById("status").textContent = "Full screen is not available in this browser.";
  }}
}}
document.getElementById("continue").addEventListener("click", () => showScreen("sport"));
document.getElementById("guide").addEventListener("click", () => {{
  document.getElementById("guideText").classList.toggle("visible");
}});
document.getElementById("chooseTennis").addEventListener("click", async () => {{
  setSport("tennis");
  showScreen("motion");
  await beginMotionSetup();
}});
document.getElementById("chooseVolley").addEventListener("click", async () => {{
  setSport("volleyball");
  showScreen("motion");
  await beginMotionSetup();
}});
document.getElementById("retryMotion").addEventListener("click", async () => {{
  document.getElementById("retryMotion").classList.add("hidden");
  await beginMotionSetup();
}});
async function beginMotionSetup() {{
  connect();
  document.getElementById("motionTitle").textContent = "Starting Motion";
  document.getElementById("motionHelp").textContent = "Accept motion access if your browser asks.";
  try {{
    await requestMotionPermission();
  }} catch (error) {{
    motionDenied = true;
    document.getElementById("status").textContent = "Motion permission denied. Backup buttons are connected.";
    document.getElementById("motionTitle").textContent = "Backup Controls";
    document.getElementById("motionHelp").textContent = "Use full screen, move on the left, and stroke buttons on the right.";
    document.getElementById("retryMotion").classList.remove("hidden");
    showFallbackControls(true);
    return;
  }}
  neutral = {{...latest}};
  gravity = {{x: 0, y: 0, z: 0}};
  motionDenied = false;
  motionEnabled = true;
  showFallbackControls(false);
  document.getElementById("status").textContent = "Motion enabled. Swing the phone.";
  document.getElementById("motionTitle").textContent = "Motion Ready";
  document.getElementById("motionHelp").textContent = "Calibrate if your aim feels off.";
  clearTimeout(sensorTimer);
  sensorTimer = setTimeout(() => {{
    if (orientationSamples === 0 && motionSamples === 0) {{
      document.getElementById("status").innerHTML = `<span class="warning">No sensor events received.</span> Use backup controls or retry motion.`;
      document.getElementById("motionTitle").textContent = "Backup Controls";
      document.getElementById("motionHelp").textContent = "Use full screen, move on the left, and stroke buttons on the right.";
      document.getElementById("retryMotion").classList.remove("hidden");
      showFallbackControls(true);
    }}
  }}, 1800);
}}
async function requestMotionPermission() {{
  if (!window.isSecureContext && location.hostname !== "localhost" && location.hostname !== "127.0.0.1") {{
    document.getElementById("status").innerHTML = `<span class="warning">This browser may block motion sensors on insecure HTTP.</span> Trying anyway...`;
  }}
  const requests = [];
  if (window.DeviceMotionEvent && typeof DeviceMotionEvent.requestPermission === "function") {{
    requests.push(DeviceMotionEvent.requestPermission());
  }}
  if (window.DeviceOrientationEvent && typeof DeviceOrientationEvent.requestPermission === "function") {{
    requests.push(DeviceOrientationEvent.requestPermission());
  }}
  const results = await Promise.all(requests);
  if (results.some(result => result !== "granted")) {{
    throw new Error("Motion permission denied");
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
function classifyVolleyballSwing(sample) {{
  const power = clamp(sample.accelStrength / 16 + sample.rotationSpeed / 850, 0, 1);
  if (sample.ay > 4 || relativeOrientation().beta > 18) {{
    return {{type: "bump", power: Math.max(0.45, power), confidence: 0.76}};
  }}
  if (sample.ay < -4 || sample.rotationSpeed > 210) {{
    return {{type: "spike", power: Math.max(0.55, power), confidence: 0.82}};
  }}
  return {{type: "spike", power, confidence: 0.68}};
}}
document.querySelectorAll("[data-gesture]").forEach(button => {{
  button.addEventListener("click", () => {{
    const gesture = button.dataset.gesture;
    const sport = gesture === "spike" ? "volleyball" : activeSport;
    sendGesture(gesture, sport);
  }});
}});
const joystick = document.getElementById("joystick");
const joystickKnob = document.getElementById("joystickKnob");
let joystickPointer = null;
function setJoystickFromEvent(event) {{
  const rect = joystick.getBoundingClientRect();
  const centerX = rect.left + rect.width / 2;
  const centerY = rect.top + rect.height / 2;
  const radius = rect.width * 0.38;
  const dx = clamp(event.clientX - centerX, -radius, radius);
  const dy = clamp(event.clientY - centerY, -radius, radius);
  const distance = Math.hypot(dx, dy);
  const scale = distance > radius ? radius / distance : 1;
  const x = (dx * scale) / radius;
  const y = (dy * scale) / radius;
  joystickKnob.style.left = `${{32 + x * 32}}%`;
  joystickKnob.style.top = `${{32 + y * 32}}%`;
  document.getElementById("moveValue").textContent =
    Math.abs(x) < 0.18 && Math.abs(y) < 0.18 ? "Center" :
    `${{y < -0.25 ? "Forward " : y > 0.25 ? "Back " : ""}}${{x < -0.18 ? "Left" : x > 0.18 ? "Right" : ""}}`.trim();
  sendFallbackMove(x, -y);
}}
function resetJoystick() {{
  joystickPointer = null;
  joystickKnob.style.left = "32%";
  joystickKnob.style.top = "32%";
  document.getElementById("moveValue").textContent = "Center";
  sendFallbackMove(0, 0);
}}
joystick.addEventListener("pointerdown", event => {{
  joystickPointer = event.pointerId;
  joystick.setPointerCapture(event.pointerId);
  setJoystickFromEvent(event);
}});
joystick.addEventListener("pointermove", event => {{
  if (joystickPointer !== event.pointerId) return;
  setJoystickFromEvent(event);
}});
joystick.addEventListener("pointerup", resetJoystick);
joystick.addEventListener("pointercancel", resetJoystick);
function setSport(sport) {{
  activeSport = sport;
}}
function showFallbackControls(show) {{
  document.getElementById("fallbackPanel").classList.toggle("hidden", !show);
  document.getElementById("backupButtons").classList.toggle("hidden", !show);
  document.getElementById("motionPad").classList.toggle("hidden", show);
  document.getElementById("setupButtons").classList.toggle("hidden", show);
  document.getElementById("fullscreenFloat").classList.toggle("hidden", !show);
  document.getElementById("motionSetup").classList.toggle("fallback-left", show);
}}
function showScreen(screen) {{
  document.getElementById("welcomeScreen").classList.toggle("hidden", screen !== "welcome");
  document.getElementById("sportScreen").classList.toggle("hidden", screen !== "sport");
  document.getElementById("motionScreen").classList.toggle("hidden", screen !== "motion");
}}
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
