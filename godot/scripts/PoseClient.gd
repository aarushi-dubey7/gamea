extends Node

signal gesture_received(event: Dictionary)
signal debug_pose_received(event: Dictionary)
signal phone_orientation_received(event: Dictionary)
signal connection_changed(status: String)

@export var url: String = "ws://127.0.0.1:8765"
@export var reconnect_seconds: float = 2.0

var _socket := WebSocketPeer.new()
var _connected := false
var _reconnect_timer := 0.0


func _ready() -> void:
	_connect()


func _process(delta: float) -> void:
	_socket.poll()
	var state := _socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			connection_changed.emit("connected")
		_read_packets()
	elif state == WebSocketPeer.STATE_CLOSED:
		if _connected:
			_connected = false
			connection_changed.emit("disconnected")
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_connect()


func _connect() -> void:
	_reconnect_timer = reconnect_seconds
	var error := _socket.connect_to_url(url)
	if error != OK:
		connection_changed.emit("connect failed")


func _read_packets() -> void:
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet().get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(packet)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var event := parsed as Dictionary
		if event.get("type", "") == "status":
			connection_changed.emit(str(event.get("status", "connected")))
		elif event.get("type", "") == "controller_status":
			var player_id := _normalized_player_id(event)
			connection_changed.emit("phone p%d %s" % [player_id, str(event.get("status", "unknown"))])
		elif event.get("type", "") == "phone_orientation":
			event["player_id"] = _normalized_player_id(event)
			phone_orientation_received.emit(event)
		elif event.get("type", "") == "debug_pose":
			event["player_id"] = _normalized_player_id(event)
			debug_pose_received.emit(event)
		elif _is_valid_gesture(event):
			event["player_id"] = _normalized_player_id(event)
			gesture_received.emit(event)


func _is_valid_gesture(event: Dictionary) -> bool:
	return event.has("gesture") and event.has("power") and event.has("direction") and event.has("confidence")


func _normalized_player_id(event: Dictionary) -> int:
	return clampi(int(event.get("player_id", 1)), 1, 2)
