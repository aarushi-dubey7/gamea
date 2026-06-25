extends Node

signal gesture_received(event: Dictionary)
signal motion_received(event: Dictionary)
signal pairing_changed(player_id: int, status: String, pairing_url: String, qr_image_url: String)
signal connection_changed(status: String)

@export var url: String = "ws://127.0.0.1:8765"
@export var fallback_pairing_base_url: String = "http://127.0.0.1:8766"
@export var reconnect_seconds: float = 2.0

var _socket := WebSocketPeer.new()
var _connected := false
var _reconnect_timer := 0.0
var _last_connection_status := ""
var _player_status := {
	1: {"status": "waiting", "pairing_url": "", "qr_image_url": ""},
	2: {"status": "waiting", "pairing_url": "", "qr_image_url": ""},
}
var _last_motion_by_player := {}
var _last_swing_msec_by_player := {1: 0, 2: 0}


func _ready() -> void:
	_seed_pairing_urls()
	_connect()


func _process(delta: float) -> void:
	_socket.poll()
	var state := _socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			_emit_connection_status("connected")
		_read_packets()
	elif state == WebSocketPeer.STATE_CLOSED:
		if _connected:
			_connected = false
			_emit_connection_status("disconnected")
			_set_all_player_status("waiting")
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_connect()


func get_pairing_url(player_id: int) -> String:
	var normalized := _normalized_player_id({"player_id": player_id})
	return str(_player_status.get(normalized, {}).get("pairing_url", ""))


func get_qr_image_url(player_id: int) -> String:
	var normalized := _normalized_player_id({"player_id": player_id})
	return str(_player_status.get(normalized, {}).get("qr_image_url", ""))


func get_player_status(player_id: int) -> String:
	var normalized := _normalized_player_id({"player_id": player_id})
	return str(_player_status.get(normalized, {}).get("status", "waiting"))


func _connect() -> void:
	_reconnect_timer = reconnect_seconds
	var error := _socket.connect_to_url(url)
	if error != OK:
		_emit_connection_status("connect failed")


func _read_packets() -> void:
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet().get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(packet)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		_handle_server_event(parsed as Dictionary)


func _handle_server_event(event: Dictionary) -> void:
	var event_type := str(event.get("type", ""))
	match event_type:
		"status":
			_emit_connection_status(str(event.get("status", "connected")))
			_update_pairing_from_status(event)
		"phone_status":
			_update_phone_status_event(event)
		"phone_motion", "motion", "orientation":
			_handle_motion_event(event)
		"debug_pose":
			pass
		_:
			if _is_valid_gesture(event):
				event["player_id"] = _normalized_player_id(event)
				gesture_received.emit(event)


func _handle_motion_event(event: Dictionary) -> void:
	event["player_id"] = _normalized_player_id(event)
	event["alpha"] = float(event.get("alpha", 0.0))
	event["beta"] = float(event.get("beta", 0.0))
	event["gamma"] = float(event.get("gamma", 0.0))
	event["direction"] = clamp(float(event.get("direction", event["gamma"] / 45.0)), -1.0, 1.0)
	event["accel_strength"] = max(0.0, float(event.get("accel_strength", 0.0)))
	event["rotation_speed"] = max(0.0, float(event.get("rotation_speed", 0.0)))
	event["tilt_x"] = float(event.get("tilt_x", event["gamma"]))
	event["tilt_y"] = float(event.get("tilt_y", event["beta"]))
	event["motion_x"] = float(event.get("motion_x", 0.0))
	event["motion_y"] = float(event.get("motion_y", 0.0))
	event["motion_z"] = float(event.get("motion_z", 0.0))
	event["source"] = str(event.get("source", "phone"))
	_last_motion_by_player[event["player_id"]] = event.duplicate(true)
	motion_received.emit(event)

	if _is_valid_gesture(event):
		_emit_phone_gesture(event)


func _emit_phone_gesture(event: Dictionary) -> void:
	var player_id := _normalized_player_id(event)
	var now := Time.get_ticks_msec()
	var last_msec := int(_last_swing_msec_by_player.get(player_id, 0))
	if now - last_msec < 250:
		return
	_last_swing_msec_by_player[player_id] = now
	var gesture := {
		"type": "gesture",
		"sport": str(event.get("sport", "tennis")),
		"player_id": player_id,
		"gesture": str(event.get("gesture", "forehand")),
		"phase": str(event.get("phase", "completed")),
		"hand": str(event.get("hand", "right")),
		"power": clamp(float(event.get("power", 0.75)), 0.0, 1.0),
		"direction": clamp(float(event.get("direction", 0.0)), -1.0, 1.0),
		"confidence": clamp(float(event.get("confidence", 0.85)), 0.0, 1.0),
		"source": str(event.get("source", "phone")),
		"alpha": float(event.get("alpha", 0.0)),
		"beta": float(event.get("beta", 0.0)),
		"gamma": float(event.get("gamma", 0.0)),
		"accel_strength": max(0.0, float(event.get("accel_strength", 0.0))),
		"rotation_speed": max(0.0, float(event.get("rotation_speed", 0.0))),
		"motion_x": float(event.get("motion_x", 0.0)),
		"motion_y": float(event.get("motion_y", 0.0)),
		"motion_z": float(event.get("motion_z", 0.0)),
	}
	gesture_received.emit(gesture)


func _update_pairing_from_status(event: Dictionary) -> void:
	if event.has("pairing_urls") and typeof(event["pairing_urls"]) == TYPE_DICTIONARY:
		for player_key in event["pairing_urls"].keys():
			var player_id := _normalized_player_id({"player_id": int(player_key)})
			_set_player_pairing_url(player_id, str(event["pairing_urls"][player_key]))
	if event.has("qr_image_urls") and typeof(event["qr_image_urls"]) == TYPE_DICTIONARY:
		for player_key in event["qr_image_urls"].keys():
			var player_id := _normalized_player_id({"player_id": int(player_key)})
			_player_status[player_id]["qr_image_url"] = str(event["qr_image_urls"][player_key])
			_emit_pairing_changed(player_id)
	if event.has("players") and typeof(event["players"]) == TYPE_DICTIONARY:
		for player_key in event["players"].keys():
			var player_id := _normalized_player_id({"player_id": int(player_key)})
			var info: Variant = event["players"][player_key]
			if typeof(info) == TYPE_DICTIONARY:
				_player_status[player_id]["status"] = str(info.get("status", _player_status[player_id]["status"]))
				_emit_pairing_changed(player_id)


func _update_phone_status_event(event: Dictionary) -> void:
	var player_id := _normalized_player_id(event)
	_player_status[player_id]["status"] = str(event.get("status", "waiting"))
	if event.has("pairing_url"):
		_player_status[player_id]["pairing_url"] = str(event["pairing_url"])
	if event.has("qr_image_url"):
		_player_status[player_id]["qr_image_url"] = str(event["qr_image_url"])
	_emit_pairing_changed(player_id)


func _seed_pairing_urls() -> void:
	for player_id in [1, 2]:
		_set_player_pairing_url(player_id, "%s/p%d" % [fallback_pairing_base_url, player_id])
		_player_status[player_id]["status"] = "waiting"
		_emit_pairing_changed(player_id)


func _set_all_player_status(status: String) -> void:
	for player_id in [1, 2]:
		_player_status[player_id]["status"] = status
		_emit_pairing_changed(player_id)


func _set_player_pairing_url(player_id: int, pairing_url: String) -> void:
	_player_status[player_id]["pairing_url"] = pairing_url
	_player_status[player_id]["qr_image_url"] = _qr_image_url_for_pairing_url(pairing_url, player_id)
	_emit_pairing_changed(player_id)


func _emit_pairing_changed(player_id: int) -> void:
	var info: Dictionary = _player_status[player_id]
	pairing_changed.emit(
		player_id,
		str(info.get("status", "waiting")),
		str(info.get("pairing_url", "")),
		str(info.get("qr_image_url", ""))
	)


func _emit_connection_status(status: String) -> void:
	if status == _last_connection_status:
		return
	_last_connection_status = status
	connection_changed.emit(status)


func _is_valid_gesture(event: Dictionary) -> bool:
	return event.has("gesture") and event.has("power") and event.has("direction") and event.has("confidence")


func _normalized_player_id(event: Dictionary) -> int:
	return clampi(int(event.get("player_id", 1)), 1, 2)


func _qr_image_url_for_pairing_url(pairing_url: String, player_id: int) -> String:
	var marker := "/p%d" % player_id
	var marker_index := pairing_url.rfind(marker)
	if marker_index < 0:
		return "%s/qr/p%d.png" % [fallback_pairing_base_url, player_id]
	return "%s/qr/p%d.png" % [pairing_url.substr(0, marker_index), player_id]
