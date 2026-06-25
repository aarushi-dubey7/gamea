extends Node3D

signal status_changed(status: String)

const TennisBallScene := preload("res://scripts/Tennis/TennisBall.gd")
const PrimitiveAvatarFactory := preload("res://assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd")
const KENNEY_TENNIS_BALL_PATH := "res://assets/kenney/sports_pack/ball_tennis1.png"

const COURT_LENGTH := 18.0
const COURT_WIDTH := 8.0
const NET_Z := 0.0
const PLAYER_Z := 7.0
const AI_Z := -7.0
const COLOR_COURT := Color(0.02, 0.55, 0.94)
const COLOR_SERVICE_BOX := Color(0.06, 0.67, 1.0)
const COLOR_OUTER_FLOOR := Color(0.18, 0.76, 0.70)
const COLOR_RUNOFF := Color(0.48, 0.82, 1.0)
const COLOR_BACKDROP := Color(0.17, 0.42, 0.86)
const COLOR_SKY_SHADOW := Color(0.05, 0.18, 0.24)
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_NET := Color(0.07, 0.08, 0.1, 0.58)
const COLOR_PLAYER := Color(0.12, 0.47, 0.95)
const COLOR_AI := Color(0.95, 0.24, 0.16)
const COLOR_SKIN := Color(1.0, 0.78, 0.5)
const COLOR_RACKET := Color(0.12, 0.12, 0.14)
const COLOR_BALL := Color(0.92, 1.0, 0.08)
const SERVE_POSITION := Vector3(0.0, 0.35, PLAYER_Z)
const STATE_SERVE_READY := "serve_ready"
const STATE_RALLY := "rally"
const STATE_POINT_ENDED := "point_ended"
const STATE_MATCH_ENDED := "match_ended"
const PLAYER_HIT_MIN_Z := 3.35
const PLAYER_HIT_MAX_Z := 8.65
const PLAYER_HIT_IDEAL_Z := 6.65
const PLAYER_HIT_WINDOW := 1.85
const AI_HIT_Z := -6.35
const NET_CLEARANCE_Y := 0.92
const MIN_GESTURE_CONFIDENCE := 0.55
const PLAYER_MOVE_SPEED := 5.6
const PLAYER_X_LIMIT := COURT_WIDTH * 0.42
const PLAYER_Z_MIN := PLAYER_Z - 1.25
const PLAYER_Z_MAX := PLAYER_Z + 1.35
const AI_MOVE_SPEED := 7.2
const DOUBLE_TAP_WINDOW := 0.3
const SIDE_PLAYER := 1
const SIDE_AI := -1
const DEAD_BALL_SPEED := 0.18
const DEAD_BALL_LOW_Y := 1.15
const DEAD_BALL_SECONDS := 1.1
const PLAYER_REACH_IDEAL_X := 1.05
const PLAYER_REACH_MAX_X := 2.85
const PLAYER_REACH_LOW_Y := 0.55
const PLAYER_REACH_HIGH_Y := 3.1
const PHONE_LATERAL_DEADZONE := 0.08
const PHONE_DEPTH_RANGE := 2.0
const PHONE_AUTO_SWING_ACCEL := 5.8
const PHONE_AUTO_SWING_ROTATION := 150.0
const PHONE_AUTO_SWING_COOLDOWN_MSEC := 520

var _ball: MeshInstance3D
var _ball_body: RigidBody3D
var _status_label: Label
var _player_avatar: Node3D
var _ai_avatar: Node3D
var _score_player := 0
var _score_ai := 0
var _aim_by_player := {1: 0.0, 2: 0.0}
var _player_target := Vector3(0, 0, PLAYER_Z + 1.0)
var _ai_target := Vector3(0, 0, AI_Z - 1.0)
var _state := STATE_SERVE_READY
var _points_to_win := 7
var _win_by_two := false
var _last_gesture := "none"
var _last_player_id := 1
var _last_feedback := "Serve with Space or a phone serve gesture."
var _last_timing := "waiting"
var _last_motion_summary := "no phone motion yet"
var _point_reset_seconds := 0.0
var _last_ball_position := SERVE_POSITION
var _ai_return_count := 0
var _last_left_tap_seconds := -10.0
var _last_right_tap_seconds := -10.0
var _last_phone_auto_swing_msec_by_player := {1: 0, 2: 0}
var _selected_avatar := {}
var _last_hitter_side := SIDE_PLAYER
var _last_faulting_side := 0
var _dead_ball_seconds := 0.0
var _two_player_local_preview := false


func _ready() -> void:
	_build_court()
	_build_ball()
	_reset_point()


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status("Ready")


func configure_avatar(avatar_config: Dictionary) -> void:
	_selected_avatar = avatar_config.duplicate(true)


func apply_settings(settings: Dictionary) -> void:
	var selected_avatar: Variant = settings.get("selected_avatar", {})
	if typeof(selected_avatar) == TYPE_DICTIONARY:
		configure_avatar(selected_avatar as Dictionary)
	var scoring: Dictionary = settings.get("scoring", {})
	_points_to_win = int(scoring.get("points_to_win", 7))
	_win_by_two = bool(scoring.get("win_by_two", false))
	var multiplayer: Dictionary = settings.get("multiplayer", {})
	_two_player_local_preview = bool(multiplayer.get("two_player", false))
	_emit_status("Settings loaded")


func _physics_process(delta: float) -> void:
	_update_keyboard_input(delta)
	_update_avatar_motion(delta)
	_update_point_timer(delta)
	_update_ball(delta)


func handle_gesture_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	var gesture := str(event.get("gesture", ""))
	var sport := str(event.get("sport", "tennis"))
	if sport != "" and sport != "tennis":
		_last_feedback = "Ignored %s gesture for %s" % [gesture, sport]
		_emit_status(_last_feedback)
		return
	if player_id == 2 and not _two_player_local_preview:
		_last_feedback = "P2 input ignored: select 2P Local to preview local tennis input."
		_emit_status(_last_feedback)
		return

	_last_gesture = gesture
	_last_player_id = player_id
	match gesture:
		"serve":
			_try_serve(event)
		"forehand", "backhand":
			_try_player_hit(event)
		_:
			_last_feedback = "Gesture ignored: %s" % gesture
			_emit_status(_last_feedback)


func handle_motion_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	if player_id == 2 and not _two_player_local_preview:
		_last_feedback = "P2 motion ignored: 2P Local is an input preview."
		_emit_status(_last_feedback)
		return
	_last_player_id = player_id
	var alpha := float(event.get("alpha", 0.0))
	var beta := float(event.get("beta", 0.0))
	var gamma := float(event.get("gamma", 0.0))
	var direction: float = clamp(float(event.get("direction", gamma / 45.0)), -1.0, 1.0)
	var accel_strength := float(event.get("accel_strength", 0.0))
	var rotation_speed := float(event.get("rotation_speed", 0.0))
	var motion_x := float(event.get("motion_x", 0.0))
	_set_aim(player_id, direction)
	if player_id == 1:
		_apply_phone_player_target(direction, beta)
	_last_motion_summary = "P%d a %.0f b %.0f g %.0f swing %.1f rot %.0f" % [player_id, alpha, beta, gamma, accel_strength, rotation_speed]
	if not event.has("gesture"):
		_maybe_apply_phone_motion_swing(player_id, direction, beta, motion_x, accel_strength, rotation_speed)
	_emit_status(_last_feedback)


func handle_motion_connection_status(status: String) -> void:
	_last_feedback = "Motion input: %s" % status
	_emit_status(_last_feedback)


func _update_keyboard_input(delta: float) -> void:
	var move := Vector2.ZERO
	if _action_pressed_any(["move_left", "ui_left"]):
		move.x -= 1.0
	if _action_pressed_any(["move_right", "ui_right"]):
		move.x += 1.0
	if _action_pressed_any(["move_up", "ui_up"]):
		move.y -= 1.0
	if _action_pressed_any(["move_down", "ui_down"]):
		move.y += 1.0
	if move != Vector2.ZERO:
		move = move.normalized()
		_player_target.x = clamp(_player_target.x + move.x * PLAYER_MOVE_SPEED * delta, -PLAYER_X_LIMIT, PLAYER_X_LIMIT)
		_player_target.z = clamp(_player_target.z + move.y * PLAYER_MOVE_SPEED * delta, PLAYER_Z_MIN, PLAYER_Z_MAX)
		_set_aim(1, _player_target.x / PLAYER_X_LIMIT)

	if _action_just_pressed_any(["move_left", "ui_left"]):
		_handle_double_tap("left")
	if _action_just_pressed_any(["move_right", "ui_right"]):
		_handle_double_tap("right")

	if Input.is_action_pressed("aim_left"):
		_set_aim(1, _aim_for_player(1) - 0.025)
	if Input.is_action_pressed("aim_right"):
		_set_aim(1, _aim_for_player(1) + 0.025)
	if Input.is_action_just_pressed("serve"):
		handle_gesture_event(_keyboard_event("serve", 1, 0.7))
	if Input.is_action_just_pressed("forehand"):
		handle_gesture_event(_keyboard_event("forehand", 1, 0.8))
	if Input.is_action_just_pressed("backhand"):
		handle_gesture_event(_keyboard_event("backhand", 1, 0.72))
	if _two_player_local_preview:
		if Input.is_action_pressed("aim_left_p2"):
			_set_aim(2, _aim_for_player(2) - 0.025)
		if Input.is_action_pressed("aim_right_p2"):
			_set_aim(2, _aim_for_player(2) + 0.025)
		if Input.is_action_just_pressed("serve_p2"):
			handle_gesture_event(_keyboard_event("serve", 2, 0.7))
		if Input.is_action_just_pressed("forehand_p2"):
			handle_gesture_event(_keyboard_event("forehand", 2, 0.8))
		if Input.is_action_just_pressed("backhand_p2"):
			handle_gesture_event(_keyboard_event("backhand", 2, 0.72))


func _handle_double_tap(direction: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if direction == "left":
		if now - _last_left_tap_seconds <= DOUBLE_TAP_WINDOW:
			handle_gesture_event(_keyboard_event("forehand", 1, 0.82))
			_last_left_tap_seconds = -10.0
			return
		_last_left_tap_seconds = now
		return

	if now - _last_right_tap_seconds <= DOUBLE_TAP_WINDOW:
		handle_gesture_event(_keyboard_event("backhand", 1, 0.78))
		_last_right_tap_seconds = -10.0
		return
	_last_right_tap_seconds = now


func _update_avatar_motion(delta: float) -> void:
	if _player_avatar != null:
		_player_avatar.position = _player_avatar.position.lerp(_player_target, clamp(delta * 12.0, 0.0, 1.0))
	if _ai_avatar != null:
		_ai_avatar.position = _ai_avatar.position.move_toward(_ai_target, AI_MOVE_SPEED * delta)


func _action_pressed_any(actions: Array[String]) -> bool:
	for action in actions:
		if InputMap.has_action(action) and Input.is_action_pressed(action):
			return true
	return false


func _action_just_pressed_any(actions: Array[String]) -> bool:
	for action in actions:
		if InputMap.has_action(action) and Input.is_action_just_pressed(action):
			return true
	return false


func _update_point_timer(delta: float) -> void:
	if _state != STATE_POINT_ENDED:
		return
	_point_reset_seconds -= delta
	if _point_reset_seconds <= 0.0:
		_reset_point()


func _update_ball(delta: float) -> void:
	if _ball_body == null:
		return
	var previous_position := _last_ball_position
	var current_position := _ball_body.position
	if _state != STATE_RALLY:
		_last_ball_position = current_position
		_dead_ball_seconds = 0.0
		return

	if _crossed_net_too_low(previous_position, current_position):
		_end_fault_point(_last_hitter_side, "net fault")
		return

	if abs(current_position.x) > COURT_WIDTH * 0.58:
		_end_fault_point(_last_hitter_side, "hit wide")
		return

	if current_position.z > COURT_LENGTH * 0.58:
		_end_fault_point(_last_hitter_side, "hit long")
		return

	if current_position.z < -COURT_LENGTH * 0.58:
		_end_fault_point(_last_hitter_side, "hit long")
		return

	if current_position.z < AI_HIT_Z and _ball_body.linear_velocity.z < 0.0:
		_ai_return()
		_dead_ball_seconds = 0.0

	_update_dead_ball_timer(delta)

	_last_ball_position = _ball_body.position


func _try_serve(event: Dictionary) -> void:
	if _state == STATE_MATCH_ENDED:
		_last_feedback = "Match ended. Restart the scene to play again."
		_emit_status(_last_feedback)
		return

	if _state != STATE_SERVE_READY:
		_last_feedback = "Serve ignored: point already live"
		_emit_status(_last_feedback)
		return

	var confidence: float = clamp(float(event.get("confidence", 1.0)), 0.0, 1.0)
	if confidence < MIN_GESTURE_CONFIDENCE:
		_last_feedback = "Serve ignored: low confidence %.2f" % confidence
		_emit_status(_last_feedback)
		return

	_serve(float(event.get("power", 0.65)), float(event.get("direction", _aim_for_player(_event_player_id(event)))))


func _serve(power: float, direction: float) -> void:
	power = clamp(power, 0.25, 1.0)
	direction = clamp(direction, -1.0, 1.0)
	_set_state(STATE_RALLY)
	_last_hitter_side = SIDE_PLAYER
	_last_faulting_side = 0
	_dead_ball_seconds = 0.0
	_ball_body.reset_and_launch(
		Vector3(direction * 1.15, 1.05, PLAYER_Z),
		Vector3(direction * 2.6, 5.1 + power * 1.2, -10.2 - power * 2.4)
	)
	_last_ball_position = _ball_body.position
	_last_timing = "serve"
	_last_feedback = "Serve in. Get ready for the AI return."
	_emit_status(_last_feedback)


func _try_player_hit(event: Dictionary) -> void:
	if _state != STATE_RALLY:
		_last_feedback = "Swing ignored: not in rally"
		_last_timing = "waiting"
		_emit_status(_last_feedback)
		return

	var confidence: float = clamp(float(event.get("confidence", 1.0)), 0.0, 1.0)
	if confidence < MIN_GESTURE_CONFIDENCE:
		_last_feedback = "Swing ignored: low confidence %.2f" % confidence
		_last_timing = "ignored"
		_emit_status(_last_feedback)
		return

	if _ball_body.linear_velocity.z <= 0.0:
		_last_feedback = "Swing early: wait for the ball to come back."
		_last_timing = "early"
		_emit_status(_last_feedback)
		return

	var power: float = clamp(float(event.get("power", 0.7)), 0.2, 1.0)
	var direction: float = clamp(float(event.get("direction", 0.0)), -1.0, 1.0)
	var ball_z := _ball_body.position.z
	if ball_z < PLAYER_HIT_MIN_Z:
		_last_feedback = "Swing early: ball is still across the net."
		_last_timing = "early"
		_emit_status(_last_feedback)
		return
	if ball_z > PLAYER_HIT_MAX_Z:
		_last_feedback = "Swing late: ball passed you."
		_last_timing = "late"
		_emit_status(_last_feedback)
		return

	var timing_error: float = abs(ball_z - PLAYER_HIT_IDEAL_Z)
	var timing_quality: float = clamp(1.0 - timing_error / PLAYER_HIT_WINDOW, 0.35, 1.0)
	var ball_position := _ball_body.position
	var lateral_gap: float = abs(ball_position.x - _player_target.x)
	var reach_quality: float = _lateral_reach_quality(lateral_gap)
	var height_quality: float = _height_reach_quality(ball_position.y)
	var control_quality: float = min(reach_quality, height_quality)
	var gesture := str(event.get("gesture", "swing"))
	var side_bias: float = -0.18 if gesture == "forehand" else 0.18
	var shot_x: float = clamp(direction + side_bias, -1.0, 1.0)
	var lateral_velocity: float = shot_x * lerp(3.2, 4.0, reach_quality)
	var height: float = 4.9 + power * 1.55 + timing_quality * 0.8 - (1.0 - height_quality) * 0.55
	var depth: float = -9.3 - power * 2.6 - timing_quality * 1.4 + (1.0 - control_quality) * 1.15

	_last_hitter_side = SIDE_PLAYER
	_last_faulting_side = 0
	_dead_ball_seconds = 0.0
	_ball_body.launch(Vector3(lateral_velocity, height, depth))
	_last_ball_position = _ball_body.position
	_last_timing = "good" if timing_quality >= 0.72 else "ok"
	_last_feedback = "Hit %s: %s timing, %s, power %.2f, aim %.2f" % [gesture, _last_timing, _reach_feedback(lateral_gap, ball_position.y), power, shot_x]
	_emit_status(_last_feedback)


func _ai_return() -> void:
	_ai_return_count += 1
	_ai_target = Vector3(clamp(_ball_body.position.x, -PLAYER_X_LIMIT, PLAYER_X_LIMIT), 0, AI_Z - 1.0)
	var lane := -1.0 if _ai_return_count % 2 == 0 else 1.0
	var target_x: float = clamp(lane * 1.65 - _ball_body.position.x * 0.25, -2.45, 2.45)
	var cross_court: float = clamp(target_x - _ball_body.position.x, -3.0, 3.0)
	_last_hitter_side = SIDE_AI
	_last_faulting_side = 0
	_dead_ball_seconds = 0.0
	_ball_body.launch(Vector3(cross_court * 0.82, 5.7, 10.7))
	_last_ball_position = _ball_body.position
	_last_feedback = "AI return. Swing as the ball reaches your side."
	_last_timing = "incoming"
	_emit_status(_last_feedback)


func _end_point(player_won: bool, reason := "Point ended") -> void:
	if _state != STATE_RALLY:
		return
	if player_won:
		_score_player += 1
	else:
		_score_ai += 1
	_ball_body.stop_at(SERVE_POSITION)
	_last_ball_position = _ball_body.position
	if _has_match_winner():
		_set_state(STATE_MATCH_ENDED)
		_last_feedback = "Match ended: %s" % ("Player wins" if _score_player > _score_ai else "AI wins")
		_emit_status(_last_feedback)
		return
	_set_state(STATE_POINT_ENDED)
	_point_reset_seconds = 0.9
	_last_feedback = "%s. Point %s." % [reason, "Player" if player_won else "AI"]
	_last_timing = "point"
	_emit_status(_last_feedback)


func _end_fault_point(faulting_side: int, reason: String) -> void:
	_last_faulting_side = faulting_side
	_end_point(faulting_side == SIDE_AI, "%s %s" % [_side_label(faulting_side), reason])


func _update_dead_ball_timer(delta: float) -> void:
	if _ball_body.linear_velocity.length() <= DEAD_BALL_SPEED and _ball_body.position.y <= DEAD_BALL_LOW_Y:
		_dead_ball_seconds += delta
	else:
		_dead_ball_seconds = 0.0
	if _dead_ball_seconds >= DEAD_BALL_SECONDS:
		_end_point(_stopped_ball_player_won(), "Ball stopped")


func _stopped_ball_player_won() -> bool:
	if _ball_body.position.z < NET_Z:
		return true
	if _ball_body.position.z > NET_Z:
		return false
	return _last_hitter_side == SIDE_AI


func _reset_point() -> void:
	if _ball_body != null:
		_ball_body.stop_at(SERVE_POSITION)
		_last_ball_position = _ball_body.position
	_player_target = Vector3(0, 0, PLAYER_Z + 1.0)
	_ai_target = Vector3(0, 0, AI_Z - 1.0)
	if _player_avatar != null:
		_player_avatar.position = _player_target
	if _ai_avatar != null:
		_ai_avatar.position = _ai_target
	_set_state(STATE_SERVE_READY)
	_last_hitter_side = SIDE_PLAYER
	_last_faulting_side = 0
	_dead_ball_seconds = 0.0
	var preview_hint := " P2 U/I/O + J/L previews local input; AI remains opponent." if _two_player_local_preview else ""
	_last_feedback = "Serve ready. Space or phone serve starts the point; arrows move, double-tap left/right swings.%s" % preview_hint
	_last_timing = "waiting"
	_emit_status(_last_feedback)


func _build_court() -> void:
	_add_box("RunoffFloor", Vector3(15.0, 0.06, 25.0), Vector3.ZERO, COLOR_RUNOFF)
	_add_box("CourtApron", Vector3(12.4, 0.08, 21.4), Vector3(0, 0.04, 0), COLOR_OUTER_FLOOR)
	_add_box("ArenaShadow", Vector3(10.4, 0.02, 19.4), Vector3(0, 0.09, 0), COLOR_SKY_SHADOW, false)
	_add_box("Court", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3(0, 0.11, 0), COLOR_COURT)
	_add_box("PlayerServiceBox", Vector3(COURT_WIDTH - 0.8, 0.025, 4.2), Vector3(0, 0.16, 2.25), COLOR_SERVICE_BOX, false)
	_add_box("AIServiceBox", Vector3(COURT_WIDTH - 0.8, 0.025, 4.2), Vector3(0, 0.16, -2.25), COLOR_SERVICE_BOX, false)
	_add_box("PlayerBaseline", Vector3(COURT_WIDTH, 0.035, 0.09), Vector3(0, 0.2, PLAYER_Z), COLOR_LINE, false)
	_add_box("AIBaseline", Vector3(COURT_WIDTH, 0.035, 0.09), Vector3(0, 0.2, AI_Z), COLOR_LINE, false)
	_add_box("LeftDoublesSideline", Vector3(0.09, 0.035, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.5, 0.2, 0), COLOR_LINE, false)
	_add_box("RightDoublesSideline", Vector3(0.09, 0.035, COURT_LENGTH), Vector3(COURT_WIDTH * 0.5, 0.2, 0), COLOR_LINE, false)
	_add_box("LeftSinglesSideline", Vector3(0.07, 0.035, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.34, 0.205, 0), COLOR_LINE, false)
	_add_box("RightSinglesSideline", Vector3(0.07, 0.035, COURT_LENGTH), Vector3(COURT_WIDTH * 0.34, 0.205, 0), COLOR_LINE, false)
	_add_box("CenterServiceLine", Vector3(0.075, 0.035, 9.0), Vector3(0, 0.21, 0), COLOR_LINE, false)
	_add_box("PlayerServiceLine", Vector3(COURT_WIDTH - 0.8, 0.035, 0.09), Vector3(0, 0.21, 4.5), COLOR_LINE, false)
	_add_box("AIServiceLine", Vector3(COURT_WIDTH - 0.8, 0.035, 0.09), Vector3(0, 0.21, -4.5), COLOR_LINE, false)
	_add_box("PlayerCenterMark", Vector3(0.1, 0.035, 0.42), Vector3(0, 0.21, PLAYER_Z - 0.2), COLOR_LINE, false)
	_add_box("AICenterMark", Vector3(0.1, 0.035, 0.42), Vector3(0, 0.21, AI_Z + 0.2), COLOR_LINE, false)
	_add_box("BackdropWall", Vector3(10.5, 3.0, 0.18), Vector3(0, 1.5, AI_Z - 3.15), COLOR_BACKDROP, false)
	_add_box("Net", Vector3(COURT_WIDTH + 0.45, 0.62, 0.08), Vector3(0, 0.52, NET_Z), COLOR_NET)
	_add_box("LeftNetPost", Vector3(0.13, 1.0, 0.13), Vector3(-COURT_WIDTH * 0.54, 0.58, NET_Z), COLOR_RACKET)
	_add_box("RightNetPost", Vector3(0.13, 1.0, 0.13), Vector3(COURT_WIDTH * 0.54, 0.58, NET_Z), COLOR_RACKET)
	_add_box("NetTape", Vector3(COURT_WIDTH + 0.55, 0.07, 0.11), Vector3(0, 0.87, NET_Z), COLOR_LINE, false)
	for x in [-3.2, -2.4, -1.6, -0.8, 0.0, 0.8, 1.6, 2.4, 3.2]:
		_add_box("NetCord%s" % str(x), Vector3(0.025, 0.58, 0.09), Vector3(x, 0.53, NET_Z), Color(0.94, 0.96, 0.9, 0.5), false)
	_player_avatar = _add_avatar("Player", _player_target, COLOR_PLAYER, -1.0)
	_ai_avatar = _add_avatar("AI", _ai_target, COLOR_AI, 1.0)
	_add_box("LeftWall", Vector3(0.12, 2.0, COURT_LENGTH + 2.0), Vector3(-COURT_WIDTH * 0.64, 1.0, 0), Color(0, 0, 0, 0), true, false)
	_add_box("RightWall", Vector3(0.12, 2.0, COURT_LENGTH + 2.0), Vector3(COURT_WIDTH * 0.64, 1.0, 0), Color(0, 0, 0, 0), true, false)
	_add_box("BackWall", Vector3(COURT_WIDTH + 2.0, 2.0, 0.12), Vector3(0, 1.0, COURT_LENGTH * 0.64), Color(0, 0, 0, 0), true, false)
	_add_box("FarWall", Vector3(COURT_WIDTH + 2.0, 2.0, 0.12), Vector3(0, 1.0, -COURT_LENGTH * 0.64), Color(0, 0, 0, 0), true, false)


func _build_ball() -> void:
	_ball_body = TennisBallScene.new()
	_ball_body.name = "BallBody"
	_ball_body.gravity_scale = 1.0
	_ball_body.physics_material_override = PhysicsMaterial.new()
	_ball_body.physics_material_override.bounce = 0.68
	_ball_body.physics_material_override.friction = 0.15
	_ball_body.ball_sleeping.connect(_on_ball_sleeping)

	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.22
	collision.shape = shape
	_ball_body.add_child(collision)

	_ball = MeshInstance3D.new()
	_ball.name = "BallMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	sphere.radial_segments = 10
	sphere.rings = 5
	_ball.mesh = sphere
	_ball.material_override = _textured_material(COLOR_BALL, KENNEY_TENNIS_BALL_PATH)
	_ball_body.add_child(_ball)
	add_child(_ball_body)


func _add_box(node_name: String, size: Vector3, position: Vector3, color: Color, collide := true, visible := true) -> void:
	var node: Node3D
	if collide:
		var body := StaticBody3D.new()
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.bounce = 0.55
		body.physics_material_override.friction = 0.35
		node = body
	else:
		node = Node3D.new()
	node.name = "%sBody" % node_name
	node.position = position

	if collide:
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		node.add_child(collision)

	if visible:
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = node_name
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh_instance.mesh = mesh
		mesh_instance.material_override = _material(color)
		node.add_child(mesh_instance)
	add_child(node)


func _add_avatar(node_name: String, position: Vector3, color: Color, facing: float) -> Node3D:
	var accent := Color(0.06, 0.15, 0.35) if node_name == "Player" else Color(0.42, 0.06, 0.04)
	var avatar: Node3D
	if node_name == "Player" and not _selected_avatar.is_empty():
		avatar = PrimitiveAvatarFactory.create_avatar_from_config(node_name, _selected_avatar, color, accent, facing, "tennis")
	else:
		avatar = PrimitiveAvatarFactory.create_avatar(node_name, color, accent, facing, "tennis")
	avatar.position = position
	add_child(avatar)
	return avatar


func _mesh(node_name: String, mesh: Mesh, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.mesh = mesh
	mesh_instance.position = position
	mesh_instance.material_override = material
	return mesh_instance


func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _sphere_mesh(radius: float, radial_segments: int, rings: int) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = radial_segments
	mesh.rings = rings
	return mesh


func _cylinder_mesh(radius: float, height: float, radial_segments: int) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = radial_segments
	return mesh


func _on_ball_sleeping() -> void:
	if _state == STATE_RALLY:
		_end_point(_stopped_ball_player_won(), "Ball stopped")


func _crossed_net_too_low(previous_position: Vector3, current_position: Vector3) -> bool:
	if is_equal_approx(previous_position.z, current_position.z):
		return false
	var crossed_forward := previous_position.z > NET_Z and current_position.z <= NET_Z
	var crossed_back := previous_position.z < NET_Z and current_position.z >= NET_Z
	if not crossed_forward and not crossed_back:
		return false
	var crossing_ratio: float = clamp((NET_Z - previous_position.z) / (current_position.z - previous_position.z), 0.0, 1.0)
	var crossing_y: float = lerp(previous_position.y, current_position.y, crossing_ratio)
	return crossing_y < NET_CLEARANCE_Y


func _lateral_reach_quality(lateral_gap: float) -> float:
	var miss_distance: float = max(lateral_gap - PLAYER_REACH_IDEAL_X, 0.0)
	var reach_range: float = PLAYER_REACH_MAX_X - PLAYER_REACH_IDEAL_X
	return clamp(1.0 - miss_distance / reach_range, 0.55, 1.0)


func _height_reach_quality(ball_y: float) -> float:
	if ball_y < PLAYER_REACH_LOW_Y:
		return clamp(1.0 - (PLAYER_REACH_LOW_Y - ball_y) / 0.9, 0.68, 1.0)
	if ball_y > PLAYER_REACH_HIGH_Y:
		return clamp(1.0 - (ball_y - PLAYER_REACH_HIGH_Y) / 1.9, 0.68, 1.0)
	return 1.0


func _reach_feedback(lateral_gap: float, ball_y: float) -> String:
	var lateral_note := "centered reach"
	if lateral_gap > PLAYER_REACH_MAX_X:
		lateral_note = "full-stretch reach"
	elif lateral_gap > PLAYER_REACH_IDEAL_X:
		lateral_note = "stretch reach"
	var height_note := "strike height"
	if ball_y < PLAYER_REACH_LOW_Y:
		height_note = "low ball"
	elif ball_y > PLAYER_REACH_HIGH_Y:
		height_note = "high ball"
	return "%s, %s" % [lateral_note, height_note]


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _textured_material(color: Color, texture_path: String) -> StandardMaterial3D:
	var material := _material(color)
	var image := Image.new()
	if FileAccess.file_exists(texture_path):
		var bytes := FileAccess.get_file_as_bytes(texture_path)
		if image.load_png_from_buffer(bytes) != OK:
			return material
		material.albedo_texture = ImageTexture.create_from_image(image)
	return material


func _has_match_winner() -> bool:
	var leader: int = max(_score_player, _score_ai)
	var gap: int = abs(_score_player - _score_ai)
	if leader < _points_to_win:
		return false
	return gap >= 2 if _win_by_two else true


func _keyboard_event(gesture: String, player_id: int, power: float) -> Dictionary:
	return {
		"type": "gesture",
		"sport": "tennis",
		"player_id": player_id,
		"gesture": gesture,
		"phase": "completed",
		"hand": "right",
		"power": power,
		"direction": _aim_for_player(player_id),
		"confidence": 1.0,
		"source": "keyboard",
	}


func _event_player_id(event: Dictionary) -> int:
	return clampi(int(event.get("player_id", 1)), 1, 2)


func _aim_for_player(player_id: int) -> float:
	return float(_aim_by_player.get(_event_player_id({"player_id": player_id}), 0.0))


func _set_aim(player_id: int, value: float) -> void:
	_aim_by_player[_event_player_id({"player_id": player_id})] = clamp(value, -1.0, 1.0)


func _apply_phone_player_target(direction: float, beta: float) -> void:
	var lateral := 0.0 if abs(direction) < PHONE_LATERAL_DEADZONE else direction
	_player_target.x = clamp(lateral * PLAYER_X_LIMIT, -PLAYER_X_LIMIT, PLAYER_X_LIMIT)
	var depth_offset: float = clamp((beta + 8.0) / 36.0, -1.0, 1.0) * PHONE_DEPTH_RANGE
	_player_target.z = clamp(PLAYER_Z + 1.0 + depth_offset, PLAYER_Z_MIN, PLAYER_Z_MAX)


func _maybe_apply_phone_motion_swing(player_id: int, direction: float, beta: float, motion_x: float, accel_strength: float, rotation_speed: float) -> void:
	if accel_strength < PHONE_AUTO_SWING_ACCEL and rotation_speed < PHONE_AUTO_SWING_ROTATION:
		return
	var now := Time.get_ticks_msec()
	var last_msec := int(_last_phone_auto_swing_msec_by_player.get(player_id, 0))
	if now - last_msec < PHONE_AUTO_SWING_COOLDOWN_MSEC:
		return
	_last_phone_auto_swing_msec_by_player[player_id] = now
	var power: float = clamp(accel_strength / 15.0 + rotation_speed / 800.0, 0.35, 1.0)
	var gesture := "serve" if _state == STATE_SERVE_READY and beta < -28.0 else ("forehand" if motion_x >= 0.0 else "backhand")
	handle_gesture_event({
		"type": "gesture",
		"sport": "tennis",
		"player_id": player_id,
		"gesture": gesture,
		"phase": "completed",
		"hand": "right",
		"power": power,
		"direction": direction,
		"confidence": 0.78,
		"source": "phone_motion",
	})


func _set_state(next_state: String) -> void:
	_state = next_state


func _side_label(side: int) -> String:
	return "AI" if side == SIDE_AI else "Player"


func _emit_status(message: String) -> void:
	var mode_text := "2P local input preview, AI opponent" if _two_player_local_preview else "1P vs deterministic AI"
	var p2_controls := "P2 U/I/O + J/L preview" if _two_player_local_preview else "P2 gated until 2P Local"
	var text := "Motion Sports Tennis - %s\nPhone motion %s | Last P%d %s | Timing %s | Last hit %s\nScore P1 %d - AI %d | State %s | First to %d%s | Aim P1 %.2f P2 %.2f\nBall z %.1f vx %.1f vz %.1f\n%s\nP1 Space/F/B + A/D aim + arrows move + double-tap Left/Right swing | %s" % [
		mode_text,
		_last_motion_summary,
		_last_player_id,
		_last_gesture,
		_last_timing,
		_side_label(_last_hitter_side),
		_score_player,
		_score_ai,
		_state,
		_points_to_win,
		" win by 2" if _win_by_two else "",
		_aim_for_player(1),
		_aim_for_player(2),
		_ball_body.position.z if _ball_body != null else 0.0,
		_ball_body.linear_velocity.x if _ball_body != null else 0.0,
		_ball_body.linear_velocity.z if _ball_body != null else 0.0,
		message,
		p2_controls,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
