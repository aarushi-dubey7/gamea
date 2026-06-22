extends Node
class_name SplitScreenManager

@export var two_player_enabled := false

var player_one_camera: Camera3D
var player_two_camera: Camera3D


func configure(camera_one: Camera3D, camera_two: Camera3D, enabled: bool) -> void:
	player_one_camera = camera_one
	player_two_camera = camera_two
	two_player_enabled = enabled
	_apply_layout()


func set_two_player_enabled(enabled: bool) -> void:
	two_player_enabled = enabled
	_apply_layout()


func _apply_layout() -> void:
	if player_one_camera == null:
		return

	if not two_player_enabled:
		player_one_camera.current = true
		player_one_camera.set_cull_mask_value(1, true)
		if player_two_camera != null:
			player_two_camera.current = false
		return

	# Viewport wiring will move to SubViewports when the full UI shell lands.
	# For now this keeps the split-screen decision explicit in the runtime.
	player_one_camera.current = true
	if player_two_camera != null:
		player_two_camera.current = false

