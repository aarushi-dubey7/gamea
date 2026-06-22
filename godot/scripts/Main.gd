extends Node3D

const VolleyballGameScript := preload("res://scripts/Volleyball/VolleyballGame.gd")

@onready var pose_client: Node = $PoseClient
@onready var game_config: Node = $GameConfig
@onready var split_screen_manager: Node = $SplitScreenManager
@onready var tennis_game: Node = $TennisGame
@onready var status_label: Label = $HUD/StatusLabel
@onready var player_one_camera: Camera3D = $Camera3D
@onready var player_two_camera: Camera3D = $PlayerTwoCamera3D

var _active_game: Node
var _volleyball_game: Node


func _ready() -> void:
	pose_client.gesture_received.connect(_on_gesture_received)
	pose_client.debug_pose_received.connect(_on_debug_pose_received)
	pose_client.connection_changed.connect(_on_connection_changed)
	_configure_active_game()
	_frame_preview_cameras()
	split_screen_manager.configure_from_settings(player_one_camera, player_two_camera, game_config.settings)
	_on_connection_changed("connecting")


func _configure_active_game() -> void:
	var sports: Dictionary = game_config.settings.get("sports", {})
	var active_sport := str(sports.get("default", "tennis")).to_lower()
	if active_sport == "volleyball":
		_volleyball_game = VolleyballGameScript.new()
		_volleyball_game.name = "VolleyballGame"
		_volleyball_game.build_preview_on_ready = false
		add_child(_volleyball_game)
		var multiplayer: Dictionary = game_config.settings.get("multiplayer", {})
		_volleyball_game.configure_teams(2 if bool(multiplayer.get("two_player", false)) else 1, bool(multiplayer.get("same_team_volleyball", true)))
		_volleyball_game.build_preview()
		_volleyball_game.status_changed.connect(_on_game_status_changed)
		_volleyball_game.set_status_label(status_label)
		tennis_game.visible = false
		tennis_game.process_mode = Node.PROCESS_MODE_DISABLED
		_active_game = _volleyball_game
	else:
		tennis_game.status_changed.connect(_on_game_status_changed)
		tennis_game.set_status_label(status_label)
		tennis_game.apply_settings(game_config.settings)
		_active_game = tennis_game


func _on_gesture_received(event: Dictionary) -> void:
	if _active_game != null and _active_game.has_method("handle_gesture_event"):
		_active_game.handle_gesture_event(event)


func _frame_preview_cameras() -> void:
	var target := Vector3.ZERO
	player_one_camera.look_at(target, Vector3.UP)
	player_two_camera.look_at(target, Vector3.UP)


func _on_connection_changed(status: String) -> void:
	if _active_game != null and _active_game.has_method("handle_pose_connection_status"):
		_active_game.handle_pose_connection_status(status)
	elif status_label != null:
		status_label.text = "Pose server: %s" % status


func _on_game_status_changed(status: String) -> void:
	status_label.text = status


func _on_debug_pose_received(event: Dictionary) -> void:
	if _active_game != null and _active_game.has_method("handle_debug_pose_event"):
		_active_game.handle_debug_pose_event(event)
