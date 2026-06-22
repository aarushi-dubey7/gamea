extends Node3D
class_name VolleyballGame

const PrimitiveAvatarFactory := preload("res://assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd")
const KENNEY_VOLLEYBALL_PATH := "res://assets/kenney/sports_pack/ball_volley1.png"

signal status_changed(status: String)

enum State {
	SERVE_READY,
	RALLY,
	TEAM_TOUCH_1,
	TEAM_TOUCH_2,
	TEAM_TOUCH_3,
	POINT_ENDED,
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
const WIP_LABEL := "Preview: serve/rally/score works; advanced 2v2 actions are WIP"
const KEYBOARD_BINDINGS := [
	["serve", "serve", 1, 0.7],
	["volleyball_bump", "bump", 1, 0.7],
	["forehand", "bump", 1, 0.7],
	["volleyball_set", "set", 1, 0.65],
	["volleyball_spike", "spike", 1, 0.85],
	["volleyball_block", "block", 1, 0.75],
	["serve_p2", "serve", 2, 0.7],
	["forehand_p2", "bump", 2, 0.7],
	["backhand_p2", "set", 2, 0.65],
]
const TEAM_SIDE := {
	TEAM_A: 1.0,
	TEAM_B: -1.0,
}
const AI_CONTACT_DELAY := 0.65
const POINT_RESET_DELAY := 1.2
const BALL_FLIGHT_TIME := 0.9
const MAX_RALLY_CROSSES := 8

@export var build_preview_on_ready := true

var enabled := false
var state := State.SERVE_READY
var serving_team := TEAM_A
var active_team := TEAM_A
var team_touch_count := 0
var team_a_score := 0
var team_b_score := 0
var teams := {}
var _status_label: Label
var _last_gesture := "none"
var _last_player_id := 1
var _last_motion_summary := "no phone motion yet"
var _ball_marker: MeshInstance3D
var _ball_start := Vector3.ZERO
var _ball_target := Vector3.ZERO
var _ball_progress := 1.0
var _ball_flight_time := BALL_FLIGHT_TIME
var _ball_target_team := TEAM_B
var _ball_last_team := TEAM_A
var _ball_in_flight := false
var _ai_timer := -1.0
var _point_reset_timer := -1.0
var _rally_crosses := 0
var _selected_avatar := {}
var _preview_built := false


func _ready() -> void:
	if teams.is_empty():
		configure_teams(1)
	if build_preview_on_ready:
		build_preview()
	else:
		_set_state(State.SERVE_READY, "Volleyball preview ready")


func _process(delta: float) -> void:
	if _ball_in_flight:
		_update_ball_flight(delta)
	if _ai_timer >= 0.0:
		_ai_timer -= delta
		if _ai_timer <= 0.0:
			_ai_timer = -1.0
			_perform_ai_contact()
	if _point_reset_timer >= 0.0:
		_point_reset_timer -= delta
		if _point_reset_timer <= 0.0:
			_point_reset_timer = -1.0
			reset_for_next_serve()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	for binding in KEYBOARD_BINDINGS:
		var action := str(binding[0])
		if event.is_action_pressed(action):
			handle_gesture_event(_keyboard_event(str(binding[1]), int(binding[2]), float(binding[3])))
			get_viewport().set_input_as_handled()
			return


func build_preview() -> void:
	if teams.is_empty():
		configure_teams(1)
	if _preview_built:
		_emit_status("Volleyball preview already built")
		return

	_build_court()
	_preview_built = true
	_place_ball_for_serve()
	_set_state(State.SERVE_READY, "Volleyball preview ready")
	_schedule_ai_serve_if_needed()


func start_placeholder() -> void:
	enabled = true
	_emit_status("Volleyball preview ready")


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status("Ready")


func configure_avatar(avatar_config: Dictionary) -> void:
	_selected_avatar = avatar_config.duplicate(true)


func configure_teams(human_players: int, humans_same_team := true) -> void:
	var mode := ASSIGNMENT_SINGLE_PLAYER
	var team_a_slots := []
	var team_b_slots := []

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

	team_b_slots = [
		_make_slot("ai_opponent_1", "ai_opponent", false, Vector3(-1.8, 0.7, -5.2)),
		_make_slot("ai_opponent_2", "ai_opponent", false, Vector3(1.8, 0.7, -5.2)),
	]
	teams = {
		"mode": mode,
		TEAM_A: team_a_slots,
		TEAM_B: team_b_slots,
	}


func handle_gesture_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	var gesture := str(event.get("gesture", ""))
	if gesture == "forehand":
		gesture = "bump"
	elif gesture == "backhand":
		gesture = "set"
	if not VOLLEYBALL_GESTURES.has(gesture):
		return
	if float(event.get("confidence", 1.0)) < 0.55:
		_emit_status("Gesture ignored: low confidence")
		return

	_last_gesture = gesture
	_last_player_id = player_id
	match gesture:
		"serve":
			if state == State.SERVE_READY:
				if _team_has_human(serving_team):
					_start_serve(gesture)
				else:
					_emit_status("%s auto-serve queued" % _team_label(serving_team))
					_schedule_ai_serve_if_needed()
			else:
				_emit_status("Serve ignored outside serve_ready")
		"bump", "set", "spike":
			if _human_can_touch():
				_perform_contact(active_team, gesture, true)
			else:
				_emit_status("%s queued for %s" % [gesture.capitalize(), _team_label(active_team)])
		"block":
			if _human_can_block():
				_perform_block()
			else:
				_emit_status(_block_unavailable_reason())


func handle_motion_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	_last_player_id = player_id
	_last_motion_summary = "P%d a %.0f b %.0f g %.0f" % [
		player_id,
		float(event.get("alpha", 0.0)),
		float(event.get("beta", 0.0)),
		float(event.get("gamma", 0.0)),
	]
	_emit_status("Phone motion updated")


func handle_motion_connection_status(status: String) -> void:
	_emit_status("Motion input: %s" % status)


func end_point(winning_team: String) -> void:
	if winning_team == TEAM_A:
		team_a_score += 1
	else:
		team_b_score += 1
	serving_team = winning_team
	active_team = winning_team
	_ai_timer = -1.0
	_ball_in_flight = false
	_set_state(State.POINT_ENDED, "Point to %s" % _team_label(winning_team))
	_point_reset_timer = POINT_RESET_DELAY


func reset_for_next_serve() -> void:
	team_touch_count = 0
	_rally_crosses = 0
	_ai_timer = -1.0
	_ball_in_flight = false
	_place_ball_for_serve()
	_set_state(State.SERVE_READY, "Next serve: %s" % _team_label(serving_team))
	_schedule_ai_serve_if_needed()


func _record_team_touch(team_id: String, gesture: String) -> void:
	if state == State.SERVE_READY or state == State.POINT_ENDED:
		_emit_status("%s ignored outside rally" % gesture.capitalize())
		return

	if team_id != active_team:
		active_team = team_id
		team_touch_count = 0

	team_touch_count += 1
	if team_touch_count > 3:
		end_point(_opposing_team(active_team))
		return

	match team_touch_count:
		1:
			_set_state(State.TEAM_TOUCH_1, "Touch 1: %s" % gesture)
		2:
			_set_state(State.TEAM_TOUCH_2, "Touch 2: %s" % gesture)
		3:
			_set_state(State.TEAM_TOUCH_3, "Touch 3: %s" % gesture)


func _start_serve(gesture: String) -> void:
	_last_gesture = gesture
	active_team = serving_team
	team_touch_count = 0
	_rally_crosses = 0
	_set_state(State.RALLY, "Serve accepted")
	_launch_to_team(_opposing_team(serving_team), "Serve crosses the net")


func _perform_contact(team_id: String, gesture: String, human_controlled: bool) -> void:
	if _ball_in_flight:
		_ball_in_flight = false
	_last_gesture = gesture
	_record_team_touch(team_id, gesture)
	if state == State.POINT_ENDED:
		return

	if gesture == "spike" or team_touch_count >= 3:
		_launch_to_team(_opposing_team(team_id), "%s sends it over" % gesture.capitalize())
	else:
		_schedule_next_contact(human_controlled)


func _perform_block() -> void:
	if not _human_can_block():
		_emit_status(_block_unavailable_reason())
		return
	_last_gesture = "block"
	team_touch_count = 0
	_set_state(State.RALLY, "Block redirects the attack")
	_launch_to_team(_opposing_team(active_team), "Block sends it back")


func _schedule_next_contact(human_controlled := false) -> void:
	if _team_has_human(active_team) and human_controlled and team_touch_count < 2:
		_ai_timer = AI_CONTACT_DELAY
	elif not _team_has_human(active_team) or team_touch_count > 1:
		_ai_timer = AI_CONTACT_DELAY
	else:
		_ai_timer = AI_CONTACT_DELAY * 1.7


func _perform_ai_contact() -> void:
	if state == State.SERVE_READY:
		if not _team_has_human(serving_team):
			_start_serve("serve")
		return
	if state == State.POINT_ENDED or _ball_in_flight:
		return
	var gesture := _next_ai_gesture()
	_perform_contact(active_team, gesture, false)


func _next_ai_gesture() -> String:
	match team_touch_count:
		0:
			return "bump"
		1:
			return "set"
	return "spike"


func _launch_to_team(target_team: String, message: String) -> void:
	_ai_timer = -1.0
	_ball_last_team = active_team
	_ball_target_team = target_team
	_ball_start = _ball_marker.position if _ball_marker != null else _serve_position(active_team)
	_ball_target = _receive_position(target_team)
	_ball_progress = 0.0
	_ball_flight_time = BALL_FLIGHT_TIME
	_ball_in_flight = true
	_rally_crosses += 1
	_set_state(State.RALLY, message)


func _update_ball_flight(delta: float) -> void:
	_ball_progress = minf(_ball_progress + delta / _ball_flight_time, 1.0)
	var flat_position := _ball_start.lerp(_ball_target, _ball_progress)
	var arc_height := sin(_ball_progress * PI) * 2.4
	if _ball_marker != null:
		_ball_marker.position = flat_position + Vector3(0.0, arc_height, 0.0)
	if _ball_progress >= 1.0:
		_complete_ball_flight()


func _complete_ball_flight() -> void:
	_ball_in_flight = false
	active_team = _ball_target_team
	team_touch_count = 0
	if _rally_crosses >= MAX_RALLY_CROSSES:
		end_point(_ball_last_team)
		return
	if _team_has_human(active_team):
		_set_state(State.RALLY, "%s receive: bump, set, spike, or block" % _team_label(active_team))
		_ai_timer = AI_CONTACT_DELAY * 1.8
	else:
		_set_state(State.RALLY, "%s AI receive" % _team_label(active_team))
		_ai_timer = AI_CONTACT_DELAY


func _human_can_touch() -> bool:
	return state != State.SERVE_READY and state != State.POINT_ENDED and not _ball_in_flight and _team_has_human(active_team)


func _human_can_block() -> bool:
	return _human_can_touch()


func _block_unavailable_reason() -> String:
	if state == State.SERVE_READY:
		return "Block ignored: serve has not started"
	if state == State.POINT_ENDED:
		return "Block ignored: point has ended"
	if _ball_in_flight:
		return "Block ignored: wait for the receive window"
	if not _team_has_human(active_team):
		return "Block ignored: %s has the ball" % _team_label(active_team)
	return "Block ignored outside the receive window"


func _schedule_ai_serve_if_needed() -> void:
	if state == State.SERVE_READY and not _team_has_human(serving_team):
		_ai_timer = AI_CONTACT_DELAY


func _team_has_human(team_id: String) -> bool:
	for slot in teams.get(team_id, []):
		if bool(slot.get("human_controlled", false)):
			return true
	return false


func _place_ball_for_serve() -> void:
	if _ball_marker != null:
		_ball_marker.position = _serve_position(serving_team)


func _serve_position(team_id: String) -> Vector3:
	return Vector3(-1.2, 1.2, 6.2 * float(TEAM_SIDE[team_id]))


func _receive_position(team_id: String) -> Vector3:
	return Vector3(randf_range(-1.4, 1.4), 1.0, 3.8 * float(TEAM_SIDE[team_id]))


func _build_court() -> void:
	_add_box("BeachOuter", Vector3(COURT_WIDTH + 5.0, 0.05, COURT_LENGTH + 5.0), Vector3(0, -0.025, 0), Color(0.84, 0.7, 0.42))
	_add_box("SandCourt", Vector3(COURT_WIDTH, 0.08, COURT_LENGTH), Vector3.ZERO, Color(0.9, 0.76, 0.46))
	_add_box("BoundaryNorth", Vector3(COURT_WIDTH, 0.04, 0.08), Vector3(0, 0.09, -COURT_LENGTH * 0.5), Color.WHITE)
	_add_box("BoundarySouth", Vector3(COURT_WIDTH, 0.04, 0.08), Vector3(0, 0.09, COURT_LENGTH * 0.5), Color.WHITE)
	_add_box("BoundaryWest", Vector3(0.08, 0.04, COURT_LENGTH), Vector3(-COURT_WIDTH * 0.5, 0.1, 0), Color.WHITE)
	_add_box("BoundaryEast", Vector3(0.08, 0.04, COURT_LENGTH), Vector3(COURT_WIDTH * 0.5, 0.1, 0), Color.WHITE)
	_add_box("CenterLine", Vector3(COURT_WIDTH, 0.035, 0.06), Vector3(0, 0.12, NET_Z), Color(0.92, 0.92, 0.92))
	_add_box("Net", Vector3(COURT_WIDTH + 0.5, NET_HEIGHT, 0.08), Vector3(0, NET_HEIGHT * 0.5, NET_Z), Color(0.08, 0.1, 0.14, 0.42))
	_add_box("NetTopTape", Vector3(COURT_WIDTH + 0.65, 0.1, 0.12), Vector3(0, NET_HEIGHT + 0.02, NET_Z), Color(0.96, 0.96, 0.9))
	for x in [-3.2, -2.4, -1.6, -0.8, 0.0, 0.8, 1.6, 2.4, 3.2]:
		_add_box("NetCord%s" % str(x), Vector3(0.025, NET_HEIGHT - 0.16, 0.09), Vector3(x, NET_HEIGHT * 0.5, NET_Z), Color(0.96, 0.96, 0.9, 0.55))
	_add_box("LeftPost", Vector3(0.12, NET_HEIGHT + 0.4, 0.12), Vector3(-COURT_WIDTH * 0.5 - 0.28, (NET_HEIGHT + 0.4) * 0.5, NET_Z), Color(0.16, 0.16, 0.18))
	_add_box("RightPost", Vector3(0.12, NET_HEIGHT + 0.4, 0.12), Vector3(COURT_WIDTH * 0.5 + 0.28, (NET_HEIGHT + 0.4) * 0.5, NET_Z), Color(0.16, 0.16, 0.18))
	_add_players()
	_add_ball_marker()


func _add_players() -> void:
	for slot in teams.get(TEAM_A, []):
		_add_avatar(slot, Color(0.18, 0.48, 0.95))
	for slot in teams.get(TEAM_B, []):
		_add_avatar(slot, Color(0.95, 0.24, 0.18))


func _add_avatar(slot: Dictionary, color: Color) -> void:
	var slot_id := str(slot.get("id", "player"))
	var accent := Color(0.04, 0.18, 0.36) if color.b > color.r else Color(0.45, 0.08, 0.04)
	var spawn: Vector3 = slot.get("spawn", Vector3.ZERO)
	var facing := -1.0 if spawn.z > 0.0 else 1.0
	var avatar: Node3D
	if bool(slot.get("human_controlled", false)) and not _selected_avatar.is_empty():
		avatar = PrimitiveAvatarFactory.create_avatar_from_config(slot_id, _selected_avatar, color, accent, facing, "volleyball")
	else:
		avatar = PrimitiveAvatarFactory.create_avatar(slot_id, color, accent, facing, "volleyball")
	avatar.position = spawn - Vector3(0, 0.7, 0)
	add_child(avatar)


func _add_ball_marker() -> void:
	var ball := MeshInstance3D.new()
	ball.name = "VolleyballMarker"
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	ball.mesh = sphere
	ball.position = _serve_position(serving_team)
	ball.material_override = _textured_material(Color(0.95, 0.92, 0.78), KENNEY_VOLLEYBALL_PATH)
	add_child(ball)
	_ball_marker = ball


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


func _make_slot(id: String, role: String, human_controlled: bool, spawn: Vector3) -> Dictionary:
	return {
		"id": id,
		"role": role,
		"human_controlled": human_controlled,
		"spawn": spawn,
	}


func _keyboard_event(gesture: String, player_id: int, power: float) -> Dictionary:
	return {
		"type": "gesture",
		"sport": "volleyball",
		"player_id": player_id,
		"gesture": gesture,
		"phase": "completed",
		"hand": "both",
		"power": power,
		"direction": 0.0,
		"confidence": 1.0,
		"source": "keyboard",
	}


func _event_player_id(event: Dictionary) -> int:
	return clampi(int(event.get("player_id", 1)), 1, 2)


func _set_state(next_state: int, reason: String) -> void:
	state = next_state
	_emit_status(reason)


func _emit_status(message: String) -> void:
	var text := "Motion Sports Volleyball\n%s\n2v2 %s\nTeam A %d - Team B %d\nState: %s  touches: %d\nPhone motion %s\nLast gesture: P%d %s\n%s\nP1 Space/B/F/S/K/L | P2 U/I/O" % [
		WIP_LABEL,
		str(teams.get("mode", ASSIGNMENT_SINGLE_PLAYER)),
		team_a_score,
		team_b_score,
		_state_name(state),
		team_touch_count,
		_last_motion_summary,
		_last_player_id,
		_last_gesture,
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
	return "unknown"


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


func _textured_material(color: Color, texture_path: String) -> StandardMaterial3D:
	var material := _material(color)
	var image := Image.new()
	if FileAccess.file_exists(texture_path):
		var bytes := FileAccess.get_file_as_bytes(texture_path)
		if image.load_png_from_buffer(bytes) != OK:
			return material
		material.albedo_texture = ImageTexture.create_from_image(image)
	return material
