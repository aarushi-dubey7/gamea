extends Node3D
class_name VolleyballGame

signal status_changed(status: String)

var enabled := false


func start_placeholder() -> void:
	enabled = true
	status_changed.emit("Volleyball 2v2 placeholder ready")

