import asyncio

from pose_server.camera_devices import choose_camera, diagnose_camera_capture, list_available_cameras
from pose_server.events import GestureEvent
from pose_server.landmarks import LandmarkPoint, PoseFrame
from pose_server.phone_motion import (
    MotionInputHub,
    phone_page_html,
    player_from_path,
    player_from_qr_path,
    qr_png_bytes,
)
from pose_server.simulated_gestures import SIMULATED_TENNIS_SEQUENCE
from pose_server.settings import (
    camera_default_index,
    camera_selection_is_interactive,
    debug_pose_hz,
    stream_debug_pose_to_godot,
)
from pose_server.tennis_gestures import RightHandTennisGestureDetector, debug_pose_event


def test_tennis_event_clamps_values() -> None:
    event = GestureEvent.tennis(
        "forehand",
        power=3.0,
        direction=-4.0,
        confidence=2.0,
    )

    assert event.power == 1.0
    assert event.direction == -1.0
    assert event.confidence == 1.0
    assert event.type == "gesture"
    assert event.sport == "tennis"
    assert event.player_id == 1


def test_tennis_event_clamps_player_id() -> None:
    assert GestureEvent.tennis("serve", player_id=2).player_id == 2
    assert GestureEvent.tennis("serve", player_id=0).player_id == 1
    assert GestureEvent.tennis("serve", player_id=99).player_id == 2


def test_camera_default_index_reads_settings() -> None:
    assert camera_default_index({"camera": {"default_index": 3}}) == 3


def test_stream_debug_pose_setting_defaults_true() -> None:
    assert stream_debug_pose_to_godot({}) is True
    assert stream_debug_pose_to_godot({"camera": {"stream_debug_pose_to_godot": False}}) is False


def test_debug_pose_hz_is_clamped() -> None:
    assert debug_pose_hz({}) == 8.0
    assert debug_pose_hz({"camera": {"debug_pose_hz": 0}}) == 1.0
    assert debug_pose_hz({"camera": {"debug_pose_hz": 120}}) == 30.0


def test_camera_selection_mode_reads_settings() -> None:
    assert camera_selection_is_interactive({"camera": {"selection": "user_select"}}) is True
    assert camera_selection_is_interactive({"camera": {"selection": "default"}}) is False


def test_camera_helpers_choose_default_or_first_available() -> None:
    assert list_available_cameras(max_index=4, capture_factory=_capture_factory({1, 3})) == [1, 3]
    assert choose_camera(3, max_index=4, capture_factory=_capture_factory({1, 3})) == 3
    assert choose_camera(0, max_index=4, capture_factory=_capture_factory({1, 3})) == 1


def test_camera_diagnostic_reports_open_failure() -> None:
    result = diagnose_camera_capture(0, frame_count=3, capture_factory=_capture_factory(set()))

    assert result.opened is False
    assert result.captured_frames is False
    assert result.failure == "camera_open_failed"
    assert result.frames_captured == 0


def test_camera_diagnostic_reports_successful_frame_capture() -> None:
    consumed = 0

    def consume_frame(_frame: object) -> None:
        nonlocal consumed
        consumed += 1

    result = diagnose_camera_capture(
        1,
        frame_count=3,
        capture_factory=_capture_factory({1}),
        frame_consumer=consume_frame,
    )

    assert result.opened is True
    assert result.captured_frames is True
    assert result.failure is None
    assert result.frames_captured == 3
    assert result.frame_shape == (720, 1280, 3)
    assert consumed == 3


def test_right_hand_forehand_detection() -> None:
    detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    first = _pose_frame(wrist_x=0.70, wrist_y=0.50, timestamp=10.0)
    second = _pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=10.06)
    third = _pose_frame(wrist_x=0.40, wrist_y=0.50, timestamp=10.12)

    assert detector.update(first) is None
    assert detector.update(second) is None
    event = detector.update(third)

    assert event is not None
    assert event.gesture == "forehand"
    assert event.hand == "right"


def test_right_hand_backhand_detection() -> None:
    detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    first = _pose_frame(wrist_x=0.36, wrist_y=0.50, timestamp=20.0)
    second = _pose_frame(wrist_x=0.51, wrist_y=0.50, timestamp=20.06)
    third = _pose_frame(wrist_x=0.66, wrist_y=0.50, timestamp=20.12)

    assert detector.update(first) is None
    assert detector.update(second) is None
    event = detector.update(third)

    assert event is not None
    assert event.gesture == "backhand"
    assert event.hand == "right"


def test_right_hand_serve_detection() -> None:
    detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    first = _pose_frame(wrist_x=0.59, wrist_y=0.42, elbow_y=0.39, timestamp=30.0)
    second = _pose_frame(wrist_x=0.58, wrist_y=0.30, elbow_y=0.35, timestamp=30.06)
    third = _pose_frame(wrist_x=0.57, wrist_y=0.20, elbow_y=0.32, timestamp=30.12)

    assert detector.update(first) is None
    assert detector.update(second) is None
    event = detector.update(third)

    assert event is not None
    assert event.gesture == "serve"
    assert event.hand == "right"


def test_right_hand_detector_ignores_slow_or_low_visibility_frames() -> None:
    slow_detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    assert slow_detector.update(_pose_frame(wrist_x=0.50, wrist_y=0.50, timestamp=40.0)) is None
    assert slow_detector.update(_pose_frame(wrist_x=0.52, wrist_y=0.50, timestamp=40.3)) is None
    assert slow_detector.update(_pose_frame(wrist_x=0.54, wrist_y=0.50, timestamp=40.6)) is None

    hidden_detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    assert hidden_detector.update(_pose_frame(wrist_x=0.70, wrist_y=0.50, timestamp=50.0, visibility=0.4)) is None
    assert hidden_detector.update(_pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=50.06, visibility=0.4)) is None
    assert hidden_detector.update(_pose_frame(wrist_x=0.40, wrist_y=0.50, timestamp=50.12, visibility=0.4)) is None


def test_right_hand_confidence_rewards_clear_visible_swings() -> None:
    clean_detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    clean_detector.update(_pose_frame(wrist_x=0.70, wrist_y=0.50, timestamp=60.0))
    clean_detector.update(_pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=60.06))
    clean_event = clean_detector.update(_pose_frame(wrist_x=0.40, wrist_y=0.50, timestamp=60.12))

    marginal_detector = RightHandTennisGestureDetector(cooldown_seconds=0.0)
    marginal_detector.update(
        _pose_frame(wrist_x=0.70, wrist_y=0.44, timestamp=70.0, visibility=0.60)
    )
    marginal_detector.update(
        _pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=70.06, visibility=0.60)
    )
    marginal_event = marginal_detector.update(
        _pose_frame(wrist_x=0.40, wrist_y=0.57, timestamp=70.12, visibility=0.60)
    )

    assert clean_event is not None
    assert marginal_event is not None
    assert clean_event.confidence > marginal_event.confidence


def test_debug_pose_event_shape() -> None:
    event = debug_pose_event(_pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=12.0))

    assert event["type"] == "debug_pose"
    assert event["right_wrist"] is not None


def test_simulated_tennis_sequence_starts_with_playable_events() -> None:
    first_delay, first_event = SIMULATED_TENNIS_SEQUENCE[0]
    second_delay, second_event = SIMULATED_TENNIS_SEQUENCE[1]
    third_delay, third_event = SIMULATED_TENNIS_SEQUENCE[2]

    assert first_delay < 1.0
    assert first_event.gesture == "serve"
    assert second_delay > 2.0
    assert second_event.gesture == "forehand"
    assert third_delay > 2.0
    assert third_event.gesture == "backhand"


def test_motion_hub_reports_pairing_urls() -> None:
    hub = MotionInputHub(None, pairing_host="192.168.1.20", phone_port=8766)

    assert hub.pairing_urls() == {
        "1": "http://192.168.1.20:8766/p1",
        "2": "http://192.168.1.20:8766/p2",
    }
    assert hub.qr_image_urls() == {
        "1": "http://192.168.1.20:8766/qr/p1.png",
        "2": "http://192.168.1.20:8766/qr/p2.png",
    }
    status = hub.status_payload("ready")
    assert status["pairing_urls"] == hub.pairing_urls()
    assert status["qr_image_urls"] == hub.qr_image_urls()
    assert status["players"]["1"]["status"] == "waiting"


def test_motion_hub_turns_phone_payload_into_motion_and_gesture_events() -> None:
    async def scenario() -> tuple[dict[str, object], dict[str, object]]:
        hub = MotionInputHub(None, pairing_host="127.0.0.1", phone_port=8766)
        await hub.receive_phone_message(
            2,
            {
                "alpha": 12,
                "beta": -8,
                "gamma": 45,
                "gesture": "forehand",
                "power": 0.9,
                "accel_strength": 10.5,
                "rotation_speed": 240,
                "motion_x": 3.2,
                "motion_y": -1.4,
                "motion_z": 0.7,
            },
        )
        motion = await asyncio.wait_for(hub.next_event(), timeout=0.1)
        gesture = await asyncio.wait_for(hub.next_event(), timeout=0.1)
        return motion, gesture

    motion, gesture = asyncio.run(scenario())

    assert motion["type"] == "phone_motion"
    assert motion["player_id"] == 2
    assert motion["direction"] == 1.0
    assert motion["accel_strength"] == 10.5
    assert motion["rotation_speed"] == 240
    assert motion["motion_x"] == 3.2
    assert motion["motion_y"] == -1.4
    assert motion["motion_z"] == 0.7
    assert "gesture" not in motion
    assert gesture["type"] == "gesture"
    assert gesture["sport"] == "tennis"
    assert gesture["player_id"] == 2
    assert gesture["source"] == "phone"
    assert gesture["accel_strength"] == 10.5
    assert gesture["rotation_speed"] == 240
    assert gesture["motion_x"] == 3.2
    assert gesture["motion_y"] == -1.4
    assert gesture["motion_z"] == 0.7


def test_phone_page_routes_players() -> None:
    assert player_from_path("/p1", {}) == 1
    assert player_from_path("/p2", {}) == 2
    assert player_from_path("/", {"player": ["2"]}) == 2
    html = phone_page_html(1, 8765)
    assert "DeviceMotionEvent" in html
    assert "DeviceOrientationEvent" in html
    assert "Welcome, Player 1" in html
    assert 'id="welcomeScreen"' in html
    assert "url('/assets/controller-poster.jpeg')" in html
    assert "Controller ready" in html
    assert "Play like a pro" not in html
    assert 'id="sportScreen" class="screen sport-screen hidden"' in html
    assert 'id="motionScreen" class="screen motion-screen hidden"' in html
    assert "Choose Sport" in html
    assert "Turn Landscape" in html
    assert "Continue" in html
    assert 'result !== "granted"' in html
    assert "Motion permission denied" in html
    assert "backup buttons connected" in html
    assert "No sensor events received." in html
    assert "Calibrate" in html
    assert "Full Screen" in html
    assert "requestFullscreen" in html
    assert "classifyTennisSwing" in html
    assert "classifyVolleyballSwing" in html
    assert "Promise.all(requests)" in html
    assert "accel_strength" in html
    assert "rotation_speed" in html
    assert "motion_x" in html
    assert 'id="fallbackPanel" class="hidden"' in html
    assert 'id="backupButtons" class="buttons hidden"' in html
    assert 'id="setupButtons"' in html
    assert "beginMotionSetup" in html
    assert "sendFallbackMove" in html
    assert 'id="joystick" class="joystick"' in html
    assert 'id="joystickKnob" class="joystick-knob"' in html
    assert 'id="moveToggle" type="range"' not in html
    assert 'data-move=' not in html
    assert "sportTennis" not in html
    assert "sportVolley" not in html
    assert 'id="retryMotion" class="top-left secondary hidden"' in html
    assert 'id="fullscreenFloat" class="top-left secondary hidden"' in html
    assert "showFallbackControls(true)" in html
    assert "showFallbackControls(false)" in html
    assert "<strong>Beta</strong>" not in html
    assert "<strong>Gamma</strong>" not in html
    assert "<strong>Aim</strong>" not in html
    assert "<strong>Swing</strong>" not in html
    assert "<strong>Gyro</strong>" not in html
    assert "<strong>State</strong>" not in html
    assert "Drag the pad to move" not in html
    assert "updatePad" not in html
    assert "connect();" in html


def test_phone_qr_paths_and_png_generation() -> None:
    assert player_from_qr_path("/qr/p1.png") == 1
    assert player_from_qr_path("/qr/p2.png") == 2
    assert player_from_qr_path("/p1") is None

    png = qr_png_bytes("http://192.168.1.184:8766/p1")
    assert png.startswith(b"\x89PNG")
    assert len(png) > 500


def _pose_frame(
    wrist_x: float,
    wrist_y: float,
    timestamp: float,
    *,
    elbow_y: float = 0.48,
    visibility: float = 0.95,
) -> PoseFrame:
    return PoseFrame(
        landmarks={
            "right_wrist": LandmarkPoint(wrist_x, wrist_y, -0.1, visibility),
            "right_elbow": LandmarkPoint(0.62, elbow_y, -0.1, visibility),
            "right_shoulder": LandmarkPoint(0.62, 0.36, -0.1, visibility),
            "left_shoulder": LandmarkPoint(0.38, 0.36, -0.1, visibility),
            "right_hip": LandmarkPoint(0.58, 0.70, -0.1, visibility),
        },
        timestamp=timestamp,
        fps=30.0,
    )


class _FakeCapture:
    def __init__(self, available: bool) -> None:
        self.available = available
        self.released = False

    def isOpened(self) -> bool:
        return self.available

    def release(self) -> None:
        self.released = True

    def read(self):
        return self.available, _FakeFrame()


class _FakeFrame:
    shape = (720, 1280, 3)


def _capture_factory(available_indexes: set[int]):
    return lambda index: _FakeCapture(index in available_indexes)
