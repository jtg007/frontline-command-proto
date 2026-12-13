extends TestCase
## Verifies TickConfig time conversions, exponential smoothing invariance,
## and 30 Hz vs 60 Hz simulation equivalence (Contract 3).

const HZ_30: int = 30
const HZ_60: int = 60


func test_seconds_and_ticks_conversions() -> void:
	check_eq(TickConfig.SIM_TICK_HZ, HZ_30, "Etappe 1A keeps 30 Hz sim baseline")
	check_eq(TickConfig.SNAPSHOT_HZ, 15, "Etappe 1A keeps 15 Hz snapshots baseline")
	check_eq(TickConfig.SNAPSHOT_INTERVAL_TICKS, 2, "snapshot stride matches 30/15")
	check_eq(TickConfig.seconds_to_ticks(0.0, HZ_30), 0, "zero seconds -> 0 ticks")
	check_eq(TickConfig.seconds_to_ticks(-1.0, HZ_30), 0, "negative seconds -> 0 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.001, HZ_30), 1, "tiny positive duration clamps to >= 1 tick")
	check_eq(TickConfig.seconds_to_ticks(3.0, HZ_30), 90, "3.0 s at 30 Hz = 90 ticks")
	check_eq(TickConfig.seconds_to_ticks(3.0, HZ_60), 180, "3.0 s at 60 Hz = 180 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.10, HZ_30), 3, "0.10 s at 30 Hz = 3 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.10, HZ_60), 6, "0.10 s at 60 Hz = 6 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.15, HZ_30), 5, "0.15 s at 30 Hz = 5 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.15, HZ_60), 9, "0.15 s at 60 Hz = 9 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.40, HZ_30), 12, "0.40 s at 30 Hz = 12 ticks")
	check_eq(TickConfig.seconds_to_ticks(0.40, HZ_60), 24, "0.40 s at 60 Hz = 24 ticks")
	check_near(TickConfig.ticks_to_seconds(90, HZ_30), 3.0, 0.0001, "90 ticks at 30 Hz = 3.0 s")
	check_near(TickConfig.ticks_to_seconds(180, HZ_60), 3.0, 0.0001, "180 ticks at 60 Hz = 3.0 s")


func test_exp_alpha_calibration_and_rate_invariance() -> void:
	check_eq(TickConfig.exp_alpha(0.0, TickConfig.DT), 0.0, "zero rate -> alpha 0")
	check_eq(TickConfig.exp_alpha(10.0, 0.0), 0.0, "zero dt -> alpha 0")
	# Exact calibration match against legacy 30 Hz per-tick factors (0.35 tilt, 0.50 hull_y).
	check_near(TankSuspension.tilt_alpha(TickConfig.dt_for_hz(HZ_30)), 0.35, 0.0001, "tilt alpha at 30 Hz == 0.35")
	check_near(TankSuspension.height_alpha(TickConfig.dt_for_hz(HZ_30)), 0.50, 0.0001, "height alpha at 30 Hz == 0.50")

	# Analytical convergence over 0.2 s and 1.0 s must match identically at 30 Hz and 60 Hz.
	var dt30: float = TickConfig.dt_for_hz(HZ_30)
	var dt60: float = TickConfig.dt_for_hz(HZ_60)
	for duration: float in [0.2, 1.0]:
		var v30: float = 0.0
		for i: int in range(TickConfig.seconds_to_ticks(duration, HZ_30)):
			v30 = lerpf(v30, 1.0, TickConfig.exp_alpha(6.0, dt30))
		var v60: float = 0.0
		for i: int in range(TickConfig.seconds_to_ticks(duration, HZ_60)):
			v60 = lerpf(v60, 1.0, TickConfig.exp_alpha(6.0, dt60))
		check_near(v30, v60, 0.0001, "exp_alpha convergence identical at 30 Hz vs 60 Hz (%.1fs)" % duration)


func test_suspension_and_tank_drive_consistent_at_30hz_and_60hz() -> void:
	var dt30: float = TickConfig.dt_for_hz(HZ_30)
	var dt60: float = TickConfig.dt_for_hz(HZ_60)
	var steps30: int = TickConfig.seconds_to_ticks(1.0, HZ_30)
	var steps60: int = TickConfig.seconds_to_ticks(1.0, HZ_60)

	# TankSuspension tilt + hull height smoothing over 0.2 s and 1.0 s.
	var pitch30: float = 0.0
	var hull30: float = 0.0
	for i: int in range(TickConfig.seconds_to_ticks(0.2, HZ_30)):
		pitch30 = TankSuspension.smooth_angle(pitch30, 0.25, dt30)
		hull30 = TankSuspension.smooth_height(hull30, 2.0, dt30)
	var pitch60: float = 0.0
	var hull60: float = 0.0
	for i: int in range(TickConfig.seconds_to_ticks(0.2, HZ_60)):
		pitch60 = TankSuspension.smooth_angle(pitch60, 0.25, dt60)
		hull60 = TankSuspension.smooth_height(hull60, 2.0, dt60)
	check_near(pitch30, pitch60, 0.0001, "TankSuspension pitch matches at 30 Hz vs 60 Hz")
	check_near(hull30, hull60, 0.0001, "TankSuspension hull_y matches at 30 Hz vs 60 Hz")

	# TankDriveModel acceleration, steering yaw, and coasting over 1.0 s.
	var spd30: float = 0.0
	var yaw30: float = 0.0
	for i: int in range(steps30):
		spd30 = TankDriveModel.step_speed(spd30, 1.0, dt30)
		yaw30 += TankDriveModel.yaw_rate(0.5, spd30) * dt30
	var spd60: float = 0.0
	var yaw60: float = 0.0
	for i: int in range(steps60):
		spd60 = TankDriveModel.step_speed(spd60, 1.0, dt60)
		yaw60 += TankDriveModel.yaw_rate(0.5, spd60) * dt60
	check_near(spd30, spd60, 0.001, "TankDriveModel 1.0 s accel speed matches at 30 Hz vs 60 Hz")
	check_near(yaw30, yaw60, 0.02, "TankDriveModel 1.0 s yaw turn consistent at 30 Hz vs 60 Hz")

	for i: int in range(steps30):
		spd30 = TankDriveModel.step_speed(spd30, 0.0, dt30)
	for i: int in range(steps60):
		spd60 = TankDriveModel.step_speed(spd60, 0.0, dt60)
	check_near(spd30, spd60, 0.001, "TankDriveModel 1.0 s coast speed matches at 30 Hz vs 60 Hz")
