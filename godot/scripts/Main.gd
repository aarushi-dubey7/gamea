extends Node3D

@onready var pose_client: Node = $PoseClient
@onready var game_config: Node = $GameConfig
@onready var split_screen_manager: Node = $SplitScreenManager
@onready var tennis_game: Node = $TennisGame
@onready var status_label: Label = $HUD/StatusPanel/StatusLabel
@onready var player_one_camera: Camera3D = $Camera3D
@onready var player_two_camera: Camera3D = $PlayerTwoCamera3D
@onready var loading_layer: CanvasLayer = $LoadingLayer
@onready var loading_bar: ProgressBar = $LoadingLayer/LoadingContent/LoadingBar
@onready var loading_hint: Label = $LoadingLayer/LoadingContent/LoadingHint

var _loading_progress := 0.0


func _ready() -> void:
	status_label.add_theme_color_override("font_color", Color(0.96, 0.98, 0.9))
	status_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	status_label.add_theme_constant_override("shadow_offset_x", 1)
	status_label.add_theme_constant_override("shadow_offset_y", 1)
	_show_loading_step(8.0, "Loading match settings")
	pose_client.gesture_received.connect(tennis_game.handle_gesture_event)
	pose_client.debug_pose_received.connect(_on_debug_pose_received)
	pose_client.connection_changed.connect(_on_connection_changed)
	_show_loading_step(28.0, "Connecting motion input")
	tennis_game.status_changed.connect(_on_game_status_changed)
	tennis_game.set_status_label(status_label)
	tennis_game.apply_settings(game_config.settings)
	_show_loading_step(58.0, "Building courts")
	var multiplayer: Dictionary = game_config.settings.get("multiplayer", {})
	var split_enabled := bool(multiplayer.get("two_player", false)) and str(multiplayer.get("split_screen", "")) == "vertical"
	split_screen_manager.configure(player_one_camera, player_two_camera, split_enabled)
	_show_loading_step(86.0, "Preparing rally")
	_on_connection_changed("connecting")
	_finish_loading()


func _show_loading_step(progress: float, hint: String) -> void:
	_loading_progress = max(_loading_progress, progress)
	if loading_bar != null:
		loading_bar.value = _loading_progress
	if loading_hint != null:
		loading_hint.text = hint


func _finish_loading() -> void:
	if loading_bar != null:
		loading_bar.value = 100.0
	await get_tree().create_timer(0.65).timeout
	if loading_layer != null:
		var tween := create_tween()
		tween.tween_property(loading_layer, "offset:y", -get_viewport().get_visible_rect().size.y, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		await tween.finished
		loading_layer.visible = false


func _on_connection_changed(status: String) -> void:
	tennis_game.handle_pose_connection_status(status)


func _on_game_status_changed(status: String) -> void:
	status_label.text = status


func _on_debug_pose_received(event: Dictionary) -> void:
	tennis_game.handle_debug_pose_event(event)
