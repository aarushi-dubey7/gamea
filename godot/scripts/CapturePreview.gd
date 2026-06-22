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
	await process_frame
	_apply_preview_screen(scene)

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


func _apply_preview_screen(scene: Node) -> void:
	var screen := _screen_from_args()
	if screen == "":
		return
	if screen in ["game", "pause", "results"] and scene.has_method("_launch_selected_game"):
		scene.call("_launch_selected_game")
		await process_frame
		await process_frame
	if screen == "pause" and scene.has_method("_set_match_paused"):
		scene.call("_set_match_paused", true)
	if screen == "results" and scene.has_method("_show_results_screen"):
		var fake_status := "Motion Sports Tennis - 1P vs deterministic AI\nPhone motion preview | Last P1 serve | Timing point | Last hit Player\nScore P1 7 - AI 4 | State match_ended | First to 7 win by 2 | Aim P1 0.00 P2 0.00\nBall z 0.0 vx 0.0 vz 0.0\nMatch ended: Player wins\nP1 Space/F/B + A/D aim + arrows move + double-tap Left/Right swing | P2 gated until 2P Local"
		scene.call("_show_results_screen", fake_status)


func _screen_from_args() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--screen="):
			return argument.trim_prefix("--screen=")
	return ""
