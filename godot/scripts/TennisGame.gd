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
const COLOR_COURT := Color(0.06, 0.47, 0.32)
const COLOR_SERVICE_BOX := Color(0.1, 0.6, 0.4)
const COLOR_OUTER_FLOOR := Color(0.17, 0.5, 0.68)
const COLOR_SKY_SHADOW := Color(0.07, 0.22, 0.28)
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_TARGET_DECAL := Color(0.9, 0.96, 0.68, 0.38)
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
const MIN_GESTURE_CONFIDENCE := 0.55

var _ball: MeshInstance3D
var _ball_body: RigidBody3D
var _status_label: Label
var _score_player := 0
var _score_ai := 0
var _aim_by_player := {1: 0.0, 2: 0.0}
var _state := STATE_SERVE_READY
var _points_to_win := 7
var _win_by_two := false
var _last_pose_fps := 0.0
var _last_gesture := "none"
var _last_player_id := 1
var _last_feedback := "Serve with Space or a webcam serve gesture."
var _last_timing := "waiting"
var _last_pose_summary := "no pose frames yet"
var _point_reset_seconds := 0.0


func _ready() -> void:
	_build_court()
	_build_ball()
	_reset_point()


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status("Ready")


func apply_settings(settings: Dictionary) -> void:
	var scoring: Dictionary = settings.get("scoring", {})
	_points_to_win = int(scoring.get("points_to_win", 7))
	_win_by_two = bool(scoring.get("win_by_two", false))
	_emit_status("Settings loaded")


func _physics_process(delta: float) -> void:
	_update_keyboard_input()
	_update_point_timer(delta)
	_update_ball()


func handle_gesture_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	var gesture := str(event.get("gesture", ""))
	var sport := str(event.get("sport", "tennis"))
	if sport != "" and sport != "tennis":
		_last_feedback = "Ignored %s gesture for %s" % [gesture, sport]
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


func handle_debug_pose_event(event: Dictionary) -> void:
	_last_pose_fps = float(event.get("fps", 0.0))
	var wrist: Variant = event.get("right_wrist")
	if typeof(wrist) == TYPE_DICTIONARY:
		_last_pose_summary = "wrist %.2f, %.2f" % [float(wrist.get("x", 0.0)), float(wrist.get("y", 0.0))]
	else:
		_last_pose_summary = "pose frame"
	_emit_status(_last_feedback)


func handle_pose_connection_status(status: String) -> void:
	_last_feedback = "Pose server: %s" % status
	_emit_status(_last_feedback)


func _update_keyboard_input() -> void:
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


func _update_point_timer(delta: float) -> void:
	if _state != STATE_POINT_ENDED:
		return
	_point_reset_seconds -= delta
	if _point_reset_seconds <= 0.0:
		_reset_point()


func _update_ball() -> void:
	if _state != STATE_RALLY:
		return

	if abs(_ball_body.position.x) > COURT_WIDTH * 0.58:
		_end_point(_ball_body.position.z < 0.0, "Wide")
		return

	if _ball_body.position.z > COURT_LENGTH * 0.58:
		_end_point(false, "Player missed long")
		return

	if _ball_body.position.z < -COURT_LENGTH * 0.58:
		_end_point(true, "AI hit long")
		return

	if _ball_body.position.z < AI_Z + 1.0 and _ball_body.linear_velocity.z < 0.0:
		_ai_return()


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
	_ball_body.reset_and_launch(
		Vector3(direction * 1.15, 1.05, PLAYER_Z),
		Vector3(direction * 2.6, 5.1 + power * 1.2, -10.2 - power * 2.4)
	)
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
	var gesture := str(event.get("gesture", "swing"))
	var side_bias: float = -0.18 if gesture == "forehand" else 0.18
	var shot_x: float = clamp(direction + side_bias, -1.0, 1.0)
	var height: float = 4.9 + power * 1.55 + timing_quality * 0.8
	var depth: float = -9.3 - power * 2.6 - timing_quality * 1.4

	_ball_body.launch(Vector3(shot_x * 4.0, height, depth))
	_last_timing = "good" if timing_quality >= 0.72 else "ok"
	_last_feedback = "Hit %s: %s timing, power %.2f, aim %.2f" % [gesture, _last_timing, power, shot_x]
	_emit_status(_last_feedback)


func _ai_return() -> void:
	var target_x := randf_range(-2.1, 2.1)
	var cross_court: float = clamp(target_x - _ball_body.position.x, -3.0, 3.0)
	_ball_body.launch(Vector3(cross_court * 0.9, randf_range(5.1, 6.3), randf_range(9.8, 11.8)))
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


func _reset_point() -> void:
	if _ball_body != null:
		_ball_body.stop_at(SERVE_POSITION)
	_set_state(STATE_SERVE_READY)
	_last_feedback = "Serve ready. Space or webcam serve starts the point."
	_last_timing = "waiting"
	_emit_status(_last_feedback)


func _build_court() -> void:
	_add_box("OuterFloor", Vector3(15.0, 0.06, 25.0), Vector3.ZERO, COLOR_OUTER_FLOOR)
	_add_box("ArenaShadow", Vector3(13.0, 0.02, 22.2), Vector3(0, 0.04, 0), COLOR_SKY_SHADOW, false)
	_add_box("Court", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3.ZERO, COLOR_COURT)
	var service_panel_width := (COURT_WIDTH - 1.0) * 0.5
	var service_panel_x := service_panel_width * 0.5
	_add_box("PlayerLeftServicePanel", Vector3(service_panel_width, 0.025, 4.2), Vector3(-service_panel_x, 0.08, 2.25), COLOR_SERVICE_BOX, false)
	_add_box("PlayerRightServicePanel", Vector3(service_panel_width, 0.025, 4.2), Vector3(service_panel_x, 0.08, 2.25), COLOR_SERVICE_BOX, false)
	_add_box("AILeftServicePanel", Vector3(service_panel_width, 0.025, 4.2), Vector3(-service_panel_x, 0.08, -2.25), COLOR_SERVICE_BOX, false)
	_add_box("AIRightServicePanel", Vector3(service_panel_width, 0.025, 4.2), Vector3(service_panel_x, 0.08, -2.25), COLOR_SERVICE_BOX, false)
	_add_box("PlayerBaseline", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.13, PLAYER_Z), COLOR_LINE, false)
	_add_box("AIBaseline", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.13, AI_Z), COLOR_LINE, false)
	_add_box("LeftSideline", Vector3(0.08, 0.03, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.5, 0.13, 0), COLOR_LINE, false)
	_add_box("RightSideline", Vector3(0.08, 0.03, COURT_LENGTH), Vector3(COURT_WIDTH * 0.5, 0.13, 0), COLOR_LINE, false)
	_add_box("CenterServiceLine", Vector3(0.08, 0.03, 9.0), Vector3(0, 0.14, 0), COLOR_LINE, false)
	_add_box("PlayerServiceLine", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.14, 4.5), COLOR_LINE, false)
	_add_box("AIServiceLine", Vector3(COURT_WIDTH, 0.03, 0.08), Vector3(0, 0.14, -4.5), COLOR_LINE, false)
	_add_box("PlayerCenterMark", Vector3(0.08, 0.03, 0.45), Vector3(0, 0.14, PLAYER_Z - 0.22), COLOR_LINE, false)
	_add_box("AICenterMark", Vector3(0.08, 0.03, 0.45), Vector3(0, 0.14, AI_Z + 0.22), COLOR_LINE, false)
	_add_box("Net", Vector3(COURT_WIDTH + 0.35, 0.7, 0.08), Vector3(0, 0.48, NET_Z), COLOR_NET)
	_add_box("LeftNetPost", Vector3(0.14, 1.0, 0.14), Vector3(-COURT_WIDTH * 0.52, 0.52, NET_Z), COLOR_RACKET)
	_add_box("RightNetPost", Vector3(0.14, 1.0, 0.14), Vector3(COURT_WIDTH * 0.52, 0.52, NET_Z), COLOR_RACKET)
	_add_box("NetTape", Vector3(COURT_WIDTH + 0.45, 0.08, 0.11), Vector3(0, 0.86, NET_Z), COLOR_LINE, false)
	for x in [-3.2, -2.4, -1.6, -0.8, 0.0, 0.8, 1.6, 2.4, 3.2]:
		_add_box("NetCord%s" % str(x), Vector3(0.025, 0.64, 0.09), Vector3(x, 0.5, NET_Z), Color(0.94, 0.96, 0.9, 0.58), false)
	_add_landing_guide("PlayerLeftLandingGuide", Vector3(-2.1, 0, 5.9), COLOR_TARGET_DECAL)
	_add_landing_guide("PlayerRightLandingGuide", Vector3(2.1, 0, 5.9), COLOR_TARGET_DECAL)
	_add_landing_guide("AILeftLandingGuide", Vector3(-2.1, 0, -5.9), Color(COLOR_TARGET_DECAL.r, COLOR_TARGET_DECAL.g, COLOR_TARGET_DECAL.b, 0.26))
	_add_landing_guide("AIRightLandingGuide", Vector3(2.1, 0, -5.9), Color(COLOR_TARGET_DECAL.r, COLOR_TARGET_DECAL.g, COLOR_TARGET_DECAL.b, 0.26))
	_add_avatar("Player", Vector3(0, 0, PLAYER_Z + 1.0), COLOR_PLAYER, -1.0)
	_add_avatar("AI", Vector3(0, 0, AI_Z - 1.0), COLOR_AI, 1.0)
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


func _add_landing_guide(node_name: String, position: Vector3, color: Color) -> void:
	var y := 0.155
	var center := Vector3(position.x, y, position.z)
	_add_box("%sLeftTick" % node_name, Vector3(0.055, 0.018, 0.68), center + Vector3(-0.34, 0.0, 0.0), color, false)
	_add_box("%sRightTick" % node_name, Vector3(0.055, 0.018, 0.68), center + Vector3(0.34, 0.0, 0.0), color, false)
	_add_box("%sFrontTick" % node_name, Vector3(0.46, 0.018, 0.055), center + Vector3(0.0, 0.0, -0.34), color, false)
	_add_box("%sBackTick" % node_name, Vector3(0.46, 0.018, 0.055), center + Vector3(0.0, 0.0, 0.34), color, false)
	_add_box("%sCenterDot" % node_name, Vector3(0.14, 0.016, 0.14), center, Color(color.r, color.g, color.b, color.a * 0.55), false)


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


func _add_avatar(node_name: String, position: Vector3, color: Color, facing: float) -> void:
	var accent := Color(0.06, 0.15, 0.35) if node_name == "Player" else Color(0.42, 0.06, 0.04)
	var avatar: Node3D = PrimitiveAvatarFactory.create_avatar(node_name, color, accent, facing, "tennis")
	avatar.position = position
	add_child(avatar)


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
		_end_point(_ball_body.position.z < 0.0, "Ball stopped")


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


func _set_state(next_state: String) -> void:
	_state = next_state


func _emit_status(message: String) -> void:
	var text := "Motion Sports Tennis\nPose FPS %.1f | %s | Last P%d %s | Timing %s\nScore P1 %d - AI %d | State %s | First to %d%s | Aim P1 %.2f P2 %.2f\nBall z %.1f vx %.1f vz %.1f\n%s\nP1 Space/F/B + A/D | P2 U/I/O + J/L" % [
		_last_pose_fps,
		_last_pose_summary,
		_last_player_id,
		_last_gesture,
		_last_timing,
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
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
