extends Node3D

signal status_changed(status: String)

const TennisBallScene := preload("res://scripts/Tennis/TennisBall.gd")

const COURT_LENGTH := 18.0
const COURT_WIDTH := 8.0
const NET_Z := 0.0
const PLAYER_Z := 7.0
const AI_Z := -7.0
const COLOR_COURT := Color(0.08, 0.44, 0.26)
const COLOR_SERVICE_BOX := Color(0.11, 0.56, 0.34)
const COLOR_OUTER_FLOOR := Color(0.18, 0.42, 0.58)
const COLOR_SKY_SHADOW := Color(0.07, 0.22, 0.28)
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_NET := Color(0.09, 0.1, 0.12, 0.78)
const COLOR_PLAYER := Color(0.18, 0.48, 1.0)
const COLOR_AI := Color(1.0, 0.22, 0.16)
const COLOR_SKIN := Color(1.0, 0.78, 0.5)
const COLOR_RACKET := Color(0.12, 0.12, 0.14)
const COLOR_BALL := Color(0.92, 1.0, 0.08)
const COLOR_FEEDBACK_GOOD := Color(0.25, 1.0, 0.48)
const COLOR_FEEDBACK_WARN := Color(1.0, 0.8, 0.18)
const COLOR_FEEDBACK_BAD := Color(1.0, 0.25, 0.18)
const SERVE_POSITION := Vector3(0.0, 0.35, PLAYER_Z)
const STATE_SERVE_READY := "serve_ready"
const STATE_RALLY := "rally"
const STATE_POINT_ENDED := "point_ended"
const STATE_MATCH_ENDED := "match_ended"
const SIDE_PLAYER := "player"
const SIDE_AI := "ai"
const SIDE_NONE := "none"
const PLAYER_HIT_MIN_Z := 2.2
const PLAYER_HIT_MAX_Z := 8.6
const PLAYER_REACH_X := 3.6
const AI_REACH_X := 3.25
const AI_HIT_MIN_Z := -8.8
const AI_HIT_MAX_Z := -2.7
const OUT_X := COURT_WIDTH * 0.58
const OUT_Z := COURT_LENGTH * 0.58

var _ball: MeshInstance3D
var _ball_body: RigidBody3D
var _status_label: Label
var _score_player := 0
var _score_ai := 0
var _aim := 0.0
var _state := STATE_SERVE_READY
var _points_to_win := 7
var _win_by_two := false
var _last_pose_fps := 0.0
var _last_gesture := "none"
var _point_reset_seconds := 0.0
var _last_hitter := SIDE_NONE
var _target_side := SIDE_NONE
var _target_bounces := 0
var _ai_returned_for_shot := false
var _ai_windup_seconds := -1.0
var _last_status_message := "Ready"
var _feedback_message := "Stand near the baseline. Space serves."
var _feedback_seconds := 0.0
var _trail_seconds := 0.0
var _player_avatar: Node3D
var _ai_avatar: Node3D
var _player_target_marker: MeshInstance3D
var _ai_target_marker: MeshInstance3D
var _ball_trail_root: Node3D


func _ready() -> void:
	randomize()
	_build_court()
	_build_ball()
	_reset_match()


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status(_last_status_message)


func apply_settings(settings: Dictionary) -> void:
	var scoring: Dictionary = settings.get("scoring", {})
	_points_to_win = int(scoring.get("points_to_win", 7))
	_win_by_two = bool(scoring.get("win_by_two", false))
	_emit_status("Settings loaded")


func _physics_process(delta: float) -> void:
	_update_keyboard_input()
	_update_point_timer(delta)
	_update_feedback(delta)
	_update_avatars(delta)
	_update_target_markers()
	_update_ball_trail(delta)
	_update_ball()
	_update_ai_return(delta)


func handle_gesture_event(event: Dictionary) -> void:
	var gesture := str(event.get("gesture", ""))
	_last_gesture = gesture
	if gesture == "serve" and _state == STATE_SERVE_READY:
		_serve(float(event.get("power", 0.65)), float(event.get("direction", _aim)))
	elif gesture == "forehand" or gesture == "backhand":
		_try_player_hit(event)
	else:
		_emit_status("Gesture ignored")


func handle_debug_pose_event(event: Dictionary) -> void:
	_last_pose_fps = float(event.get("fps", 0.0))


func handle_pose_connection_status(status: String) -> void:
	_emit_status("Pose server: %s" % status)


func _update_keyboard_input() -> void:
	if Input.is_action_pressed("aim_left"):
		_aim = max(_aim - 0.03, -1.0)
	if Input.is_action_pressed("aim_right"):
		_aim = min(_aim + 0.03, 1.0)
	if Input.is_action_just_pressed("restart_match"):
		_reset_match()
		return
	if Input.is_action_just_pressed("serve"):
		if _state == STATE_MATCH_ENDED:
			_reset_match()
		else:
			handle_gesture_event({"gesture": "serve", "power": 0.72, "direction": _aim, "confidence": 1.0})
	if Input.is_action_just_pressed("forehand"):
		handle_gesture_event({"gesture": "forehand", "power": 0.84, "direction": _aim, "confidence": 1.0})
	if Input.is_action_just_pressed("backhand"):
		handle_gesture_event({"gesture": "backhand", "power": 0.76, "direction": _aim, "confidence": 1.0})


func _update_point_timer(delta: float) -> void:
	if _state != STATE_POINT_ENDED:
		return
	_point_reset_seconds -= delta
	if _point_reset_seconds <= 0.0:
		_reset_point()


func _update_feedback(delta: float) -> void:
	if _feedback_seconds <= 0.0:
		return
	_feedback_seconds = max(_feedback_seconds - delta, 0.0)


func _update_avatars(delta: float) -> void:
	if _player_avatar != null:
		var target_x: float = _aim * 2.2
		_player_avatar.position.x = lerp(_player_avatar.position.x, target_x, min(delta * 8.0, 1.0))
	if _ai_avatar != null and _ball_body != null:
		var ai_target_x: float = clamp(_ball_body.position.x, -2.6, 2.6) if _target_side == SIDE_AI else 0.0
		_ai_avatar.position.x = lerp(_ai_avatar.position.x, ai_target_x, min(delta * 5.5, 1.0))


func _update_target_markers() -> void:
	if _player_target_marker != null:
		_player_target_marker.position.x = _aim * 2.5
		_player_target_marker.visible = _state == STATE_SERVE_READY or _target_side == SIDE_PLAYER
	if _ai_target_marker != null:
		_ai_target_marker.position.x = _aim * 2.6
		_ai_target_marker.visible = _state == STATE_SERVE_READY or _last_hitter == SIDE_PLAYER


func _update_ball_trail(delta: float) -> void:
	if _state != STATE_RALLY or _ball_body == null:
		return
	_trail_seconds -= delta
	if _trail_seconds > 0.0:
		return
	_trail_seconds = 0.045
	_spawn_trail_dot()


func _update_ball() -> void:
	if _state != STATE_RALLY:
		return

	if _ball_body.position.y < -1.2:
		_end_point(_last_hitter != SIDE_PLAYER, "Ball dropped out")
		return

	if abs(_ball_body.position.x) > OUT_X:
		if _target_bounces > 0:
			_end_point(_last_hitter == SIDE_PLAYER, "Returner could not reach the angle")
		else:
			_end_point(_last_hitter != SIDE_PLAYER, "Shot wide")
		return

	if _ball_body.position.z < -OUT_Z:
		_end_point(_last_hitter == SIDE_PLAYER if _target_bounces > 0 else _last_hitter != SIDE_PLAYER, "Ball past AI baseline")
		return

	if _ball_body.position.z > OUT_Z:
		_end_point(_last_hitter == SIDE_PLAYER if _target_bounces > 0 else _last_hitter != SIDE_PLAYER, "Ball past player baseline")
		return


func _update_ai_return(delta: float) -> void:
	if _state != STATE_RALLY or _target_side != SIDE_AI or _ai_returned_for_shot:
		_ai_windup_seconds = -1.0
		return
	if _ball_body.linear_velocity.z >= 0.0:
		return
	if _ball_body.position.z < AI_HIT_MIN_Z or _ball_body.position.z > AI_HIT_MAX_Z:
		return

	if _ai_windup_seconds < 0.0:
		var distance_penalty: float = abs(_ball_body.position.x) / AI_REACH_X
		_ai_windup_seconds = lerp(0.12, 0.34, clamp(distance_penalty, 0.0, 1.0))
		_emit_status("AI lining up return")
		return

	_ai_windup_seconds -= delta
	if _ai_windup_seconds > 0.0:
		return

	_ai_returned_for_shot = true
	var reach_quality: float = 1.0 - clamp(abs(_ball_body.position.x) / AI_REACH_X, 0.0, 1.0)
	var bounce_bonus: float = 0.08 if _target_bounces > 0 else 0.0
	var ai_success_chance: float = clamp(0.62 + reach_quality * 0.24 + bounce_bonus, 0.46, 0.9)
	if randf() > ai_success_chance:
		_set_feedback("AI miss pressure", COLOR_FEEDBACK_GOOD)
		_emit_status("AI missed the return window")
		return
	_ai_return()


func _serve(power: float, direction: float) -> void:
	_set_state(STATE_RALLY)
	_start_shot(SIDE_PLAYER, SIDE_AI)
	var serve_power: float = clamp(power, 0.35, 1.0)
	var serve_direction: float = clamp(direction, -1.0, 1.0)
	_ball_body.reset_and_launch(
		Vector3(serve_direction * 1.15, 1.0, PLAYER_Z),
		Vector3(serve_direction * 3.0, 4.5 + serve_power, -9.4 - serve_power * 2.6)
	)
	_spawn_impact(COLOR_FEEDBACK_GOOD)
	_set_feedback("Serve in play", COLOR_FEEDBACK_GOOD)
	_emit_status("Serve started")


func _try_player_hit(event: Dictionary) -> void:
	if _state != STATE_RALLY:
		_emit_status("Swing ignored: wait for serve")
		return
	if _target_side != SIDE_PLAYER:
		_set_feedback("Too early", COLOR_FEEDBACK_WARN)
		_emit_status("Swing missed: wait for the AI shot")
		return

	var ball_position := _ball_body.position
	if ball_position.z < PLAYER_HIT_MIN_Z or ball_position.z > PLAYER_HIT_MAX_Z or abs(ball_position.x - _player_avatar.position.x) > PLAYER_REACH_X:
		_set_feedback("Missed timing", COLOR_FEEDBACK_BAD)
		_emit_status("Swing missed: move/aim earlier")
		return

	var confidence: float = clamp(float(event.get("confidence", 1.0)), 0.0, 1.0)
	if confidence < 0.55:
		_set_feedback("Low confidence", COLOR_FEEDBACK_WARN)
		_emit_status("Swing ignored: low confidence")
		return

	var power: float = clamp(float(event.get("power", 0.7)), 0.2, 1.0)
	var direction: float = clamp(float(event.get("direction", _aim)), -1.0, 1.0)
	var ideal_z: float = PLAYER_Z - 1.25
	var timing_quality: float = clamp(1.0 - abs(ball_position.z - ideal_z) / 3.5, 0.2, 1.0)
	var side_spin: float = direction * lerp(2.6, 5.3, timing_quality)
	var lift: float = lerp(4.0, 6.6, power * timing_quality)
	var depth: float = -lerp(8.0, 13.2, power * timing_quality)

	_start_shot(SIDE_PLAYER, SIDE_AI)
	_ball_body.launch(Vector3(side_spin, lift, depth))
	_spawn_impact(COLOR_FEEDBACK_GOOD if timing_quality >= 0.62 else COLOR_FEEDBACK_WARN)
	if timing_quality >= 0.78:
		_set_feedback("Great timing", COLOR_FEEDBACK_GOOD)
	elif timing_quality >= 0.48:
		_set_feedback("Playable hit", COLOR_FEEDBACK_WARN)
	else:
		_set_feedback("Late contact", COLOR_FEEDBACK_WARN)
	_emit_status("Hit %s power %.2f aim %.2f" % [event.get("gesture", "swing"), power, direction])


func _ai_return() -> void:
	var target_x := randf_range(-2.6, 2.6)
	var pace := randf_range(8.4, 11.8)
	var lift := randf_range(4.6, 6.5)
	_start_shot(SIDE_AI, SIDE_PLAYER)
	_ball_body.launch(Vector3((target_x - _ball_body.position.x) * 0.55, lift, pace))
	_spawn_impact(COLOR_FEEDBACK_WARN)
	_set_feedback("AI returned", COLOR_FEEDBACK_WARN)
	_emit_status("AI return")


func _start_shot(hitter: String, target: String) -> void:
	_last_hitter = hitter
	_target_side = target
	_target_bounces = 0
	_ai_returned_for_shot = false
	_ai_windup_seconds = -1.0


func _end_point(player_won: bool, reason := "Point ended") -> void:
	if _state != STATE_RALLY:
		return
	if player_won:
		_score_player += 1
	else:
		_score_ai += 1
	_ball_body.stop_at(SERVE_POSITION)
	_spawn_impact(COLOR_FEEDBACK_GOOD if player_won else COLOR_FEEDBACK_BAD)
	_set_feedback("%s +1" % ("Player" if player_won else "AI"), COLOR_FEEDBACK_GOOD if player_won else COLOR_FEEDBACK_BAD)
	if _has_match_winner():
		_set_state(STATE_MATCH_ENDED)
		var winner := "Player" if _score_player > _score_ai else "AI"
		_emit_status("%s wins match. Press R or Space to restart." % winner)
		return
	_set_state(STATE_POINT_ENDED)
	_point_reset_seconds = 1.05
	_emit_status("%s. Player %d - AI %d" % [reason, _score_player, _score_ai])


func _reset_match() -> void:
	_score_player = 0
	_score_ai = 0
	_reset_point()
	_set_feedback("New match. Space to serve.", COLOR_FEEDBACK_GOOD)


func _reset_point() -> void:
	if _ball_body != null:
		_ball_body.stop_at(SERVE_POSITION)
	_set_state(STATE_SERVE_READY)
	_start_shot(SIDE_NONE, SIDE_NONE)
	_point_reset_seconds = 0.0
	_clear_trail()
	_emit_status("Serve ready")


func _build_court() -> void:
	_add_box("OuterFloor", Vector3(15.0, 0.06, 25.0), Vector3.ZERO, COLOR_OUTER_FLOOR)
	_add_box("ArenaShadow", Vector3(13.0, 0.02, 22.2), Vector3(0, 0.04, 0), COLOR_SKY_SHADOW, false)
	_add_box("Court", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3.ZERO, COLOR_COURT)
	_add_box("PlayerServiceBox", Vector3(COURT_WIDTH - 0.8, 0.025, 4.2), Vector3(0, 0.08, 2.25), COLOR_SERVICE_BOX, false)
	_add_box("AIServiceBox", Vector3(COURT_WIDTH - 0.8, 0.025, 4.2), Vector3(0, 0.08, -2.25), COLOR_SERVICE_BOX, false)
	_add_box("PlayerBaseline", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.13, PLAYER_Z), COLOR_LINE, false)
	_add_box("AIBaseline", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.13, AI_Z), COLOR_LINE, false)
	_add_box("LeftSideline", Vector3(0.08, 0.03, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.5, 0.13, 0), COLOR_LINE, false)
	_add_box("RightSideline", Vector3(0.08, 0.03, COURT_LENGTH), Vector3(COURT_WIDTH * 0.5, 0.13, 0), COLOR_LINE, false)
	_add_box("CenterLine", Vector3(0.08, 0.03, COURT_LENGTH), Vector3(0, 0.14, 0), COLOR_LINE, false)
	_add_box("PlayerServiceLine", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.14, 4.5), COLOR_LINE, false)
	_add_box("AIServiceLine", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.14, -4.5), COLOR_LINE, false)
	_add_box("Net", Vector3(COURT_WIDTH + 0.35, 0.7, 0.08), Vector3(0, 0.48, NET_Z), COLOR_NET)
	_add_box("LeftNetPost", Vector3(0.14, 1.0, 0.14), Vector3(-COURT_WIDTH * 0.52, 0.52, NET_Z), COLOR_RACKET)
	_add_box("RightNetPost", Vector3(0.14, 1.0, 0.14), Vector3(COURT_WIDTH * 0.52, 0.52, NET_Z), COLOR_RACKET)
	_add_box("NetTape", Vector3(COURT_WIDTH + 0.45, 0.08, 0.11), Vector3(0, 0.86, NET_Z), COLOR_LINE, false)
	_add_box("PlayerTargetLeft", Vector3(0.8, 0.035, 0.8), Vector3(-2.1, 0.16, 5.9), Color(0.95, 1.0, 0.25, 0.55), false)
	_add_box("PlayerTargetRight", Vector3(0.8, 0.035, 0.8), Vector3(2.1, 0.16, 5.9), Color(0.95, 1.0, 0.25, 0.55), false)
	_add_box("AITargetLeft", Vector3(0.8, 0.035, 0.8), Vector3(-2.1, 0.16, -5.9), Color(0.95, 1.0, 0.25, 0.35), false)
	_add_box("AITargetRight", Vector3(0.8, 0.035, 0.8), Vector3(2.1, 0.16, -5.9), Color(0.95, 1.0, 0.25, 0.35), false)
	_player_target_marker = _add_target_marker("PlayerAimMarker", Vector3(0, 0.2, 5.9), COLOR_FEEDBACK_GOOD)
	_ai_target_marker = _add_target_marker("AIAimMarker", Vector3(0, 0.2, -5.9), COLOR_FEEDBACK_WARN)
	_player_avatar = _add_avatar("Player", Vector3(0, 0, PLAYER_Z + 1.0), COLOR_PLAYER, -1.0)
	_ai_avatar = _add_avatar("AI", Vector3(0, 0, AI_Z - 1.0), COLOR_AI, 1.0)
	_ball_trail_root = Node3D.new()
	_ball_trail_root.name = "BallTrail"
	add_child(_ball_trail_root)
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
	_ball_body.body_entered.connect(_on_ball_body_entered)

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
	_ball.material_override = _material(COLOR_BALL)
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


func _add_target_marker(node_name: String, position: Vector3, color: Color) -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	marker.name = node_name
	marker.position = position
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.52
	mesh.bottom_radius = 0.52
	mesh.height = 0.035
	mesh.radial_segments = 18
	marker.mesh = mesh
	marker.material_override = _material(Color(color.r, color.g, color.b, 0.58))
	add_child(marker)
	return marker


func _add_avatar(node_name: String, position: Vector3, color: Color, facing: float) -> Node3D:
	var avatar := Node3D.new()
	avatar.name = node_name
	avatar.position = position
	add_child(avatar)

	avatar.add_child(_mesh("Shadow", _cylinder_mesh(0.44, 0.025, 12), Vector3(0, 0.04, 0), _material(Color(0.02, 0.03, 0.035, 0.35))))
	avatar.add_child(_mesh("Body", _cylinder_mesh(0.32, 1.15, 6), Vector3(0, 0.78, 0), _material(color)))
	avatar.add_child(_mesh("Head", _sphere_mesh(0.23, 8, 4), Vector3(0, 1.5, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("Hair", _sphere_mesh(0.245, 8, 4), Vector3(0, 1.61, -0.025), _material(Color(0.08, 0.045, 0.03))))
	avatar.add_child(_mesh("LeftArm", _box_mesh(Vector3(0.16, 0.72, 0.16)), Vector3(-0.42, 0.92, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("RightArm", _box_mesh(Vector3(0.16, 0.72, 0.16)), Vector3(0.42, 0.92, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("RacketHandle", _box_mesh(Vector3(0.08, 0.55, 0.08)), Vector3(0.64, 0.72, facing * 0.18), _material(COLOR_RACKET)))
	avatar.add_child(_mesh("RacketFace", _cylinder_mesh(0.24, 0.05, 8), Vector3(0.7, 1.08, facing * 0.28), _material(COLOR_LINE)))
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


func _spawn_trail_dot() -> void:
	if _ball_trail_root == null or _ball_body == null:
		return
	var dot := MeshInstance3D.new()
	dot.name = "TrailDot"
	dot.global_position = _ball_body.global_position
	dot.mesh = _sphere_mesh(0.08, 6, 3)
	dot.material_override = _material(Color(COLOR_BALL.r, COLOR_BALL.g, COLOR_BALL.b, 0.34))
	_ball_trail_root.add_child(dot)
	var tween := create_tween()
	tween.tween_property(dot, "scale", Vector3(0.25, 0.25, 0.25), 0.26)
	tween.finished.connect(dot.queue_free)


func _spawn_impact(color: Color) -> void:
	if _ball_body == null:
		return
	var impact := MeshInstance3D.new()
	impact.name = "ImpactPulse"
	impact.global_position = _ball_body.global_position
	impact.mesh = _sphere_mesh(0.16, 8, 4)
	impact.material_override = _material(Color(color.r, color.g, color.b, 0.45))
	add_child(impact)
	var tween := create_tween()
	tween.tween_property(impact, "scale", Vector3(2.2, 2.2, 2.2), 0.18)
	tween.finished.connect(impact.queue_free)


func _clear_trail() -> void:
	if _ball_trail_root == null:
		return
	for child in _ball_trail_root.get_children():
		child.queue_free()


func _on_ball_body_entered(body: Node) -> void:
	if _state != STATE_RALLY:
		return
	var body_name := body.name
	if body_name == "NetBody" or body_name == "NetTapeBody":
		_end_point(_last_hitter != SIDE_PLAYER, "Shot hit the net")
		return
	if body_name == "OuterFloorBody":
		_end_point(_last_hitter != SIDE_PLAYER, "Shot landed out")
		return
	if body_name != "CourtBody":
		return

	var bounce_side := SIDE_AI if _ball_body.position.z < NET_Z else SIDE_PLAYER
	_spawn_impact(COLOR_FEEDBACK_WARN)
	if bounce_side != _target_side:
		_end_point(_last_hitter != SIDE_PLAYER, "Shot landed on wrong side")
		return
	_target_bounces += 1
	if _target_bounces == 1:
		_set_feedback("In play", COLOR_FEEDBACK_GOOD)
		_emit_status("Ball bounced in")
	else:
		_end_point(_last_hitter == SIDE_PLAYER, "Second bounce")


func _on_ball_sleeping() -> void:
	if _state == STATE_RALLY:
		_end_point(_last_hitter != SIDE_PLAYER if _target_bounces == 0 else _last_hitter == SIDE_PLAYER, "Dead ball")


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _has_match_winner() -> bool:
	var leader: int = max(_score_player, _score_ai)
	var gap: int = abs(_score_player - _score_ai)
	if leader < _points_to_win:
		return false
	return gap >= 2 if _win_by_two else true


func _set_feedback(message: String, _color: Color) -> void:
	_feedback_message = message
	_feedback_seconds = 1.4


func _set_state(next_state: String) -> void:
	_state = next_state


func _emit_status(message: String) -> void:
	_last_status_message = message
	var feedback := _feedback_message if _feedback_seconds > 0.0 else "Aim marker shows target. Hit when the ball reaches your side."
	var text := "Motion Sports Tennis\nPose FPS %.1f | Last %s | Score P1 %d - AI %d | State %s\nFirst to %d%s | Aim %.2f | Target %s | Bounces %d\n%s\n%s\nSpace serve/restart | F forehand | B backhand | A/D aim | R reset" % [
		_last_pose_fps,
		_last_gesture,
		_score_player,
		_score_ai,
		_state,
		_points_to_win,
		" win by 2" if _win_by_two else "",
		_aim,
		_target_side,
		_target_bounces,
		feedback,
		message,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
