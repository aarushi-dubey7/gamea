extends Node3D

@onready var pose_client: Node = $PoseClient
@onready var game_config: Node = $GameConfig
@onready var split_screen_manager: Node = $SplitScreenManager
@onready var tennis_game: Node = $TennisGame
@onready var status_label: Label = $HUD/StatusLabel
@onready var player_one_camera: Camera3D = $Camera3D
@onready var player_two_camera: Camera3D = $PlayerTwoCamera3D


func _ready() -> void:
	pose_client.gesture_received.connect(tennis_game.handle_gesture_event)
	pose_client.debug_pose_received.connect(_on_debug_pose_received)
	pose_client.connection_changed.connect(_on_connection_changed)
	tennis_game.status_changed.connect(_on_game_status_changed)
	tennis_game.set_status_label(status_label)
	tennis_game.apply_settings(game_config.settings)
	var multiplayer: Dictionary = game_config.settings.get("multiplayer", {})
	var split_enabled := bool(multiplayer.get("two_player", false)) and str(multiplayer.get("split_screen", "")) == "vertical"
	split_screen_manager.configure(player_one_camera, player_two_camera, split_enabled)
	_on_connection_changed("connecting")


func _on_connection_changed(status: String) -> void:
	tennis_game.handle_pose_connection_status(status)


func _on_game_status_changed(status: String) -> void:
	status_label.text = status


func _on_debug_pose_received(event: Dictionary) -> void:
	tennis_game.handle_debug_pose_event(event)
