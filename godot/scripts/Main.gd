extends Node3D

const TennisGameScene := preload("res://scripts/TennisGame.gd")
const VolleyballGameScene := preload("res://scripts/Volleyball/VolleyballGame.gd")

const SPORT_TENNIS := "tennis"
const SPORT_VOLLEYBALL := "volleyball"
const QR_POSE_ENDPOINT_PATH := "res://assets/qr/pose_server_ws.png"
const QR_CAMERA_QA_PATH := "res://assets/qr/camera_pairing_qa.png"

@onready var pose_client: Node = $PoseClient
@onready var game_config: Node = $GameConfig
@onready var split_screen_manager: Node = $SplitScreenManager
@onready var status_panel: PanelContainer = $HUD/StatusPanel
@onready var status_label: Label = $HUD/StatusPanel/StatusLabel
@onready var player_one_camera: Camera3D = $Camera3D
@onready var player_two_camera: Camera3D = $PlayerTwoCamera3D
@onready var shell_layer: CanvasLayer = $Shell
@onready var shell_root: Control = $Shell/Root
@onready var loading_layer: CanvasLayer = $LoadingLayer
@onready var loading_bar: ProgressBar = $LoadingLayer/LoadingContent/LoadingBar
@onready var loading_hint: Label = $LoadingLayer/LoadingContent/LoadingHint

var _selected_sport := SPORT_TENNIS
var _player_count := 1
var _vertical_split_screen := false
var _active_game: Node
var _sport_buttons: Dictionary = {}
var _player_buttons: Dictionary = {}
var _split_button: Button
var _launch_button: Button
var _status_badge: Label
var _loading_progress := 0.0


func _ready() -> void:
	status_panel.visible = false
	status_label.add_theme_color_override("font_color", Color(0.96, 0.98, 0.9))
	status_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	status_label.add_theme_constant_override("shadow_offset_x", 1)
	status_label.add_theme_constant_override("shadow_offset_y", 1)
	_show_loading_step(8.0, "Loading match settings")
	pose_client.gesture_received.connect(_on_gesture_received)
	pose_client.debug_pose_received.connect(_on_debug_pose_received)
	pose_client.connection_changed.connect(_on_connection_changed)
	_show_loading_step(28.0, "Connecting motion input")
	_load_defaults()
	_show_loading_step(48.0, "Preparing sport picker")
	_build_shell_arena()
	_build_shell_ui()
	_apply_shell_state()
	_show_loading_step(72.0, "Building courts")
	_frame_preview_cameras()
	split_screen_manager.configure(player_one_camera, player_two_camera, false)
	_show_loading_step(86.0, "Preparing rally")
	_on_connection_changed("connecting")
	_finish_loading()


func _load_defaults() -> void:
	var settings: Dictionary = game_config.settings
	var sports: Dictionary = settings.get("sports", {})
	_selected_sport = str(sports.get("default", SPORT_TENNIS))
	var multiplayer: Dictionary = settings.get("multiplayer", {})
	if multiplayer.has("single_player_vs_ai"):
		_player_count = 1 if bool(multiplayer.get("single_player_vs_ai", true)) else 2
	else:
		_player_count = 2 if bool(multiplayer.get("two_player", false)) else 1
	_vertical_split_screen = _player_count == 2 and str(multiplayer.get("split_screen", "")) == "vertical"


func _build_shell_ui() -> void:
	shell_root.set_anchors_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.name = "ModePanel"
	panel.anchor_left = 0.05
	panel.anchor_top = 0.08
	panel.anchor_right = 0.45
	panel.anchor_bottom = 0.88
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.12, 0.16, 0.82), Color(0.92, 0.96, 0.86, 0.9)))
	shell_root.add_child(panel)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	panel.add_child(layout)

	var title := Label.new()
	title.text = "Motion Sports"
	title.add_theme_font_size_override("font_size", 40)
	layout.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Pick a court, player setup, and launch."
	subtitle.add_theme_font_size_override("font_size", 18)
	layout.add_child(subtitle)

	layout.add_child(_section_label("Sport"))
	var sport_row := HBoxContainer.new()
	sport_row.add_theme_constant_override("separation", 10)
	layout.add_child(sport_row)
	_sport_buttons[SPORT_TENNIS] = _add_choice_button(sport_row, "Tennis", Callable(self, "_select_tennis"))
	_sport_buttons[SPORT_VOLLEYBALL] = _add_choice_button(sport_row, "Volleyball", Callable(self, "_select_volleyball"))

	layout.add_child(_section_label("Players"))
	var player_row := HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 10)
	layout.add_child(player_row)
	_player_buttons[1] = _add_choice_button(player_row, "1P vs AI", Callable(self, "_select_single_player"))
	_player_buttons[2] = _add_choice_button(player_row, "2P Local", Callable(self, "_select_two_player"))

	layout.add_child(_section_label("View"))
	_split_button = _add_choice_button(layout, "Vertical Split Screen", Callable(self, "_toggle_split_screen"))

	_launch_button = Button.new()
	_launch_button.text = "Launch"
	_launch_button.custom_minimum_size = Vector2(220, 58)
	_launch_button.add_theme_font_size_override("font_size", 24)
	_launch_button.pressed.connect(_launch_selected_game)
	layout.add_child(_launch_button)

	_status_badge = Label.new()
	_status_badge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_badge.add_theme_font_size_override("font_size", 16)
	layout.add_child(_status_badge)

	_build_qr_panel()


func _build_qr_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "QrPanel"
	panel.anchor_left = 0.58
	panel.anchor_top = 0.12
	panel.anchor_right = 0.94
	panel.anchor_bottom = 0.84
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.94, 0.96, 0.88, 0.9), Color(0.08, 0.12, 0.16, 0.85)))
	shell_root.add_child(panel)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	panel.add_child(layout)

	var title := Label.new()
	title.text = "Setup QR Codes"
	title.add_theme_color_override("font_color", Color(0.04, 0.07, 0.09))
	title.add_theme_font_size_override("font_size", 28)
	layout.add_child(title)

	_add_qr_item(layout, "Pose server", "ws://127.0.0.1:8765", QR_POSE_ENDPOINT_PATH)
	_add_qr_item(layout, "Camera QA", "Pairing checklist", QR_CAMERA_QA_PATH)


func _add_qr_item(parent: Node, title: String, subtitle: String, texture_path: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)

	var qr := TextureRect.new()
	qr.custom_minimum_size = Vector2(136, 136)
	qr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	qr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	qr.texture = _load_png_texture(texture_path)
	row.add_child(qr)

	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 4)
	row.add_child(copy)

	var title_label := Label.new()
	title_label.text = title
	title_label.add_theme_color_override("font_color", Color(0.04, 0.07, 0.09))
	title_label.add_theme_font_size_override("font_size", 20)
	copy.add_child(title_label)

	var subtitle_label := Label.new()
	subtitle_label.text = subtitle
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.add_theme_color_override("font_color", Color(0.16, 0.2, 0.22))
	subtitle_label.add_theme_font_size_override("font_size", 16)
	copy.add_child(subtitle_label)


func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	return label


func _add_choice_button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(150, 48)
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _select_tennis() -> void:
	_selected_sport = SPORT_TENNIS
	_apply_shell_state()


func _select_volleyball() -> void:
	_selected_sport = SPORT_VOLLEYBALL
	_apply_shell_state()


func _select_single_player() -> void:
	_player_count = 1
	_vertical_split_screen = false
	_apply_shell_state()


func _select_two_player() -> void:
	_player_count = 2
	_apply_shell_state()


func _toggle_split_screen() -> void:
	if _player_count == 2:
		_vertical_split_screen = not _vertical_split_screen
	_apply_shell_state()


func _apply_shell_state() -> void:
	for sport in _sport_buttons.keys():
		_sport_buttons[sport].button_pressed = sport == _selected_sport
	for count in _player_buttons.keys():
		_player_buttons[count].button_pressed = count == _player_count
	if _split_button != null:
		_split_button.disabled = _player_count != 2
		_split_button.button_pressed = _vertical_split_screen and _player_count == 2
	if _status_badge != null:
		var player_text := "single-player vs AI" if _player_count == 1 else "two-player local"
		var view_text := "vertical split" if _vertical_split_screen and _player_count == 2 else "single camera"
		_status_badge.text = "%s - %s - %s" % [_selected_sport.capitalize(), player_text, view_text]


func _launch_selected_game() -> void:
	var effective_settings: Dictionary = game_config.set_runtime_selection(_selected_sport, _player_count, _vertical_split_screen)
	shell_layer.visible = false
	status_panel.visible = true
	_clear_active_game()

	if _selected_sport == SPORT_VOLLEYBALL:
		_start_volleyball(effective_settings)
	else:
		_start_tennis(effective_settings)

	var split_enabled := _player_count == 2 and _vertical_split_screen
	split_screen_manager.split_mode = "vertical" if split_enabled else "off"
	split_screen_manager.configure(player_one_camera, player_two_camera, split_enabled)
	_on_connection_changed("connecting")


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


func _start_tennis(settings: Dictionary) -> void:
	var tennis_game := TennisGameScene.new()
	tennis_game.name = "TennisGame"
	add_child(tennis_game)
	_active_game = tennis_game
	tennis_game.status_changed.connect(_on_game_status_changed)
	tennis_game.set_status_label(status_label)
	tennis_game.apply_settings(settings)


func _start_volleyball(settings: Dictionary) -> void:
	var volleyball_game := VolleyballGameScene.new()
	volleyball_game.name = "VolleyballGame"
	volleyball_game.build_preview_on_ready = false
	var multiplayer: Dictionary = settings.get("multiplayer", {})
	volleyball_game.configure_teams(_player_count, bool(multiplayer.get("same_team_volleyball", true)))
	add_child(volleyball_game)
	volleyball_game.build_preview()
	_active_game = volleyball_game
	volleyball_game.status_changed.connect(_on_game_status_changed)
	volleyball_game.set_status_label(status_label)
	volleyball_game.start_placeholder()


func _clear_active_game() -> void:
	if _active_game != null:
		_active_game.queue_free()
	_active_game = null


func _on_connection_changed(status: String) -> void:
	if _active_game != null and _active_game.has_method("handle_pose_connection_status"):
		_active_game.handle_pose_connection_status(status)
	else:
		status_label.text = "Pose server: %s" % status


func _on_game_status_changed(status: String) -> void:
	status_label.text = status


func _on_debug_pose_received(event: Dictionary) -> void:
	if _active_game != null and _active_game.has_method("handle_debug_pose_event"):
		_active_game.handle_debug_pose_event(event)


func _on_gesture_received(event: Dictionary) -> void:
	if _active_game != null and _active_game.has_method("handle_gesture_event"):
		_active_game.handle_gesture_event(event)


func _frame_preview_cameras() -> void:
	var target := Vector3.ZERO
	player_one_camera.look_at(target, Vector3.UP)
	player_two_camera.look_at(target, Vector3.UP)


func _build_shell_arena() -> void:
	_add_box("ShellFloor", Vector3(16.0, 0.12, 16.0), Vector3(0, -0.08, 0), Color(0.14, 0.42, 0.44))
	_add_box("TennisPodium", Vector3(4.2, 0.3, 5.0), Vector3(-3.8, 0.08, 0.2), Color(0.08, 0.46, 0.26))
	_add_box("VolleyPodium", Vector3(4.2, 0.3, 5.0), Vector3(3.8, 0.08, 0.2), Color(0.72, 0.56, 0.28))
	_add_box("CenterRibbon", Vector3(0.18, 0.18, 5.7), Vector3(0, 0.2, 0.2), Color(0.95, 0.95, 0.86))
	_add_ball(Vector3(-3.8, 0.75, 0.2), 0.42, Color(0.9, 1.0, 0.08))
	_add_ball(Vector3(3.8, 0.75, 0.2), 0.48, Color(0.95, 0.92, 0.78))
	_add_box("BackDrop", Vector3(15.0, 4.0, 0.18), Vector3(0, 2.0, -5.0), Color(0.2, 0.32, 0.62))


func _add_box(node_name: String, size: Vector3, position: Vector3, color: Color) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.position = position
	mesh_instance.material_override = _material(color)
	add_child(mesh_instance)


func _add_ball(position: Vector3, radius: float, color: Color) -> void:
	var ball := MeshInstance3D.new()
	ball.name = "ShellBall"
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	ball.mesh = mesh
	ball.position = position
	ball.material_override = _material(color)
	add_child(ball)


func _panel_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	return style


func _load_png_texture(texture_path: String) -> Texture2D:
	var image := Image.new()
	if not FileAccess.file_exists(texture_path):
		return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	var bytes := FileAccess.get_file_as_bytes(texture_path)
	if image.load_png_from_buffer(bytes) != OK:
		return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	return ImageTexture.create_from_image(image)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
