class_name ServerTickVehicles
extends RefCounted
## Tick Phase 3 (Contract 1): skid-steer tank driving, calibrated 4-ray hull
## suspension, kill-plane reset, and seated occupant position sync — gated by ActionOwner.


static func step(state: ServerState, delta: float) -> void:
	var veh_def: VehicleDefs.VehicleSpec = GameDefs.default_vehicle()
	var kill_y: float = GameDefs.infantry().kill_y
	for v: ServerState.ServerVehicle in state.vehicles:
		var throttle: float = 0.0
		var steer: float = 0.0
		if v.driver != 0 and state.players.has(v.driver):
			var d: ServerState.ServerPlayer = state.players[v.driver]
			if ActionOwner.can_drive_vehicle(d.seat.mode) and d.seat.vehicle_id == v.id:
				throttle = d.move.y
				steer = d.move.x
		v.speed = TankDriveModel.step_speed(v.speed, throttle, delta)
		v.yaw = wrapf(v.yaw + TankDriveModel.yaw_rate(steer, v.speed) * delta, -PI, PI)
		var b: CharacterBody3D = v.body
		b.rotation = Vector3(0.0, v.yaw, 0.0)
		var fwd: Vector3 = PlayerMotor.forward(v.yaw)
		var vy: float = 0.0 if b.is_on_floor() else b.velocity.y - veh_def.gravity * delta
		b.velocity = fwd * v.speed + Vector3.UP * vy
		b.move_and_slide()
		# Hitting a wall bleeds speed instead of silently storing it.
		var real_fwd: float = b.get_real_velocity().dot(fwd)
		if absf(real_fwd) < absf(v.speed) - 0.5:
			v.speed = real_fwd
		_update_suspension(state, v, delta)
		if b.global_position.y < kill_y:
			state.reset_vehicle(v)
		if v.driver != 0 and state.players.has(v.driver):
			var occ: ServerState.ServerPlayer = state.players[v.driver]
			if ActionOwner.is_in_vehicle(occ.seat.mode):
				occ.body.global_position = b.global_position + veh_def.driver_seat_offset


## Four corner rays -> hull pitch/roll and hull height (the "raycast" in raycast vehicle).
static func _update_suspension(state: ServerState, v: ServerState.ServerVehicle, delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = v.body.get_world_3d().direct_space_state
	var susp: VehicleDefs.SuspensionSpec = GameDefs.default_vehicle().suspension
	var b := Basis(Vector3.UP, v.yaw)
	var origin: Vector3 = v.body.global_position
	var heights := PackedFloat32Array()
	var sum: float = 0.0
	for off: Vector3 in TankSuspension.corner_offsets():
		var p: Vector3 = origin + b * off
		state.ray.from = p + Vector3.UP * susp.ray_up
		state.ray.to = p - Vector3.UP * susp.ray_down
		var hit: Dictionary = space.intersect_ray(state.ray)
		var h: float = origin.y
		if not hit.is_empty():
			var hp: Vector3 = hit["position"]
			h = hp.y
		heights.append(h)
		sum += h
	var tilt: Vector2 = TankSuspension.tilt_from_heights(heights[0], heights[1], heights[2], heights[3])
	v.pitch = TankSuspension.smooth_angle(v.pitch, tilt.x, delta)
	v.roll = TankSuspension.smooth_angle(v.roll, tilt.y, delta)
	v.hull_y = TankSuspension.smooth_height(v.hull_y, maxf(sum / 4.0, origin.y), delta)
