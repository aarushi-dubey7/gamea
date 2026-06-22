extends Node
class_name SplitScreenManager

@export var two_player_enabled := false
@export var split_mode := "off"
@export var split_gap_pixels := 4
@export var split_background := Color(0.03, 0.035, 0.04)

var player_one_camera: Camera3D
var player_two_camera: Camera3D
var _original_parent_one: Node
var _original_parent_two: Node
var _split_layer: CanvasLayer
var _root_control: Control
var _viewport_one: SubViewport
var _viewport_two: SubViewport
var _container_one: SubViewportContainer
var _container_two: SubViewportContainer


func configure(camera_one: Camera3D, camera_two: Camera3D, enabled: bool) -> void:
	player_one_camera = camera_one
	player_two_camera = camera_two
	_capture_original_parents()
	two_player_enabled = enabled
	_apply_layout()


func configure_from_settings(camera_one: Camera3D, camera_two: Camera3D, settings: Dictionary) -> void:
	var multiplayer: Dictionary = settings.get("multiplayer", {})
	split_mode = str(multiplayer.get("split_screen", "off")).to_lower()
	two_player_enabled = bool(multiplayer.get("two_player", false)) and split_mode == "vertical"
	configure(camera_one, camera_two, two_player_enabled)


func set_two_player_enabled(enabled: bool) -> void:
	two_player_enabled = enabled
	_apply_layout()


func _apply_layout() -> void:
	if player_one_camera == null:
		return

	if not two_player_enabled or split_mode != "vertical":
		_teardown_split_view()
		player_one_camera.current = true
		player_one_camera.set_cull_mask_value(1, true)
		if player_two_camera != null:
			player_two_camera.current = false
		return

	_setup_split_view()
	player_one_camera.current = true
	player_one_camera.set_cull_mask_value(1, true)
	if player_two_camera == null:
		return
	player_two_camera.current = true
	player_two_camera.set_cull_mask_value(1, true)


func _setup_split_view() -> void:
	_capture_original_parents()
	if _split_layer == null:
		_split_layer = CanvasLayer.new()
		_split_layer.name = "SplitScreenPreview"
		_split_layer.layer = 10
		add_child(_split_layer)

	if _root_control == null:
		_root_control = Control.new()
		_root_control.name = "VerticalSplitRoot"
		_root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
		_root_control.draw.connect(_draw_split_background)
		_split_layer.add_child(_root_control)

	if _viewport_one == null:
		_viewport_one = _add_viewport_panel("PlayerOneViewport", 0.0, 0.5, true)
	if _viewport_two == null:
		_viewport_two = _add_viewport_panel("PlayerTwoViewport", 0.5, 1.0, false)

	var shared_world := get_viewport().world_3d
	_viewport_one.world_3d = shared_world
	_viewport_two.world_3d = shared_world

	if player_one_camera.get_parent() != _viewport_one:
		player_one_camera.reparent(_viewport_one, true)
	if player_two_camera != null and player_two_camera.get_parent() != _viewport_two:
		player_two_camera.reparent(_viewport_two, true)


func _add_viewport_panel(panel_name: String, anchor_left: float, anchor_right: float, left_side: bool) -> SubViewport:
	var container := SubViewportContainer.new()
	container.name = "%sContainer" % panel_name
	container.stretch = true
	container.anchor_left = anchor_left
	container.anchor_right = anchor_right
	container.anchor_top = 0.0
	container.anchor_bottom = 1.0
	container.offset_left = 0.0
	container.offset_right = 0.0
	container.offset_top = 0.0
	container.offset_bottom = 0.0
	if left_side:
		container.offset_right = -float(split_gap_pixels) * 0.5
		_container_one = container
	else:
		container.offset_left = float(split_gap_pixels) * 0.5
		_container_two = container
	_root_control.add_child(container)

	var viewport := SubViewport.new()
	viewport.name = panel_name
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.physics_object_picking = false
	viewport.transparent_bg = false
	viewport.canvas_cull_mask = 1
	container.add_child(viewport)
	return viewport


func _teardown_split_view() -> void:
	if (
		player_one_camera != null
		and is_instance_valid(_original_parent_one)
		and player_one_camera.get_parent() != _original_parent_one
	):
		player_one_camera.reparent(_original_parent_one, true)
	if (
		player_two_camera != null
		and is_instance_valid(_original_parent_two)
		and player_two_camera.get_parent() != _original_parent_two
	):
		player_two_camera.reparent(_original_parent_two, true)
	if _split_layer != null:
		_split_layer.queue_free()
	_split_layer = null
	_root_control = null
	_viewport_one = null
	_viewport_two = null
	_container_one = null
	_container_two = null


func _capture_original_parents() -> void:
	if player_one_camera != null and player_one_camera.get_parent() != _viewport_one:
		_original_parent_one = player_one_camera.get_parent()
	if player_two_camera != null and player_two_camera.get_parent() != _viewport_two:
		_original_parent_two = player_two_camera.get_parent()


func _draw_split_background() -> void:
	if _root_control == null:
		return
	var rect := Rect2(Vector2.ZERO, _root_control.size)
	_root_control.draw_rect(rect, split_background, true)
	var center_x := _root_control.size.x * 0.5 - float(split_gap_pixels) * 0.5
	_root_control.draw_rect(Rect2(center_x, 0.0, float(split_gap_pixels), _root_control.size.y), Color(0.0, 0.0, 0.0, 1.0), true)
