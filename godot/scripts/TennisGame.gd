extends Node3D

signal status_changed(status: String)

const TennisBallScene := preload("res://scripts/Tennis/TennisBall.gd")
const PrimitiveAvatarFactory := preload("res://assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd")
const CharacterSuitCatalog := preload("res://scripts/Shared/CharacterSuitCatalog.gd")
const CharacterSelectMenu := preload("res://scripts/Shared/CharacterSelectMenu.gd")
const KENNEY_TENNIS_BALL := preload("res://assets/kenney/sports_pack/ball_tennis1.png")

const COURT_LENGTH := 18.0
const COURT_WIDTH := 8.0
const NET_Z := 0.0
const PLAYER_Z := 7.0
const AI_Z := -7.0
const COLOR_COURT := Color(0.06, 0.47, 0.32)
const COLOR_SERVICE_BOX := Color(0.1, 0.6, 0.4)
const COLOR_OUTER_FLOOR := Color(0.17, 0.5, 0.68)
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_NET := Color(0.07, 0.08, 0.1, 0.46)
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
var _player_avatar: Node3D
var _selected_suit := CharacterSuitCatalog.get_default_suit(CharacterSuitCatalog.GAME_TENNIS)
var _character_select_active := true


func _ready() -> void:
	_build_court()
	_build_ball()
	_reset_point()
	call_deferred("_open_character_select")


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
	if _character_select_active:
		_emit_status("Choose a tennis suit to start")
		return
	var gesture := str(event.get("gesture", ""))
	_last_gesture = gesture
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
	if _character_select_active:
		return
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
	_emit_status("Hit: %s power %.2f aim %.2f" % [event.get("gesture", "swing"), power, direction])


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
	_add_box("NetTopTape", Vector3(COURT_WIDTH + 0.45, 0.08, 0.11), Vector3(0, 0.86, NET_Z), COLOR_LINE, false)
	for x in [-3.2, -2.4, -1.6, -0.8, 0.0, 0.8, 1.6, 2.4, 3.2]:
		_add_box("NetCord%s" % str(x), Vector3(0.025, 0.64, 0.09), Vector3(x, 0.5, NET_Z), Color(0.94, 0.96, 0.9, 0.58), false)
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
	_ball.material_override = _textured_material(COLOR_BALL, KENNEY_TENNIS_BALL)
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
	var accent := Color(0.06, 0.15, 0.35) if node_name == "Player" else Color(0.42, 0.06, 0.04)
	if node_name == "Player" and not _selected_suit.is_empty():
		color = _selected_suit.get("uniform", color)
		accent = _selected_suit.get("accent", accent)
	var avatar: Node3D = PrimitiveAvatarFactory.create_avatar(node_name, color, accent, facing, "tennis")
	avatar.position = position
	add_child(avatar)
	if node_name == "Player":
		_player_avatar = avatar
		_attach_suit_sprite(_player_avatar, _selected_suit)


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


func _textured_material(color: Color, texture: Texture2D) -> StandardMaterial3D:
	var material := _material(color)
	material.albedo_texture = texture
	return material


func _open_character_select() -> void:
	var menu := CharacterSelectMenu.new()
	menu.name = "TennisCharacterSelect"
	menu.suit_selected.connect(_on_suit_selected)
	add_child(menu)
	menu.open_for_game(CharacterSuitCatalog.GAME_TENNIS, str(_selected_suit.get("id", "")))
	_emit_status("Choose a tennis suit to start")


func _on_suit_selected(suit: Dictionary) -> void:
	_selected_suit = suit
	_character_select_active = false
	_attach_suit_sprite(_player_avatar, _selected_suit)
	_emit_status("Suit selected: %s" % str(suit.get("label", "Player")))


func _attach_suit_sprite(avatar: Node3D, suit: Dictionary) -> void:
	if avatar == null or suit.is_empty():
		return
	var existing := avatar.get_node_or_null("SelectedSuitSprite")
	if existing != null:
		existing.queue_free()
	var sprite := Sprite3D.new()
	sprite.name = "SelectedSuitSprite"
	sprite.texture = load(str(suit.get("avatar_path", "")))
	sprite.pixel_size = 0.0031
	sprite.position = Vector3(0.0, 1.0, 0.06)
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.no_depth_test = true
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	avatar.add_child(sprite)


func _has_match_winner() -> bool:
	var leader: int = max(_score_player, _score_ai)
	var gap: int = abs(_score_player - _score_ai)
	if leader < _points_to_win:
		return false
	return gap >= 2 if _win_by_two else true


func _set_state(next_state: String) -> void:
	_state = next_state


func _emit_status(message: String) -> void:
	var text := "Motion Sports Tennis\nPose FPS %.1f | Last %s | Score P1 %d - AI %d | State %s\nFirst to %d%s | Aim %.2f\n%s\nSpace serve | F/B swing | A/D aim" % [
		_last_pose_fps,
		_last_gesture,
		_score_player,
		_score_ai,
		_state,
		_points_to_win,
		" win by 2" if _win_by_two else "",
		_aim,
		message,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)
