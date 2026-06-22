from pose_server.events import GestureEvent
from pose_server.landmarks import LandmarkPoint, PoseFrame
from pose_server.settings import camera_default_index, stream_debug_pose_to_godot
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


def test_debug_pose_event_shape() -> None:
    event = debug_pose_event(_pose_frame(wrist_x=0.55, wrist_y=0.50, timestamp=12.0))

    assert event["type"] == "debug_pose"
    assert event["right_wrist"] is not None


def _pose_frame(wrist_x: float, wrist_y: float, timestamp: float) -> PoseFrame:
    return PoseFrame(
        landmarks={
            "right_wrist": LandmarkPoint(wrist_x, wrist_y, -0.1, 0.95),
            "right_elbow": LandmarkPoint(0.62, 0.48, -0.1, 0.95),
            "right_shoulder": LandmarkPoint(0.62, 0.36, -0.1, 0.95),
            "left_shoulder": LandmarkPoint(0.38, 0.36, -0.1, 0.95),
            "right_hip": LandmarkPoint(0.58, 0.70, -0.1, 0.95),
        },
        timestamp=timestamp,
        fps=30.0,
    )
