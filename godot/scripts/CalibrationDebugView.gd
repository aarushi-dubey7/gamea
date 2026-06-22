extends CanvasLayer
class_name CalibrationDebugView

signal launch_requested
signal closed
signal player_count_requested(players: int)

const READY_COLOR := Color(0.55, 0.95, 0.45)
const WARN_COLOR := Color(1.0, 0.78, 0.28)
const BAD_COLOR := Color(1.0, 0.35, 0.28)
const MUTED_COLOR := Color(0.66, 0.72, 0.76)
const POINT_NAMES := [
	"nose",
	"left_shoulder",
	"right_shoulder",
	"left_elbow",
	"right_elbow",
	"left_wrist",
	"right_wrist",
	"left_hip",
	"right_hip",
	"left_knee",
	"right_knee",
	"left_ankle",
	"right_ankle",
]
const LIMBS := [
	["left_shoulder", "right_shoulder"],
	["left_shoulder", "left_elbow"],
	["left_elbow", "left_wrist"],
	["right_shoulder", "right_elbow"],
	["right_elbow", "right_wrist"],
	["left_shoulder", "left_hip"],
	["right_shoulder", "right_hip"],
	["left_hip", "right_hip"],
	["left_hip", "left_knee"],
	["left_knee", "left_ankle"],
	["right_hip", "right_knee"],
	["right_knee", "right_ankle"],
]

var bypass_readiness := false
var selected_player_count := 1
var player_camera_assignment := {1: "auto", 2: "auto"}

var _root: Control
var _connection_label: Label
var _mapping_label: Label
var _last_gesture_label: Label
var _readiness_label: Label
var _launch_button: Button
var _bypass_check: CheckBox
var _player_buttons: Dictionary = {}
var _camera_selects: Dictionary = {}
var _player_status_labels: Dictionary = {}
var _pose_canvases: Dictionary = {}
var _pose_details: Dictionary = {}
var _latest_pose_by_player: Dictionary = {}
var _latest_gesture := "none"
var _connection_status := "connecting"
var _known_camera_ids: Array[String] = ["auto"]


func _ready() -> void:
	layer = 12
	visible = false
	_build_ui()
	_refresh_camera_selects()
	_refresh_all()


func configure(players: int, settings: Dictionary = {}) -> void:
	selected_player_count = clampi(players, 1, 2)
	var camera_settings: Dictionary = settings.get("camera", {})
	var assignments: Dictionary = camera_settings.get("player_camera_assignment", {})
	for player_id in [1, 2]:
		var key := str(player_id)
		if assignments.has(key):
			player_camera_assignment[player_id] = str(assignments.get(key, "auto"))
	_refresh_player_buttons()
	_refresh_all()


func set_connection_status(status: String) -> void:
	_connection_status = status
	_refresh_all()


func handle_gesture_event(event: Dictionary) -> void:
	var player_id := _event_player_id(event)
	_latest_gesture = "P%d %s %.2f" % [
		player_id,
		str(event.get("gesture", "gesture")),
		float(event.get("confidence", 0.0)),
	]
	_refresh_all()


func handle_debug_pose_event(event: Dictionary) -> void:
	var normalized := _normalize_pose_event(event)
	var player_id: int = normalized.get("player_id", 1)
	_latest_pose_by_player[player_id] = normalized
	var camera_id: String = normalized.get("camera_id", "auto")
	_register_camera_id(camera_id)
	_register_camera_ids_from_event(event)
	_refresh_all()


func readiness_for_player(player_id: int) -> Dictionary:
	if bypass_readiness:
		return {
			"ready": true,
			"checks": {"bypass": true},
			"summary": "Bypass enabled",
		}

	var pose: Dictionary = _latest_pose_by_player.get(player_id, {})
	if pose.is_empty():
		return {
			"ready": false,
			"checks": {
				"centered": false,
				"body_visible": false,
				"right_hand": false,
				"stance": false,
			},
			"summary": "Waiting for pose",
		}

	var center: Vector2 = pose.get("center", Vector2(-1.0, -1.0))
	var height: float = float(pose.get("body_height", 0.0))
	var landmarks: Dictionary = pose.get("landmarks", {})
	var visible_count := 0
	for point_name in landmarks.keys():
		var point: Dictionary = landmarks.get(point_name, {})
		if float(point.get("visibility", 1.0)) >= 0.45:
			visible_count += 1

	var right_wrist: Dictionary = landmarks.get("right_wrist", {})
	var centered := center.x >= 0.28 and center.x <= 0.72 and center.y >= 0.18 and center.y <= 0.88
	var body_visible := visible_count >= 6 or bool(pose.get("body_visible", false))
	var right_hand := not right_wrist.is_empty() and float(right_wrist.get("visibility", 0.0)) >= 0.45
	var stance := (height >= 0.32 and height <= 0.88) or bool(pose.get("stance_ready", false))
	var ready := centered and body_visible and right_hand and stance
	return {
		"ready": ready,
		"checks": {
			"centered": centered,
			"body_visible": body_visible,
			"right_hand": right_hand,
			"stance": stance,
		},
		"summary": _readiness_summary(center, height, visible_count),
	}


func all_required_ready() -> bool:
	if bypass_readiness:
		return true
	for player_id in range(1, selected_player_count + 1):
		var readiness := readiness_for_player(player_id)
		if not bool(readiness.get("ready", false)):
			return false
	return true


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CalibrationRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.035, 0.045, 0.94)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_bottom", 24)
	_root.add_child(margin)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	margin.add_child(columns)

	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(360, 0)
	left_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.11, 0.14, 0.9), Color(0.88, 0.95, 0.76, 0.84)))
	columns.add_child(left_panel)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left_panel.add_child(left)

	var title := Label.new()
	title.text = "Camera Setup"
	title.add_theme_font_size_override("font_size", 34)
	left.add_child(title)

	_connection_label = _body_label("Pose server: connecting")
	left.add_child(_connection_label)

	left.add_child(_section_label("Players"))
	var player_row := HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 8)
	left.add_child(player_row)
	_player_buttons[1] = _choice_button(player_row, "1P", Callable(self, "_select_one_player"))
	_player_buttons[2] = _choice_button(player_row, "2P", Callable(self, "_select_two_player"))

	left.add_child(_section_label("Camera Assignment"))
	for player_id in [1, 2]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		left.add_child(row)
		var label := _body_label("P%d" % player_id)
		label.custom_minimum_size = Vector2(34, 0)
		row.add_child(label)
		var selector := OptionButton.new()
		selector.custom_minimum_size = Vector2(190, 38)
		selector.item_selected.connect(_on_camera_selected.bind(player_id))
		row.add_child(selector)
		_camera_selects[player_id] = selector

	_mapping_label = _body_label("")
	_mapping_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_mapping_label)

	left.add_child(_section_label("Readiness"))
	_readiness_label = _body_label("")
	_readiness_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_readiness_label)

	_bypass_check = CheckBox.new()
	_bypass_check.text = "Bypass for keyboard or simulated input"
	_bypass_check.toggled.connect(_on_bypass_toggled)
	left.add_child(_bypass_check)

	_last_gesture_label = _body_label("Last gesture: none")
	left.add_child(_last_gesture_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)

	_launch_button = Button.new()
	_launch_button.text = "Start Game"
	_launch_button.custom_minimum_size = Vector2(0, 54)
	_launch_button.add_theme_font_size_override("font_size", 22)
	_launch_button.pressed.connect(_on_launch_pressed)
	left.add_child(_launch_button)

	var close_button := Button.new()
	close_button.text = "Back"
	close_button.custom_minimum_size = Vector2(0, 44)
	close_button.pressed.connect(_on_close_pressed)
	left.add_child(close_button)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	columns.add_child(right)

	for player_id in [1, 2]:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", _panel_style(Color(0.055, 0.078, 0.095, 0.86), Color(0.55, 0.78, 0.86, 0.7)))
		right.add_child(panel)

		var player_layout := HBoxContainer.new()
		player_layout.add_theme_constant_override("separation", 12)
		panel.add_child(player_layout)

		var canvas := PoseCanvas.new()
		canvas.custom_minimum_size = Vector2(360, 245)
		canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
		player_layout.add_child(canvas)
		_pose_canvases[player_id] = canvas

		var details := VBoxContainer.new()
		details.custom_minimum_size = Vector2(300, 0)
		details.size_flags_vertical = Control.SIZE_EXPAND_FILL
		player_layout.add_child(details)

		var player_title := Label.new()
		player_title.text = "Player %d" % player_id
		player_title.add_theme_font_size_override("font_size", 24)
		details.add_child(player_title)

		var status := _body_label("Waiting for pose")
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(status)
		_player_status_labels[player_id] = status

		var pose_text := _body_label("")
		pose_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pose_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
		details.add_child(pose_text)
		_pose_details[player_id] = pose_text


func _choice_button(parent: Node, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(76, 40)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.92, 0.96, 0.82))
	return label


func _body_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.86, 0.91, 0.92))
	return label


func _panel_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	return style


func _select_one_player() -> void:
	selected_player_count = 1
	player_count_requested.emit(1)
	_refresh_all()


func _select_two_player() -> void:
	selected_player_count = 2
	player_count_requested.emit(2)
	_refresh_all()


func _on_camera_selected(index: int, player_id: int) -> void:
	var selector: OptionButton = _camera_selects.get(player_id)
	if selector == null:
		return
	player_camera_assignment[player_id] = selector.get_item_text(index)
	_refresh_all()


func _on_bypass_toggled(enabled: bool) -> void:
	bypass_readiness = enabled
	_refresh_all()


func _on_launch_pressed() -> void:
	launch_requested.emit()


func _on_close_pressed() -> void:
	closed.emit()


func _refresh_all() -> void:
	if _root == null:
		return
	_refresh_player_buttons()
	_refresh_camera_selects()
	if _connection_label != null:
		_connection_label.text = "Pose server: %s" % _connection_status
		_connection_label.add_theme_color_override("font_color", _status_color(_connection_status))
	if _mapping_label != null:
		_mapping_label.text = "Selected mapping: P1 -> %s, P2 -> %s" % [
			str(player_camera_assignment.get(1, "auto")),
			str(player_camera_assignment.get(2, "auto")),
		]
	if _last_gesture_label != null:
		_last_gesture_label.text = "Last gesture: %s" % _latest_gesture
	if _launch_button != null:
		var ready := all_required_ready()
		_launch_button.disabled = not ready
		_launch_button.text = "Start Game" if ready else "Waiting for Player"
	if _readiness_label != null:
		_readiness_label.text = _overall_readiness_text()

	for player_id in [1, 2]:
		var active: bool = int(player_id) <= selected_player_count
		var canvas: PoseCanvas = _pose_canvases.get(player_id)
		if canvas != null:
			canvas.modulate = Color(1, 1, 1, 1) if active else Color(1, 1, 1, 0.42)
			canvas.set_pose(_latest_pose_by_player.get(player_id, {}), readiness_for_player(player_id), active)
		var status_label: Label = _player_status_labels.get(player_id)
		if status_label != null:
			var readiness := readiness_for_player(player_id)
			status_label.text = "%s\n%s" % [
				"Active" if active else "Inactive",
				str(readiness.get("summary", "")),
			]
			status_label.add_theme_color_override("font_color", READY_COLOR if bool(readiness.get("ready", false)) else WARN_COLOR)
		var details_label: Label = _pose_details.get(player_id)
		if details_label != null:
			details_label.text = _pose_details_text(player_id)


func _refresh_player_buttons() -> void:
	for player_id in _player_buttons.keys():
		var button: Button = _player_buttons.get(player_id)
		if button != null:
			button.button_pressed = int(player_id) == selected_player_count


func _refresh_camera_selects() -> void:
	for player_id in [1, 2]:
		var selector: OptionButton = _camera_selects.get(player_id)
		if selector == null:
			continue
		var current := str(player_camera_assignment.get(player_id, "auto"))
		selector.clear()
		for camera_id in _known_camera_ids:
			selector.add_item(camera_id)
		if not _known_camera_ids.has(current):
			selector.add_item(current)
		var selected_index: int = _known_camera_ids.find(current)
		if selected_index == -1:
			selected_index = selector.item_count - 1
		selector.select(selected_index)


func _overall_readiness_text() -> String:
	var chunks: Array[String] = []
	for player_id in range(1, selected_player_count + 1):
		var readiness := readiness_for_player(player_id)
		chunks.append("P%d %s" % [player_id, "ready" if bool(readiness.get("ready", false)) else "not ready"])
	if chunks.is_empty():
		return "No active players"
	return " | ".join(chunks)


func _pose_details_text(player_id: int) -> String:
	var pose: Dictionary = _latest_pose_by_player.get(player_id, {})
	if pose.is_empty():
		return "No debug_pose event yet.\nRun webcam mode with stream_debug_pose_to_godot enabled, or use bypass for keyboard/simulated testing."

	var center: Vector2 = pose.get("center", Vector2(-1.0, -1.0))
	var lines: Array[String] = [
		"Camera: %s" % str(pose.get("camera_id", "auto")),
		"FPS: %.1f  confidence: %.2f" % [float(pose.get("fps", 0.0)), float(pose.get("confidence", 0.0))],
		"Center: %.2f, %.2f  height: %.2f" % [center.x, center.y, float(pose.get("body_height", 0.0))],
	]

	var checks: Dictionary = readiness_for_player(player_id).get("checks", {})
	lines.append("Checks: center %s | body %s | right hand %s | stance %s" % [
		_ok_text(bool(checks.get("centered", false))),
		_ok_text(bool(checks.get("body_visible", false))),
		_ok_text(bool(checks.get("right_hand", false))),
		_ok_text(bool(checks.get("stance", false))),
	])

	var angles: Dictionary = pose.get("angles", {})
	if not angles.is_empty():
		lines.append("Angles: %s" % _dictionary_preview(angles, "%.0f"))

	var landmarks: Dictionary = pose.get("landmarks", {})
	var positions: Array[String] = []
	for name in ["right_wrist", "right_elbow", "right_shoulder", "left_shoulder", "left_hip", "right_hip"]:
		if landmarks.has(name):
			var point: Dictionary = landmarks.get(name, {})
			positions.append("%s %.2f,%.2f v%.2f" % [
				name.replace("_", " "),
				float(point.get("x", 0.0)),
				float(point.get("y", 0.0)),
				float(point.get("visibility", 0.0)),
			])
	if not positions.is_empty():
		lines.append("Positions:\n%s" % "\n".join(positions))

	return "\n".join(lines)


func _dictionary_preview(values: Dictionary, number_format: String) -> String:
	var parts: Array[String] = []
	for key in values.keys():
		var value: Variant = values.get(key)
		if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
			parts.append("%s %s" % [str(key), number_format % float(value)])
		else:
			parts.append("%s %s" % [str(key), str(value)])
	return ", ".join(parts)


func _ok_text(ok: bool) -> String:
	return "ok" if ok else "wait"


func _readiness_summary(center: Vector2, height: float, visible_count: int) -> String:
	return "center %.2f, %.2f | height %.2f | visible %d" % [center.x, center.y, height, visible_count]


func _status_color(status: String) -> Color:
	var lower := status.to_lower()
	if lower.find("ready") >= 0 or lower.find("connected") >= 0:
		return READY_COLOR
	if lower.find("fail") >= 0 or lower.find("unavailable") >= 0 or lower.find("disconnect") >= 0:
		return BAD_COLOR
	return WARN_COLOR


func _register_camera_id(camera_id: String) -> void:
	if camera_id == "":
		camera_id = "auto"
	if not _known_camera_ids.has(camera_id):
		_known_camera_ids.append(camera_id)
		_known_camera_ids.sort()


func _register_camera_ids_from_event(event: Dictionary) -> void:
	var cameras: Variant = event.get("cameras", event.get("camera_ids", []))
	if typeof(cameras) == TYPE_ARRAY:
		for camera in (cameras as Array):
			if typeof(camera) == TYPE_DICTIONARY:
				var camera_dict := camera as Dictionary
				_register_camera_id(str(camera_dict.get("id", camera_dict.get("camera_id", camera_dict.get("index", "auto")))))
			else:
				_register_camera_id(str(camera))


func _normalize_pose_event(event: Dictionary) -> Dictionary:
	var player_id := _event_player_id(event)
	var landmarks := _extract_landmarks(event)
	var center := _extract_center(event, landmarks)
	var body_height := _extract_body_height(event, landmarks)
	var confidence := _extract_confidence(event, landmarks)
	var camera_id := _extract_camera_id(event)
	return {
		"player_id": player_id,
		"camera_id": camera_id,
		"fps": float(event.get("fps", event.get("pose_fps", 0.0))),
		"timestamp": float(event.get("timestamp", 0.0)),
		"landmarks": landmarks,
		"center": center,
		"body_height": body_height,
		"confidence": confidence,
		"angles": _extract_angles(event),
		"body_visible": bool(event.get("body_visible", false)),
		"stance_ready": bool(event.get("stance_ready", false)),
	}


func _extract_landmarks(event: Dictionary) -> Dictionary:
	var landmarks: Dictionary = {}
	var raw: Variant = event.get("landmarks", event.get("points", {}))
	if typeof(raw) == TYPE_DICTIONARY:
		for key in (raw as Dictionary).keys():
			var point := _normalize_point((raw as Dictionary).get(key))
			if not point.is_empty():
				landmarks[str(key)] = point
	elif typeof(raw) == TYPE_ARRAY:
		for value in (raw as Array):
			if typeof(value) != TYPE_DICTIONARY:
				continue
			var value_dict := value as Dictionary
			var name := str(value_dict.get("name", value_dict.get("id", "")))
			var point := _normalize_point(value_dict)
			if name != "" and not point.is_empty():
				landmarks[name] = point

	for name in POINT_NAMES:
		if event.has(name):
			var direct_point := _normalize_point(event.get(name))
			if not direct_point.is_empty():
				landmarks[name] = direct_point
	if event.has("dominant_wrist") and not landmarks.has("right_wrist"):
		landmarks["right_wrist"] = _normalize_point(event.get("dominant_wrist"))
	if event.has("dominant_elbow") and not landmarks.has("right_elbow"):
		landmarks["right_elbow"] = _normalize_point(event.get("dominant_elbow"))
	if event.has("dominant_shoulder") and not landmarks.has("right_shoulder"):
		landmarks["right_shoulder"] = _normalize_point(event.get("dominant_shoulder"))
	return landmarks


func _normalize_point(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_DICTIONARY:
		return {}
	var point := value as Dictionary
	if not point.has("x") or not point.has("y"):
		return {}
	return {
		"x": clampf(float(point.get("x", 0.0)), 0.0, 1.0),
		"y": clampf(float(point.get("y", 0.0)), 0.0, 1.0),
		"z": float(point.get("z", 0.0)),
		"visibility": clampf(float(point.get("visibility", point.get("confidence", 1.0))), 0.0, 1.0),
	}


func _extract_center(event: Dictionary, landmarks: Dictionary) -> Vector2:
	var raw_center: Variant = event.get("center", event.get("body_center", event.get("position", {})))
	var center_point := _normalize_point(raw_center)
	if not center_point.is_empty():
		return Vector2(float(center_point.get("x", 0.5)), float(center_point.get("y", 0.5)))

	if landmarks.is_empty():
		return Vector2(-1.0, -1.0)
	var total := Vector2.ZERO
	var count := 0
	for name in landmarks.keys():
		var point: Dictionary = landmarks.get(name, {})
		total += Vector2(float(point.get("x", 0.0)), float(point.get("y", 0.0)))
		count += 1
	return total / max(1, count)


func _extract_body_height(event: Dictionary, landmarks: Dictionary) -> float:
	if event.has("body_height"):
		return clampf(float(event.get("body_height", 0.0)), 0.0, 1.0)
	var body_box: Variant = event.get("body_box", event.get("bbox", {}))
	if typeof(body_box) == TYPE_DICTIONARY:
		var box := body_box as Dictionary
		if box.has("height"):
			return clampf(float(box.get("height", 0.0)), 0.0, 1.0)
		if box.has("y_min") and box.has("y_max"):
			return clampf(abs(float(box.get("y_max", 0.0)) - float(box.get("y_min", 0.0))), 0.0, 1.0)
	if landmarks.is_empty():
		return 0.0
	var min_y := 1.0
	var max_y := 0.0
	for name in landmarks.keys():
		var point: Dictionary = landmarks.get(name, {})
		var y := float(point.get("y", 0.0))
		min_y = min(min_y, y)
		max_y = max(max_y, y)
	return clampf(max_y - min_y, 0.0, 1.0)


func _extract_confidence(event: Dictionary, landmarks: Dictionary) -> float:
	if event.has("confidence"):
		return clampf(float(event.get("confidence", 0.0)), 0.0, 1.0)
	if landmarks.is_empty():
		return 0.0
	var total := 0.0
	for name in landmarks.keys():
		var point: Dictionary = landmarks.get(name, {})
		total += float(point.get("visibility", 0.0))
	return clampf(total / float(max(1, landmarks.size())), 0.0, 1.0)


func _extract_angles(event: Dictionary) -> Dictionary:
	var angles: Dictionary = {}
	var raw: Variant = event.get("angles", {})
	if typeof(raw) == TYPE_DICTIONARY:
		for key in (raw as Dictionary).keys():
			angles[str(key)] = (raw as Dictionary).get(key)
	for key in event.keys():
		var key_text := str(key)
		if key_text.ends_with("_angle") or key_text.ends_with("_deg"):
			angles[key_text] = event.get(key)
	return angles


func _extract_camera_id(event: Dictionary) -> String:
	for key in ["camera_id", "camera", "source_camera", "device_id", "camera_index"]:
		if event.has(key):
			return str(event.get(key))
	return "auto"


func _event_player_id(event: Dictionary) -> int:
	return clampi(int(event.get("player_id", 1)), 1, 2)


class PoseCanvas:
	extends Control

	var pose: Dictionary = {}
	var readiness: Dictionary = {}
	var active := true

	func set_pose(next_pose: Dictionary, next_readiness: Dictionary, next_active: bool) -> void:
		pose = next_pose
		readiness = next_readiness
		active = next_active
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.025, 0.038, 0.046, 1.0), true)
		_draw_guides(rect)
		if not active:
			_draw_centered_text("Inactive")
			return
		if pose.is_empty():
			_draw_centered_text("Waiting for pose")
			return

		var landmarks: Dictionary = pose.get("landmarks", {})
		for limb in CalibrationDebugView.LIMBS:
			if landmarks.has(limb[0]) and landmarks.has(limb[1]):
				var a := _point_to_screen(landmarks.get(limb[0]))
				var b := _point_to_screen(landmarks.get(limb[1]))
				draw_line(a, b, Color(0.64, 0.84, 0.9, 0.82), 3.0)

		for name in landmarks.keys():
			var point: Dictionary = landmarks.get(name, {})
			var screen_point := _point_to_screen(point)
			var visibility := float(point.get("visibility", 0.0))
			var color := CalibrationDebugView.READY_COLOR if visibility >= 0.45 else CalibrationDebugView.BAD_COLOR
			draw_circle(screen_point, 5.5, color)
			if name == "right_wrist":
				draw_circle(screen_point, 9.0, Color(1.0, 0.92, 0.38, 0.34))

		var center: Vector2 = pose.get("center", Vector2(-1.0, -1.0))
		if center.x >= 0.0:
			var center_screen := Vector2(center.x * size.x, center.y * size.y)
			draw_circle(center_screen, 8.0, Color(1.0, 0.9, 0.25, 0.92))
			draw_line(center_screen + Vector2(-12, 0), center_screen + Vector2(12, 0), Color(1.0, 0.9, 0.25, 0.8), 2)
			draw_line(center_screen + Vector2(0, -12), center_screen + Vector2(0, 12), Color(1.0, 0.9, 0.25, 0.8), 2)

	func _draw_guides(rect: Rect2) -> void:
		var ready_rect := Rect2(size.x * 0.28, size.y * 0.18, size.x * 0.44, size.y * 0.70)
		draw_rect(ready_rect, Color(0.22, 0.42, 0.36, 0.2), true)
		draw_rect(ready_rect, Color(0.72, 0.94, 0.62, 0.55), false, 2.0)
		draw_line(Vector2(size.x * 0.5, 0), Vector2(size.x * 0.5, size.y), Color(1, 1, 1, 0.14), 1)
		draw_line(Vector2(0, size.y * 0.5), Vector2(size.x, size.y * 0.5), Color(1, 1, 1, 0.14), 1)

	func _draw_centered_text(text: String) -> void:
		var font := get_theme_default_font()
		var font_size := 18
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, (size - text_size) * 0.5, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, CalibrationDebugView.MUTED_COLOR)

	func _point_to_screen(point: Dictionary) -> Vector2:
		return Vector2(float(point.get("x", 0.0)) * size.x, float(point.get("y", 0.0)) * size.y)
