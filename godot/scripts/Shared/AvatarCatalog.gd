extends RefCounted

const CONFIG_PATH := "res://../config/avatar_options.json"
const DEFAULT_AVATAR_ID := "ace"

const FALLBACK_CONFIG := {
	"default": DEFAULT_AVATAR_ID,
	"avatars": [
		{
			"id": "ace",
			"name": "Ace",
			"uniform_color": "#1E78F2",
			"accent_color": "#0B2C59",
			"skin_color": "#FFD0A3",
			"hair_color": "#1A2230",
			"shoe_color": "#F1F3E8",
			"headwear": "headband",
			"height_scale": 1.0
		}
	]
}

static var _cached_config: Dictionary = {}


static func all() -> Array:
	var avatars: Array = _config().get("avatars", [])
	return avatars.duplicate(true)


static func default_avatar_id() -> String:
	return str(_config().get("default", DEFAULT_AVATAR_ID))


static func resolve_avatar_id(avatar_id: String) -> String:
	return str(get_avatar(avatar_id).get("id", default_avatar_id()))


static func get_avatar(avatar_id: String) -> Dictionary:
	var normalized_id := avatar_id.strip_edges()
	for avatar in all():
		if typeof(avatar) == TYPE_DICTIONARY:
			var avatar_config := avatar as Dictionary
			if str(avatar_config.get("id", "")) == normalized_id:
				return avatar_config.duplicate(true)
	return _fallback_avatar()


static func avatar_name(avatar: Dictionary) -> String:
	return str(avatar.get("name", avatar.get("id", "Player")))


static func _config() -> Dictionary:
	if not _cached_config.is_empty():
		return _cached_config

	_cached_config = FALLBACK_CONFIG.duplicate(true)
	if not FileAccess.file_exists(CONFIG_PATH):
		return _cached_config

	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return _cached_config

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return _cached_config

	var parsed_config := parsed as Dictionary
	if typeof(parsed_config.get("avatars", [])) != TYPE_ARRAY:
		return _cached_config

	var normalized_avatars := []
	for avatar in parsed_config.get("avatars", []):
		if typeof(avatar) == TYPE_DICTIONARY:
			var avatar_config := avatar as Dictionary
			if str(avatar_config.get("id", "")) != "":
				normalized_avatars.append(avatar_config.duplicate(true))

	if normalized_avatars.is_empty():
		return _cached_config

	_cached_config = {
		"default": str(parsed_config.get("default", normalized_avatars[0].get("id", DEFAULT_AVATAR_ID))),
		"avatars": normalized_avatars,
	}
	return _cached_config


static func _fallback_avatar() -> Dictionary:
	var fallback_id := default_avatar_id()
	for avatar in all():
		if typeof(avatar) == TYPE_DICTIONARY:
			var avatar_config := avatar as Dictionary
			if str(avatar_config.get("id", "")) == fallback_id:
				return avatar_config.duplicate(true)
	var avatars := all()
	if not avatars.is_empty() and typeof(avatars[0]) == TYPE_DICTIONARY:
		return (avatars[0] as Dictionary).duplicate(true)
	return FALLBACK_CONFIG["avatars"][0].duplicate(true)
