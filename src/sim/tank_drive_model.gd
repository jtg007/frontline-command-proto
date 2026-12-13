class_name TankDriveModel
extends RefCounted
## Pure, deterministic tank drive model (skid steering). All parameters come from VehicleDefs.
## throttle/steer in [-1, 1]; steer > 0 turns right (yaw decreases).


static func step_speed(speed: float, throttle: float, delta: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	var d: VehicleDefs.VehicleSpec = spec if spec != null else GameDefs.default_vehicle()
	var t: float = clampf(throttle, -1.0, 1.0)
	if is_zero_approx(t):
		return move_toward(speed, 0.0, d.coast_deceleration * delta)
	if speed * t < 0.0:
		return move_toward(speed, 0.0, d.brake_deceleration * delta * absf(t))
	# Throttle sets a target speed proportional to the pedal; partial throttle cruises slower.
	var target: float = d.max_forward_speed * t if t > 0.0 else d.max_reverse_speed * t
	if absf(speed) > absf(target):
		return move_toward(speed, target, d.coast_deceleration * delta)
	return move_toward(speed, target, d.acceleration * absf(t) * delta)


static func yaw_rate(steer: float, speed: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	var d: VehicleDefs.VehicleSpec = spec if spec != null else GameDefs.default_vehicle()
	var s: float = clampf(steer, -1.0, 1.0)
	var t: float = clampf(absf(speed) / d.max_forward_speed, 0.0, 1.0)
	return -s * lerpf(d.turn_rate_standing, d.turn_rate_at_speed, t)
