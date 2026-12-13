class_name PlayerMotor
extends RefCounted
## Pure infantry movement math (metres, seconds). All tuning values come from GameDefs.infantry().
## Yaw 0 faces -Z (Godot forward); positive yaw turns left.


static func forward(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


static func right(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))


## move.x = strafe right, move.y = forward. Returns the new velocity.
static func compute_velocity(current: Vector3, move: Vector2, yaw: float, on_floor: bool, jump: bool, delta: float, def: InfantryDef = null) -> Vector3:
	var d: InfantryDef = def if def != null else GameDefs.infantry()
	var m: Vector2 = move.limit_length(1.0)
	var wish: Vector3 = (right(yaw) * m.x + forward(yaw) * m.y) * d.walk_speed
	var horizontal := Vector3(current.x, 0.0, current.z)
	var accel: float = d.ground_accel if on_floor else d.air_accel
	horizontal = horizontal.move_toward(wish, accel * delta)
	var vy: float = current.y
	if on_floor:
		vy = d.jump_speed if jump else 0.0
	else:
		vy -= d.gravity * delta
	return Vector3(horizontal.x, vy, horizontal.z)


## Tank-style heading so a body faces `direction` (xz-plane).
static func yaw_towards(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)
