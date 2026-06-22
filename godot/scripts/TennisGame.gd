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
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_NET := Color(0.09, 0.1, 0.12, 0.78)
const COLOR_PLAYER := Color(0.18, 0.48, 1.0)
const COLOR_AI := Color(1.0, 0.22, 0.16)
const COLOR_SKIN := Color(1.0, 0.78, 0.5)
const COLOR_RACKET := Color(0.12, 0.12, 0.14)
const COLOR_BALL := Color(0.92, 1.0, 0.08)
const SERVE_POSITION := Vector3(0.0, 0.35, PLAYER_Z)
const STATE_SERVE_READY := "serve_ready"
const STATE_RALLY := "rally"
const STATE_POINT_ENDED := "point_ended"
const STATE_MATCH_ENDED := "match_ended"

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
	_last_gesture = gesture
	_last_player_id = player_id
	if gesture == "serve" and _state == STATE_SERVE_READY:
		_serve(float(event.get("power", 0.65)), float(event.get("direction", 0.0)))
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

	if abs(_ball_body.position.x) > COURT_WIDTH * 0.58 or abs(_ball_body.position.z) > COURT_LENGTH * 0.58:
		_end_point(_ball_body.position.z < 0.0)
		return

	if _ball_body.position.z < AI_Z + 1.0 and _ball_body.linear_velocity.z < 0.0:
		_ai_return()


func _serve(power: float, direction: float) -> void:
	_set_state(STATE_RALLY)
	_ball_body.reset_and_launch(
		Vector3(direction * 1.2, 1.0, PLAYER_Z),
		Vector3(direction * 3.0, 4.2 + power, -9.0 - power * 3.0)
	)
	_emit_status("Serve started")


func _try_player_hit(event: Dictionary) -> void:
	if _state != STATE_RALLY:
		_emit_status("Swing ignored: not in rally")
		return
	if _ball_body.position.z < 2.5 or _ball_body.position.z > PLAYER_Z + 1.5:
		_emit_status("Swing missed: bad timing")
		return

	var power: float = clamp(float(event.get("power", 0.7)), 0.2, 1.0)
	var direction: float = clamp(float(event.get("direction", 0.0)), -1.0, 1.0)
	var confidence: float = clamp(float(event.get("confidence", 1.0)), 0.0, 1.0)
	if confidence < 0.55:
		_emit_status("Swing ignored: low confidence")
		return

	_ball_body.launch(Vector3(direction * 5.0, 4.5 + power * 2.5, -8.5 - power * 5.0))
	_emit_status("P%d hit: %s power %.2f aim %.2f" % [_event_player_id(event), event.get("gesture", "swing"), power, direction])


func _ai_return() -> void:
	var target_x := randf_range(-2.4, 2.4)
	_ball_body.launch(Vector3(target_x * 0.6, randf_range(4.5, 6.5), randf_range(8.0, 11.5)))
	_emit_status("AI return")


func _end_point(player_won: bool) -> void:
	if _state != STATE_RALLY:
		return
	if player_won:
		_score_player += 1
	else:
		_score_ai += 1
	_ball_body.stop_at(SERVE_POSITION)
	if _has_match_winner():
		_set_state(STATE_MATCH_ENDED)
		_emit_status("Match ended")
		return
	_set_state(STATE_POINT_ENDED)
	_point_reset_seconds = 0.9
	_emit_status("Point ended  Player %d - AI %d" % [_score_player, _score_ai])


func _reset_point() -> void:
	if _ball_body != null:
		_ball_body.stop_at(SERVE_POSITION)
	_set_state(STATE_SERVE_READY)
	_emit_status("Serve ready")


func _build_court() -> void:
	_add_box("OuterFloor", Vector3(14.0, 0.06, 24.0), Vector3.ZERO, COLOR_OUTER_FLOOR)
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


func _add_avatar(node_name: String, position: Vector3, color: Color, facing: float) -> void:
	var avatar := Node3D.new()
	avatar.name = node_name
	avatar.position = position
	add_child(avatar)

	avatar.add_child(_mesh("Body", _cylinder_mesh(0.32, 1.15, 6), Vector3(0, 0.78, 0), _material(color)))
	avatar.add_child(_mesh("Head", _sphere_mesh(0.23, 8, 4), Vector3(0, 1.5, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("LeftArm", _box_mesh(Vector3(0.16, 0.72, 0.16)), Vector3(-0.42, 0.92, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("RightArm", _box_mesh(Vector3(0.16, 0.72, 0.16)), Vector3(0.42, 0.92, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("RacketHandle", _box_mesh(Vector3(0.08, 0.55, 0.08)), Vector3(0.64, 0.72, facing * 0.18), _material(COLOR_RACKET)))
	avatar.add_child(_mesh("RacketFace", _cylinder_mesh(0.24, 0.05, 8), Vector3(0.7, 1.08, facing * 0.28), _material(COLOR_LINE)))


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
		_end_point(_ball_body.position.z < 0.0)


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
	var text := "Motion Sports Tennis\nPose FPS %.1f | Last P%d %s | Score P1 %d - AI %d | State %s\nFirst to %d%s | Aim P1 %.2f P2 %.2f\n%s\nP1 Space/F/B + A/D | P2 U/I/O + J/L" % [
		_last_pose_fps,
		_last_player_id,
		_last_gesture,
		_score_player,
		_score_ai,
		_state,
		_points_to_win,
		" win by 2" if _win_by_two else "",
		_aim_for_player(1),
		_aim_for_player(2),
		message,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
