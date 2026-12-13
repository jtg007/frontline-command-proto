extends TestCase

const BOUNDS: AABB = AABB(Vector3(-95, -20, -95), Vector3(190, 80, 190))


func _make_building(id: int, kind: int, team: int, pos: Vector3, yaw: float = 0.0, built: bool = false, node_index: int = -1) -> BuildRules.Building:
	var b := BuildRules.Building.new()
	b.id = id
	b.kind = kind
	b.team = team
	b.pos = pos
	b.yaw = yaw
	b.built = built
	b.progress = 1.0 if built else 0.0
	b.node_index = node_index
	return b


func test_refinery_placement_validation() -> void:
	var nodes: Array[Vector3] = [Vector3(-36.0, 0.0, 72.0), Vector3(40.0, 0.0, 0.0)]
	var empty: Array[BuildRules.Building] = []
	check(BuildRules.check_place_refinery(false, nodes[0], BOUNDS, nodes, empty, 200).begins_with("Only the Commander"), "non-commander refused")
	check_eq(BuildRules.check_place_refinery(true, Vector3(500.0, 0.0, 0.0), BOUNDS, nodes, empty, 200), "That spot is outside the map.", "outside map")
	check(BuildRules.check_place_refinery(true, Vector3(NAN, 0.0, 0.0), BOUNDS, nodes, empty, 200) != "", "NaN refused")
	check(BuildRules.check_place_refinery(true, Vector3.ZERO, BOUNDS, nodes, empty, 200).contains("Resource Node"), "far from node refused")
	var ref_cost: int = BuildRules.cost_of(BuildRules.Kind.REFINERY)
	check_eq(BuildRules.check_place_refinery(true, nodes[0] + Vector3(3.0, 0.0, -2.0), BOUNDS, nodes, empty, ref_cost), "", "snaps onto nearby node")
	var low_msg: String = BuildRules.check_place_refinery(true, nodes[0], BOUNDS, nodes, empty, ref_cost - 40)
	check(low_msg.contains("Need 40 more"), "exact shortfall reported")
	var occupied: Array[BuildRules.Building] = [_make_building(1, BuildRules.Kind.REFINERY, Teams.BLUE, nodes[0], 0.0, false, 0)]
	check(BuildRules.check_place_refinery(true, nodes[0], BOUNDS, nodes, occupied, 500).contains("already has a Refinery"), "occupied node refused")
	check_eq(BuildRules.check_place_refinery(true, nodes[1], BOUNDS, nodes, occupied, 500), "", "other free node allowed")


func test_refinery_income_only_when_built_and_once_per_interval() -> void:
	var unbuilt: BuildRules.Building = _make_building(1, BuildRules.Kind.REFINERY, Teams.BLUE, Vector3.ZERO, 0.0, false, 0)
	unbuilt.progress = 0.99
	var unbuilt_total: int = 0
	for t: int in range(1, 500):
		unbuilt_total += BuildRules.step_refinery_payout(unbuilt, t)
	check_eq(unbuilt_total, 0, "unbuilt refinery pays nothing across many intervals")
	check_eq(BuildRules.team_income_per_interval(Teams.BLUE, [unbuilt]), 0, "income rate is 0 while unbuilt")

	var interval: int = BuildRules.refinery_interval_ticks()
	var payout: int = GameDefs.economy().refinery_payout
	var built: BuildRules.Building = _make_building(2, BuildRules.Kind.REFINERY, Teams.BLUE, Vector3.ZERO, 0.0, true, 0)
	built.next_payout_tick = 100 + interval
	var payouts: Array[int] = []
	for t: int in range(100, 100 + interval * 2 + 10):
		var pay: int = BuildRules.step_refinery_payout(built, t)
		if pay > 0:
			payouts.append(t)
			check_eq(pay, payout, "exact payout amount")
	check_eq(payouts.size(), 2, "exactly two payouts in two intervals")
	if payouts.size() == 2:
		check_eq(payouts[0], 100 + interval, "first payout exact tick")
		check_eq(payouts[1], 100 + interval * 2, "second payout exact tick")
	var enemy: BuildRules.Building = _make_building(3, BuildRules.Kind.REFINERY, Teams.RED, Vector3(40, 0, 0), 0.0, true, 1)
	check_eq(BuildRules.team_income_per_interval(Teams.BLUE, [unbuilt, built, enemy]), payout, "only built own-team refineries count")


func test_factory_placement_validation() -> void:
	var empty: Array[BuildRules.Building] = []
	var forbidden_pts: Array[Vector3] = [Vector3(-14.0, 0.0, 72.0), Vector3(-4.0, 0.0, 84.0), Vector3(-36.0, 0.0, 72.0)]
	var forbidden_r := PackedFloat32Array([6.0, 5.0, 4.5])
	var good_pos := Vector3(14.0, 0.0, 72.0)

	check(BuildRules.check_place_factory(false, good_pos, 0.0, BOUNDS, empty, Teams.BLUE, 500, forbidden_pts, forbidden_r).begins_with("Only the Commander"), "non-commander refused")
	var low_msg: String = BuildRules.check_place_factory(true, good_pos, 0.0, BOUNDS, empty, Teams.BLUE, 150, forbidden_pts, forbidden_r)
	check(low_msg.contains("Need 150 more"), "insufficient funds refused with shortfall")
	check_eq(BuildRules.check_place_factory(true, good_pos, 0.0, BOUNDS, empty, Teams.BLUE, 300, forbidden_pts, forbidden_r), "", "valid base spot allowed")
	check(BuildRules.check_place_factory(true, Vector3(92.0, 0.0, 72.0), 0.0, BOUNDS, empty, Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("map edge"), "too close to map edge refused")
	check(BuildRules.check_place_factory(true, Vector3(-12.0, 0.0, 72.0), 0.0, BOUNDS, empty, Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("Too close"), "near Command Vehicle refused")

	# Overlapping existing building or blocking exit lanes (in either direction).
	var existing_ref: BuildRules.Building = _make_building(1, BuildRules.Kind.REFINERY, Teams.BLUE, Vector3(14.0, 0.0, 58.0), 0.0, true, 0)
	check(BuildRules.check_place_factory(true, good_pos, 0.0, BOUNDS, [existing_ref], Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("exit would be blocked"), "exit pointing into building refused")
	check_eq(BuildRules.check_place_factory(true, good_pos, PI * 0.5, BOUNDS, [existing_ref], Teams.BLUE, 500, forbidden_pts, forbidden_r), "", "rotating exit away succeeds")
	var existing_fac: BuildRules.Building = _make_building(2, BuildRules.Kind.FACTORY, Teams.BLUE, good_pos, 0.0, true)
	check(BuildRules.check_place_factory(true, Vector3(14.0, 0.0, 56.0), PI * 0.5, BOUNDS, [existing_fac], Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("existing Vehicle Factory's exit lane"), "blocking existing factory's exit lane refused")

	# Huge finite yaw rejected cleanly (no precision mismatch).
	check(BuildRules.check_place_factory(true, good_pos, 1e20, BOUNDS, empty, Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("Invalid"), "huge finite yaw refused")

	# Max factories per team enforced.
	var maxed: Array[BuildRules.Building] = [
		_make_building(1, BuildRules.Kind.FACTORY, Teams.BLUE, Vector3(40, 0, 40), 0.0, true),
		_make_building(2, BuildRules.Kind.FACTORY, Teams.BLUE, Vector3(-40, 0, 40), 0.0, true),
	]
	check(BuildRules.check_place_factory(true, good_pos, 0.0, BOUNDS, maxed, Teams.BLUE, 500, forbidden_pts, forbidden_r).contains("maximum number"), "max factories cap enforced")

	# Flat ground slope & void-miss checks.
	check_eq(BuildRules.check_flat_ground(PackedFloat32Array([0.0, 0.2, -0.1, 0.3])), "", "flat ground allowed")
	check(BuildRules.check_flat_ground(PackedFloat32Array([0.0, 0.0, 1.8, 0.0])).contains("uneven"), "steep slope refused")
	check(BuildRules.check_flat_ground(PackedFloat32Array([0.0, NAN, 0.0])).contains("No solid ground"), "void miss refused")


func test_build_progress_math() -> void:
	var ref_time: float = BuildRules.build_time_of(BuildRules.Kind.REFINERY)
	check_near(BuildRules.step_build_progress(0.25, BuildRules.Kind.REFINERY, 0, 1.0), 0.25, 0.0001, "zero builders makes no progress")
	check_near(BuildRules.step_build_progress(0.0, BuildRules.Kind.REFINERY, 1, ref_time * 0.5), 0.5, 0.0001, "half time = 50%")
	check_near(BuildRules.step_build_progress(0.0, BuildRules.Kind.REFINERY, 2, ref_time * 0.5), 1.0, 0.0001, "two builders finish twice as fast")
	check_near(BuildRules.step_build_progress(0.9, BuildRules.Kind.FACTORY, 1, 5.0), 1.0, 0.0001, "clamps to 1.0")


func test_buy_vehicle_validation_and_bay_geometry() -> void:
	var tank_cost: int = GameDefs.default_vehicle().cost
	var max_veh: int = GameDefs.economy().max_vehicles_per_team
	check_eq(BuildRules.check_buy_vehicle(true, false, false, true, true, 2.0, true, 1.0, 0, tank_cost, ""), "", "valid buy allowed")
	check(BuildRules.check_buy_vehicle(false, false, false, true, true, 2.0, true, 1.0, 0, 500, "").contains("dead"), "dead refused")
	check(BuildRules.check_buy_vehicle(true, true, false, true, true, 2.0, true, 1.0, 0, 500, "").contains("Commander"), "commander refused")
	check(BuildRules.check_buy_vehicle(true, false, true, true, true, 2.0, true, 1.0, 0, 500, "").contains("vehicle"), "in vehicle refused")
	check(BuildRules.check_buy_vehicle(true, false, false, false, false, INF, false, 0.0, 0, 500, "").contains("no Vehicle Factory"), "no factory refused")
	check(BuildRules.check_buy_vehicle(true, false, false, true, false, 2.0, true, 1.0, 0, 500, "").contains("enemy"), "enemy factory refused")
	check(BuildRules.check_buy_vehicle(true, false, false, true, true, 20.0, true, 1.0, 0, 500, "").contains("Walk closer"), "too far refused")
	check(BuildRules.check_buy_vehicle(true, false, false, true, true, 2.0, false, 0.4, 0, 500, "").contains("40%"), "unbuilt factory refused with percent")
	check(BuildRules.check_buy_vehicle(true, false, false, true, true, 2.0, true, 1.0, max_veh, 500, "").contains("maximum number"), "vehicle cap enforced")
	check(BuildRules.check_buy_vehicle(true, false, false, true, true, 2.0, true, 1.0, 0, 120, "").contains("Need 80 more"), "insufficient funds refused")
	check_eq(BuildRules.check_buy_vehicle(true, false, false, true, true, 2.0, true, 1.0, 0, 500, "Factory exit is blocked."), "Factory exit is blocked.", "blocked reason returned")

	# Bay geometry for yaw = 0 (open toward -Z) and yaw = PI (open toward +Z).
	var fpos := Vector3(14.0, 0.0, 72.0)
	var spawn0: Transform3D = BuildRules.factory_spawn_transform(fpos, 0.0)
	check(BuildRules.is_point_in_factory_vehicle_bay(spawn0.origin, fpos, 0.0), "spawned tank is inside bay (yaw 0)")
	check(BuildRules.is_point_in_factory_vehicle_bay(fpos + Vector3(0.0, 0.0, -10.0), fpos, 0.0), "tank in exit lane blocks bay")
	check(not BuildRules.is_point_in_factory_vehicle_bay(fpos + Vector3(0.0, 0.0, -18.0), fpos, 0.0), "tank clear of exit lane does not block")
	check(not BuildRules.is_point_in_factory_player_bay(fpos + Vector3(-6.0, 0.0, -4.0), fpos, 0.0), "player at buy terminal is clear of bay")
	check(BuildRules.is_point_in_factory_player_bay(spawn0.origin, fpos, 0.0), "player standing on spawn spot blocks bay")

	var spawn_pi: Transform3D = BuildRules.factory_spawn_transform(fpos, PI)
	check(BuildRules.is_point_in_factory_vehicle_bay(spawn_pi.origin, fpos, PI), "spawned tank is inside bay (yaw PI)")
	check(BuildRules.is_point_in_factory_vehicle_bay(fpos + Vector3(0.0, 0.0, 10.0), fpos, PI), "rotated exit lane (+Z) blocks bay")
	check(not BuildRules.is_point_in_factory_vehicle_bay(fpos + Vector3(0.0, 0.0, -10.0), fpos, PI), "behind rotated factory does not block")


func test_footprint_distance_obb_and_nudge() -> void:
	var c := Vector3(10.0, 0.0, 20.0)
	var half := Vector3(3.0, 2.0, 3.0)
	check_near(BuildRules.distance_to_footprint(c + Vector3(1.0, 0.0, -1.0), c, 0.0, half), 0.0, 0.0001, "inside footprint = 0")
	check_near(BuildRules.distance_to_footprint(c + Vector3(5.0, 0.0, 0.0), c, 0.0, half), 2.0, 0.0001, "outside footprint = exact edge dist")
	check(BuildRules.footprints_overlap(Vector3.ZERO, 0.0, Vector3(5, 1, 7), Vector3(8, 0, 0), 0.0, Vector3(5, 1, 7)), "overlapping boxes")
	check(not BuildRules.footprints_overlap(Vector3.ZERO, 0.0, Vector3(5, 1, 7), Vector3(12, 0, 0), 0.0, Vector3(5, 1, 7)), "separated boxes")

	var inside := Vector3(11.0, 0.0, 20.5)
	var nudged: Vector3 = BuildRules.nudge_outside_footprint(inside, c, 0.0, half, 0.9)
	check(BuildRules.distance_to_footprint(nudged, c, 0.0, half) >= 0.89, "nudge pushes player cleanly outside solid footprint")
	var outside := Vector3(20.0, 0.0, 20.0)
	check(BuildRules.nudge_outside_footprint(outside, c, 0.0, half, 0.9).is_equal_approx(outside), "outside player untouched")
