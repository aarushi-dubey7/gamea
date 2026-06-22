extends RefCounted

const GAME_TENNIS := "tennis"
const GAME_VOLLEYBALL := "volleyball"

const SUITS := [
	{
		"id": "tennis_male",
		"game": GAME_TENNIS,
		"label": "Tennis White",
		"avatar_path": "res://assets/character_suits/tennis/tennis_male_avatar.png",
		"source_path": "res://assets/character_suits/tennis/tennis_male_sprite.png",
		"uniform": Color(0.94, 0.9, 0.76),
		"accent": Color(0.0, 0.62, 0.58),
	},
	{
		"id": "tennis_female",
		"game": GAME_TENNIS,
		"label": "Tennis Dress",
		"avatar_path": "res://assets/character_suits/tennis/tennis_female_avatar.png",
		"source_path": "res://assets/character_suits/tennis/tennis_female_sprite.png",
		"uniform": Color(0.96, 0.92, 0.78),
		"accent": Color(0.0, 0.58, 0.54),
	},
	{
		"id": "volleyball_female",
		"game": GAME_VOLLEYBALL,
		"label": "Volley Purple",
		"avatar_path": "res://assets/character_suits/volleyball/volleyball_female_avatar.png",
		"source_path": "res://assets/character_suits/volleyball/volleyball_female_sprite.png",
		"uniform": Color(0.56, 0.13, 0.54),
		"accent": Color(0.0, 0.72, 0.76),
	},
	{
		"id": "volleyball_male",
		"game": GAME_VOLLEYBALL,
		"label": "Volley Blue",
		"avatar_path": "res://assets/character_suits/volleyball/volleyball_male_avatar.png",
		"source_path": "res://assets/character_suits/volleyball/volleyball_male_sprite.png",
		"uniform": Color(0.05, 0.28, 0.78),
		"accent": Color(0.96, 0.76, 0.1),
	},
]


static func get_suits(game_id: String) -> Array:
	var filtered := []
	for suit in SUITS:
		if str(suit.get("game", "")) == game_id:
			filtered.append(suit)
	return filtered


static func get_default_suit(game_id: String) -> Dictionary:
	var suits := get_suits(game_id)
	if suits.is_empty():
		return {}
	return suits[0]
