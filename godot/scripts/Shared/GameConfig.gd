extends Node
class_name GameConfig

const CONFIG_PATH := "res://../config/game_settings.json"

var settings: Dictionary = {}
var runtime_selection: Dictionary = {}


func _ready() -> void:
	settings = load_settings()
	runtime_selection = {
		"sport": str(settings.get("sports", {}).get("default", "tennis")),
		"players": 1 if bool(settings.get("multiplayer", {}).get("single_player_vs_ai", true)) else 2,
		"vertical_split_screen": false,
	}


func set_runtime_selection(sport: String, players: int, vertical_split_screen: bool) -> Dictionary:
	runtime_selection = {
		"sport": sport,
		"players": players,
		"vertical_split_screen": vertical_split_screen,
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
	return effective


static func load_settings() -> Dictionary:
	var defaults := {
		"sports": {"enabled": ["tennis", "volleyball"], "default": "tennis"},
		"scoring": {"mode": "arcade", "points_to_win": 7, "win_by_two": false},
		"multiplayer": {"two_player": true, "split_screen": "vertical"},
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
