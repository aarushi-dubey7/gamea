extends RigidBody3D
class_name TennisBall

signal ball_sleeping

const BALL_RADIUS := 0.22
const SLEEP_SPEED := 0.16
const FLOOR_SLEEP_Y := 0.35
const CONTACT_SLEEP_Y := 1.15

var _sleep_reported := false


func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 8
	continuous_cd = true
	can_sleep = true
	mass = 0.08


func launch(velocity: Vector3) -> void:
	freeze = false
	sleeping = false
	_sleep_reported = false
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO


func stop_at(position_value: Vector3) -> void:
	freeze = true
	global_position = position_value
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = true
	_sleep_reported = false


func reset_and_launch(position_value: Vector3, velocity: Vector3) -> void:
	stop_at(position_value)
	launch(velocity)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _sleep_reported:
		return
	var low_contact := state.get_contact_count() > 0 and state.transform.origin.y <= CONTACT_SLEEP_Y
	if state.linear_velocity.length() < SLEEP_SPEED and (state.transform.origin.y <= FLOOR_SLEEP_Y or low_contact):
		_sleep_reported = true
		ball_sleeping.emit()
