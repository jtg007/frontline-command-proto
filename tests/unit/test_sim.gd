extends TestCase


func test_infantry_forward_strafe_and_jump() -> void:
	var dt: float = TickConfig.DT
	var inf: InfantryDef = GameDefs.infantry()
	var v: Vector3 = Vector3.ZERO
	for i: int in range(TickConfig.seconds_to_ticks(1.0)):
		v = PlayerMotor.compute_velocity(v, Vector2(0, 1), 0.0, true, false, dt)
	check_near(v.z, -inf.walk_speed, 0.01, "yaw 0 walks toward -Z at walk speed")
	check_near(v.x, 0.0, 0.001, "no sideways drift")
	var s: Vector3 = PlayerMotor.compute_velocity(Vector3.ZERO, Vector2(1, 0), 0.0, true, false, 1.0)
	check(s.x > 0.0, "strafe right is +X at yaw 0")
	var diag: Vector3 = PlayerMotor.compute_velocity(Vector3.ZERO, Vector2(1, 1), 0.0, true, false, 1.0)
	check(Vector2(diag.x, diag.z).length() <= inf.walk_speed + 0.001, "diagonal not faster")
	check_near(PlayerMotor.compute_velocity(Vector3.ZERO, Vector2.ZERO, 0.0, true, true, dt).y, inf.jump_speed, 0.001, "jump on floor")
	check(PlayerMotor.compute_velocity(Vector3.ZERO, Vector2.ZERO, 0.0, false, true, dt).y < 0.0, "no air jump")


func test_tank_speed_limits_and_coasting() -> void:
	var dt: float = TickConfig.DT
	var tank: VehicleDefs.VehicleSpec = GameDefs.default_vehicle()
	var ten_sec_ticks: int = TickConfig.seconds_to_ticks(10.0)
	var one_sec_ticks: int = TickConfig.seconds_to_ticks(1.0)
	var speed: float = 0.0
	for i: int in range(ten_sec_ticks):
		speed = TankDriveModel.step_speed(speed, 1.0, dt)
	check_near(speed, tank.max_forward_speed, 0.001, "top speed reached, never exceeded")
	for i: int in range(ten_sec_ticks):
		speed = TankDriveModel.step_speed(speed, 0.0, dt)
	check_eq(speed, 0.0, "coasts to a stop")
	for i: int in range(ten_sec_ticks):
		speed = TankDriveModel.step_speed(speed, -1.0, dt)
	check_near(speed, -tank.max_reverse_speed, 0.001, "reverse limit")
	var braking: float = TankDriveModel.step_speed(10.0, -1.0, dt)
	check(braking < 10.0 and braking > 0.0, "opposite throttle brakes first")
	var one_sec: float = 0.0
	for i: int in range(one_sec_ticks):
		one_sec = TankDriveModel.step_speed(one_sec, 1.0, dt)
	check(one_sec >= 10.0, "tank accelerates briskly within 1 s")


func test_mouse_sensitivity_clamping() -> void:
	check_near(ClientInput.clamp_sensitivity(NAN), ClientInput.MOUSE_SENSITIVITY, 0.00001, "NaN falls back to default")
	check_near(ClientInput.clamp_sensitivity(0.0), ClientInput.MIN_MOUSE_SENSITIVITY, 0.00001, "clamps low")
	check_near(ClientInput.clamp_sensitivity(1.0), ClientInput.MAX_MOUSE_SENSITIVITY, 0.00001, "clamps high")
	check_near(ClientInput.clamp_sensitivity(0.0015), 0.0015, 0.00001, "preserves in-range value")


func test_tank_steering_direction() -> void:
	var tank: VehicleDefs.VehicleSpec = GameDefs.default_vehicle()
	check(TankDriveModel.yaw_rate(1.0, 0.0) < 0.0, "steer right decreases yaw (turns clockwise from above)")
	check(absf(TankDriveModel.yaw_rate(1.0, 0.0)) > absf(TankDriveModel.yaw_rate(1.0, tank.max_forward_speed)), "turns tighter when slow")
	check_eq(TankDriveModel.yaw_rate(0.0, 5.0), 0.0, "no steer no turn")


func test_suspension_tilt() -> void:
	var flat: Vector2 = TankSuspension.tilt_from_heights(0, 0, 0, 0)
	check(flat.is_zero_approx(), "flat ground")
	var nose_up: Vector2 = TankSuspension.tilt_from_heights(1, 1, 0, 0)
	check(nose_up.x > 0.0 and is_zero_approx(nose_up.y), "front higher -> positive pitch")
	var right_up: Vector2 = TankSuspension.tilt_from_heights(0, 1, 0, 1)
	check(right_up.y > 0.0 and is_zero_approx(right_up.x), "right higher -> positive roll")
	# Hull basis agrees: with positive pitch the nose (-Z) points upward.
	var nose: Vector3 = TankSuspension.hull_basis(0.0, nose_up.x, 0.0) * Vector3.FORWARD
	check(nose.y > 0.0, "visual nose up")
	var right: Vector3 = TankSuspension.hull_basis(0.0, 0.0, right_up.y) * Vector3.RIGHT
	check(right.y > 0.0, "visual right side up")
