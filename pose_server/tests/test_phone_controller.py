from pose_server.phone_controller import (
    PhoneControllerSession,
    PlayerMotionState,
    _parse_player_id,
    normalize_orientation_message,
    shape_phone_events,
)


def test_session_creates_pairings_for_two_players() -> None:
    session = PhoneControllerSession(session_id="test-session")

    assert sorted(session.players) == [1, 2]
    assert session.players[1].token != session.players[2].token


def test_session_validates_player_token() -> None:
    session = PhoneControllerSession(session_id="test-session")
    token = session.players[1].token

    assert session.validate(1, token) is True
    assert session.validate(2, token) is False
    assert session.validate(1, "wrong") is False
    assert session.validate(3, token) is False


def test_parse_player_id_rejects_invalid_values() -> None:
    assert _parse_player_id("1") == 1
    assert _parse_player_id("2") == 2
    assert _parse_player_id("0") is None
    assert _parse_player_id("abc") is None


def test_controller_url_contains_session_player_and_token() -> None:
    session = PhoneControllerSession(session_id="abc")
    url = session.controller_url("https://game.local:8765", 2)

    assert url.startswith("https://game.local:8765/controller?")
    assert "session_id=abc" in url
    assert "player_id=2" in url
    assert f"token={session.players[2].token}" in url


def test_normalize_orientation_message_clamps_and_wraps_values() -> None:
    normalized = normalize_orientation_message(
        {
            "type": "orientation",
            "alpha": -10,
            "beta": 240,
            "gamma": -120,
            "client_timestamp": 123.5,
        }
    )

    assert normalized == {
        "alpha": 350.0,
        "beta": 180.0,
        "gamma": -90.0,
        "client_timestamp": 123.5,
    }


def test_normalize_orientation_message_accepts_nested_reference_shape() -> None:
    normalized = normalize_orientation_message(
        {
            "type": "ORIENTATION",
            "data": {
                "alpha": 12,
                "beta": -34,
                "gamma": 56,
            },
        }
    )

    assert normalized["alpha"] == 12.0
    assert normalized["beta"] == -34.0
    assert normalized["gamma"] == 56.0


def test_shape_phone_events_first_sample_is_orientation_only() -> None:
    state = PlayerMotionState()
    events = shape_phone_events(
        1,
        {"alpha": 10.0, "beta": 5.0, "gamma": 20.0, "client_timestamp": 0.0},
        state,
        timestamp=100.0,
    )

    assert len(events) == 1
    event = events[0]
    assert event["type"] == "phone_orientation"
    assert event["source"] == "phone"
    assert event["player_id"] == 1
    assert event["movement"]["direction"] == 20.0 / 45.0
    assert event["swing"]["detected"] is False


def test_shape_phone_events_emits_gesture_for_fast_motion() -> None:
    state = PlayerMotionState()
    shape_phone_events(
        2,
        {"alpha": 10.0, "beta": 5.0, "gamma": 40.0, "client_timestamp": 0.0},
        state,
        timestamp=100.0,
    )
    events = shape_phone_events(
        2,
        {"alpha": 12.0, "beta": 6.0, "gamma": -25.0, "client_timestamp": 0.0},
        state,
        timestamp=100.2,
    )

    assert [event["type"] for event in events] == ["phone_orientation", "gesture"]
    gesture = events[1]
    assert gesture["source"] == "phone"
    assert gesture["player_id"] == 2
    assert gesture["gesture"] == "forehand"
    assert gesture["power"] > 0.25
    assert gesture["orientation"]["gamma"] == -25.0


def test_shape_phone_events_uses_gesture_cooldown() -> None:
    state = PlayerMotionState()
    shape_phone_events(
        1,
        {"alpha": 0.0, "beta": 0.0, "gamma": 45.0, "client_timestamp": 0.0},
        state,
        timestamp=10.0,
    )
    first = shape_phone_events(
        1,
        {"alpha": 0.0, "beta": 0.0, "gamma": -45.0, "client_timestamp": 0.0},
        state,
        timestamp=10.2,
    )
    second = shape_phone_events(
        1,
        {"alpha": 0.0, "beta": 0.0, "gamma": 45.0, "client_timestamp": 0.0},
        state,
        timestamp=10.35,
    )

    assert len(first) == 2
    assert len(second) == 1
