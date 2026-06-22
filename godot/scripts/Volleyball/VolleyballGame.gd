extends Node3D
class_name VolleyballGame

const PrimitiveAvatarFactory := preload("res://assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd")
const CharacterSuitCatalog := preload("res://scripts/Shared/CharacterSuitCatalog.gd")
const CharacterSelectMenu := preload("res://scripts/Shared/CharacterSelectMenu.gd")
const KENNEY_VOLLEYBALL := preload("res://assets/kenney/sports_pack/ball_volley1.png")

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
var _player_avatar: Node3D
var _selected_suit := CharacterSuitCatalog.get_default_suit(CharacterSuitCatalog.GAME_VOLLEYBALL)
var _character_select_active := true


func _ready() -> void:
	configure_teams(1)
	if build_preview_on_ready:
		_build_court()
	_set_state(State.SERVE_READY, "Volleyball 2v2 scaffold ready")
	call_deferred("_open_character_select")

func start_placeholder() -> void:
	enabled = true
	_emit_status("Volleyball 2v2 placeholder ready")


func set_status_label(label: Label) -> void:
	_status_label = label
	_emit_status("Ready")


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
	if _character_select_active:
		_emit_status("Choose a volleyball suit to start")
		return
	var gesture := str(event.get("gesture", ""))
	if not VOLLEYBALL_GESTURES.has(gesture):
		return
	if float(event.get("confidence", 1.0)) < 0.55:
		_emit_status("Gesture ignored: low confidence")
		return

	_last_gesture = gesture
	match gesture:
		"serve":
			if state == State.SERVE_READY:
				active_team = serving_team
				team_touch_count = 0
				_set_state(State.RALLY, "Serve accepted")
			else:
				_emit_status("Serve ignored outside serve_ready")
		"bump", "set", "spike":
			_record_team_touch(active_team, gesture)
		"block":
			_set_state(State.RALLY, "Block placeholder")


func end_point(winning_team: String) -> void:
	if winning_team == TEAM_A:
		team_a_score += 1
	else:
		team_b_score += 1
	serving_team = winning_team
	active_team = winning_team
	_set_state(State.POINT_ENDED, "Point to %s" % _team_label(winning_team))


func reset_for_next_serve() -> void:
	team_touch_count = 0
	_set_state(State.SERVE_READY, "Next serve: %s" % _team_label(serving_team))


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
	if slot_id == "human_1" and not _selected_suit.is_empty():
		color = _selected_suit.get("uniform", color)
		accent = _selected_suit.get("accent", accent)
	var facing := -1.0 if slot.get("spawn", Vector3.ZERO).z > 0.0 else 1.0
	var avatar: Node3D = PrimitiveAvatarFactory.create_avatar(slot_id, color, accent, facing, "volleyball")
	avatar.position = slot.get("spawn", Vector3.ZERO) - Vector3(0, 0.7, 0)
	add_child(avatar)
	if slot_id == "human_1":
		_player_avatar = avatar
		_attach_suit_sprite(_player_avatar, _selected_suit)


func _add_ball_marker() -> void:
	var ball := MeshInstance3D.new()
	ball.name = "VolleyballMarker"
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	ball.mesh = sphere
	ball.position = Vector3(0.0, 1.2, 4.0)
	ball.material_override = _textured_material(Color(0.95, 0.92, 0.78), KENNEY_VOLLEYBALL)
	add_child(ball)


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


func _set_state(next_state: int, reason: String) -> void:
	state = next_state
	_emit_status(reason)


func _emit_status(message: String) -> void:
	var text := "Motion Sports Volleyball\n2v2 %s\nTeam A %d - Team B %d\nState: %s  touches: %d\nLast gesture: %s\n%s" % [
		str(teams.get("mode", ASSIGNMENT_SINGLE_PLAYER)),
		team_a_score,
		team_b_score,
		_state_name(state),
		team_touch_count,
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


func _textured_material(color: Color, texture: Texture2D) -> StandardMaterial3D:
	var material := _material(color)
	material.albedo_texture = texture
	return material


func _open_character_select() -> void:
	var menu := CharacterSelectMenu.new()
	menu.name = "VolleyballCharacterSelect"
	menu.suit_selected.connect(_on_suit_selected)
	add_child(menu)
	menu.open_for_game(CharacterSuitCatalog.GAME_VOLLEYBALL, str(_selected_suit.get("id", "")))
	_emit_status("Choose a volleyball suit to start")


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
