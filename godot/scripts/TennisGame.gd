extends Node3D

signal status_changed(status: String)

const TennisBallScene := preload("res://scripts/Tennis/TennisBall.gd")

const COURT_LENGTH := 18.0
const COURT_WIDTH := 8.0
const NET_Z := 0.0
const PLAYER_Z := 7.0
const AI_Z := -7.0

var _ball: MeshInstance3D
var _ball_body: RigidBody3D
var _status_label: Label
var _score_player := 0
var _score_ai := 0
var _aim := 0.0
var _in_rally := false
var _points_to_win := 7
var _last_pose_fps := 0.0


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


func _physics_process(delta: float) -> void:
	_update_keyboard_input()
	_update_ball()


func handle_gesture_event(event: Dictionary) -> void:
	var gesture := str(event.get("gesture", ""))
	if gesture == "serve" and not _in_rally:
		_serve(float(event.get("power", 0.65)), float(event.get("direction", 0.0)))
	elif gesture == "forehand" or gesture == "backhand":
		_try_player_hit(event)


func handle_debug_pose_event(event: Dictionary) -> void:
	_last_pose_fps = float(event.get("fps", 0.0))


func _update_keyboard_input() -> void:
	if Input.is_action_pressed("aim_left"):
		_aim = max(_aim - 0.025, -1.0)
	if Input.is_action_pressed("aim_right"):
		_aim = min(_aim + 0.025, 1.0)
	if Input.is_action_just_pressed("serve"):
		handle_gesture_event({"gesture": "serve", "power": 0.7, "direction": _aim, "confidence": 1.0})
	if Input.is_action_just_pressed("forehand"):
		handle_gesture_event({"gesture": "forehand", "power": 0.8, "direction": _aim, "confidence": 1.0})
	if Input.is_action_just_pressed("backhand"):
		handle_gesture_event({"gesture": "backhand", "power": 0.72, "direction": _aim, "confidence": 1.0})


func _update_ball() -> void:
	if not _in_rally:
		return

	if abs(_ball_body.position.x) > COURT_WIDTH * 0.58 or abs(_ball_body.position.z) > COURT_LENGTH * 0.58:
		_end_point(_ball_body.position.z < 0.0)
		return

	if _ball_body.position.z < AI_Z + 1.0 and _ball_body.linear_velocity.z < 0.0:
		_ai_return()


func _serve(power: float, direction: float) -> void:
	_ball_body.position = Vector3(direction * 1.2, 1.0, PLAYER_Z)
	_ball_body.launch(Vector3(direction * 3.0, 4.2 + power, -9.0 - power * 3.0))
	_in_rally = true
	_emit_status("Serve started")


func _try_player_hit(event: Dictionary) -> void:
	if not _in_rally:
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
	_emit_status("Hit: %s power %.2f aim %.2f" % [event.get("gesture", "swing"), power, direction])


func _ai_return() -> void:
	var target_x := randf_range(-2.4, 2.4)
	_ball_body.launch(Vector3(target_x * 0.6, randf_range(4.5, 6.5), randf_range(8.0, 11.5)))
	_emit_status("AI return")


func _end_point(player_won: bool) -> void:
	_in_rally = false
	if player_won:
		_score_player += 1
	else:
		_score_ai += 1
	_emit_status("Point ended  Player %d - AI %d" % [_score_player, _score_ai])
	_reset_point()


func _reset_point() -> void:
	if _ball_body != null:
		_ball_body.stop_at(Vector3(0.0, 0.35, PLAYER_Z))


func _build_court() -> void:
	_add_box("Court", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3.ZERO, Color(0.12, 0.48, 0.24))
	_add_box("PlayerLine", Vector3(COURT_WIDTH, 0.02, 0.08), Vector3(0, 0.08, PLAYER_Z), Color.WHITE)
	_add_box("AILine", Vector3(COURT_WIDTH, 0.02, 0.08), Vector3(0, 0.08, AI_Z), Color.WHITE)
	_add_box("CenterLine", Vector3(0.08, 0.02, COURT_LENGTH), Vector3(0, 0.09, 0), Color.WHITE)
	_add_box("Net", Vector3(COURT_WIDTH, 0.7, 0.08), Vector3(0, 0.45, NET_Z), Color(0.08, 0.08, 0.1, 0.75))
	_add_box("Player", Vector3(0.7, 1.4, 0.7), Vector3(0, 0.7, PLAYER_Z + 1.0), Color(0.2, 0.5, 1.0))
	_add_box("AI", Vector3(0.7, 1.4, 0.7), Vector3(0, 0.7, AI_Z - 1.0), Color(1.0, 0.25, 0.2))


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
	_ball.mesh = sphere
	_ball.material_override = _material(Color(0.95, 1.0, 0.15))
	_ball_body.add_child(_ball)
	add_child(_ball_body)


func _add_box(node_name: String, size: Vector3, position: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = "%sBody" % node_name
	body.position = position

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	body.add_child(mesh_instance)
	add_child(body)


func _on_ball_sleeping() -> void:
	if _in_rally:
		_end_point(_ball_body.position.z < 0.0)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _emit_status(message: String) -> void:
	var text := "Motion Sports Tennis\nPlayer %d - AI %d  First to %d\n%s\nPose FPS %.1f\nSpace serve | F/B swing | A/D aim" % [
		_score_player,
		_score_ai,
		_points_to_win,
		message,
		_last_pose_fps,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
