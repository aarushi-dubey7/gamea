extends SceneTree

const DEFAULT_OUTPUT_PATH := "user://current-scene.png"
const PREVIEW_SCENE_PATH := "res://scenes/Main.tscn"
const PREVIEW_SIZE := Vector2i(1280, 720)


func _initialize() -> void:
	call_deferred("_capture_preview")


func _capture_preview() -> void:
	root.size = _preview_size_from_args()

	var packed_scene: PackedScene = load(PREVIEW_SCENE_PATH)
	if packed_scene == null:
		printerr("Could not load preview scene: %s" % PREVIEW_SCENE_PATH)
		quit(1)
		return

	var scene := packed_scene.instantiate()
	root.add_child(scene)
	if scene.has_node("LoadingLayer"):
		scene.get_node("LoadingLayer").visible = false

	for frame in 60:
		await process_frame

	var texture := root.get_texture()
	var image := texture.get_image() if texture != null else null
	if image == null:
		printerr("Could not capture preview screenshot. The active display driver did not expose a viewport image.")
		quit(1)
		return

	var output_path := _output_path_from_args()
	var error := image.save_png(output_path)
	if error != OK:
		printerr("Could not save preview screenshot to %s. Error: %s" % [output_path, error])
		quit(1)
		return

	print("Saved preview screenshot to %s" % ProjectSettings.globalize_path(output_path))
	quit(0)


func _output_path_from_args() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			return argument.trim_prefix("--output=")
	return DEFAULT_OUTPUT_PATH


func _preview_size_from_args() -> Vector2i:
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--size="):
			continue
		var raw_size := argument.trim_prefix("--size=")
		var parts := raw_size.split("x")
		if parts.size() != 2:
			continue
		var width: int = max(int(parts[0]), 320)
		var height: int = max(int(parts[1]), 480)
		return Vector2i(width, height)
	return PREVIEW_SIZE
