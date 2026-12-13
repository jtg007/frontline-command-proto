class_name TankSuspension
extends RefCounted
## Raycast suspension: four corner rays sample the ground; the hull is tilted to match.
## Pure math with tick-rate-invariant exponential smoothing via TickConfig.exp_alpha().


## Local corner offsets: front-left, front-right, rear-left, rear-right (front = -Z).
static func corner_offsets(spec: VehicleDefs.VehicleSpec = null) -> Array[Vector3]:
	var s: VehicleDefs.SuspensionSpec = (spec if spec != null else GameDefs.default_vehicle()).suspension
	return [
		Vector3(-s.half_width, 0.0, -s.half_length),
		Vector3(s.half_width, 0.0, -s.half_length),
		Vector3(-s.half_width, 0.0, s.half_length),
		Vector3(s.half_width, 0.0, s.half_length),
	]


## Returns Vector2(pitch, roll). pitch > 0 = nose up; roll > 0 = right side up
## (rotation about local +Z).
static func tilt_from_heights(front_left: float, front_right: float, rear_left: float, rear_right: float, spec: VehicleDefs.VehicleSpec = null) -> Vector2:
	var s: VehicleDefs.SuspensionSpec = (spec if spec != null else GameDefs.default_vehicle()).suspension
	var front: float = (front_left + front_right) * 0.5
	var rear: float = (rear_left + rear_right) * 0.5
	var left: float = (front_left + rear_left) * 0.5
	var right: float = (front_right + rear_right) * 0.5
	var pitch: float = atan2(front - rear, s.half_length * 2.0)
	var roll: float = atan2(right - left, s.half_width * 2.0)
	return Vector2(pitch, roll)


static func tilt_alpha(delta: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	var s: VehicleDefs.SuspensionSpec = (spec if spec != null else GameDefs.default_vehicle()).suspension
	return TickConfig.exp_alpha(s.tilt_smooth_rate, delta)


static func height_alpha(delta: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	var s: VehicleDefs.SuspensionSpec = (spec if spec != null else GameDefs.default_vehicle()).suspension
	return TickConfig.exp_alpha(s.height_smooth_rate, delta)


static func smooth_angle(current: float, target: float, delta: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	return lerpf(current, target, tilt_alpha(delta, spec))


static func smooth_height(current: float, target: float, delta: float, spec: VehicleDefs.VehicleSpec = null) -> float:
	return lerpf(current, target, height_alpha(delta, spec))


## Hull orientation used by both the server (ground clearance) and the client visual.
static func hull_basis(yaw: float, pitch: float, roll: float) -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
