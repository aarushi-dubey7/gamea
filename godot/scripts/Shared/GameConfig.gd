extends Node
class_name GameConfig

const CONFIG_PATH := "res://../config/game_settings.json"

var settings: Dictionary = {}


func _ready() -> void:
	settings = load_settings()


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

