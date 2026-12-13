class_name Playtest2Bot
extends Node
## Scripted headless test clients for the Step D–F release gates (Playtest 2 simulation).
## Plays through the exact same client code paths and server validation as humans.
##
##   p2_commander (Blue): checks starting balance, tests insufficient-funds Factory refusal,
##                        places Refinery, checks duplicate-node refusal & zero unbuilt income,
##                        orders Engineer to build, waits for payouts, places Factory, drops
##                        rollout waypoint, watches bought tank arrive, saves F8 bundle.
##   p2_engineer  (Blue): builds Refinery, tests unbuilt-Factory buy refusal, builds Factory,
##                        tests duplicate request_id tank buy (charged once, 1 tank) and blocked
##                        factory exit refusal, then drives Tank #1 to the waypoint and exits.
##   p2_buyer     (Blue): (2 instances) wait beside the Factory; once Tank #1 clears the exit
##                        lane and team has >= 400 res, both send BUY_VEHICLE concurrently ->
##                        only one succeeds, total tanks == 2.
##   p2_spy       (Red):  tests non-commander build refusals; must NEVER receive Blue's private
##                        waypoints or private economy updates.

const ARRIVE_RADIUS: float = 6.0

var game: ClientGame
var role: String = ""
var checks: Dictionary = {}
var notes: PackedStringArray = PackedStringArray()

var _args: LaunchArgs
var _step: String = "join"
var _step_started: float = 0.0
var _started: float = 0.0
var _results: Dictionary[int, Array] = {}
var _notices: PackedStringArray = PackedStringArray()
var _bug_path: String = ""
var _req_id: int = 0
var _req_id_2: int = 0
var _req_id_3: int = 0
var _balance_before: int = 0
var _last_econ_time: float = -10.0
var _max_tilt: float = 0.0
var _saw_driver_ride: bool = false
var _vehicle_start: Vector3 = Vector3.INF
var _vehicle_max_travel: float = 0.0
var _path_index: int = 0
var _done: bool = false


func setup(client: ClientGame, launch_args: LaunchArgs) -> void:
	game = client
	_args = launch_args
	role = launch_args.bot
	game.bot_controlled = true
	game.action_result.connect(func(id: int, ok: bool, msg: String) -> void: _results[id] = [ok, msg])
	game.notice.connect(func(text: String) -> void: _notices.append(text))
	game.economy_changed.connect(func() -> void: _last_econ_time = _now())
	game.bug_report_written.connect(func(path: String) -> void: _bug_path = path)
	_started = _now()
	_step_started = _started
	if not role in ["p2_commander", "p2_engineer", "p2_buyer", "p2_spy"]:
		_fail("unknown Playtest 2 bot role '%s'" % role)


func _physics_process(_delta: float) -> void:
	if _done:
		return
	if _args.test_timeout > 0.0 and _now() - _started > _args.test_timeout:
		_fail("timeout in step '%s' (res=%d, bld=%d, veh=%d)" % [_step, game.team_resources, game.buildings.size(), game.view.vehicles.size()])
		return
	game.bot_move = Vector2.ZERO
	game.bot_buttons = 0
	if game.state != ClientGame.State.IN_GAME:
		return
	match role:
		"p2_commander":
			_commander()
		"p2_engineer":
			_engineer()
		"p2_buyer":
			_buyer()
		"p2_spy":
			_spy()


# ============================== p2_commander ================================

func _commander() -> void:
	match _step:
		"join":
			if _sees_players(5) and game.economy_log.size() >= 1:
				_check("A_sees_all_clients", true)
				_check("D_initial_balance_exact", game.team_resources == GameDefs.economy().starting_resources)
				_go("walk_to_post")
		"walk_to_post":
			if _walk_to(game.map.command_posts[game.my_team], 5.0):
				game.request_action(NetProtocol.Action.TOGGLE_COMMAND)
				_go("wait_command")
		"wait_command":
			if game.mode == ActionOwner.Mode.COMMANDER_RTS:
				_check("B_took_command", true)
				# Step E gate: placing a Factory without enough funds must be refused and leave balance unchanged.
				var site: Transform3D = game.map.factory_sites[game.my_team]
				_req_id = game.request_action(NetProtocol.Action.PLACE_FACTORY, site.origin, site.basis.get_euler().y)
				_go("check_poor_factory")
			elif _elapsed() > 5.0:
				_fail("never became Commander")
		"check_poor_factory":
			if _results.has(_req_id):
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				var msg: String = r[1]
				_check("E_insufficient_funds_factory_refused", not accepted and msg.contains("Need") and game.team_resources == GameDefs.economy().starting_resources)
				notes.append("poor factory refusal: %s" % msg)
				# Step D gate: place Refinery on home Resource Node.
				_req_id = game.request_action(NetProtocol.Action.PLACE_REFINERY, game.map.resource_nodes[0])
				_go("check_place_refinery")
		"check_place_refinery":
			if _results.has(_req_id) and game.team_resources == GameDefs.economy().starting_resources - BuildRules.cost_of(BuildRules.Kind.REFINERY):
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				_check("D_refinery_placed_balance_exact", accepted and game.team_resources == 50)
				# Trying a second Refinery on the exact same node must be refused.
				_req_id = game.request_action(NetProtocol.Action.PLACE_REFINERY, game.map.resource_nodes[0])
				_go("check_dup_node")
			elif _elapsed() > 4.0:
				_fail("refinery placement failed or balance mismatch (res=%d)" % game.team_resources)
		"check_dup_node":
			if _results.has(_req_id):
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				_check("D_duplicate_node_refused", not accepted and game.team_resources == 50)
				_go("wait_unbuilt_income")
		"wait_unbuilt_income":
			# Wait > 1.5 payout intervals while Refinery is still unbuilt: balance MUST stay 50.
			if _elapsed() >= BuildRules.payout_interval_sec() + 1.5:
				_check("D_unbuilt_refinery_no_income", game.team_resources == 50 and game.team_income == 0)
				# Signal the Engineer via a real team waypoint on the Refinery node!
				game.request_action(NetProtocol.Action.PLACE_WAYPOINT, game.map.resource_nodes[0])
				_go("wait_for_factory_funds")
		"wait_for_factory_funds":
			# Wait until Refinery is built and has paid out up to >= FACTORY_COST, right after an economy tick.
			if game.team_income >= GameDefs.economy().refinery_payout and game.team_resources >= BuildRules.cost_of(BuildRules.Kind.FACTORY) and _now() - _last_econ_time < 0.8:
				_check("D_refinery_income_received", true)
				_balance_before = game.team_resources
				var site: Transform3D = game.map.factory_sites[game.my_team]
				_req_id = game.request_action(NetProtocol.Action.PLACE_FACTORY, site.origin, site.basis.get_euler().y)
				_go("check_place_factory")
		"check_place_factory":
			if _results.has(_req_id) and game.team_resources == _balance_before - BuildRules.cost_of(BuildRules.Kind.FACTORY):
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				_check("E_factory_placed_balance_exact", accepted)
				_go("wait_factory_built")
			elif _elapsed() > 4.0:
				_fail("factory placement failed or balance mismatch (before=%d now=%d)" % [_balance_before, game.team_resources])
		"wait_factory_built":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac != null and fac.built:
				_check("E_factory_completed", true)
				# Drop Waypoint #2 on the center mesa for the bought tank rollout!
				game.request_action(NetProtocol.Action.PLACE_WAYPOINT, game.map.test_waypoint)
				_go("observe_rollout")
		"observe_rollout":
			var v: SnapshotCodec.VehicleSnap = _vehicle_by_id(1)
			if v != null:
				if _vehicle_start == Vector3.INF:
					_vehicle_start = v.pos
				_vehicle_max_travel = maxf(_vehicle_max_travel, _vehicle_start.distance_to(v.pos))
				if v.driver != 0:
					_saw_driver_ride = true
			var reached: bool = false
			for n: String in _notices:
				if n.begins_with("Waypoint reached") and n.contains("in the tank"):
					reached = true
			# Wait for both Tank #1 arrival AND Tank #2 concurrent-buy verification to finish.
			if reached and _saw_driver_ride and _vehicle_max_travel > 30.0 and game.view.vehicles.size() == 2:
				_check("F_commander_watched_bought_tank_rollout", true)
				notes.append("bought tank travelled %.1f m; final vehicles=%d" % [_vehicle_max_travel, game.view.vehicles.size()])
				game.request_bug_report()
				_go("bug_report")
		"bug_report":
			if _bug_path != "":
				_check("A_f8_bundle_with_economy", _verify_bundle(_bug_path))
				_finish()
			elif _elapsed() > 4.0:
				_fail("F8 bundle was never written")


# =============================== p2_engineer ================================

func _engineer() -> void:
	match _step:
		"join":
			if _sees_players(5):
				_go("wait_refinery_order")
		"wait_refinery_order":
			# Wait for Commander's Waypoint #1 (placed after the unbuilt-income check finishes).
			if game.waypoint_active and game.waypoint_serial >= 1:
				var ref: BuildRules.Building = _own_building(BuildRules.Kind.REFINERY)
				if ref != null and not ref.built:
					_go("walk_to_refinery")
		"walk_to_refinery":
			var ref: BuildRules.Building = _own_building(BuildRules.Kind.REFINERY)
			if ref == null:
				return
			var route: Array[Vector3] = [Vector3(-12.0, 0.0, 89.0), Vector3(-28.0, 0.0, 84.0)]
			if _path_index < route.size():
				if _walk_to(route[_path_index], 1.8):
					_path_index += 1
			elif _walk_to(ref.pos, 4.2):
				_go("build_refinery")
		"build_refinery":
			var ref: BuildRules.Building = _own_building(BuildRules.Kind.REFINERY)
			if ref == null:
				return
			if ref.built:
				_check("D_built_refinery", true)
				_path_index = 0
				_go("wait_factory_blueprint")
			else:
				game.bot_buttons = NetProtocol.BUTTON_BUILD
		"wait_factory_blueprint":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac != null:
				_go("walk_to_factory")
		"walk_to_factory":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac == null:
				return
			# Walk around behind CV to the left buy-terminal side (strictly outside spawn bay!).
			var buy_spot: Vector3 = fac.pos + Basis(Vector3.UP, fac.yaw) * Vector3(-6.2, 0.0, -4.5)
			var route: Array[Vector3] = [Vector3(-12.0, 0.0, 81.0), Vector3(4.0, 0.0, 81.0), buy_spot]
			if _path_index < route.size():
				if _walk_to(route[_path_index], 1.5):
					_path_index += 1
			else:
				# Step E gate: buying a tank from an UNBUILT factory must be refused!
				_req_id = game.request_action(NetProtocol.Action.BUY_VEHICLE, Vector3.ZERO, 0.0, fac.id)
				_go("check_unbuilt_buy")
		"check_unbuilt_buy":
			if _results.has(_req_id):
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				var msg: String = r[1]
				_check("E_unbuilt_factory_buy_refused", not accepted and msg.contains("under construction"))
				notes.append("unbuilt buy refusal: %s" % msg)
				_go("build_factory")
		"build_factory":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac == null:
				return
			if fac.built:
				_check("E_built_factory", true)
				_go("wait_buy_funds")
			else:
				game.bot_buttons = NetProtocol.BUTTON_BUILD
		"wait_buy_funds":
			# Wait until >= 400 res right after an economy tick so both duplicate-buy AND blocked-exit checks run with exact balances!
			if game.team_resources >= GameDefs.default_vehicle().cost * 2 and _now() - _last_econ_time < 0.8 and game.waypoint_serial >= 2:
				var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
				if fac == null:
					return
				_balance_before = game.team_resources
				# Step F gate: send the exact same request_id TWICE -> must charge once & spawn 1 tank!
				_req_id = game.request_action(NetProtocol.Action.BUY_VEHICLE, Vector3.ZERO, 0.0, fac.id)
				game.resend_action(_req_id, NetProtocol.Action.BUY_VEHICLE, Vector3.ZERO, 0.0, fac.id)
				_go("check_dup_buy")
		"check_dup_buy":
			if _results.has(_req_id) and _elapsed() > 0.6:
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				var single_charge: bool = game.team_resources == _balance_before - GameDefs.default_vehicle().cost
				_check("F_duplicate_request_bought_once", accepted and single_charge and game.view.vehicles.size() == 1)
				notes.append("dup buy: before=%d after=%d vehicles=%d" % [_balance_before, game.team_resources, game.view.vehicles.size()])
				# Step F gate: while Tank #1 sits in the Factory bay (and we still have >= 200 res), a fresh buy must be REFUSED!
				_balance_before = game.team_resources
				var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
				_req_id_2 = game.request_action(NetProtocol.Action.BUY_VEHICLE, Vector3.ZERO, 0.0, fac.id if fac != null else 0)
				_go("check_blocked_exit")
		"check_blocked_exit":
			if _results.has(_req_id_2):
				var r: Array = _results[_req_id_2]
				var accepted: bool = r[0]
				var msg: String = r[1]
				_check("F_blocked_factory_exit_refused", not accepted and msg.contains("blocked") and game.team_resources == _balance_before and game.view.vehicles.size() == 1)
				notes.append("blocked exit refusal: %s" % msg)
				_path_index = 0
				_go("walk_to_tank")
		"walk_to_tank":
			var v: SnapshotCodec.VehicleSnap = _vehicle_by_id(1)
			if v == null:
				return
			var fwd: Vector3 = PlayerMotor.forward(v.yaw)
			var left: Vector3 = -PlayerMotor.right(v.yaw)
			var route: Array[Vector3] = [v.pos + fwd * 10.0 + left * 6.5, v.pos + fwd * 5.0]
			if _path_index < route.size():
				if _walk_to(route[_path_index], 1.5):
					_path_index += 1
			elif _walk_to(v.pos, 3.2):
				game.request_action(NetProtocol.Action.USE_VEHICLE)
				_go("wait_seat")
		"wait_seat":
			if game.mode == ActionOwner.Mode.VEHICLE_DRIVER:
				_check("C_entered_bought_tank", true)
				_go("drive")
			elif _elapsed() > 3.0:
				_go("walk_to_tank")
		"drive":
			var v: SnapshotCodec.VehicleSnap = game.my_vehicle()
			if v == null:
				return
			_max_tilt = maxf(_max_tilt, absf(v.pitch))
			var to_target: Vector3 = game.waypoint_pos - v.pos
			var dist: float = Vector2(to_target.x, to_target.z).length()
			var err: float = wrapf(PlayerMotor.yaw_towards(to_target) - v.yaw, -PI, PI)
			var steer: float = clampf(-err * 2.0, -1.0, 1.0)
			var throttle: float = 1.0 if absf(err) < 0.5 else 0.35
			if dist < 16.0:
				throttle = minf(throttle, 0.45)
			if dist < ARRIVE_RADIUS:
				throttle = -0.6 if v.speed > 0.5 else 0.0
				steer = 0.0
				if absf(v.speed) < 0.6:
					_check("F_bought_tank_drove_to_waypoint", true)
					_check("C_suspension_tilted_on_ramp", _max_tilt > deg_to_rad(5.0))
					notes.append("max hull pitch %.1f°" % rad_to_deg(_max_tilt))
					game.request_action(NetProtocol.Action.USE_VEHICLE)
					_go("wait_exit")
			game.bot_move = Vector2(steer, throttle)
			if _elapsed() > 45.0:
				_fail("drive took too long (%.0f m left)" % dist)
		"wait_exit":
			if game.mode == ActionOwner.Mode.INFANTRY_WEAPON:
				_check("C_exited_vehicle", true)
				_go("wait_done")
			elif _elapsed() > 3.0:
				_fail("could not exit the tank")
		"wait_done":
			if game.view.vehicles.size() >= 2 and _elapsed() > 1.0:
				_finish()


# ================================ p2_buyer ==================================

func _buyer() -> void:
	match _step:
		"join":
			if _sees_players(5):
				_go("clear_spawn")
		"clear_spawn":
			# Step off the spawn pad immediately so teammates never bump into idle buyers.
			var z_off: float = 84.0 if (game.my_id % 2 == 0) else 88.0
			if _walk_to(Vector3(10.0, 0.0, z_off), 1.8):
				_go("wait_factory")
		"wait_factory":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac != null and fac.built:
				_go("walk_to_factory")
		"walk_to_factory":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			if fac == null:
				return
			# Route behind the solid back wall to the right side of the Factory (clear of bay & exit lane).
			var z_off: float = -3.0 if (game.my_id % 2 == 0) else 1.5
			var rot := Basis(Vector3.UP, fac.yaw)
			var route: Array[Vector3] = [
				fac.pos + rot * Vector3(7.5, 0.0, 10.5),
				fac.pos + rot * Vector3(6.8, 0.0, z_off),
			]
			if _path_index < route.size():
				if _walk_to(route[_path_index], 1.5):
					_path_index += 1
			else:
				_go("wait_exit_clear")
		"wait_exit_clear":
			var fac: BuildRules.Building = _own_building(BuildRules.Kind.FACTORY)
			var tank1: SnapshotCodec.VehicleSnap = _vehicle_by_id(1)
			if fac == null or tank1 == null:
				return
			# Wait until Tank #1 has driven > 20 m clear of the Factory AND team has >= 400 res -> both buyers fire together!
			if _flat(tank1.pos, fac.pos) > 20.0 and game.team_resources >= GameDefs.default_vehicle().cost * 2:
				_req_id = game.request_action(NetProtocol.Action.BUY_VEHICLE, Vector3.ZERO, 0.0, fac.id)
				_go("check_concurrent_buy")
		"check_concurrent_buy":
			if _results.has(_req_id) and _elapsed() > 1.0:
				var r: Array = _results[_req_id]
				var accepted: bool = r[0]
				var msg: String = r[1]
				var clean_outcome: bool = accepted or msg.contains("blocked") or msg.contains("Need")
				_check("F_concurrent_buy_single_spawn", clean_outcome and game.view.vehicles.size() == 2)
				notes.append("concurrent buy: accepted=%s msg='%s' vehicles=%d" % [str(accepted), msg, game.view.vehicles.size()])
				_finish()


# ================================= p2_spy ===================================

func _spy() -> void:
	match _step:
		"join":
			if _sees_players(5) and game.economy_log.size() >= 1:
				_req_id = game.request_action(NetProtocol.Action.PLACE_REFINERY, game.map.resource_nodes[1])
				_req_id_2 = game.request_action(NetProtocol.Action.PLACE_FACTORY, game.map.factory_sites[game.my_team].origin, 0.0)
				_req_id_3 = game.request_action(NetProtocol.Action.BUY_VEHICLE)
				_go("check_refusals")
		"check_refusals":
			if _results.has(_req_id) and _results.has(_req_id_2) and _results.has(_req_id_3):
				var ok1: bool = _results[_req_id][0]
				var ok2: bool = _results[_req_id_2][0]
				var ok3: bool = _results[_req_id_3][0]
				_check("D_non_commander_build_refused", not ok1 and not ok2 and not ok3)
				_go("watch")
		"watch":
			var commander_present: bool = false
			for id: int in game.roster_names:
				if game.roster_names[id] == "BotCommander":
					commander_present = true
			if not commander_present and _elapsed() > 2.0:
				var leaked_wp: int = 0
				for entry: PackedInt32Array in game.waypoint_log:
					if entry[0] != game.my_team or entry[1] == 1:
						leaked_wp += 1
				var leaked_econ: int = 0
				for entry: PackedInt32Array in game.economy_log:
					if entry[0] != game.my_team:
						leaked_econ += 1
				_check("B_enemy_never_received_private_waypoint", leaked_wp == 0)
				_check("D_enemy_never_received_private_economy", leaked_econ == 0)
				_finish()


# ================================ helpers ===================================

func _sees_players(n: int) -> bool:
	return game.view.players.size() >= n and game.roster_names.size() >= n


func _own_building(kind: int) -> BuildRules.Building:
	for id: int in game.buildings:
		var b: BuildRules.Building = game.buildings[id]
		if b.team == game.my_team and b.kind == kind:
			return b
	return null


func _vehicle_by_id(id: int) -> SnapshotCodec.VehicleSnap:
	return game.view.vehicles.get(id)


func _walk_to(target: Vector3, radius: float) -> bool:
	var me: SnapshotCodec.PlayerSnap = game.my_snap()
	if me == null:
		return false
	var d: Vector3 = target - me.pos
	if Vector2(d.x, d.z).length() <= radius:
		return true
	game.look_yaw = PlayerMotor.yaw_towards(d)
	game.bot_move = Vector2(0.0, 1.0)
	return false


func _verify_bundle(path: String) -> bool:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return false
	var files: PackedStringArray = zip.get_files()
	var ok: bool = files.has("info.json") and files.has("client_events.log") and files.has("server_events.log")
	if ok:
		var info: Variant = JSON.parse_string(zip.read_file("info.json").get_string_from_utf8())
		ok = info is Dictionary and (info as Dictionary).has("economy")
		var server_log: String = zip.read_file("server_events.log").get_string_from_utf8()
		ok = ok and server_log.contains("BUILD") and server_log.contains("BUY")
	zip.close()
	return ok


func _go(step: String) -> void:
	_step = step
	_step_started = _now()


func _elapsed() -> float:
	return _now() - _step_started


func _check(check_name: String, passed: bool) -> void:
	checks[check_name] = passed
	print("[bot %s] %s %s" % [role, "PASS" if passed else "FAIL", check_name])


func _fail(reason: String) -> void:
	checks["no_errors"] = false
	notes.append(reason)
	print("[bot %s] FAIL %s" % [role, reason])
	_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	var passed: bool = not checks.is_empty()
	for k: String in checks:
		if checks[k] != true:
			passed = false
	var out: Dictionary = {
		"role": role,
		"passed": passed,
		"checks": checks,
		"notes": Array(notes),
		"duration_sec": snappedf(_now() - _started, 0.1),
		"client_events": Array(game.events.tail()),
	}
	if _args.test_out != "":
		var f := FileAccess.open(_args.test_out, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(out, "  "))
			f.close()
	print("[bot %s] finished: %s" % [role, "PASSED" if passed else "FAILED"])
	game.disconnect_from_server("test finished")
	get_tree().create_timer(0.3).timeout.connect(get_tree().quit.bind(0 if passed else 1))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
