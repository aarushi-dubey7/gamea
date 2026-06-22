extends Node
class_name GameConfig

const AvatarCatalog := preload("res://scripts/Shared/AvatarCatalog.gd")
const CONFIG_PATH := "res://../config/game_settings.json"

var settings: Dictionary = {}
var runtime_selection: Dictionary = {}


func _ready() -> void:
	settings = load_settings()
	runtime_selection = {
		"sport": str(settings.get("sports", {}).get("default", "tennis")),
		"players": 1 if bool(settings.get("multiplayer", {}).get("single_player_vs_ai", true)) else 2,
		"vertical_split_screen": false,
		"avatar_id": _default_avatar_id(),
	}


func set_runtime_selection(sport: String, players: int, vertical_split_screen: bool, avatar_id := "") -> Dictionary:
	runtime_selection = {
		"sport": sport,
		"players": players,
		"vertical_split_screen": vertical_split_screen,
		"avatar_id": AvatarCatalog.resolve_avatar_id(avatar_id if avatar_id != "" else _default_avatar_id()),
	}
	return get_effective_settings()


func get_effective_settings() -> Dictionary:
	var effective := settings.duplicate(true)
	var multiplayer: Dictionary = effective.get("multiplayer", {})
	multiplayer["single_player_vs_ai"] = int(runtime_selection.get("players", 1)) == 1
	multiplayer["two_player"] = int(runtime_selection.get("players", 1)) == 2
	multiplayer["split_screen"] = "vertical" if bool(runtime_selection.get("vertical_split_screen", false)) else "single"
	effective["multiplayer"] = multiplayer
	effective["selected_sport"] = str(runtime_selection.get("sport", "tennis"))
	var avatar_id := str(runtime_selection.get("avatar_id", _default_avatar_id()))
	effective["selected_avatar_id"] = avatar_id
	effective["selected_avatar"] = AvatarCatalog.get_avatar(avatar_id)
	return effective


func _default_avatar_id() -> String:
	var player: Dictionary = settings.get("player", {})
	return AvatarCatalog.resolve_avatar_id(str(player.get("avatar_id", AvatarCatalog.default_avatar_id())))


static func load_settings() -> Dictionary:
	var defaults := {
		"sports": {"enabled": ["tennis", "volleyball"], "default": "tennis"},
		"player": {
			"expected_posture": "standing",
			"allow_seated": true,
			"dominant_hand": "right",
			"avatar_id": AvatarCatalog.default_avatar_id(),
		},
		"scoring": {"mode": "arcade", "points_to_win": 7, "win_by_two": false},
		"camera": {
			"selection": "user_select",
			"default_index": 0,
			"stream_debug_pose_to_godot": true,
			"debug_pose_hz": 8,
		},
		"multiplayer": {
			"single_player_vs_ai": true,
			"two_player": false,
			"split_screen": "vertical",
			"same_team_volleyball": true,
		},
		"volleyball": {
			"format": "2v2",
			"single_player_team": "player_plus_ai_teammate",
			"two_player_team": "players_same_team",
		},
		"visual_style": "low_poly_arcade",
		"physics": {"godot_builtin_physics": true, "intent_based_hits": true},
	}
	if not FileAccess.file_exists(CONFIG_PATH):
		return defaults

	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return defaults

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return defaults
	return parsed as Dictionary
