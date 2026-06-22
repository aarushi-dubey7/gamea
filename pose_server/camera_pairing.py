from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass
from typing import Iterable


DEFAULT_PLAYERS = ("p1",)
SHARED_PLAYERS = ("p1", "p2")


@dataclass(frozen=True)
class CameraAssignment:
    camera_index: int
    player_ids: tuple[str, ...]
    shared: bool = False

    @property
    def camera_id(self) -> str:
        return f"camera_{self.camera_index}"

    @property
    def max_poses(self) -> int:
        return max(1, len(self.player_ids))

    def to_dict(self) -> dict[str, object]:
        return {
            "camera_id": self.camera_id,
            "camera_index": self.camera_index,
            "player_ids": list(self.player_ids),
            "shared": self.shared,
            "max_poses": self.max_poses,
        }


def parse_players(raw: str | Iterable[str] | None) -> tuple[str, ...]:
    if raw is None:
        return DEFAULT_PLAYERS
    if isinstance(raw, str):
        values = raw.split(",")
    else:
        values = raw
    players = tuple(_clean_player_id(value) for value in values if str(value).strip())
    if not players:
        raise ValueError("at least one player id is required")
    if len(set(players)) != len(players):
        raise ValueError(f"duplicate player ids are not allowed: {players}")
    return players


def parse_camera_assignment(raw: str) -> tuple[str, int]:
    if "=" not in raw:
        raise ValueError(f"camera assignment must use PLAYER=INDEX syntax: {raw}")
    player_id, camera_index = raw.split("=", 1)
    player_id = _clean_player_id(player_id)
    try:
        index = int(camera_index)
    except ValueError as exc:
        raise ValueError(f"camera index must be an integer in assignment: {raw}") from exc
    if index < 0:
        raise ValueError(f"camera index must be non-negative in assignment: {raw}")
    return player_id, index


def build_camera_assignments(
    *,
    mode: str,
    default_camera: int,
    players: tuple[str, ...] = DEFAULT_PLAYERS,
    available_cameras: tuple[int, ...] | None = None,
    assignment_args: tuple[str, ...] = (),
    p1_camera: int | None = None,
    p2_camera: int | None = None,
) -> tuple[CameraAssignment, ...]:
    normalized_mode = mode.lower().replace("_", "-")
    if assignment_args:
        return _assignments_from_explicit_args(assignment_args)

    if normalized_mode in {"p1", "p1-only", "single-player"}:
        return (CameraAssignment(default_camera, (players[0],), shared=False),)

    if normalized_mode in {"shared", "one-camera-shared"}:
        return (CameraAssignment(default_camera, players, shared=len(players) > 1),)

    if normalized_mode in {"two-camera", "dual", "per-player"}:
        return _two_camera_assignments(
            players=players,
            default_camera=default_camera,
            p1_camera=p1_camera,
            p2_camera=p2_camera,
            available_cameras=available_cameras,
        )

    if normalized_mode != "auto":
        raise ValueError(f"unknown camera mode: {mode}")

    if len(players) == 1:
        return (CameraAssignment(default_camera, (players[0],), shared=False),)

    discovered = tuple(available_cameras or ())
    if len(discovered) >= 2:
        return tuple(
            CameraAssignment(discovered[index], (player_id,), shared=False)
            for index, player_id in enumerate(players[: len(discovered)])
        )

    camera_index = discovered[0] if discovered else default_camera
    return (CameraAssignment(camera_index, players, shared=True),)


def _assignments_from_explicit_args(raw_assignments: tuple[str, ...]) -> tuple[CameraAssignment, ...]:
    grouped: dict[int, list[str]] = defaultdict(list)
    seen_players: set[str] = set()
    for raw_assignment in raw_assignments:
        player_id, camera_index = parse_camera_assignment(raw_assignment)
        if player_id in seen_players:
            raise ValueError(f"player {player_id} has more than one camera assignment")
        seen_players.add(player_id)
        grouped[camera_index].append(player_id)

    return tuple(
        CameraAssignment(camera_index, tuple(player_ids), shared=len(player_ids) > 1)
        for camera_index, player_ids in sorted(grouped.items())
    )


def _two_camera_assignments(
    *,
    players: tuple[str, ...],
    default_camera: int,
    p1_camera: int | None,
    p2_camera: int | None,
    available_cameras: tuple[int, ...] | None,
) -> tuple[CameraAssignment, ...]:
    if len(players) < 2:
        raise ValueError("two-camera mode requires at least two player ids")

    discovered = tuple(available_cameras or ())
    first_camera = p1_camera
    second_camera = p2_camera
    if first_camera is None:
        first_camera = discovered[0] if discovered else default_camera
    if second_camera is None:
        if len(discovered) >= 2:
            second_camera = discovered[1]
        else:
            second_camera = first_camera + 1

    if first_camera == second_camera:
        return (CameraAssignment(first_camera, players[:2], shared=True),)

    return (
        CameraAssignment(first_camera, (players[0],), shared=False),
        CameraAssignment(second_camera, (players[1],), shared=False),
    )


def _clean_player_id(value: object) -> str:
    player_id = str(value).strip().lower()
    if not player_id:
        raise ValueError("player id cannot be empty")
    if any(char.isspace() for char in player_id):
        raise ValueError(f"player id cannot contain whitespace: {value}")
    return player_id
