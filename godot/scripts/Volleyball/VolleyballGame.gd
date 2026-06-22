extends Node3D
class_name VolleyballGame

signal status_changed(status: String)

const VolleyballBallScene := preload("res://scripts/Tennis/TennisBall.gd")

enum State {
	SERVE_READY,
	RALLY,
	TEAM_TOUCH_1,
	TEAM_TOUCH_2,
	TEAM_TOUCH_3,
	POINT_ENDED,
	MATCH_ENDED,
}

const COURT_LENGTH := 16.0
const COURT_WIDTH := 8.0
const NET_HEIGHT := 2.2
const NET_Z := 0.0
const TEAM_A := "team_a"
const TEAM_B := "team_b"
const ASSIGNMENT_SINGLE_PLAYER := "single_player_player_plus_ai"
const ASSIGNMENT_TWO_HUMANS_SAME_TEAM := "two_humans_same_team"
const VOLLEYBALL_GESTURES := ["serve", "bump", "set", "spike", "block"]
const BALL_READY_HEIGHT := 1.35
const TEAM_A_SERVE_POSITION := Vector3(0.0, BALL_READY_HEIGHT, 6.25)
const TEAM_B_SERVE_POSITION := Vector3(0.0, BALL_READY_HEIGHT, -6.25)
const COLOR_SAND := Color(0.78, 0.62, 0.36)
const COLOR_LINE := Color(0.94, 0.96, 0.9)
const COLOR_NET := Color(0.08, 0.1, 0.14, 0.72)
const COLOR_TEAM_A := Color(0.18, 0.48, 0.95)
const COLOR_TEAM_B := Color(0.95, 0.24, 0.18)
const COLOR_SKIN := Color(1.0, 0.78, 0.5)
const COLOR_BALL := Color(0.95, 0.92, 0.78)

@export var build_preview_on_ready := true

var enabled := true
var state := State.SERVE_READY
var serving_team := TEAM_A
var active_team := TEAM_A
var team_touch_count := 0
var team_a_score := 0
var team_b_score := 0
var teams := {}

var _status_label: Label
var _ball: MeshInstance3D
var _ball_body: RigidBody3D
var _points_to_win := 7
var _win_by_two := false
var _human_players := 1
var _humans_same_team := true
var _aim_player_one := 0.0
var _aim_player_two := 0.0
var _last_pose_fps := 0.0
var _last_gesture := "none"
var _last_actor := "none"
var _last_hit_team := TEAM_A
var _last_ball_z := TEAM_A_SERVE_POSITION.z
var _point_reset_seconds := 0.0
var _ai_action_timer := -1.0
var _player_markers: Array[Node] = []


func _ready() -> void:
	configure_teams(1)
	if build_preview_on_ready:
		_build_court()
		_build_ball()
	_reset_point("Volleyball 2v2 ready")


func start_placeholder() -> void:
	enabled = true
	_emit_status("Volleyball 2v2 placeholder ready")


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status("Ready")


func apply_settings(settings: Dictionary) -> void:
	var scoring: Dictionary = settings.get("scoring", {})
	_points_to_win = int(scoring.get("points_to_win", 7))
	_win_by_two = bool(scoring.get("win_by_two", false))

	var multiplayer: Dictionary = settings.get("multiplayer", {})
	_human_players = 2 if bool(multiplayer.get("two_player", false)) else 1
	_humans_same_team = bool(multiplayer.get("same_team_volleyball", true))
	configure_teams(_human_players, _humans_same_team)
	if _player_markers.size() > 0:
		_rebuild_player_markers()
	_emit_status("Settings loaded")


func configure_teams(human_players: int, humans_same_team := true) -> void:
	var mode := ASSIGNMENT_SINGLE_PLAYER
	var team_a_slots := []

	if human_players >= 2 and humans_same_team:
		mode = ASSIGNMENT_TWO_HUMANS_SAME_TEAM
		team_a_slots = [
			_make_slot("human_1", "human", true, Vector3(-1.8, 0.7, 5.2)),
			_make_slot("human_2", "human", true, Vector3(1.8, 0.7, 5.2)),
		]
	else:
		team_a_slots = [
			_make_slot("human_1", "human", true, Vector3(-1.8, 0.7, 5.2)),
			_make_slot("ai_teammate", "ai_teammate", false, Vector3(1.8, 0.7, 5.2)),
		]

	var team_b_slots := [
		_make_slot("ai_opponent_1", "ai_opponent", false, Vector3(-1.8, 0.7, -5.2)),
		_make_slot("ai_opponent_2", "ai_opponent", false, Vector3(1.8, 0.7, -5.2)),
	]
	teams = {
		"mode": mode,
		TEAM_A: team_a_slots,
		TEAM_B: team_b_slots,
	}


func handle_pose_connection_status(status: String) -> void:
	_emit_status("Pose server: %s" % status)


func handle_debug_pose_event(event: Dictionary) -> void:
	_last_pose_fps = float(event.get("fps", 0.0))
	_emit_status("Debug pose")


func handle_gesture_event(event: Dictionary) -> void:
	var gesture := str(event.get("gesture", ""))
	if not VOLLEYBALL_GESTURES.has(gesture):
		return
	if float(event.get("confidence", 1.0)) < 0.55:
		_emit_status("Gesture ignored: low confidence")
		return

	var actor_team := _team_from_event(event)
	_last_gesture = gesture
	_last_actor = str(event.get("player_id", event.get("player", "pose")))
	match gesture:
		"serve":
			if state == State.SERVE_READY:
				_serve(actor_team, float(event.get("power", 0.7)), float(event.get("direction", 0.0)))
			else:
				_emit_status("Serve ignored outside serve_ready")
		"bump", "set", "spike", "block":
			_record_team_touch(actor_team, gesture, event)


func end_point(winning_team: String, reason := "Point ended") -> void:
	if state == State.MATCH_ENDED:
		return
	if winning_team == TEAM_A:
		team_a_score += 1
	else:
		team_b_score += 1
	serving_team = winning_team
	active_team = winning_team
	team_touch_count = 0
	_stop_ball_at(_serve_position(serving_team))
	if _has_match_winner():
		_set_state(State.MATCH_ENDED, "%s. Match to %s" % [reason, _team_label(winning_team)])
		return
	_point_reset_seconds = 1.2
	_set_state(State.POINT_ENDED, "%s. Point to %s" % [reason, _team_label(winning_team)])


func reset_for_next_serve() -> void:
	_reset_point("Next serve: %s" % _team_label(serving_team))


func _physics_process(delta: float) -> void:
	if not enabled:
		return
	_update_keyboard_input()
	_update_point_timer(delta)
	_update_ball_state()
	_update_ai(delta)


func _record_team_touch(team_id: String, gesture: String, event: Dictionary) -> void:
	if state == State.SERVE_READY or state == State.POINT_ENDED:
		_emit_status("%s ignored outside rally" % gesture.capitalize())
		return
	if state == State.MATCH_ENDED:
		_emit_status("Match already ended")
		return

	if team_id != active_team:
		active_team = team_id
		team_touch_count = 0

	team_touch_count += 1
	if team_touch_count > 3:
		end_point(_opposing_team(active_team), "Four-touch fault by %s" % _team_label(active_team))
		return

	_last_hit_team = team_id
	_launch_for_touch(team_id, gesture, event)
	_ai_action_timer = -1.0

	match team_touch_count:
		1:
			_set_state(State.TEAM_TOUCH_1, "Touch 1: %s" % gesture)
		2:
			_set_state(State.TEAM_TOUCH_2, "Touch 2: %s" % gesture)
		3:
			_set_state(State.TEAM_TOUCH_3, "Touch 3: %s" % gesture)


func _update_keyboard_input() -> void:
	if Input.is_action_pressed("aim_left"):
		_aim_player_one = max(_aim_player_one - 0.025, -1.0)
	if Input.is_action_pressed("aim_right"):
		_aim_player_one = min(_aim_player_one + 0.025, 1.0)
	if Input.is_action_pressed("volleyball_p2_aim_left"):
		_aim_player_two = max(_aim_player_two - 0.025, -1.0)
	if Input.is_action_pressed("volleyball_p2_aim_right"):
		_aim_player_two = min(_aim_player_two + 0.025, 1.0)

	if Input.is_action_just_pressed("serve"):
		handle_gesture_event(_keyboard_event("serve", 1, _aim_player_one, 0.72))
	if Input.is_action_just_pressed("volleyball_bump"):
		handle_gesture_event(_keyboard_event("bump", 1, _aim_player_one, 0.68))
	if Input.is_action_just_pressed("volleyball_set"):
		handle_gesture_event(_keyboard_event("set", 1, _aim_player_one, 0.58))
	if Input.is_action_just_pressed("volleyball_spike"):
		handle_gesture_event(_keyboard_event("spike", 1, _aim_player_one, 0.86))
	if Input.is_action_just_pressed("volleyball_block"):
		handle_gesture_event(_keyboard_event("block", 1, _aim_player_one, 0.62))

	if Input.is_action_just_pressed("volleyball_p2_serve"):
		handle_gesture_event(_keyboard_event("serve", 2, _aim_player_two, 0.72))
	if Input.is_action_just_pressed("volleyball_p2_bump"):
		handle_gesture_event(_keyboard_event("bump", 2, _aim_player_two, 0.68))
	if Input.is_action_just_pressed("volleyball_p2_set"):
		handle_gesture_event(_keyboard_event("set", 2, _aim_player_two, 0.58))
	if Input.is_action_just_pressed("volleyball_p2_spike"):
		handle_gesture_event(_keyboard_event("spike", 2, _aim_player_two, 0.86))
	if Input.is_action_just_pressed("volleyball_p2_block"):
		handle_gesture_event(_keyboard_event("block", 2, _aim_player_two, 0.62))


func _update_point_timer(delta: float) -> void:
	if state != State.POINT_ENDED:
		return
	_point_reset_seconds -= delta
	if _point_reset_seconds <= 0.0:
		reset_for_next_serve()


func _update_ball_state() -> void:
	if not _is_rally_state() or _ball_body == null:
		return

	var position := _ball_body.global_position
	if abs(position.x) > COURT_WIDTH * 0.62 or abs(position.z) > COURT_LENGTH * 0.62:
		end_point(_opposing_team(_last_hit_team), "Ball out by %s" % _team_label(_last_hit_team))
		return

	if position.y <= 0.33 and _ball_body.linear_velocity.y <= 0.0:
		end_point(_opposing_team(_team_for_side(position.z)), "Ball down on %s side" % _team_label(_team_for_side(position.z)))
		return

	if _last_ball_z > 0.0 and position.z <= 0.0:
		_on_ball_crossed_net(TEAM_B)
	elif _last_ball_z < 0.0 and position.z >= 0.0:
		_on_ball_crossed_net(TEAM_A)
	_last_ball_z = position.z


func _update_ai(delta: float) -> void:
	if not _is_rally_state() or _ball_body == null:
		return

	var ball_side := _team_for_side(_ball_body.global_position.z)
	var ai_can_act := active_team == TEAM_B and ball_side == TEAM_B
	var teammate_can_act := _has_ai_teammate() and active_team == TEAM_A and ball_side == TEAM_A and team_touch_count > 0
	if not ai_can_act and not teammate_can_act:
		_ai_action_timer = -1.0
		return

	if _ai_action_timer < 0.0:
		_ai_action_timer = 0.38 if ai_can_act else 0.5
		return

	_ai_action_timer -= delta
	if _ai_action_timer > 0.0:
		return

	var acting_team := TEAM_B if ai_can_act else TEAM_A
	var gesture := "bump"
	if team_touch_count == 1:
		gesture = "set"
	elif team_touch_count >= 2:
		gesture = "spike"
	_last_actor = "ai_opponent" if acting_team == TEAM_B else "ai_teammate"
	_record_team_touch(acting_team, gesture, {
		"gesture": gesture,
		"power": randf_range(0.62, 0.86),
		"direction": randf_range(-0.55, 0.55),
		"confidence": 1.0,
		"player_id": _last_actor,
	})


func _serve(team_id: String, power: float, direction: float) -> void:
	if team_id != serving_team:
		team_id = serving_team
	var serve_direction := _forward_for_team(team_id)
	var clamped_power: float = clamp(power, 0.25, 1.0)
	var clamped_direction: float = clamp(direction, -1.0, 1.0)
	team_touch_count = 0
	_last_hit_team = team_id
	active_team = _opposing_team(team_id)
	_last_ball_z = _serve_position(team_id).z
	_set_state(State.RALLY, "Serve by %s" % _team_label(team_id))
	_ball_body.reset_and_launch(
		_serve_position(team_id) + Vector3(clamped_direction * 0.5, 0.0, 0.0),
		Vector3(clamped_direction * 2.3, 5.6 + clamped_power * 1.1, serve_direction * (8.7 + clamped_power * 2.0))
	)


func _launch_for_touch(team_id: String, gesture: String, event: Dictionary) -> void:
	if _ball_body == null:
		return
	var direction: float = clamp(float(event.get("direction", 0.0)), -1.0, 1.0)
	var power: float = clamp(float(event.get("power", 0.7)), 0.25, 1.0)
	var forward := _forward_for_team(team_id)
	var velocity := Vector3.ZERO

	match gesture:
		"bump":
			velocity = Vector3(direction * 2.4, 6.2 + power, forward * 3.3)
		"set":
			velocity = Vector3(direction * 1.4, 7.2 + power, forward * 2.3)
		"spike":
			velocity = Vector3(direction * 4.2, 3.6 + power, forward * (9.0 + power * 3.5))
		"block":
			velocity = Vector3(direction * 2.0, 4.8 + power, forward * (6.5 + power * 2.0))

	if team_touch_count >= 3 and gesture != "spike":
		velocity.z = forward * (8.0 + power * 2.0)
		velocity.y = max(velocity.y, 5.1)

	_ball_body.launch(velocity)


func _build_court() -> void:
	_add_box("SandCourt", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3.ZERO, COLOR_SAND)
	_add_box("BoundaryNorth", Vector3(COURT_WIDTH, 0.04, 0.08), Vector3(0, 0.09, -COURT_LENGTH * 0.5), COLOR_LINE, false)
	_add_box("BoundarySouth", Vector3(COURT_WIDTH, 0.04, 0.08), Vector3(0, 0.09, COURT_LENGTH * 0.5), COLOR_LINE, false)
	_add_box("BoundaryWest", Vector3(0.08, 0.04, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.5, 0.1, 0), COLOR_LINE, false)
	_add_box("BoundaryEast", Vector3(0.08, 0.04, COURT_LENGTH), Vector3(COURT_WIDTH * 0.5, 0.1, 0), COLOR_LINE, false)
	_add_box("CenterLine", Vector3(COURT_WIDTH, 0.035, 0.06), Vector3(0, 0.12, NET_Z), COLOR_LINE, false)
	_add_box("AttackLineA", Vector3(COURT_WIDTH, 0.03, 0.06), Vector3(0, 0.13, 3.0), Color(0.9, 0.86, 0.64), false)
	_add_box("AttackLineB", Vector3(COURT_WIDTH, 0.03, 0.06), Vector3(0, 0.13, -3.0), Color(0.9, 0.86, 0.64), false)
	_add_box("Net", Vector3(COURT_WIDTH + 0.5, NET_HEIGHT, 0.08), Vector3(0, NET_HEIGHT * 0.5, NET_Z), COLOR_NET)
	_add_box("LeftPost", Vector3(0.12, NET_HEIGHT + 0.4, 0.12), Vector3(-COURT_WIDTH * 0.5 - 0.28, (NET_HEIGHT + 0.4) * 0.5, NET_Z), Color(0.16, 0.16, 0.18))
	_add_box("RightPost", Vector3(0.12, NET_HEIGHT + 0.4, 0.12), Vector3(COURT_WIDTH * 0.5 + 0.28, (NET_HEIGHT + 0.4) * 0.5, NET_Z), Color(0.16, 0.16, 0.18))
	_add_players()


func _add_players() -> void:
	for slot in teams.get(TEAM_A, []):
		_add_avatar(slot, COLOR_TEAM_A)
	for slot in teams.get(TEAM_B, []):
		_add_avatar(slot, COLOR_TEAM_B)


func _add_avatar(slot: Dictionary, color: Color) -> void:
	var avatar := Node3D.new()
	avatar.name = str(slot.get("id", "player"))
	avatar.position = slot.get("spawn", Vector3.ZERO)
	add_child(avatar)
	_player_markers.append(avatar)

	avatar.add_child(_mesh("Shadow", _cylinder_mesh(0.42, 0.025, 12), Vector3(0, -0.64, 0), _material(Color(0.03, 0.025, 0.02, 0.35))))
	avatar.add_child(_mesh("Body", _cylinder_mesh(0.34, 1.2, 6), Vector3(0, 0.0, 0), _material(color)))
	avatar.add_child(_mesh("Head", _sphere_mesh(0.23, 8, 4), Vector3(0, 0.78, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("LeftArm", _box_mesh(Vector3(0.16, 0.78, 0.16)), Vector3(-0.44, 0.04, 0), _material(COLOR_SKIN)))
	avatar.add_child(_mesh("RightArm", _box_mesh(Vector3(0.16, 0.78, 0.16)), Vector3(0.44, 0.04, 0), _material(COLOR_SKIN)))


func _rebuild_player_markers() -> void:
	for marker in _player_markers:
		if is_instance_valid(marker):
			if marker.get_parent() == self:
				remove_child(marker)
			marker.queue_free()
	_player_markers.clear()
	_add_players()


func _build_ball() -> void:
	_ball_body = VolleyballBallScene.new()
	_ball_body.name = "VolleyballBody"
	_ball_body.gravity_scale = 1.0
	_ball_body.physics_material_override = PhysicsMaterial.new()
	_ball_body.physics_material_override.bounce = 0.45
	_ball_body.physics_material_override.friction = 0.2
	_ball_body.ball_sleeping.connect(_on_ball_sleeping)

	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.24
	collision.shape = shape
	_ball_body.add_child(collision)

	_ball = MeshInstance3D.new()
	_ball.name = "VolleyballMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	sphere.radial_segments = 12
	sphere.rings = 6
	_ball.mesh = sphere
	_ball.material_override = _material(COLOR_BALL)
	_ball_body.add_child(_ball)
	add_child(_ball_body)


func _add_box(node_name: String, size: Vector3, position: Vector3, color: Color, collide := true) -> void:
	var body := StaticBody3D.new()
	body.name = "%sBody" % node_name
	body.position = position
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.bounce = 0.42
	body.physics_material_override.friction = 0.4

	if collide:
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


func _make_slot(id: String, role: String, human_controlled: bool, spawn: Vector3) -> Dictionary:
	return {
		"id": id,
		"role": role,
		"human_controlled": human_controlled,
		"spawn": spawn,
	}


func _keyboard_event(gesture: String, player_index: int, aim: float, power: float) -> Dictionary:
	return {
		"gesture": gesture,
		"power": power,
		"direction": aim,
		"confidence": 1.0,
		"player_index": player_index,
		"player_id": "human_%d" % player_index,
	}


func _team_from_event(event: Dictionary) -> String:
	var player_index := int(event.get("player_index", 1))
	if player_index == 2 and _human_players >= 2 and not _humans_same_team:
		return TEAM_B
	return TEAM_A


func _on_ball_crossed_net(receiving_team: String) -> void:
	if _last_hit_team == receiving_team:
		return
	active_team = receiving_team
	team_touch_count = 0
	_set_state(State.RALLY, "Ball crossed to %s" % _team_label(receiving_team))


func _on_ball_sleeping() -> void:
	if _is_rally_state():
		var side := _team_for_side(_ball_body.global_position.z)
		end_point(_opposing_team(side), "Ball down on %s side" % _team_label(side))


func _reset_point(message: String) -> void:
	team_touch_count = 0
	active_team = serving_team
	_last_hit_team = serving_team
	_ai_action_timer = -1.0
	_point_reset_seconds = 0.0
	_stop_ball_at(_serve_position(serving_team))
	_set_state(State.SERVE_READY, message)


func _stop_ball_at(position_value: Vector3) -> void:
	if _ball_body != null:
		_ball_body.stop_at(position_value)
		_last_ball_z = position_value.z


func _serve_position(team_id: String) -> Vector3:
	return TEAM_A_SERVE_POSITION if team_id == TEAM_A else TEAM_B_SERVE_POSITION


func _forward_for_team(team_id: String) -> float:
	return -1.0 if team_id == TEAM_A else 1.0


func _team_for_side(z_position: float) -> String:
	return TEAM_A if z_position >= 0.0 else TEAM_B


func _has_ai_teammate() -> bool:
	for slot in teams.get(TEAM_A, []):
		if str(slot.get("role", "")) == "ai_teammate":
			return true
	return false


func _is_rally_state() -> bool:
	return state == State.RALLY or state == State.TEAM_TOUCH_1 or state == State.TEAM_TOUCH_2 or state == State.TEAM_TOUCH_3


func _has_match_winner() -> bool:
	var leader: int = max(team_a_score, team_b_score)
	var gap: int = abs(team_a_score - team_b_score)
	if leader < _points_to_win:
		return false
	return gap >= 2 if _win_by_two else true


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


func _set_state(next_state: int, reason: String) -> void:
	state = next_state
	_emit_status(reason)


func _emit_status(message: String) -> void:
	var text := "Motion Sports Volleyball\n2v2 %s | Pose FPS %.1f\nTeam A %d - Team B %d | First to %d%s\nState: %s | Receiving: %s | touches: %d\nLast: %s by %s | P1 aim %.2f | P2 aim %.2f\n%s\nP1 Space serve, F bump, S set, E spike, Q block, A/D aim\nP2 Y serve, U bump, I set, O spike, P block, J/L aim" % [
		_assignment_label(),
		_last_pose_fps,
		team_a_score,
		team_b_score,
		_points_to_win,
		" win by 2" if _win_by_two else "",
		_state_name(state),
		_team_label(active_team),
		team_touch_count,
		_last_gesture,
		_last_actor,
		_aim_player_one,
		_aim_player_two,
		message,
	]
	if _status_label != null:
		_status_label.text = text
	status_changed.emit(text)


func _state_name(value: int) -> String:
	match value:
		State.SERVE_READY:
			return "serve_ready"
		State.RALLY:
			return "rally"
		State.TEAM_TOUCH_1:
			return "team_touch_1"
		State.TEAM_TOUCH_2:
			return "team_touch_2"
		State.TEAM_TOUCH_3:
			return "team_touch_3"
		State.POINT_ENDED:
			return "point_ended"
		State.MATCH_ENDED:
			return "match_ended"
	return "unknown"


func _assignment_label() -> String:
	if teams.get("mode", ASSIGNMENT_SINGLE_PLAYER) == ASSIGNMENT_TWO_HUMANS_SAME_TEAM:
		return "two humans same team vs AI pair"
	return "single player plus AI teammate vs AI pair"


func _team_label(team_id: String) -> String:
	return "Team A" if team_id == TEAM_A else "Team B"


func _opposing_team(team_id: String) -> String:
	return TEAM_B if team_id == TEAM_A else TEAM_A


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
