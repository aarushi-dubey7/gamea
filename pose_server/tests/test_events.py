import asyncio

from pose_server.camera_pairing import CameraAssignment, build_camera_assignments, parse_players
from pose_server.camera_pose_source import CameraPoseEventSource
from pose_server.camera_devices import choose_camera, diagnose_camera_capture, list_available_cameras
from pose_server.events import GestureEvent
from pose_server.landmarks import LandmarkPoint, PoseFrame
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


def test_auto_camera_pairing_uses_two_cameras_for_two_players() -> None:
    assignments = build_camera_assignments(
        mode="auto",
        default_camera=0,
        players=parse_players("p1,p2"),
        available_cameras=(2, 4),
    )

    assert assignments == (
        CameraAssignment(2, ("p1",), shared=False),
        CameraAssignment(4, ("p2",), shared=False),
    )


def test_auto_camera_pairing_shares_one_camera_for_two_players() -> None:
    assignments = build_camera_assignments(
        mode="auto",
        default_camera=0,
        players=parse_players("p1,p2"),
        available_cameras=(3,),
    )

    assert assignments == (CameraAssignment(3, ("p1", "p2"), shared=True),)


def test_explicit_camera_assignments_group_shared_camera() -> None:
    assignments = build_camera_assignments(
        mode="auto",
        default_camera=0,
        assignment_args=("p1=1", "p2=1"),
    )

    assert assignments == (CameraAssignment(1, ("p1", "p2"), shared=True),)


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
    event = debug_pose_event(
        _pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=12.0, world=True),
        player_id="p1",
        camera_id="camera_0",
        camera_index=0,
        pose_index=0,
        shared_camera=False,
        metrics={"speed": 1.5},
    )

    assert event["type"] == "debug_pose"
    assert event["schema_version"] == 2
    assert event["player_id"] == "p1"
    assert event["camera_id"] == "camera_0"
    assert event["landmarks"]["right_wrist"]["world"] is not None
    assert event["metrics"]["speed"] == 1.5


def test_camera_pose_source_routes_debug_events_to_players() -> None:
    async def run() -> tuple[dict[str, object], dict[str, object]]:
        source = CameraPoseEventSource(
            default_camera=0,
            select_camera=False,
            stream_debug_pose=True,
            camera_assignments=(CameraAssignment(5, ("p1", "p2"), shared=True),),
        )
        detectors = {
            "p1": RightHandTennisGestureDetector(),
            "p2": RightHandTennisGestureDetector(),
        }
        await source._route_pose_frames(
            CameraAssignment(5, ("p1", "p2"), shared=True),
            [
                _pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=12.0),
                _pose_frame(wrist_x=0.45, wrist_y=0.50, timestamp=12.0),
            ],
            detectors,
        )
        return await source.next_event(), await source.next_event()

    first, second = asyncio.run(run())

    assert first["type"] == "debug_pose"
    assert first["player_id"] == "p1"
    assert first["camera_id"] == "camera_5"
    assert first["shared_camera"] is True
    assert second["player_id"] == "p2"


def test_camera_pose_source_routes_gestures_with_camera_context() -> None:
    async def run() -> dict[str, object]:
        source = CameraPoseEventSource(
            default_camera=0,
            select_camera=False,
            stream_debug_pose=False,
            camera_assignments=(CameraAssignment(2, ("p1",), shared=False),),
        )
        detectors = {"p1": RightHandTennisGestureDetector(cooldown_seconds=0.0)}
        assignment = CameraAssignment(2, ("p1",), shared=False)
        await source._route_pose_frames(
            assignment,
            [_pose_frame(wrist_x=0.70, wrist_y=0.50, timestamp=10.0)],
            detectors,
        )
        await source._route_pose_frames(
            assignment,
            [_pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=10.06)],
            detectors,
        )
        await source._route_pose_frames(
            assignment,
            [_pose_frame(wrist_x=0.40, wrist_y=0.50, timestamp=10.12)],
            detectors,
        )
        return await source.next_event()

    event = asyncio.run(run())

    assert event["type"] == "gesture"
    assert event["gesture"] == "forehand"
    assert event["player_id"] == "p1"
    assert event["camera_id"] == "camera_2"
    assert event["camera_index"] == 2


def _pose_frame(
    wrist_x: float,
    wrist_y: float,
    timestamp: float,
    *,
    elbow_y: float = 0.48,
    visibility: float = 0.95,
    world: bool = False,
) -> PoseFrame:
    world_args = (0.1, 0.2, 0.3) if world else (None, None, None)
    return PoseFrame(
        landmarks={
            "right_wrist": LandmarkPoint(wrist_x, wrist_y, -0.1, visibility, *world_args),
            "right_elbow": LandmarkPoint(0.62, elbow_y, -0.1, visibility, *world_args),
            "right_shoulder": LandmarkPoint(0.62, 0.36, -0.1, visibility, *world_args),
            "left_shoulder": LandmarkPoint(0.38, 0.36, -0.1, visibility, *world_args),
            "right_hip": LandmarkPoint(0.58, 0.70, -0.1, visibility, *world_args),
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
