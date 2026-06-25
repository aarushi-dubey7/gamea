extends Node3D

const TennisGameScene := preload("res://scripts/TennisGame.gd")
const VolleyballGameScene := preload("res://scripts/Volleyball/VolleyballGame.gd")
const AvatarCatalog := preload("res://scripts/Shared/AvatarCatalog.gd")
const PrimitiveAvatarFactory := preload("res://assets/quaternius/universal_base_characters/PrimitiveAvatarFactory.gd")
const QrCodeTexture := preload("res://scripts/Shared/QrCodeTexture.gd")

const SPORT_TENNIS := "tennis"
const SPORT_VOLLEYBALL := "volleyball"

@onready var motion_input_client: Node = $MotionInputClient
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
var _selected_avatar_id := ""
var _avatar_options := []
var _player_count := 1
var _vertical_split_screen := false
var _active_game: Node
var _sport_buttons: Dictionary = {}
var _avatar_buttons: Dictionary = {}
var _player_buttons: Dictionary = {}
var _setup_scroll: ScrollContainer
var _setup_layout: GridContainer
var _mode_panel: PanelContainer
var _pairing_panel: PanelContainer
var _avatar_preview_viewport: SubViewport
var _avatar_preview_name: Label
var _avatar_preview_details: Label
var _avatar_preview_swatches: HBoxContainer
var _split_button: Button
var _launch_button: Button
var _hud_actions: HBoxContainer
var _restart_button: Button
var _menu_button: Button
var _hud_title_label: Label
var _hud_mode_badge: Label
var _hud_player_score_label: Label
var _hud_ai_score_label: Label
var _hud_player_point_label: Label
var _hud_ai_point_label: Label
var _hud_serve_label: Label
var _hud_hint_label: Label
var _hud_rule_label: Label
var _hud_controls_label: Label
var _rule_pill: PanelContainer
var _rule_pill_label: Label
var _feedback_toast: PanelContainer
var _feedback_title: Label
var _feedback_body: Label
var _pause_overlay: Control
var _pause_summary_score_label: Label
var _pause_phone_label: Label
var _results_overlay: Control
var _results_title: Label
var _results_score_label: Label
var _results_stats_label: Label
var _status_badge: Label
var _pairing_status_labels := {}
var _pairing_url_labels := {}
var _pairing_orientation_labels := {}
var _pairing_qr_labels := {}
var _pairing_qr_messages := {}
var _pairing_qr_requests := {}
var _pairing_qr_image_urls := {}
var _pairing_qr_sources := {}
var _last_orientation_by_player := {
	1: {"alpha": 0.0, "beta": 0.0, "gamma": 0.0},
	2: {"alpha": 0.0, "beta": 0.0, "gamma": 0.0},
}
var _loading_progress := 0.0
var _last_match_status := ""
var _last_player_score := 0
var _last_ai_score := 0
var _rallies_won := 0
var _perfect_hits := 0
var _aces := 0
var _longest_rally := 0
var _current_rally_hits := 0
var _match_paused := false


func _ready() -> void:
	status_panel.visible = false
	status_label.add_theme_color_override("font_color", Color(0.96, 0.98, 0.9))
	status_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	status_label.add_theme_constant_override("shadow_offset_x", 1)
	status_label.add_theme_constant_override("shadow_offset_y", 1)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_match_status_panel()
	_show_loading_step(8.0, "Loading match settings")
	motion_input_client.gesture_received.connect(_on_gesture_received)
	motion_input_client.motion_received.connect(_on_motion_received)
	motion_input_client.pairing_changed.connect(_on_pairing_changed)
	motion_input_client.connection_changed.connect(_on_connection_changed)
	_show_loading_step(28.0, "Connecting motion input")
	_load_defaults()
	_show_loading_step(48.0, "Preparing sport picker")
	_build_shell_arena()
	_build_shell_ui()
	_build_hud_actions()
	_build_rule_pill()
	_build_feedback_toast()
	_build_pause_overlay()
	_build_results_overlay()
	_apply_shell_state()
	_show_loading_step(72.0, "Building courts")
	_frame_preview_cameras()
	split_screen_manager.configure(player_one_camera, player_two_camera, false)
	_show_loading_step(86.0, "Preparing rally")
	_on_connection_changed("connecting")
	_finish_loading()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_SIZE_CHANGED:
		_update_setup_layout()
		_update_hud_layout()


func _unhandled_input(event: InputEvent) -> void:
	if shell_layer.visible or (_results_overlay != null and _results_overlay.visible):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE or key_event.keycode == KEY_P:
			_set_match_paused(not _match_paused)
			get_viewport().set_input_as_handled()


func _load_defaults() -> void:
	var settings: Dictionary = game_config.settings
	var sports: Dictionary = settings.get("sports", {})
	_selected_sport = str(sports.get("default", SPORT_TENNIS))
	_avatar_options = AvatarCatalog.all()
	var player: Dictionary = settings.get("player", {})
	_selected_avatar_id = AvatarCatalog.resolve_avatar_id(str(player.get("avatar_id", AvatarCatalog.default_avatar_id())))
	var multiplayer: Dictionary = settings.get("multiplayer", {})
	if multiplayer.has("single_player_vs_ai"):
		_player_count = 1 if bool(multiplayer.get("single_player_vs_ai", true)) else 2
	else:
		_player_count = 2 if bool(multiplayer.get("two_player", false)) else 1
	_vertical_split_screen = _player_count == 2 and str(multiplayer.get("split_screen", "")) == "vertical"


func _build_shell_ui() -> void:
	shell_root.set_anchors_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.name = "ShellTint"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.01, 0.04, 0.07, 0.66)
	shell_root.add_child(backdrop)

	_setup_scroll = ScrollContainer.new()
	_setup_scroll.name = "SetupScroll"
	_setup_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_setup_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_setup_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_setup_scroll.set("horizontal_scroll_mode", 0)
	shell_root.add_child(_setup_scroll)

	_setup_layout = GridContainer.new()
	_setup_layout.name = "SetupGrid"
	_setup_layout.columns = 2
	_setup_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_setup_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_setup_layout.add_theme_constant_override("h_separation", 22)
	_setup_layout.add_theme_constant_override("v_separation", 18)
	_setup_scroll.add_child(_setup_layout)

	var panel := PanelContainer.new()
	panel.name = "ModePanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.025, 0.07, 0.11, 0.88), Color(0.20, 0.32, 0.45, 0.92)))
	_setup_layout.add_child(panel)
	_mode_panel = panel

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	panel.add_child(layout)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	layout.add_child(title_row)

	var logo := Label.new()
	logo.text = "M"
	logo.custom_minimum_size = Vector2(58, 58)
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	logo.add_theme_font_size_override("font_size", 36)
	logo.add_theme_color_override("font_color", Color(0.42, 0.93, 0.76))
	logo.add_theme_stylebox_override("normal", _button_card_style(Color(0.62, 0.88, 0.96, 0.10), Color(0.64, 0.96, 0.92, 0.08)))
	title_row.add_child(logo)

	var title := Label.new()
	title.text = "Motion Sports"
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(0.97, 0.99, 1.0))
	title_row.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Pick a court, player setup, and launch."
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", Color(0.74, 0.80, 0.88))
	layout.add_child(subtitle)

	layout.add_child(_section_label("Sport"))
	var sport_row := _choice_row()
	layout.add_child(sport_row)
	_sport_buttons[SPORT_TENNIS] = _add_choice_button(sport_row, "Tennis", Callable(self, "_select_tennis"))
	_sport_buttons[SPORT_VOLLEYBALL] = _add_choice_button(sport_row, "Volleyball Preview", Callable(self, "_select_volleyball"))

	layout.add_child(_section_label("Players"))
	var player_row := _choice_row()
	layout.add_child(player_row)
	_player_buttons[1] = _add_choice_button(player_row, "1P vs AI", Callable(self, "_select_single_player"))
	_player_buttons[2] = _add_choice_button(player_row, "2P Local", Callable(self, "_select_two_player"))

	layout.add_child(_section_label("Character"))
	layout.add_child(_build_selected_avatar_panel())
	var avatar_row := _choice_row()
	layout.add_child(avatar_row)
	for avatar in _avatar_options:
		if typeof(avatar) != TYPE_DICTIONARY:
			continue
		var avatar_config := avatar as Dictionary
		var avatar_id := str(avatar_config.get("id", ""))
		if avatar_id == "":
			continue
		_avatar_buttons[avatar_id] = _add_avatar_card(avatar_row, avatar_config)

	layout.add_child(_section_label("View"))
	_split_button = _add_choice_button(layout, "Vertical Split Screen", Callable(self, "_toggle_split_screen"))
	_split_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_launch_button = Button.new()
	_launch_button.text = ">  Launch"
	_launch_button.custom_minimum_size = Vector2(220, 58)
	_launch_button.add_theme_font_size_override("font_size", 24)
	_launch_button.add_theme_stylebox_override("normal", _button_card_style(Color(0.08, 0.42, 0.95, 1.0), Color(0.27, 0.62, 1.0, 0.95)))
	_launch_button.add_theme_stylebox_override("hover", _button_card_style(Color(0.12, 0.50, 1.0, 1.0), Color(0.52, 0.88, 1.0, 1.0)))
	_launch_button.add_theme_stylebox_override("pressed", _button_card_style(Color(0.30, 0.88, 0.68, 1.0), Color(0.65, 1.0, 0.90, 1.0)))
	_launch_button.add_theme_color_override("font_color", Color(0.98, 1.0, 1.0))
	_launch_button.pressed.connect(_launch_selected_game)
	layout.add_child(_launch_button)

	_status_badge = Label.new()
	_status_badge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_badge.add_theme_font_size_override("font_size", 16)
	layout.add_child(_status_badge)

	_build_pairing_ui()
	_update_setup_layout()


func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.35, 0.95, 0.82))
	return label


func _choice_row() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	return row


func _add_choice_button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(190, 48)
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", Color(0.84, 0.89, 0.95))
	button.add_theme_color_override("font_pressed_color", Color(0.98, 1.0, 1.0))
	button.add_theme_stylebox_override("normal", _button_card_style(Color(0.08, 0.11, 0.14, 0.78), Color(0.30, 0.38, 0.48, 0.72)))
	button.add_theme_stylebox_override("hover", _button_card_style(Color(0.10, 0.16, 0.20, 0.88), Color(0.32, 0.58, 0.92, 0.88)))
	button.add_theme_stylebox_override("pressed", _button_card_style(Color(0.07, 0.26, 0.56, 0.92), Color(0.16, 0.52, 1.0, 1.0)))
	button.add_theme_stylebox_override("disabled", _button_card_style(Color(0.08, 0.11, 0.14, 0.42), Color(0.30, 0.38, 0.48, 0.48)))
	button.add_theme_color_override("font_disabled_color", Color(0.70, 0.76, 0.84, 0.72))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _build_selected_avatar_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "SelectedAvatarPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 180)
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.10, 0.16, 0.88), Color(0.15, 0.49, 1.0, 0.92)))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)

	var preview := _avatar_preview_container(AvatarCatalog.get_avatar(_selected_avatar_id), Vector2(132, 128), "SelectedAvatarPreview")
	row.add_child(preview)
	_avatar_preview_viewport = preview.get_node("Viewport") as SubViewport

	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 8)
	row.add_child(copy)

	var kicker := Label.new()
	kicker.text = "Selected player"
	kicker.add_theme_font_size_override("font_size", 13)
	kicker.add_theme_color_override("font_color", Color(0.26, 0.64, 1.0))
	copy.add_child(kicker)

	_avatar_preview_name = Label.new()
	_avatar_preview_name.add_theme_font_size_override("font_size", 30)
	_avatar_preview_name.add_theme_color_override("font_color", Color(0.98, 1.0, 1.0))
	copy.add_child(_avatar_preview_name)

	_avatar_preview_details = Label.new()
	_avatar_preview_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_avatar_preview_details.add_theme_font_size_override("font_size", 15)
	_avatar_preview_details.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96))
	copy.add_child(_avatar_preview_details)

	_avatar_preview_swatches = HBoxContainer.new()
	_avatar_preview_swatches.add_theme_constant_override("separation", 6)
	copy.add_child(_avatar_preview_swatches)
	return panel


func _add_avatar_card(parent: Node, avatar_config: Dictionary) -> Button:
	var avatar_id := str(avatar_config.get("id", ""))
	var button := Button.new()
	button.name = "Avatar%sCard" % avatar_id.capitalize()
	button.toggle_mode = true
	button.text = ""
	button.custom_minimum_size = Vector2(166, 156)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.clip_contents = true
	button.add_theme_stylebox_override("normal", _button_card_style(Color(0.07, 0.10, 0.13, 0.82), Color(0.34, 0.42, 0.50, 0.72)))
	button.add_theme_stylebox_override("hover", _button_card_style(Color(0.08, 0.14, 0.19, 0.94), Color(0.22, 0.63, 1.0, 0.86)))
	button.add_theme_stylebox_override("pressed", _button_card_style(Color(0.07, 0.25, 0.55, 0.98), Color(0.16, 0.56, 1.0, 1.0)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.pressed.connect(Callable(self, "_select_avatar").bind(avatar_id))
	parent.add_child(button)

	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.offset_left = 10
	layout.offset_top = 10
	layout.offset_right = -10
	layout.offset_bottom = -10
	layout.add_theme_constant_override("separation", 8)
	button.add_child(layout)

	layout.add_child(_avatar_preview_container(avatar_config, Vector2(146, 82), "Avatar%sPreview" % avatar_id.capitalize()))

	var name := Label.new()
	name.text = AvatarCatalog.avatar_name(avatar_config)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.add_theme_font_size_override("font_size", 16)
	name.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	layout.add_child(name)

	var detail := Label.new()
	detail.text = _avatar_short_detail(avatar_config)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_theme_font_size_override("font_size", 12)
	detail.add_theme_color_override("font_color", Color(0.42, 0.72, 1.0))
	layout.add_child(detail)

	return button


func _avatar_preview_container(avatar_config: Dictionary, size: Vector2, node_name: String) -> SubViewportContainer:
	var container := SubViewportContainer.new()
	container.name = node_name
	container.custom_minimum_size = size
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var viewport := SubViewport.new()
	viewport.name = "Viewport"
	viewport.size = Vector2i(int(size.x), int(size.y))
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_3d = _avatar_preview_world()
	container.add_child(viewport)
	_populate_avatar_viewport(viewport, avatar_config)
	return container


func _avatar_preview_world() -> World3D:
	var world := World3D.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.07, 0.12, 0.15)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.76, 0.82)
	environment.ambient_light_energy = 0.7
	world.environment = environment
	return world


func _populate_avatar_viewport(viewport: SubViewport, avatar_config: Dictionary) -> void:
	for child in viewport.get_children():
		viewport.remove_child(child)
		child.free()

	var root := Node3D.new()
	root.name = "PreviewRoot"
	viewport.add_child(root)

	var floor := MeshInstance3D.new()
	floor.name = "PreviewFloor"
	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = 0.72
	floor_mesh.bottom_radius = 0.72
	floor_mesh.height = 0.035
	floor_mesh.radial_segments = 24
	floor.mesh = floor_mesh
	floor.position = Vector3(0, -0.02, 0)
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.06, 0.10, 0.12, 0.58)
	floor_material.roughness = 0.9
	floor_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	floor.material_override = floor_material
	root.add_child(floor)

	var avatar := PrimitiveAvatarFactory.create_avatar_from_config(
		"CharacterPreview",
		avatar_config,
		_color_from_avatar(avatar_config, "uniform_color", Color(0.2, 0.45, 0.95)),
		_color_from_avatar(avatar_config, "accent_color", Color(0.08, 0.16, 0.28)),
		-1.0,
		"tennis"
	)
	avatar.position = Vector3(0, 0, 0)
	avatar.rotation_degrees.y = -18.0
	root.add_child(avatar)

	var light := DirectionalLight3D.new()
	light.name = "PreviewKeyLight"
	light.light_energy = 1.65
	light.rotation_degrees = Vector3(-48, -28, 0)
	root.add_child(light)

	var fill := OmniLight3D.new()
	fill.name = "PreviewFillLight"
	fill.light_energy = 0.55
	fill.omni_range = 4.0
	fill.position = Vector3(-1.5, 2.0, 1.4)
	root.add_child(fill)

	var camera := Camera3D.new()
	camera.name = "PreviewCamera"
	camera.current = true
	camera.fov = 34.0
	camera.look_at_from_position(Vector3(0, 1.12, 4.45), Vector3(0, 0.95, 0), Vector3.UP)
	root.add_child(camera)


func _avatar_swatch_row(avatar_config: Dictionary, centered: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	if centered:
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	for key in ["uniform_color", "accent_color", "skin_color"]:
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(22, 10)
		swatch.color = _color_from_avatar(avatar_config, key, Color(0.8, 0.82, 0.78))
		row.add_child(swatch)
	return row


func _color_from_avatar(avatar_config: Dictionary, key: String, fallback: Color) -> Color:
	var value: Variant = avatar_config.get(key, fallback)
	if typeof(value) == TYPE_COLOR:
		return value
	if typeof(value) == TYPE_STRING and str(value) != "":
		return Color.html(str(value))
	return fallback


func _avatar_short_detail(avatar_config: Dictionary) -> String:
	var headwear := str(avatar_config.get("headwear", ""))
	if headwear == "":
		return "Classic kit"
	return "%s kit" % headwear.capitalize()


func _update_selected_avatar_preview() -> void:
	var avatar_config := AvatarCatalog.get_avatar(_selected_avatar_id)
	if _avatar_preview_viewport != null:
		_populate_avatar_viewport(_avatar_preview_viewport, avatar_config)
	if _avatar_preview_name != null:
		_avatar_preview_name.text = AvatarCatalog.avatar_name(avatar_config)
	if _avatar_preview_details != null:
		_avatar_preview_details.text = "%s, %.0f%% height, match-ready tennis gear." % [
			_avatar_short_detail(avatar_config),
			float(avatar_config.get("height_scale", 1.0)) * 100.0,
		]
	if _avatar_preview_swatches != null:
		for child in _avatar_preview_swatches.get_children():
			_avatar_preview_swatches.remove_child(child)
			child.free()
		var swatches := _avatar_swatch_row(avatar_config)
		for swatch in swatches.get_children():
			swatches.remove_child(swatch)
			_avatar_preview_swatches.add_child(swatch)
		swatches.free()


func _button_card_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8)
	return style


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


func _select_avatar(avatar_id: String) -> void:
	_selected_avatar_id = avatar_id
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
	for avatar_id in _avatar_buttons.keys():
		_avatar_buttons[avatar_id].button_pressed = avatar_id == _selected_avatar_id
	_update_selected_avatar_preview()
	if _split_button != null:
		_split_button.disabled = _player_count != 2
		_split_button.button_pressed = _vertical_split_screen and _player_count == 2
	if _status_badge != null:
		var sport_label := "Volleyball Preview" if _selected_sport == SPORT_VOLLEYBALL else _selected_sport.capitalize()
		var player_text := "single-player vs AI" if _player_count == 1 else "two-player local"
		var view_text := "vertical split" if _vertical_split_screen and _player_count == 2 else "single camera"
		var avatar_name := AvatarCatalog.avatar_name(AvatarCatalog.get_avatar(_selected_avatar_id))
		_status_badge.text = "%s - %s - %s - %s" % [sport_label, avatar_name, player_text, view_text]
	_update_pairing_mode_visibility()


func _launch_selected_game() -> void:
	var effective_settings: Dictionary = game_config.set_runtime_selection(_selected_sport, _player_count, _vertical_split_screen, _selected_avatar_id)
	shell_layer.visible = false
	status_panel.visible = true
	_reset_match_ui_state()
	if _hud_actions != null:
		_hud_actions.visible = true
	if _rule_pill != null:
		_rule_pill.visible = true
	_clear_active_game()

	if _selected_sport == SPORT_VOLLEYBALL:
		_start_volleyball(effective_settings)
	else:
		_start_tennis(effective_settings)

	var split_enabled := _player_count == 2 and _vertical_split_screen
	split_screen_manager.split_mode = "vertical" if split_enabled else "off"
	split_screen_manager.configure(player_one_camera, player_two_camera, split_enabled)
	_on_connection_changed("connecting")


func _return_to_menu() -> void:
	_set_match_paused(false)
	_clear_active_game()
	shell_layer.visible = true
	status_panel.visible = false
	if _hud_actions != null:
		_hud_actions.visible = false
	if _rule_pill != null:
		_rule_pill.visible = false
	if _feedback_toast != null:
		_feedback_toast.visible = false
	if _results_overlay != null:
		_results_overlay.visible = false
	split_screen_manager.configure(player_one_camera, player_two_camera, false)
	_frame_preview_cameras()
	_apply_shell_state()


func _restart_current_game() -> void:
	if shell_layer.visible:
		return
	_set_match_paused(false)
	_launch_selected_game()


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
	if tennis_game.has_method("configure_avatar"):
		var avatar_config: Dictionary = settings.get("selected_avatar", {})
		tennis_game.configure_avatar(avatar_config)
	_active_game = tennis_game
	tennis_game.status_changed.connect(_on_game_status_changed)
	tennis_game.set_status_label(status_label)
	add_child(tennis_game)
	tennis_game.apply_settings(settings)


func _start_volleyball(settings: Dictionary) -> void:
	var volleyball_game := VolleyballGameScene.new()
	volleyball_game.name = "VolleyballGame"
	volleyball_game.build_preview_on_ready = false
	if volleyball_game.has_method("configure_avatar"):
		var avatar_config: Dictionary = settings.get("selected_avatar", {})
		volleyball_game.configure_avatar(avatar_config)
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
	if _active_game != null and _active_game.has_method("handle_motion_connection_status"):
		_active_game.handle_motion_connection_status(status)
	else:
		status_label.text = "Motion input: %s" % status


func _on_game_status_changed(status: String) -> void:
	status_label.text = status
	_last_match_status = status
	_update_match_stats(status)
	_refresh_match_status_panel(status)
	_refresh_pause_overlay(status)
	if status.find("match_ended") >= 0:
		_show_results_screen(status)


func _on_gesture_received(event: Dictionary) -> void:
	if _active_game != null and _active_game.has_method("handle_gesture_event"):
		_active_game.handle_gesture_event(event)


func _on_motion_received(event: Dictionary) -> void:
	var player_id := clampi(int(event.get("player_id", 1)), 1, 2)
	_last_orientation_by_player[player_id] = {
		"alpha": float(event.get("alpha", 0.0)),
		"beta": float(event.get("beta", 0.0)),
		"gamma": float(event.get("gamma", 0.0)),
	}
	_update_orientation_label(player_id)
	if _active_game != null and _active_game.has_method("handle_motion_event"):
		_active_game.handle_motion_event(event)


func _on_pairing_changed(player_id: int, status: String, pairing_url: String, qr_image_url: String) -> void:
	if _pairing_status_labels.has(player_id):
		_pairing_status_labels[player_id].text = "Status: %s" % status
	if _pairing_url_labels.has(player_id):
		_pairing_url_labels[player_id].text = pairing_url
	if _pairing_qr_labels.has(player_id):
		_set_pairing_qr_from_url(player_id, pairing_url)
		_request_pairing_qr(player_id, qr_image_url)
	_update_pairing_mode_visibility()


func _build_pairing_ui() -> void:
	var panel := PanelContainer.new()
	panel.name = "PairingPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.07, 0.12, 0.90), Color(0.20, 0.32, 0.45, 0.92)))
	_setup_layout.add_child(panel)
	_pairing_panel = panel

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	panel.add_child(layout)

	var title := Label.new()
	title.text = "PHONE PAIRING"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.88, 1.0, 0.97))
	layout.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Scan or open a player URL, allow motion access, then swing the phone. Keyboard fallback: P1 Space/F/B + A/D, P2 U/I/O + J/L."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.78, 0.83, 0.90))
	layout.add_child(subtitle)

	for player_id in [1, 2]:
		var card := PanelContainer.new()
		card.name = "Player%dPairing" % player_id
		var accent := Color(0.26, 0.95, 0.78, 0.95) if player_id == 1 else Color(0.24, 0.55, 1.0, 0.95)
		card.add_theme_stylebox_override("panel", _compact_panel_style(Color(0.11, 0.16, 0.22, 0.72), accent))
		layout.add_child(card)

		var card_layout := VBoxContainer.new()
		card_layout.add_theme_constant_override("separation", 12)
		card.add_child(card_layout)

		var card_title := Label.new()
		card_title.text = "PLAYER %d PHONE" % player_id
		card_title.add_theme_font_size_override("font_size", 16)
		card_title.add_theme_color_override("font_color", accent)
		card_layout.add_child(card_title)

		var body_row := HBoxContainer.new()
		body_row.add_theme_constant_override("separation", 24)
		card_layout.add_child(body_row)

		var qr_frame := PanelContainer.new()
		qr_frame.custom_minimum_size = Vector2(158, 138)
		qr_frame.add_theme_stylebox_override("panel", _compact_panel_style(Color(0.90, 0.94, 0.98, 0.96), Color(0.12, 0.18, 0.24, 0.8)))
		body_row.add_child(qr_frame)

		var qr_texture := TextureRect.new()
		qr_texture.custom_minimum_size = Vector2(118, 118)
		qr_texture.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		qr_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		qr_frame.add_child(qr_texture)
		_pairing_qr_labels[player_id] = qr_texture

		var qr_message := Label.new()
		qr_message.text = ""
		qr_message.visible = false
		qr_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qr_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		qr_message.add_theme_color_override("font_color", Color(0.06, 0.08, 0.1))
		qr_message.add_theme_font_size_override("font_size", 16)
		qr_frame.add_child(qr_message)
		_pairing_qr_messages[player_id] = qr_message

		var qr_request := HTTPRequest.new()
		qr_request.request_completed.connect(_on_pairing_qr_request_completed.bind(player_id))
		add_child(qr_request)
		_pairing_qr_requests[player_id] = qr_request

		var copy := VBoxContainer.new()
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.add_theme_constant_override("separation", 10)
		body_row.add_child(copy)

		var status := Label.new()
		status.text = "Status: waiting"
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.add_theme_font_size_override("font_size", 20)
		status.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
		copy.add_child(status)
		_pairing_status_labels[player_id] = status

		var url := Label.new()
		url.text = "http://127.0.0.1:8766/p%d" % player_id
		url.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		url.add_theme_font_size_override("font_size", 15)
		url.add_theme_color_override("font_color", accent)
		url.add_theme_stylebox_override("normal", _compact_panel_style(Color(0.93, 0.97, 1.0, 0.08), Color(0.70, 0.82, 1.0, 0.15)))
		copy.add_child(url)
		_pairing_url_labels[player_id] = url

		var orientation := Label.new()
		orientation.text = "alpha 0.0  beta 0.0  gamma 0.0"
		orientation.add_theme_font_size_override("font_size", 14)
		orientation.add_theme_color_override("font_color", Color(0.72, 0.80, 0.90))
		copy.add_child(orientation)
		_pairing_orientation_labels[player_id] = orientation

		_on_pairing_changed(
			player_id,
			motion_input_client.get_player_status(player_id),
			motion_input_client.get_pairing_url(player_id),
			motion_input_client.get_qr_image_url(player_id)
		)


func _build_match_status_panel() -> void:
	status_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.07, 0.12, 0.88), Color(0.18, 0.52, 1.0, 0.90)))
	status_label.visible = false

	var layout := VBoxContainer.new()
	layout.name = "MatchStatusLayout"
	layout.add_theme_constant_override("separation", 12)
	status_panel.add_child(layout)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	layout.add_child(header)

	var ball := Label.new()
	ball.text = "O"
	ball.custom_minimum_size = Vector2(34, 34)
	ball.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ball.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ball.add_theme_font_size_override("font_size", 24)
	ball.add_theme_color_override("font_color", Color(0.78, 1.0, 0.18))
	header.add_child(ball)

	_hud_title_label = Label.new()
	_hud_title_label.text = "Motion Sports Tennis"
	_hud_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_title_label.add_theme_font_size_override("font_size", 22)
	_hud_title_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	header.add_child(_hud_title_label)

	_hud_mode_badge = Label.new()
	_hud_mode_badge.text = "1P vs AI"
	_hud_mode_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_mode_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hud_mode_badge.custom_minimum_size = Vector2(92, 34)
	_hud_mode_badge.add_theme_font_size_override("font_size", 14)
	_hud_mode_badge.add_theme_color_override("font_color", Color(0.35, 0.95, 0.82))
	_hud_mode_badge.add_theme_stylebox_override("normal", _button_card_style(Color(0.05, 0.32, 0.30, 0.72), Color(0.10, 0.48, 0.44, 0.88)))
	header.add_child(_hud_mode_badge)

	var score_card := PanelContainer.new()
	score_card.add_theme_stylebox_override("panel", _compact_panel_style(Color(0.04, 0.08, 0.13, 0.72), Color(0.30, 0.42, 0.55, 0.72)))
	layout.add_child(score_card)

	var score_rows := VBoxContainer.new()
	score_rows.add_theme_constant_override("separation", 6)
	score_card.add_child(score_rows)

	var player_row := _score_row("Ace", Color(0.13, 0.51, 1.0))
	score_rows.add_child(player_row)
	_hud_player_score_label = player_row.get_node("Games") as Label
	_hud_player_point_label = player_row.get_node("Point") as Label

	var divider := HSeparator.new()
	score_rows.add_child(divider)

	var ai_row := _score_row("AI", Color(1.0, 0.76, 0.16))
	score_rows.add_child(ai_row)
	_hud_ai_score_label = ai_row.get_node("Games") as Label
	_hud_ai_point_label = ai_row.get_node("Point") as Label

	var serve_row := HBoxContainer.new()
	serve_row.add_theme_constant_override("separation", 10)
	layout.add_child(serve_row)

	var serve_icon := Label.new()
	serve_icon.text = ">"
	serve_icon.custom_minimum_size = Vector2(38, 38)
	serve_icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	serve_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	serve_icon.add_theme_font_size_override("font_size", 22)
	serve_icon.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	serve_icon.add_theme_stylebox_override("normal", _button_card_style(Color(0.10, 0.45, 0.92, 0.95), Color(0.24, 0.62, 1.0, 0.85)))
	serve_row.add_child(serve_icon)

	var serve_copy := VBoxContainer.new()
	serve_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	serve_copy.add_theme_constant_override("separation", 2)
	serve_row.add_child(serve_copy)

	_hud_serve_label = Label.new()
	_hud_serve_label.text = "Serve: Ace"
	_hud_serve_label.add_theme_font_size_override("font_size", 16)
	_hud_serve_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	serve_copy.add_child(_hud_serve_label)

	_hud_hint_label = Label.new()
	_hud_hint_label.text = "Press Space or swing phone to serve."
	_hud_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_hint_label.add_theme_font_size_override("font_size", 13)
	_hud_hint_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.91))
	serve_copy.add_child(_hud_hint_label)

	_hud_rule_label = Label.new()
	_hud_rule_label.text = "First to 7 games  |  Win by 2 off"
	_hud_rule_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_rule_label.add_theme_font_size_override("font_size", 13)
	_hud_rule_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	layout.add_child(_hud_rule_label)

	var separator := HSeparator.new()
	layout.add_child(separator)

	_hud_controls_label = Label.new()
	_hud_controls_label.text = "< >  Move     Mouse  Swing Left / Right     Space  Serve"
	_hud_controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_controls_label.add_theme_font_size_override("font_size", 13)
	_hud_controls_label.add_theme_color_override("font_color", Color(0.86, 0.91, 0.98))
	layout.add_child(_hud_controls_label)


func _score_row(player_name: String, dot_color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "%sScoreRow" % player_name
	row.add_theme_constant_override("separation", 10)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(14, 14)
	dot.color = dot_color
	row.add_child(dot)

	var name := Label.new()
	name.text = player_name
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.add_theme_font_size_override("font_size", 19)
	name.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	row.add_child(name)

	var games := Label.new()
	games.name = "Games"
	games.text = "0"
	games.custom_minimum_size = Vector2(36, 30)
	games.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	games.add_theme_font_size_override("font_size", 20)
	games.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	row.add_child(games)

	var points := Label.new()
	points.name = "Point"
	points.text = "0"
	points.custom_minimum_size = Vector2(42, 34)
	points.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	points.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	points.add_theme_font_size_override("font_size", 20)
	points.add_theme_color_override("font_color", Color(0.97, 0.99, 1.0))
	points.add_theme_stylebox_override("normal", _button_card_style(Color(0.10, 0.44, 0.94, 0.98) if player_name != "AI" else Color(1.0, 0.72, 0.16, 0.98), Color(1, 1, 1, 0.08)))
	row.add_child(points)

	return row


func _refresh_match_status_panel(status: String) -> void:
	if _hud_player_score_label == null:
		return
	var player_score := _extract_score(status, "P1")
	var ai_score := _extract_score(status, "AI")
	_hud_player_score_label.text = str(player_score)
	_hud_ai_score_label.text = str(ai_score)
	_hud_player_point_label.text = "0"
	_hud_ai_point_label.text = "0"
	_hud_mode_badge.text = "2P Local" if status.find("2P local") >= 0 else "1P vs AI"
	_hud_rule_label.text = "First to %d games  |  %s" % [_extract_first_to(status), "Win by 2" if status.find("win by 2") >= 0 else "Win by 2 off"]
	if _rule_pill_label != null:
		_rule_pill_label.text = "i   First to %d games   |   %s" % [_extract_first_to(status), "Win by 2" if status.find("win by 2") >= 0 else "Win by 2 off"]
	var message := _last_status_line(status)
	_hud_serve_label.text = "Serve: Ace" if status.find("serve_ready") >= 0 else "Rally: Ace"
	_hud_hint_label.text = message if message != "" else "Press Space or swing phone to serve."
	_update_feedback_toast(message)


func _extract_score(status: String, side: String) -> int:
	var marker := "Score P1 "
	var index := status.find(marker)
	if index < 0:
		return 0
	var score_text := status.substr(index + marker.length(), 20)
	var parts := score_text.split(" ")
	if parts.size() < 4:
		return 0
	return int(parts[0]) if side == "P1" else int(parts[3])


func _extract_first_to(status: String) -> int:
	var marker := "First to "
	var index := status.find(marker)
	if index < 0:
		return 7
	var rest := status.substr(index + marker.length(), 8)
	return max(1, int(rest.split(" ")[0]))


func _last_status_line(status: String) -> String:
	var lines := status.split("\n", false)
	for i in range(lines.size() - 1, -1, -1):
		var line := str(lines[i]).strip_edges()
		if line == "" or line.begins_with("P1 Space/"):
			continue
		if line.begins_with("Ball z") or line.begins_with("Score P1") or line.begins_with("Phone motion"):
			continue
		if line.begins_with("Motion Sports Tennis"):
			continue
		return line
	return ""


func _update_feedback_toast(message: String) -> void:
	if _feedback_toast == null or message == "":
		return
	var lower := message.to_lower()
	var should_show := lower.find("serve in") >= 0 or lower.find("point") >= 0 or lower.find("great") >= 0 or lower.find("match ended") >= 0
	if not should_show:
		return
	_feedback_toast.visible = true
	if lower.find("match ended") >= 0:
		_feedback_title.text = "Match point!"
		_feedback_body.text = message
	elif lower.find("serve in") >= 0:
		_feedback_title.text = "Clean serve!"
		_feedback_body.text = "Get ready for the return."
	elif lower.find("player") >= 0:
		_feedback_title.text = "Point won!"
		_feedback_body.text = message
	else:
		_feedback_title.text = "Good rally!"
		_feedback_body.text = message


func _last_orientation_summary() -> String:
	var p1: Dictionary = _last_orientation_by_player.get(1, {})
	var p2: Dictionary = _last_orientation_by_player.get(2, {})
	return "P1 alpha %.0f beta %.0f gamma %.0f | P2 alpha %.0f beta %.0f gamma %.0f" % [
		float(p1.get("alpha", 0.0)),
		float(p1.get("beta", 0.0)),
		float(p1.get("gamma", 0.0)),
		float(p2.get("alpha", 0.0)),
		float(p2.get("beta", 0.0)),
		float(p2.get("gamma", 0.0)),
	]


func _build_hud_actions() -> void:
	_hud_actions = HBoxContainer.new()
	_hud_actions.name = "HUDMatchActions"
	_hud_actions.anchor_left = 1.0
	_hud_actions.anchor_top = 0.0
	_hud_actions.anchor_right = 1.0
	_hud_actions.anchor_bottom = 0.0
	_hud_actions.offset_left = -296.0
	_hud_actions.offset_top = 18.0
	_hud_actions.offset_right = -18.0
	_hud_actions.offset_bottom = 66.0
	_hud_actions.add_theme_constant_override("separation", 10)
	_hud_actions.visible = false
	$HUD.add_child(_hud_actions)

	_restart_button = Button.new()
	_restart_button.text = "<  Restart"
	_restart_button.custom_minimum_size = Vector2(150, 54)
	_restart_button.add_theme_font_size_override("font_size", 16)
	_restart_button.add_theme_stylebox_override("normal", _button_card_style(Color(0.10, 0.45, 0.92, 0.98), Color(0.30, 0.68, 1.0, 0.95)))
	_restart_button.add_theme_stylebox_override("hover", _button_card_style(Color(0.14, 0.54, 1.0, 1.0), Color(0.62, 0.90, 1.0, 1.0)))
	_restart_button.add_theme_stylebox_override("pressed", _button_card_style(Color(0.08, 0.36, 0.80, 1.0), Color(0.30, 0.68, 1.0, 0.95)))
	_restart_button.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0))
	_restart_button.pressed.connect(_restart_current_game)
	_hud_actions.add_child(_restart_button)

	_menu_button = Button.new()
	_menu_button.text = "=  Menu"
	_menu_button.custom_minimum_size = Vector2(132, 54)
	_menu_button.add_theme_font_size_override("font_size", 16)
	_menu_button.add_theme_stylebox_override("normal", _button_card_style(Color(0.03, 0.08, 0.14, 0.96), Color(0.24, 0.36, 0.50, 0.92)))
	_menu_button.add_theme_stylebox_override("hover", _button_card_style(Color(0.06, 0.13, 0.22, 1.0), Color(0.44, 0.62, 0.82, 0.95)))
	_menu_button.add_theme_stylebox_override("pressed", _button_card_style(Color(0.02, 0.05, 0.09, 1.0), Color(0.24, 0.36, 0.50, 0.92)))
	_menu_button.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0))
	_menu_button.pressed.connect(_open_pause_menu)
	_hud_actions.add_child(_menu_button)
	_update_hud_layout()


func _build_rule_pill() -> void:
	_rule_pill = PanelContainer.new()
	_rule_pill.name = "MatchRulePill"
	_rule_pill.visible = false
	_rule_pill.anchor_left = 0.5
	_rule_pill.anchor_top = 1.0
	_rule_pill.anchor_right = 0.5
	_rule_pill.anchor_bottom = 1.0
	_rule_pill.offset_left = -160.0
	_rule_pill.offset_top = -76.0
	_rule_pill.offset_right = 160.0
	_rule_pill.offset_bottom = -28.0
	_rule_pill.add_theme_stylebox_override("panel", _compact_panel_style(Color(0.03, 0.08, 0.14, 0.88), Color(0.22, 0.34, 0.48, 0.7)))
	$HUD.add_child(_rule_pill)

	_rule_pill_label = Label.new()
	_rule_pill_label.text = "i   First to 7 games   |   Win by 2"
	_rule_pill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rule_pill_label.add_theme_font_size_override("font_size", 16)
	_rule_pill_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	_rule_pill.add_child(_rule_pill_label)


func _build_feedback_toast() -> void:
	_feedback_toast = PanelContainer.new()
	_feedback_toast.name = "FeedbackToast"
	_feedback_toast.visible = false
	_feedback_toast.anchor_left = 1.0
	_feedback_toast.anchor_top = 1.0
	_feedback_toast.anchor_right = 1.0
	_feedback_toast.anchor_bottom = 1.0
	_feedback_toast.offset_left = -360.0
	_feedback_toast.offset_top = -118.0
	_feedback_toast.offset_right = -28.0
	_feedback_toast.offset_bottom = -28.0
	_feedback_toast.add_theme_stylebox_override("panel", _compact_panel_style(Color(0.04, 0.10, 0.16, 0.90), Color(0.30, 0.95, 0.75, 0.62)))
	$HUD.add_child(_feedback_toast)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_feedback_toast.add_child(row)

	var icon := Label.new()
	icon.text = "✓"
	icon.custom_minimum_size = Vector2(48, 48)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size", 28)
	icon.add_theme_color_override("font_color", Color(0.10, 0.18, 0.18))
	icon.add_theme_stylebox_override("normal", _button_card_style(Color(0.22, 0.92, 0.68, 1.0), Color(0.70, 1.0, 0.86, 0.75)))
	row.add_child(icon)

	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(copy)

	_feedback_title = Label.new()
	_feedback_title.text = "Perfect timing!"
	_feedback_title.add_theme_font_size_override("font_size", 16)
	_feedback_title.add_theme_color_override("font_color", Color(0.30, 0.95, 0.78))
	copy.add_child(_feedback_title)

	_feedback_body = Label.new()
	_feedback_body.text = "Great shot!"
	_feedback_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_body.add_theme_font_size_override("font_size", 14)
	_feedback_body.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))
	copy.add_child(_feedback_body)


func _build_pause_overlay() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.visible = false
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	$HUD.add_child(_pause_overlay)

	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.01, 0.04, 0.08, 0.58)
	_pause_overlay.add_child(scrim)

	var summary := PanelContainer.new()
	summary.anchor_left = 0.0
	summary.anchor_top = 0.0
	summary.offset_left = 34.0
	summary.offset_top = 52.0
	summary.offset_right = 452.0
	summary.offset_bottom = 430.0
	summary.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.11, 0.18, 0.84), Color(0.32, 0.45, 0.58, 0.76)))
	_pause_overlay.add_child(summary)

	var summary_layout := VBoxContainer.new()
	summary_layout.add_theme_constant_override("separation", 16)
	summary.add_child(summary_layout)
	var summary_title := Label.new()
	summary_title.text = "Match Summary"
	summary_title.add_theme_font_size_override("font_size", 22)
	summary_title.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	summary_layout.add_child(summary_title)
	_pause_summary_score_label = Label.new()
	_pause_summary_score_label.text = "Ace 0    AI 0\nFirst to 7 games\nCurrent set 1"
	_pause_summary_score_label.add_theme_font_size_override("font_size", 20)
	_pause_summary_score_label.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0))
	summary_layout.add_child(_pause_summary_score_label)

	var center := PanelContainer.new()
	center.anchor_left = 0.5
	center.anchor_top = 0.5
	center.anchor_right = 0.5
	center.anchor_bottom = 0.5
	center.offset_left = -260.0
	center.offset_top = -330.0
	center.offset_right = 260.0
	center.offset_bottom = 330.0
	center.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.10, 0.17, 0.88), Color(0.32, 0.70, 0.82, 0.78)))
	_pause_overlay.add_child(center)

	var menu_layout := VBoxContainer.new()
	menu_layout.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_layout.add_theme_constant_override("separation", 14)
	center.add_child(menu_layout)

	var pause_icon := Label.new()
	pause_icon.text = "II"
	pause_icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_icon.add_theme_font_size_override("font_size", 52)
	pause_icon.add_theme_color_override("font_color", Color(0.30, 0.95, 0.78))
	menu_layout.add_child(pause_icon)

	var paused := Label.new()
	paused.text = "Paused"
	paused.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	paused.add_theme_font_size_override("font_size", 42)
	paused.add_theme_color_override("font_color", Color(0.98, 1.0, 1.0))
	menu_layout.add_child(paused)

	var pause_hint := Label.new()
	pause_hint.text = "Take a break. You can resume whenever you're ready."
	pause_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pause_hint.add_theme_font_size_override("font_size", 17)
	pause_hint.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	menu_layout.add_child(pause_hint)

	menu_layout.add_child(_overlay_button(">  Resume", Callable(self, "_resume_match"), true))
	menu_layout.add_child(_overlay_button("<  Restart Match", Callable(self, "_restart_current_game")))
	menu_layout.add_child(_overlay_button("Controls", Callable(self, "_noop_overlay_action")))
	menu_layout.add_child(_overlay_button("Audio", Callable(self, "_noop_overlay_action")))
	menu_layout.add_child(_overlay_button("^  Return to Menu", Callable(self, "_return_to_menu")))

	var phone := PanelContainer.new()
	phone.anchor_left = 1.0
	phone.anchor_top = 0.0
	phone.anchor_right = 1.0
	phone.offset_left = -530.0
	phone.offset_top = 52.0
	phone.offset_right = -34.0
	phone.offset_bottom = 520.0
	phone.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.11, 0.18, 0.86), Color(0.32, 0.45, 0.58, 0.76)))
	_pause_overlay.add_child(phone)

	var phone_layout := VBoxContainer.new()
	phone_layout.add_theme_constant_override("separation", 14)
	phone.add_child(phone_layout)
	var phone_title := Label.new()
	phone_title.text = "Phone Connection"
	phone_title.add_theme_font_size_override("font_size", 24)
	phone_title.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	phone_layout.add_child(phone_title)
	_pause_phone_label = Label.new()
	_pause_phone_label.text = "Player 1: waiting\nPlayer 2: inactive\n\nControls Reminder\nP1 Serve: Space or phone serve starts the point\nArrows move, double-tap Left/Right swings"
	_pause_phone_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_phone_label.add_theme_font_size_override("font_size", 16)
	_pause_phone_label.add_theme_color_override("font_color", Color(0.78, 0.86, 0.94))
	phone_layout.add_child(_pause_phone_label)


func _build_results_overlay() -> void:
	_results_overlay = Control.new()
	_results_overlay.name = "ResultsOverlay"
	_results_overlay.visible = false
	_results_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	$HUD.add_child(_results_overlay)

	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.01, 0.04, 0.08, 0.78)
	_results_overlay.add_child(scrim)

	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.offset_left = 52.0
	layout.offset_top = 44.0
	layout.offset_right = -52.0
	layout.offset_bottom = -36.0
	layout.add_theme_constant_override("separation", 22)
	_results_overlay.add_child(layout)

	var heading := Label.new()
	heading.text = "MATCH RESULTS"
	heading.add_theme_font_size_override("font_size", 24)
	heading.add_theme_color_override("font_color", Color(0.30, 0.95, 0.78))
	layout.add_child(heading)

	_results_title = Label.new()
	_results_title.text = "VICTORY!"
	_results_title.add_theme_font_size_override("font_size", 64)
	_results_title.add_theme_color_override("font_color", Color(0.98, 1.0, 1.0))
	layout.add_child(_results_title)

	_results_score_label = Label.new()
	_results_score_label.text = "Ace 0  |  AI 0"
	_results_score_label.add_theme_font_size_override("font_size", 28)
	_results_score_label.add_theme_color_override("font_color", Color(0.86, 0.92, 1.0))
	layout.add_child(_results_score_label)

	var hero := PanelContainer.new()
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.custom_minimum_size = Vector2(0, 250)
	hero.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.13, 0.18, 0.72), Color(0.30, 0.95, 0.78, 0.74)))
	layout.add_child(hero)
	var hero_label := Label.new()
	hero_label.text = "Ace\nHEADBAND KIT\nMVP PERFORMANCE!"
	hero_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hero_label.add_theme_font_size_override("font_size", 40)
	hero_label.add_theme_color_override("font_color", Color(0.98, 1.0, 1.0))
	hero.add_child(hero_label)

	_results_stats_label = Label.new()
	_results_stats_label.text = "Rallies won 0    Perfect hits 0    Aces 0    Longest rally 0"
	_results_stats_label.add_theme_font_size_override("font_size", 22)
	_results_stats_label.add_theme_color_override("font_color", Color(0.82, 0.90, 1.0))
	layout.add_child(_results_stats_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 20)
	layout.add_child(buttons)
	buttons.add_child(_overlay_button("<  Rematch", Callable(self, "_restart_current_game"), true))
	buttons.add_child(_overlay_button("Change Character", Callable(self, "_return_to_menu")))
	buttons.add_child(_overlay_button("^  Return to Menu", Callable(self, "_return_to_menu")))


func _overlay_button(text: String, callback: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(250, 58)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 20)
	if primary:
		button.add_theme_stylebox_override("normal", _button_card_style(Color(0.24, 0.86, 0.70, 1.0), Color(0.60, 1.0, 0.86, 0.75)))
		button.add_theme_stylebox_override("hover", _button_card_style(Color(0.32, 0.94, 0.78, 1.0), Color(0.75, 1.0, 0.92, 0.9)))
		button.add_theme_color_override("font_color", Color(0.02, 0.08, 0.12))
	else:
		button.add_theme_stylebox_override("normal", _button_card_style(Color(0.04, 0.09, 0.15, 0.84), Color(0.32, 0.45, 0.58, 0.74)))
		button.add_theme_stylebox_override("hover", _button_card_style(Color(0.06, 0.13, 0.21, 0.9), Color(0.45, 0.66, 0.86, 0.86)))
		button.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))
	button.pressed.connect(callback)
	return button


func _open_pause_menu() -> void:
	_set_match_paused(true)


func _resume_match() -> void:
	_set_match_paused(false)


func _noop_overlay_action() -> void:
	pass


func _set_match_paused(paused: bool) -> void:
	_match_paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused
	_set_game_hud_visible(not paused)
	if _active_game != null:
		_active_game.process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT


func _set_game_hud_visible(visible: bool) -> void:
	if shell_layer.visible or (_results_overlay != null and _results_overlay.visible):
		visible = false
	status_panel.visible = visible
	if _hud_actions != null:
		_hud_actions.visible = visible
	if _rule_pill != null:
		_rule_pill.visible = visible
	if _feedback_toast != null and not visible:
		_feedback_toast.visible = false


func _reset_match_ui_state() -> void:
	_match_paused = false
	_last_match_status = ""
	_last_player_score = 0
	_last_ai_score = 0
	_rallies_won = 0
	_perfect_hits = 0
	_aces = 0
	_longest_rally = 0
	_current_rally_hits = 0
	if _pause_overlay != null:
		_pause_overlay.visible = false
	if _results_overlay != null:
		_results_overlay.visible = false
	if _feedback_toast != null:
		_feedback_toast.visible = false


func _update_match_stats(status: String) -> void:
	var player_score := _extract_score(status, "P1")
	var ai_score := _extract_score(status, "AI")
	if player_score > _last_player_score:
		_rallies_won += player_score - _last_player_score
	if player_score != _last_player_score or ai_score != _last_ai_score:
		_longest_rally = max(_longest_rally, _current_rally_hits)
		_current_rally_hits = 0
	if status.find("Rally:") >= 0 or status.find("State rally") >= 0:
		_current_rally_hits += 1
	var message := _last_status_line(status).to_lower()
	if message.find("great") >= 0 or message.find("perfect") >= 0 or message.find("clean") >= 0:
		_perfect_hits += 1
	if message.find("serve in") >= 0:
		_aces = max(_aces, int(ceil(float(player_score) * 0.4)))
	_last_player_score = player_score
	_last_ai_score = ai_score


func _refresh_pause_overlay(status: String) -> void:
	if _pause_summary_score_label == null:
		return
	_pause_summary_score_label.text = "Ace %d    AI %d\nFirst to %d games          %s\nCurrent set                         1" % [
		_extract_score(status, "P1"),
		_extract_score(status, "AI"),
		_extract_first_to(status),
		"Win by 2" if status.find("win by 2") >= 0 else "Win by 2 off",
	]
	if _pause_phone_label != null:
		_pause_phone_label.text = "Player 1: %s\nPlayer 2: %s\n\nControls Reminder\nP1 Serve: Space or phone serve starts the point\nArrows move, double-tap Left/Right swings" % [
			motion_input_client.get_player_status(1),
			"inactive" if _player_count == 1 else motion_input_client.get_player_status(2),
		]


func _show_results_screen(status: String) -> void:
	_set_match_paused(false)
	if _active_game != null:
		_active_game.process_mode = Node.PROCESS_MODE_DISABLED
	if _hud_actions != null:
		_hud_actions.visible = false
	status_panel.visible = false
	if _rule_pill != null:
		_rule_pill.visible = false
	if _feedback_toast != null:
		_feedback_toast.visible = false
	if _results_overlay != null:
		_results_overlay.visible = true
	var player_score := _extract_score(status, "P1")
	var ai_score := _extract_score(status, "AI")
	var player_won := player_score >= ai_score
	_results_title.text = "VICTORY!" if player_won else "DEFEAT"
	_results_score_label.text = "Ace %d  |  AI %d" % [player_score, ai_score]
	_results_stats_label.text = "Rallies won %d    Perfect hits %d    Aces %d    Longest rally %d" % [
		_rallies_won,
		_perfect_hits,
		_aces,
		max(_longest_rally, _current_rally_hits),
	]


func _update_setup_layout() -> void:
	if _setup_layout == null or _setup_scroll == null:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var compact := viewport_size.x < 900.0
	var margin := 14.0 if compact else 28.0
	var scrollbar_allowance := 24.0 if compact else 0.0
	_setup_layout.columns = 1 if compact else 2
	_setup_scroll.offset_left = margin
	_setup_scroll.offset_top = margin
	_setup_scroll.offset_right = -margin
	_setup_scroll.offset_bottom = -margin
	_setup_layout.custom_minimum_size = Vector2(max(viewport_size.x - margin * 2.0 - scrollbar_allowance, 300.0), 0.0)
	if _mode_panel != null:
		_mode_panel.custom_minimum_size = Vector2(300.0 if compact else 470.0, 0.0)
	if _pairing_panel != null:
		_pairing_panel.custom_minimum_size = Vector2(300.0 if compact else 540.0, 0.0)


func _update_hud_layout() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var compact := viewport_size.x < 760.0
	status_panel.offset_left = 12.0 if compact else 18.0
	status_panel.offset_top = 12.0 if compact else 16.0
	status_panel.offset_right = min(viewport_size.x - 12.0, 470.0)
	status_panel.offset_bottom = 360.0 if compact else 390.0
	if _hud_actions == null:
		return
	if compact:
		_hud_actions.anchor_left = 0.0
		_hud_actions.anchor_right = 0.0
		_hud_actions.offset_left = 12.0
		_hud_actions.offset_top = 164.0
		_hud_actions.offset_right = 260.0
		_hud_actions.offset_bottom = 212.0
	else:
		_hud_actions.anchor_left = 1.0
		_hud_actions.anchor_right = 1.0
		_hud_actions.offset_left = -324.0
		_hud_actions.offset_top = 26.0
		_hud_actions.offset_right = -28.0
		_hud_actions.offset_bottom = 84.0
	if _rule_pill != null:
		_rule_pill.offset_left = -180.0 if compact else -200.0
		_rule_pill.offset_right = 180.0 if compact else 200.0
		_rule_pill.offset_top = -72.0
		_rule_pill.offset_bottom = -24.0
	if _feedback_toast != null:
		_feedback_toast.visible = _feedback_toast.visible and not compact


func _update_pairing_mode_visibility() -> void:
	for player_id in [1, 2]:
		if not _pairing_status_labels.has(player_id):
			continue
		var active_for_mode: bool = player_id == 1 or _player_count == 2
		var parent_card: CanvasItem = _pairing_status_labels[player_id].get_parent().get_parent().get_parent().get_parent()
		parent_card.modulate = Color(1, 1, 1, 1) if active_for_mode else Color(1, 1, 1, 0.48)
		if not active_for_mode:
			_pairing_status_labels[player_id].text = "Status: inactive until 2P is selected"
		else:
			_pairing_status_labels[player_id].text = "Status: %s" % motion_input_client.get_player_status(player_id)


func _update_orientation_label(player_id: int) -> void:
	if not _pairing_orientation_labels.has(player_id):
		return
	var orientation: Dictionary = _last_orientation_by_player[player_id]
	_pairing_orientation_labels[player_id].text = "alpha %.1f  beta %.1f  gamma %.1f" % [
		float(orientation.get("alpha", 0.0)),
		float(orientation.get("beta", 0.0)),
		float(orientation.get("gamma", 0.0)),
	]


func _request_pairing_qr(player_id: int, qr_image_url: String) -> void:
	if qr_image_url == "" or not _pairing_qr_requests.has(player_id):
		return
	if str(_pairing_qr_image_urls.get(player_id, "")) == qr_image_url:
		return
	_pairing_qr_image_urls[player_id] = qr_image_url
	var request: HTTPRequest = _pairing_qr_requests[player_id]
	if request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		request.cancel_request()
	var error := request.request(qr_image_url)
	if error != OK:
		_pairing_qr_image_urls.erase(player_id)
		_set_pairing_qr_message(player_id, "")


func _on_pairing_qr_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray,
	player_id: int
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_pairing_qr_image_urls.erase(player_id)
		_set_pairing_qr_message(player_id, "")
		return
	if body.size() < 8 or body.slice(0, 4) != PackedByteArray([0x89, 0x50, 0x4e, 0x47]):
		_pairing_qr_image_urls.erase(player_id)
		_set_pairing_qr_message(player_id, "")
		return
	var image := Image.new()
	if image.load_png_from_buffer(body) != OK:
		_pairing_qr_image_urls.erase(player_id)
		_set_pairing_qr_message(player_id, "")
		return
	if _pairing_qr_labels.has(player_id):
		var qr_texture: TextureRect = _pairing_qr_labels[player_id]
		qr_texture.texture = ImageTexture.create_from_image(image)
		_set_pairing_qr_message(player_id, "")


func _set_pairing_qr_from_url(player_id: int, pairing_url: String) -> void:
	if pairing_url == "" or not _pairing_qr_labels.has(player_id):
		return
	if str(_pairing_qr_sources.get(player_id, "")) == pairing_url:
		return
	var qr_texture: TextureRect = _pairing_qr_labels[player_id]
	qr_texture.texture = QrCodeTexture.create_texture(pairing_url)
	_pairing_qr_sources[player_id] = pairing_url
	_set_pairing_qr_message(player_id, "")


func _set_pairing_qr_message(player_id: int, message: String) -> void:
	if not _pairing_qr_messages.has(player_id):
		return
	var label: Label = _pairing_qr_messages[player_id]
	label.text = message
	label.visible = message != ""


func _frame_preview_cameras() -> void:
	var target := Vector3.ZERO
	player_one_camera.look_at(target, Vector3.UP)
	player_two_camera.look_at(target, Vector3.UP)


func _build_shell_arena() -> void:
	_add_box("ShellFloor", Vector3(16.0, 0.12, 16.0), Vector3(0, -0.08, 0), Color(0.15, 0.74, 0.88))
	_build_tennis_shell_court(Vector3(-3.8, 0.08, 0.2))
	_add_box("VolleyPodium", Vector3(4.2, 0.3, 5.0), Vector3(3.8, 0.08, 0.2), Color(0.72, 0.56, 0.28))
	_add_box("CenterRibbon", Vector3(0.18, 0.18, 5.7), Vector3(0, 0.2, 0.2), Color(0.95, 0.95, 0.86))
	_add_ball(Vector3(-3.8, 0.75, 0.2), 0.42, Color(0.9, 1.0, 0.08))
	_add_ball(Vector3(3.8, 0.75, 0.2), 0.48, Color(0.95, 0.92, 0.78))
	_add_box("BackDrop", Vector3(15.0, 4.0, 0.18), Vector3(0, 2.0, -5.0), Color(0.2, 0.32, 0.62))


func _build_tennis_shell_court(origin: Vector3) -> void:
	_add_box("TennisApron", Vector3(4.8, 0.3, 5.6), origin, Color(0.27, 0.66, 0.42))
	_add_box("TennisBlueCourt", Vector3(3.8, 0.08, 4.8), origin + Vector3(0, 0.18, 0), Color(0.08, 0.35, 0.61))
	_add_box("TennisLeftLine", Vector3(0.04, 0.04, 4.8), origin + Vector3(-1.9, 0.24, 0), Color(0.94, 0.96, 0.9))
	_add_box("TennisRightLine", Vector3(0.04, 0.04, 4.8), origin + Vector3(1.9, 0.24, 0), Color(0.94, 0.96, 0.9))
	_add_box("TennisNearLine", Vector3(3.8, 0.04, 0.04), origin + Vector3(0, 0.24, 2.4), Color(0.94, 0.96, 0.9))
	_add_box("TennisFarLine", Vector3(3.8, 0.04, 0.04), origin + Vector3(0, 0.24, -2.4), Color(0.94, 0.96, 0.9))
	_add_box("TennisServiceNear", Vector3(3.2, 0.04, 0.04), origin + Vector3(0, 0.25, 1.05), Color(0.94, 0.96, 0.9))
	_add_box("TennisServiceFar", Vector3(3.2, 0.04, 0.04), origin + Vector3(0, 0.25, -1.05), Color(0.94, 0.96, 0.9))
	_add_box("TennisCenterLine", Vector3(0.04, 0.04, 2.1), origin + Vector3(0, 0.26, 0), Color(0.94, 0.96, 0.9))
	_add_box("TennisNet", Vector3(4.1, 0.42, 0.05), origin + Vector3(0, 0.52, 0), Color(0.07, 0.08, 0.1, 0.65))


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
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	return style


func _compact_panel_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := _panel_style(fill, border)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
