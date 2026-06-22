extends RigidBody3D
class_name TennisBall

signal ball_sleeping


func launch(velocity: Vector3) -> void:
	sleeping = false
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO


func stop_at(position_value: Vector3) -> void:
	position = position_value
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = true


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if state.linear_velocity.length() < 0.1 and global_position.y <= 0.35:
		ball_sleeping.emit()

