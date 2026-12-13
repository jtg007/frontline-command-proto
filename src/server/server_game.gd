class_name ServerGame
extends Node
## Authoritative dedicated server (Stage-1 netcode).
##
## Owns ALL gameplay state: players, vehicles, seats, Commander, waypoints,
## team resources, Refineries, Vehicle Factories, and vehicle purchases.
## Clients only send inputs (30 Hz) and numbered intents; the server answers with
## snapshots (15 Hz), team-private orders/economy, building updates, and plain-English results.
##
## CPU rule: one fixed tick here steps every body from flat collections —
## bodies carry no scripts and there is no per-entity _physics_process.

const WAYPOINT_CHECK_INTERVAL_SEC: float = 0.15
const BUILD_PROGRESS_SYNC_SEC: float = 0.10


class ServerPlayer:
	var peer_id: int = 0
	var name: String = ""
	var team: int = Teams.BLUE
	var body: CharacterBody3D
	var alive: bool = true
	var respawn_at_tick: int = -1
	var vehicle_id: int = 0
	var is_commander: bool = false
	var input_seq: int = -1
	var move: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var pitch: float = 0.0
	var buttons: int = 0


class ServerVehicle:
	var id: int = 0
	var team: int = Teams.BLUE
	var body: CharacterBody3D
	var driver: int = 0
	var speed: float = 0.0
	var yaw: float = 0.0
	var pitch: float = 0.0
	var roll: float = 0.0
	var hull_y: float = 0.0
	var spawn: Transform3D = Transform3D.IDENTITY


class TeamWaypoint:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var placed_by: String = ""
	var serial: int = 0
	var reached: bool = false


var events: EventLog = EventLog.new(true)
var tick: int = 0
var map: MapInfo
var players: Dictionary[int, ServerPlayer] = {}
var vehicles: Array[ServerVehicle] = []
var commanders: PackedInt32Array = PackedInt32Array([0, 0])
var waypoints: Array[TeamWaypoint] = [TeamWaypoint.new(), TeamWaypoint.new()]
var team_resources: PackedInt32Array = PackedInt32Array([0, 0])
var buildings: Array[BuildRules.Building] = []
## Diagnostics / CI: how many team-private messages each peer received, split by team.
var waypoint_sends: Dictionary[int, PackedInt32Array] = {}
var economy_sends: Dictionary[int, PackedInt32Array] = {}
var refinery_payout_count: PackedInt32Array = PackedInt32Array([0, 0])
var tank_purchases: PackedInt32Array = PackedInt32Array([0, 0])

var _net: NetBridge
var _world: Node3D
var _args: LaunchArgs
var _pending: Dictionary[int, float] = {}
var _ledger: RequestLedger = RequestLedger.new()
var _action_limiter: RateLimiter = RateLimiter.new(8.0, 4.0)
var _waypoint_limiter: RateLimiter = RateLimiter.new(6.0, 3.0)
var _debug_limiter: RateLimiter = RateLimiter.new(2.0, 0.2)
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _building_bodies: Dictionary[int, StaticBody3D] = {}
var _builders_by_id: Dictionary[int, int] = {}
var _forbidden_points: Array[Vector3] = []
var _forbidden_radii: PackedFloat32Array = PackedFloat32Array()
var _next_building_id: int = 1
var _next_vehicle_id: int = 1
var _buildings_dirty: bool = false
var _had_players: bool = false
var _start_msec: int = 0


func start(args: LaunchArgs, net: NetBridge, world: Node3D) -> Error:
	_args = args
	_net = net
	_world = world
	_start_msec = Time.get_ticks_msec()
	if GameDefs.ensure_loaded() != OK:
		return ERR_INVALID_DATA
	team_resources = PackedInt32Array([GameDefs.economy().starting_resources, GameDefs.economy().starting_resources])
	map = MapInfo.load_into(world)
	if map == null:
		return ERR_FILE_NOT_FOUND
	_forbidden_points = BuildRules.map_forbidden_points(map)
	_forbidden_radii = BuildRules.map_forbidden_radii(map)
	if args.starter_tank:
		for i: int in range(map.vehicle_spawns.size()):
			_spawn_vehicle(map.vehicle_spawn_teams[i], map.vehicle_spawns[i])

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(args.port, args.max_players, NetProtocol.ENET_CHANNELS)
	if err != OK:
		events.add("ERROR", "Could not listen on UDP port %d (%s). Is another server running?" % [args.port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	net.hello_received.connect(_on_hello)
	net.input_received.connect(_on_input)
	net.action_received.connect(_on_action)
	net.debug_tail_requested.connect(_on_debug_tail_requested)

	_ray.collision_mask = BodyFactory.LAYER_WORLD
	events.add("SERVER", "%s on UDP port %d, map %s, max %d players, defs %s" % [BuildInfo.watermark(), args.port, map.map_id, args.max_players, GameDefs.get_manifest_hash().left(12)])
	print("SERVER_READY port=%d" % args.port)
	return OK


# =============================== connection =================================

func _on_peer_connected(peer_id: int) -> void:
	_pending[peer_id] = _now()
	events.add("NET", "peer %d connected, waiting for hello" % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	_pending.erase(peer_id)
	_ledger.forget(peer_id)
	_action_limiter.forget(peer_id)
	_waypoint_limiter.forget(peer_id)
	_debug_limiter.forget(peer_id)
	if not players.has(peer_id):
		return
	var p: ServerPlayer = players[peer_id]
	players.erase(peer_id)  # First, so seat broadcasts below never target the departed peer.
	_leave_seats(p)
	p.body.queue_free()
	events.add("LEAVE", "%s (peer %d) left %s" % [p.name, peer_id, Teams.name_of(p.team)])
	_broadcast_roster()
	_broadcast_notice("%s left the game." % p.name)


func _on_hello(peer_id: int, protocol: int, build_id: String, player_name: String, team: int, manifest_hash: String) -> void:
	if not _pending.has(peer_id):
		return  # Already joined (or unknown peer): ignore repeated hellos.
	_pending.erase(peer_id)
	var reason: String = NetProtocol.check_hello(protocol, build_id, manifest_hash, BuildInfo.build_id(), GameDefs.get_manifest_hash())
	if reason != "":
		events.add("REJECT", "peer %d: %s" % [peer_id, reason])
		_net.send_reject(peer_id, reason)
		get_tree().create_timer(0.5).timeout.connect(_kick.bind(peer_id))
		return
	var p := ServerPlayer.new()
	p.peer_id = peer_id
	p.name = _unique_name(OrderRules.sanitize_name(player_name, "Player%d" % (peer_id % 1000)))
	p.team = team if Teams.is_valid(team) else Teams.auto_assign(_team_counts())
	p.body = BodyFactory.make_player_body()
	p.body.name = "Player_%d" % peer_id
	_world.add_child(p.body)
	players[peer_id] = p
	_had_players = true
	_respawn(p)
	if build_id != BuildInfo.build_id():
		events.add("WARN", "%s joined with build %s (server %s)" % [p.name, build_id, BuildInfo.build_id()])
	events.add("JOIN", "%s (peer %d) joined %s" % [p.name, peer_id, Teams.name_of(p.team)])
	_net.send_welcome(peer_id, p.team, BuildInfo.build_id(), map.map_id, tick, GameDefs.get_manifest_hash())
	_send_waypoint_to(peer_id, p.team)
	_send_economy_to(peer_id, p.team)
	_send_buildings_to(peer_id)
	_broadcast_roster()
	_broadcast_notice("%s joined %s." % [p.name, Teams.name_of(p.team)])


func _kick(peer_id: int) -> void:
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp != null and mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		mp.disconnect_peer(peer_id)


# ================================ inputs ====================================

func _on_input(peer_id: int, seq: int, move: Vector2, yaw: float, pitch: float, buttons: int) -> void:
	if not players.has(peer_id):
		return
	var p: ServerPlayer = players[peer_id]
	if seq <= p.input_seq:
		return
	if not (is_finite(move.x) and is_finite(move.y) and is_finite(yaw) and is_finite(pitch)):
		return
	p.input_seq = seq
	p.move = move.limit_length(1.0)
	p.yaw = wrapf(yaw, -PI, PI)
	p.pitch = clampf(pitch, -1.5, 1.5)
	p.buttons = buttons


func _on_action(peer_id: int, request_id: int, action: int, pos: Vector3, yaw: float, target_id: int) -> void:
	if not players.has(peer_id):
		return
	var limiter: RateLimiter = _waypoint_limiter if action == NetProtocol.Action.PLACE_WAYPOINT else _action_limiter
	var verdict: RequestLedger.Verdict = _ledger.classify(peer_id, request_id)
	match verdict:
		RequestLedger.Verdict.DUPLICATE:
			if not limiter.allow(peer_id, _now()):
				return  # Rate-limit duplicate spam without polluting logs or changing ledger state.
			events.add("DUP", "peer %d repeated request %d — not executed again" % [peer_id, request_id], players[peer_id].team)
			_net.send_action_result(peer_id, request_id, _ledger.cached_ok(peer_id), _ledger.cached_message(peer_id))
			return
		RequestLedger.Verdict.STALE:
			return
	if not limiter.allow(peer_id, _now()):
		_finish(peer_id, request_id, false, "Slow down — too many requests.")
		return
	var p: ServerPlayer = players[peer_id]
	var reason: String
	match action:
		NetProtocol.Action.USE_VEHICLE:
			reason = _do_use_vehicle(p)
		NetProtocol.Action.TOGGLE_COMMAND:
			reason = _do_toggle_command(p)
		NetProtocol.Action.PLACE_WAYPOINT:
			reason = _do_place_waypoint(p, pos)
		NetProtocol.Action.RESPAWN:
			reason = _do_respawn_request(p)
		NetProtocol.Action.SWITCH_TEAM:
			reason = _do_switch_team(p)
		NetProtocol.Action.PLACE_REFINERY:
			reason = _do_place_refinery(p, pos)
		NetProtocol.Action.PLACE_FACTORY:
			reason = _do_place_factory(p, pos, yaw)
		NetProtocol.Action.BUY_VEHICLE:
			reason = _do_buy_vehicle(p, target_id)
		_:
			reason = "Unknown action."
	_finish(peer_id, request_id, reason == "", reason)


func _finish(peer_id: int, request_id: int, ok: bool, message: String) -> void:
	_ledger.remember(peer_id, request_id, ok, message)
	_net.send_action_result(peer_id, request_id, ok, message)


# ================================ intents ===================================

func _do_use_vehicle(p: ServerPlayer) -> String:
	if p.vehicle_id != 0:
		_exit_vehicle(p)
		return ""
	var best: ServerVehicle = null
	var best_dist: float = INF
	for v: ServerVehicle in vehicles:
		var d: float = _flat_distance(p.body.global_position, v.body.global_position)
		if d < best_dist:
			best = v
			best_dist = d
	var driver_name: String = ""
	if best != null and best.driver != 0 and players.has(best.driver):
		driver_name = players[best.driver].name
	var same_team: bool = best != null and best.team == p.team
	var reason: String = OrderRules.check_enter_vehicle(p.alive, p.is_commander, same_team, best_dist, driver_name)
	if reason != "":
		return reason
	best.driver = p.peer_id
	p.vehicle_id = best.id
	BodyFactory.set_player_collision(p.body, false)
	p.body.velocity = Vector3.ZERO
	events.add("SEAT", "%s entered tank %d as driver" % [p.name, best.id], p.team)
	return ""


func _do_toggle_command(p: ServerPlayer) -> String:
	if p.is_commander:
		_leave_command(p)
		return ""
	var current: int = commanders[p.team]
	var commander_name: String = players[current].name if current != 0 and players.has(current) else ""
	var dist: float = _flat_distance(p.body.global_position, map.command_posts[p.team])
	var reason: String = OrderRules.check_take_command(p.alive, p.vehicle_id != 0, dist, commander_name)
	if reason != "":
		return reason
	commanders[p.team] = p.peer_id
	p.is_commander = true
	p.body.velocity = Vector3.ZERO
	BodyFactory.set_player_collision(p.body, false)
	events.add("COMMAND", "%s took command of %s" % [p.name, Teams.name_of(p.team)], p.team)
	_broadcast_roster()
	_broadcast_team_notice(p.team, "%s is now your Commander." % p.name)
	return ""


func _do_place_waypoint(p: ServerPlayer, pos: Vector3) -> String:
	var reason: String = OrderRules.check_place_waypoint(p.is_commander, pos, map.bounds)
	if reason != "":
		return reason
	var w: TeamWaypoint = waypoints[p.team]
	w.active = true
	w.pos = _ground_point(pos)
	w.placed_by = p.name
	w.serial += 1
	w.reached = false
	events.add("ORDER", "%s placed waypoint #%d at (%.1f, %.1f, %.1f)" % [p.name, w.serial, w.pos.x, w.pos.y, w.pos.z], p.team)
	for peer_id: int in _peers_of_team(p.team):
		_send_waypoint_to(peer_id, p.team)
	return ""


func _do_respawn_request(p: ServerPlayer) -> String:
	if p.is_commander:
		return "Leave the Commander seat first (press C)."
	_kill(p, "respawn requested")
	return ""


func _do_switch_team(p: ServerPlayer) -> String:
	_leave_seats(p)
	p.team = Teams.other(p.team)
	_respawn(p)
	events.add("TEAM", "%s switched to %s" % [p.name, Teams.name_of(p.team)])
	# Roster MUST go first on reliable channel 0 so the client updates my_team before team-scoped updates arrive.
	_broadcast_roster()
	_send_waypoint_to(p.peer_id, p.team)
	_send_economy_to(p.peer_id, p.team)
	_broadcast_notice("%s switched to %s." % [p.name, Teams.name_of(p.team)])
	return ""


func _do_place_refinery(p: ServerPlayer, pos: Vector3) -> String:
	var reason: String = BuildRules.check_place_refinery(p.is_commander, pos, map.bounds, map.resource_nodes, buildings, team_resources[p.team])
	if reason != "":
		return reason
	var node_idx: int = BuildRules.nearest_resource_node(pos, map.resource_nodes)
	var b_pos: Vector3 = _ground_point(map.resource_nodes[node_idx])
	for v: ServerVehicle in vehicles:
		if BuildRules.distance_to_footprint(v.body.global_position, b_pos, 0.0, GameDefs.buildings().refinery.half_extents) < 2.8:
			return "Clear the tank off the Resource Node before placing a Refinery."
	team_resources[p.team] -= BuildRules.cost_of(BuildRules.Kind.REFINERY)
	var b := BuildRules.Building.new()
	b.id = _next_building_id
	_next_building_id += 1
	b.kind = BuildRules.Kind.REFINERY
	b.team = p.team
	b.pos = b_pos
	b.yaw = 0.0
	b.progress = 0.0
	b.built = false
	b.node_index = node_idx
	b.next_payout_tick = -1
	buildings.append(b)
	var body: StaticBody3D = BodyFactory.make_refinery_body(false)
	body.name = "Building_%d" % b.id
	body.position = b.pos
	_world.add_child(body)
	_building_bodies[b.id] = body
	events.add("BUILD", "%s placed Refinery #%d on node %d (-%d res, balance %d)" % [p.name, b.id, node_idx, BuildRules.cost_of(BuildRules.Kind.REFINERY), team_resources[p.team]], p.team)
	_broadcast_economy(p.team)
	_broadcast_buildings()
	_broadcast_team_notice(p.team, "%s placed a Refinery blueprint (-%d res). Walk up and hold LMB or F to build it." % [p.name, BuildRules.cost_of(BuildRules.Kind.REFINERY)])
	return ""


func _do_place_factory(p: ServerPlayer, pos: Vector3, yaw: float) -> String:
	var reason: String = BuildRules.check_place_factory(p.is_commander, pos, yaw, map.bounds, buildings, p.team, team_resources[p.team], _forbidden_points, _forbidden_radii)
	if reason != "":
		return reason
	var clean_yaw: float = BuildRules.normalize_yaw(yaw)
	var flat_pos := Vector3(pos.x, 0.0, pos.z)
	var samples: Array[Vector3] = BuildRules.factory_sample_points(flat_pos, clean_yaw)
	var heights := PackedFloat32Array()
	for sp: Vector3 in samples:
		heights.append(_ground_height_or_nan(sp, 20.0))
	reason = BuildRules.check_flat_ground(heights)
	if reason != "":
		return reason
	var b_pos := Vector3(pos.x, heights[0], pos.z)
	reason = _check_factory_placement_clearance(b_pos, clean_yaw)
	if reason != "":
		return reason
	team_resources[p.team] -= BuildRules.cost_of(BuildRules.Kind.FACTORY)
	var b := BuildRules.Building.new()
	b.id = _next_building_id
	_next_building_id += 1
	b.kind = BuildRules.Kind.FACTORY
	b.team = p.team
	b.pos = b_pos
	b.yaw = clean_yaw
	b.progress = 0.0
	b.built = false
	b.node_index = -1
	buildings.append(b)
	var body: StaticBody3D = BodyFactory.make_factory_body(false)
	body.name = "Building_%d" % b.id
	body.transform = Transform3D(Basis(Vector3.UP, clean_yaw), b_pos)
	_world.add_child(body)
	_building_bodies[b.id] = body
	events.add("BUILD", "%s placed Vehicle Factory #%d at (%.1f, %.1f, %.1f) yaw %.2f (-%d res, balance %d)" % [p.name, b.id, b_pos.x, b_pos.y, b_pos.z, clean_yaw, BuildRules.cost_of(BuildRules.Kind.FACTORY), team_resources[p.team]], p.team)
	_broadcast_economy(p.team)
	_broadcast_buildings()
	_broadcast_team_notice(p.team, "%s placed a Vehicle Factory blueprint (-%d res). Walk up and hold LMB or F to build it." % [p.name, BuildRules.cost_of(BuildRules.Kind.FACTORY)])
	return ""


func _do_buy_vehicle(p: ServerPlayer, target_id: int) -> String:
	var factory: BuildRules.Building = null
	var dist: float = INF
	if target_id != 0:
		var candidate: BuildRules.Building = _building_by_id(target_id)
		if candidate != null and candidate.kind == BuildRules.Kind.FACTORY:
			factory = candidate
			dist = BuildRules.distance_to_footprint(p.body.global_position, factory.pos, factory.yaw, GameDefs.buildings().factory.half_extents)
	else:
		# Prefer the nearest own-team Factory; fall back to any Factory so enemy refusal is clear.
		for pass_idx: int in range(2):
			for b: BuildRules.Building in buildings:
				if b.kind != BuildRules.Kind.FACTORY:
					continue
				if pass_idx == 0 and b.team != p.team:
					continue
				var d: float = BuildRules.distance_to_footprint(p.body.global_position, b.pos, b.yaw, GameDefs.buildings().factory.half_extents)
				if d < dist:
					factory = b
					dist = d
			if factory != null:
				break
	var has_factory: bool = factory != null
	var same_team: bool = has_factory and factory.team == p.team
	var factory_built: bool = has_factory and factory.built
	var factory_progress: float = factory.progress if has_factory else 0.0
	var blocked_reason: String = _check_factory_exit_clear(factory, p) if (has_factory and same_team and factory_built) else ""
	var reason: String = BuildRules.check_buy_vehicle(
		p.alive,
		p.is_commander,
		p.vehicle_id != 0,
		has_factory,
		same_team,
		dist,
		factory_built,
		factory_progress,
		_team_vehicle_count(p.team),
		team_resources[p.team],
		blocked_reason
	)
	if reason != "":
		return reason
	team_resources[p.team] -= GameDefs.default_vehicle().cost
	var spawn_xf: Transform3D = BuildRules.factory_spawn_transform(factory.pos, factory.yaw)
	var v: ServerVehicle = _spawn_vehicle(p.team, spawn_xf)
	tank_purchases[p.team] += 1
	events.add("BUY", "%s bought tank #%d at Factory #%d (-%d res, balance %d)" % [p.name, v.id, factory.id, GameDefs.default_vehicle().cost, team_resources[p.team]], p.team)
	_broadcast_economy(p.team)
	_broadcast_team_notice(p.team, "%s bought a tank (-%d res). Walk up and press E to drive." % [p.name, GameDefs.default_vehicle().cost])
	return ""


# ============================== seat helpers ================================

func _leave_seats(p: ServerPlayer) -> void:
	if p.vehicle_id != 0:
		_exit_vehicle(p)
	if p.is_commander:
		_leave_command(p)


func _leave_command(p: ServerPlayer) -> void:
	p.is_commander = false
	if commanders[p.team] == p.peer_id:
		commanders[p.team] = 0
	if p.alive:
		BodyFactory.set_player_collision(p.body, true)
	events.add("COMMAND", "%s left the Commander seat" % p.name, p.team)
	_broadcast_roster()


func _exit_vehicle(p: ServerPlayer) -> void:
	var v: ServerVehicle = _vehicle_by_id(p.vehicle_id)
	p.vehicle_id = 0
	if v == null:
		return
	v.driver = 0
	p.body.global_position = _find_exit_spot(v)
	p.body.velocity = Vector3.ZERO
	BodyFactory.set_player_collision(p.body, true)
	events.add("SEAT", "%s left tank %d" % [p.name, v.id], p.team)


## Left side, right side, rear, front — first spot with room for a standing player.
func _find_exit_spot(v: ServerVehicle) -> Vector3:
	var shape := CapsuleShape3D.new()
	shape.radius = GameDefs.infantry().capsule_radius
	shape.height = GameDefs.infantry().capsule_height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = BodyFactory.LAYER_WORLD | BodyFactory.LAYER_VEHICLES | BodyFactory.LAYER_PLAYERS
	var space: PhysicsDirectSpaceState3D = v.body.get_world_3d().direct_space_state
	var b := Basis(Vector3.UP, v.yaw)
	var offsets: Array[Vector3] = [Vector3(-3.0, 0, 0), Vector3(3.0, 0, 0), Vector3(0, 0, 4.5), Vector3(0, 0, -4.5)]
	for off: Vector3 in offsets:
		var spot: Vector3 = _ground_point(v.body.global_position + b * off + Vector3.UP * 0.5)
		q.transform = Transform3D(Basis(), spot + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
		if space.intersect_shape(q, 1).is_empty():
			return spot
	return v.body.global_position + Vector3.UP * 3.0


# ================================ tick ======================================

func _physics_process(delta: float) -> void:
	if map == null:
		return
	tick += 1
	events.current_tick = tick
	_step_players(delta)
	_step_vehicles(delta)
	_step_buildings(delta)
	_step_respawns()
	if tick % TickConfig.seconds_to_ticks(WAYPOINT_CHECK_INTERVAL_SEC) == 0:
		_check_waypoints_reached()
	if tick % TickConfig.SNAPSHOT_INTERVAL_TICKS == 0:
		_broadcast_snapshots()
	_drop_silent_peers()
	_check_test_exit()


func _step_players(delta: float) -> void:
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		if not p.alive or p.is_commander or p.vehicle_id != 0:
			continue
		var b: CharacterBody3D = p.body
		b.velocity = PlayerMotor.compute_velocity(b.velocity, p.move, p.yaw, b.is_on_floor(), (p.buttons & NetProtocol.BUTTON_JUMP) != 0, delta)
		b.move_and_slide()
		if b.global_position.y < GameDefs.infantry().kill_y:
			_kill(p, "fell out of the world")


func _step_vehicles(delta: float) -> void:
	for v: ServerVehicle in vehicles:
		var throttle: float = 0.0
		var steer: float = 0.0
		if v.driver != 0 and players.has(v.driver):
			var d: ServerPlayer = players[v.driver]
			throttle = d.move.y
			steer = d.move.x
		v.speed = TankDriveModel.step_speed(v.speed, throttle, delta)
		v.yaw = wrapf(v.yaw + TankDriveModel.yaw_rate(steer, v.speed) * delta, -PI, PI)
		var b: CharacterBody3D = v.body
		b.rotation = Vector3(0.0, v.yaw, 0.0)
		var fwd: Vector3 = PlayerMotor.forward(v.yaw)
		var vy: float = 0.0 if b.is_on_floor() else b.velocity.y - GameDefs.default_vehicle().gravity * delta
		b.velocity = fwd * v.speed + Vector3.UP * vy
		b.move_and_slide()
		# Hitting a wall bleeds speed instead of silently storing it.
		var real_fwd: float = b.get_real_velocity().dot(fwd)
		if absf(real_fwd) < absf(v.speed) - 0.5:
			v.speed = real_fwd
		_update_suspension(v, delta)
		if b.global_position.y < GameDefs.infantry().kill_y:
			_reset_vehicle(v)
		if v.driver != 0 and players.has(v.driver):
			players[v.driver].body.global_position = b.global_position + GameDefs.default_vehicle().driver_seat_offset


## Four corner rays -> hull pitch/roll and hull height (the "raycast" in raycast vehicle).
func _update_suspension(v: ServerVehicle, delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = v.body.get_world_3d().direct_space_state
	var b := Basis(Vector3.UP, v.yaw)
	var origin: Vector3 = v.body.global_position
	var heights: PackedFloat32Array = PackedFloat32Array()
	var sum: float = 0.0
	for off: Vector3 in TankSuspension.corner_offsets():
		var p: Vector3 = origin + b * off
		_ray.from = p + Vector3.UP * GameDefs.default_vehicle().suspension.ray_up
		_ray.to = p - Vector3.UP * GameDefs.default_vehicle().suspension.ray_down
		var hit: Dictionary = space.intersect_ray(_ray)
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


func _step_respawns() -> void:
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		if not p.alive and p.respawn_at_tick >= 0 and tick >= p.respawn_at_tick:
			_respawn(p)


## Centralized construction + Refinery income tick (flat arrays, no per-building scripts).
func _step_buildings(delta: float) -> void:
	if buildings.is_empty():
		return
	var has_unbuilt: bool = false
	for b: BuildRules.Building in buildings:
		if not b.built:
			has_unbuilt = true
			break
	if has_unbuilt:
		_builders_by_id.clear()
		for peer_id: int in players:
			var p: ServerPlayer = players[peer_id]
			if not p.alive or p.is_commander or p.vehicle_id != 0:
				continue
			if (p.buttons & NetProtocol.BUTTON_BUILD) == 0:
				continue
			var target: BuildRules.Building = _nearest_unbuilt_for(p)
			if target != null:
				_builders_by_id[target.id] = _builders_by_id.get(target.id, 0) + 1

	var completed_any: bool = false
	var paid_blue: int = 0
	var paid_red: int = 0
	for b: BuildRules.Building in buildings:
		if not b.built:
			var count: int = _builders_by_id.get(b.id, 0) if has_unbuilt else 0
			if count > 0:
				var before: float = b.progress
				b.progress = BuildRules.step_build_progress(b.progress, b.kind, count, delta)
				if b.progress > before:
					_buildings_dirty = true
				if b.progress >= 1.0:
					_complete_building(b)
					completed_any = true
		else:
			var payout: int = BuildRules.step_refinery_payout(b, tick)
			if payout > 0:
				team_resources[b.team] += payout
				if b.team == Teams.BLUE:
					paid_blue += payout
				else:
					paid_red += payout
				refinery_payout_count[b.team] += 1

	if paid_blue > 0:
		events.add("ECON", "%s received +%d res (balance %d)" % [Teams.name_of(Teams.BLUE), paid_blue, team_resources[Teams.BLUE]], Teams.BLUE)
		_broadcast_economy(Teams.BLUE)
	if paid_red > 0:
		events.add("ECON", "%s received +%d res (balance %d)" % [Teams.name_of(Teams.RED), paid_red, team_resources[Teams.RED]], Teams.RED)
		_broadcast_economy(Teams.RED)

	if completed_any:
		_broadcast_buildings()
		_buildings_dirty = false
	elif _buildings_dirty and tick % TickConfig.seconds_to_ticks(BUILD_PROGRESS_SYNC_SEC) == 0:
		_broadcast_buildings()
		_buildings_dirty = false


func _complete_building(b: BuildRules.Building) -> void:
	b.progress = 1.0
	b.built = true
	if _building_bodies.has(b.id):
		BodyFactory.set_building_collision(_building_bodies[b.id], true)
	if b.kind == BuildRules.Kind.REFINERY:
		b.next_payout_tick = tick + BuildRules.refinery_interval_ticks()
		_nudge_entities_out_of_refinery(b)
		_broadcast_economy(b.team)
		_broadcast_team_notice(b.team, "Refinery complete — earning +%d res every %d s." % [GameDefs.economy().refinery_payout, roundi(BuildRules.payout_interval_sec())])
	elif b.kind == BuildRules.Kind.FACTORY:
		_nudge_entities_out_of_factory_walls(b)
		_broadcast_team_notice(b.team, "Vehicle Factory complete — walk up and press B to buy a tank (%d res)." % GameDefs.default_vehicle().cost)
	events.add("BUILD", "%s #%d completed for %s" % [BuildRules.name_of(b.kind), b.id, Teams.name_of(b.team)], b.team)


func _nearest_unbuilt_for(p: ServerPlayer) -> BuildRules.Building:
	var best: BuildRules.Building = null
	var best_d: float = GameDefs.infantry().build_edge_range
	for b: BuildRules.Building in buildings:
		if b.built or b.team != p.team:
			continue
		var d: float = BuildRules.distance_to_footprint(p.body.global_position, b.pos, b.yaw, BuildRules.half_extents_of(b.kind))
		if d <= best_d:
			best = b
			best_d = d
	return best


func _nudge_entities_out_of_refinery(b: BuildRules.Building) -> void:
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		if not p.alive or p.is_commander or p.vehicle_id != 0:
			continue
		var candidate: Vector3 = BuildRules.nudge_outside_footprint(p.body.global_position, b.pos, b.yaw, GameDefs.buildings().refinery.half_extents)
		if not candidate.is_equal_approx(p.body.global_position):
			p.body.global_position = _safe_player_spot(candidate, b.pos + Vector3.UP * 4.5)
	for v: ServerVehicle in vehicles:
		if BuildRules.distance_to_footprint(v.body.global_position, b.pos, b.yaw, GameDefs.buildings().refinery.half_extents) < 3.4:
			v.body.global_position = BuildRules.nudge_outside_footprint(v.body.global_position, b.pos, b.yaw, GameDefs.buildings().refinery.half_extents, 3.6)
			v.speed = 0.0
			v.body.velocity = Vector3.ZERO


func _nudge_entities_out_of_factory_walls(b: BuildRules.Building) -> void:
	var rot := Basis(Vector3.UP, b.yaw)
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		if not p.alive or p.is_commander or p.vehicle_id != 0:
			continue
		var local: Vector2 = BuildRules.to_local_xz(p.body.global_position, b.pos, b.yaw)
		var nudged := local
		var changed: bool = false
		if local.y >= -7.5 and local.y <= 8.0:
			if absf(local.x + 4.75) < 0.85:
				nudged.x = -5.8 if local.x < -4.75 else -3.6
				changed = true
			elif absf(local.x - 4.75) < 0.85:
				nudged.x = 5.8 if local.x > 4.75 else 3.6
				changed = true
		if absf(local.x) <= 5.6 and absf(local.y - 7.25) < 0.85:
			nudged.y = 8.3 if local.y > 7.25 else 6.0
			changed = true
		if changed:
			var off: Vector3 = rot * Vector3(nudged.x, 0.0, nudged.y)
			var dest := Vector3(b.pos.x + off.x, p.body.global_position.y, b.pos.z + off.z)
			# Fall back to the open interior bay if the exterior side happens to touch map cover.
			var bay_fallback: Vector3 = b.pos + rot * Vector3(clampf(local.x, -3.2, 3.2), 0.0, clampf(local.y, -6.0, 5.5))
			p.body.global_position = _safe_player_spot(dest, bay_fallback)
	# Also ensure any tank parked across a Factory wall blueprint is pushed cleanly into the open bay or outside.
	for v: ServerVehicle in vehicles:
		var local: Vector2 = BuildRules.to_local_xz(v.body.global_position, b.pos, b.yaw)
		var nudged := local
		var changed: bool = false
		if local.y >= -9.0 and local.y <= 9.5:
			if absf(local.x + 4.75) < 2.6:
				nudged.x = -7.8 if local.x < -4.75 else -1.8
				changed = true
			elif absf(local.x - 4.75) < 2.6:
				nudged.x = 7.8 if local.x > 4.75 else 1.8
				changed = true
		if absf(local.x) <= 7.0 and absf(local.y - 7.25) < 2.8:
			nudged.y = 10.6 if local.y > 7.25 else 3.8
			changed = true
		if changed:
			var off: Vector3 = rot * Vector3(nudged.x, 0.0, nudged.y)
			v.body.global_position = Vector3(b.pos.x + off.x, v.body.global_position.y, b.pos.z + off.z)
			v.speed = 0.0
			v.body.velocity = Vector3.ZERO


func _safe_player_spot(preferred: Vector3, fallback: Vector3) -> Vector3:
	var shape := CapsuleShape3D.new()
	shape.radius = GameDefs.infantry().capsule_radius
	shape.height = GameDefs.infantry().capsule_height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = BodyFactory.LAYER_WORLD | BodyFactory.LAYER_VEHICLES
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	q.transform = Transform3D(Basis(), preferred + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
	if space.intersect_shape(q, 1).is_empty():
		return preferred
	q.transform = Transform3D(Basis(), fallback + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
	if space.intersect_shape(q, 1).is_empty():
		return fallback
	return fallback + Vector3.UP * 2.0


func _check_factory_placement_clearance(pos: Vector3, yaw: float) -> String:
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var rot := Basis(Vector3.UP, yaw)
	var hull := BoxShape3D.new()
	hull.size = Vector3(GameDefs.buildings().factory.half_extents.x * 2.0, 5.4, GameDefs.buildings().factory.half_extents.z * 2.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = hull
	q.collision_mask = BodyFactory.LAYER_WORLD | BodyFactory.LAYER_VEHICLES
	q.transform = Transform3D(rot, pos + Vector3.UP * 3.05)
	if not space.intersect_shape(q, 1).is_empty():
		return "Space is blocked — move the Factory to clear ground."
	var exit_box := BoxShape3D.new()
	exit_box.size = Vector3(GameDefs.buildings().factory.half_extents.x * 2.0 - 1.2, 3.0, GameDefs.buildings().factory.exit_lane_length)
	q.shape = exit_box
	q.collision_mask = BodyFactory.LAYER_WORLD
	var exit_offset: Vector3 = rot * Vector3(0.0, 1.85, -(GameDefs.buildings().factory.half_extents.z + GameDefs.buildings().factory.exit_lane_length * 0.5))
	q.transform = Transform3D(rot, pos + exit_offset)
	if not space.intersect_shape(q, 1).is_empty():
		return "Factory exit would be blocked by an obstacle — rotate (R) or move it."
	return ""


func _check_factory_exit_clear(factory: BuildRules.Building, buyer: ServerPlayer) -> String:
	for v: ServerVehicle in vehicles:
		if BuildRules.is_point_in_factory_vehicle_bay(v.body.global_position, factory.pos, factory.yaw):
			return "Factory exit is blocked by another tank. Drive it clear of the exit lane first."
	for peer_id: int in players:
		var other: ServerPlayer = players[peer_id]
		if not other.alive or other.is_commander or other.vehicle_id != 0:
			continue
		if BuildRules.is_point_in_factory_player_bay(other.body.global_position, factory.pos, factory.yaw):
			if other.peer_id == buyer.peer_id:
				return "Step clear of the tank spawn bay before buying."
			return "Factory bay is blocked by %s — clear the exit lane first." % other.name
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var rot := Basis(Vector3.UP, factory.yaw)
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 2.0, 12.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = BodyFactory.LAYER_WORLD
	if _building_bodies.has(factory.id):
		q.exclude = [_building_bodies[factory.id].get_rid()]
	q.transform = Transform3D(rot, factory.pos + rot * Vector3(0.0, 1.4, -3.5))
	if not space.intersect_shape(q, 1).is_empty():
		return "Factory exit is blocked by an obstacle."
	return ""


func _check_waypoints_reached() -> void:
	for team: int in range(Teams.COUNT):
		var w: TeamWaypoint = waypoints[team]
		if not w.active or w.reached:
			continue
		for peer_id: int in players:
			var p: ServerPlayer = players[peer_id]
			if p.team != team or not p.alive or p.is_commander:
				continue
			if _flat_distance(p.body.global_position, w.pos) <= GameDefs.infantry().waypoint_reached_radius:
				w.reached = true
				var how: String = "in the tank" if p.vehicle_id != 0 else "on foot"
				events.add("ORDER", "waypoint #%d reached by %s %s" % [w.serial, p.name, how], team)
				_broadcast_team_notice(team, "Waypoint reached by %s (%s)." % [p.name, how])
				break


func _broadcast_snapshots() -> void:
	if players.is_empty():
		return
	var plist: Array[SnapshotCodec.PlayerSnap] = []
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		var s := SnapshotCodec.PlayerSnap.new()
		s.id = peer_id
		s.team = p.team
		s.flags = (SnapshotCodec.FLAG_ALIVE if p.alive else 0) \
			| (SnapshotCodec.FLAG_IN_VEHICLE if p.vehicle_id != 0 else 0) \
			| (SnapshotCodec.FLAG_COMMANDER if p.is_commander else 0)
		s.pos = p.body.global_position
		s.yaw = p.yaw
		s.pitch = p.pitch
		plist.append(s)
	var vlist: Array[SnapshotCodec.VehicleSnap] = []
	for v: ServerVehicle in vehicles:
		var s := SnapshotCodec.VehicleSnap.new()
		s.id = v.id
		s.team = v.team
		s.driver = v.driver
		s.pos = Vector3(v.body.global_position.x, v.hull_y, v.body.global_position.z)
		s.yaw = v.yaw
		s.pitch = v.pitch
		s.roll = v.roll
		s.speed = v.speed
		vlist.append(s)
	var body: PackedByteArray = SnapshotCodec.encode_body(plist, vlist)
	for peer_id: int in players:
		_net.send_snapshot(peer_id, SnapshotCodec.encode(tick, players[peer_id].input_seq, body))


func _drop_silent_peers() -> void:
	if _pending.is_empty():
		return
	var now: float = _now()
	for peer_id: int in _pending.keys():
		if now - _pending[peer_id] > NetProtocol.HELLO_TIMEOUT_SEC:
			events.add("NET", "peer %d never sent hello — disconnecting" % peer_id)
			_pending.erase(peer_id)
			_kick(peer_id)


func _check_test_exit() -> void:
	var elapsed: float = (Time.get_ticks_msec() - _start_msec) / 1000.0
	var timed_out: bool = _args.test_timeout > 0.0 and elapsed > _args.test_timeout
	var empty_done: bool = _args.exit_when_empty and _had_players and players.is_empty() and _pending.is_empty()
	if timed_out or empty_done:
		events.add("SERVER", "test exit (%s)" % ("timeout" if timed_out else "all players left"))
		_write_test_output(not timed_out)
		set_physics_process(false)
		get_tree().quit(0 if not timed_out else 2)


func _write_test_output(ok: bool) -> void:
	if _args.test_out == "":
		return
	var sends: Dictionary = {}
	for peer_id: int in waypoint_sends:
		sends[str(peer_id)] = Array(waypoint_sends[peer_id])
	var econ_sends: Dictionary = {}
	for peer_id: int in economy_sends:
		econ_sends[str(peer_id)] = Array(economy_sends[peer_id])
	var b_out: Array = []
	for b: BuildRules.Building in buildings:
		b_out.append({"id": b.id, "kind": b.kind, "team": b.team, "built": b.built, "progress": snappedf(b.progress, 0.01)})
	var out: Dictionary = {
		"role": "server",
		"passed": ok,
		"build_id": BuildInfo.build_id(),
		"waypoint_sends_by_peer": sends,
		"economy_sends_by_peer": econ_sends,
		"team_resources": Array(team_resources),
		"refinery_payout_count": Array(refinery_payout_count),
		"tank_purchases": Array(tank_purchases),
		"vehicle_count": vehicles.size(),
		"buildings": b_out,
		"events": Array(events.tail()),
	}
	var f := FileAccess.open(_args.test_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))


# ============================== debug (F8) ==================================

func _on_debug_tail_requested(peer_id: int, bug_id: String) -> void:
	if not players.has(peer_id) or not _debug_limiter.allow(peer_id, _now()):
		return
	var p: ServerPlayer = players[peer_id]
	var safe_id: String = _safe_file_id(bug_id)
	var lines: PackedStringArray = events.tail(p.team)
	events.add("BUG", "%s saved a bug report (%s)" % [p.name, safe_id])
	_net.send_debug_tail(peer_id, bug_id, lines)
	# Keep a server-side copy (all teams) for the host.
	DirAccess.make_dir_recursive_absolute("user://bug_reports")
	var f := FileAccess.open("user://bug_reports/server_%s.log" % safe_id, FileAccess.WRITE)
	if f != null:
		f.store_string("%s\nreported by %s (peer %d)\n\n%s\n" % [BuildInfo.watermark(), p.name, peer_id, "\n".join(events.tail())])


static func _safe_file_id(raw: String) -> String:
	var out: String = ""
	for i: int in range(mini(raw.length(), 64)):
		var c: String = raw[i]
		if c.is_valid_identifier() or c.is_valid_int() or c == "-":
			out += c
	return out if out != "" else "unnamed"


# ================================ helpers ===================================

func _spawn_vehicle(team: int, spawn: Transform3D) -> ServerVehicle:
	var v := ServerVehicle.new()
	v.id = _next_vehicle_id
	_next_vehicle_id += 1
	v.team = team
	v.spawn = spawn
	v.body = BodyFactory.make_tank_body()
	v.body.name = "Vehicle_%d" % v.id
	_world.add_child(v.body)
	vehicles.append(v)
	_reset_vehicle(v)
	return v


func _reset_vehicle(v: ServerVehicle) -> void:
	v.body.global_position = v.spawn.origin
	v.yaw = v.spawn.basis.get_euler().y
	v.body.rotation = Vector3(0.0, v.yaw, 0.0)
	v.body.velocity = Vector3.ZERO
	v.speed = 0.0
	v.pitch = 0.0
	v.roll = 0.0
	v.hull_y = v.spawn.origin.y


func _respawn(p: ServerPlayer) -> void:
	p.alive = true
	p.respawn_at_tick = -1
	var a: float = float(p.peer_id % 8) * TAU / 8.0
	var spot: Vector3 = map.spawns[p.team] + Vector3(cos(a), 0.0, sin(a)) * 2.5 + Vector3.UP * 0.2
	p.body.global_position = spot
	p.body.velocity = Vector3.ZERO
	p.yaw = PlayerMotor.yaw_towards(-spot)  # face the map centre
	BodyFactory.set_player_collision(p.body, true)


func _kill(p: ServerPlayer, why: String) -> void:
	_leave_seats(p)
	p.alive = false
	p.respawn_at_tick = tick + TickConfig.seconds_to_ticks(GameDefs.infantry().respawn_delay_sec)
	BodyFactory.set_player_collision(p.body, false)
	p.body.velocity = Vector3.ZERO
	events.add("DEATH", "%s died (%s)" % [p.name, why], p.team)


func _send_waypoint_to(peer_id: int, team: int) -> void:
	var w: TeamWaypoint = waypoints[team]
	_net.send_waypoint(peer_id, team, w.active, w.pos, w.placed_by, w.serial)
	var counts: PackedInt32Array = waypoint_sends.get(peer_id, PackedInt32Array([0, 0]))
	counts[team] += 1
	waypoint_sends[peer_id] = counts


func _send_economy_to(peer_id: int, team: int) -> void:
	var income: int = BuildRules.team_income_per_interval(team, buildings)
	_net.send_economy(peer_id, team, team_resources[team], income, BuildRules.payout_interval_sec())
	var counts: PackedInt32Array = economy_sends.get(peer_id, PackedInt32Array([0, 0]))
	counts[team] += 1
	economy_sends[peer_id] = counts


func _broadcast_economy(team: int) -> void:
	for peer_id: int in _peers_of_team(team):
		_send_economy_to(peer_id, team)


func _encode_buildings() -> Array:
	var entries: Array = []
	for b: BuildRules.Building in buildings:
		entries.append([b.id, b.kind, b.team, b.pos, b.yaw, b.progress, b.built, b.node_index])
	return entries


func _send_buildings_to(peer_id: int) -> void:
	_net.send_buildings(peer_id, _encode_buildings())


func _broadcast_buildings() -> void:
	var entries: Array = _encode_buildings()
	for peer_id: int in players:
		_net.send_buildings(peer_id, entries)


func _broadcast_roster() -> void:
	var entries: Array = []
	for peer_id: int in players:
		var p: ServerPlayer = players[peer_id]
		entries.append([peer_id, p.name, p.team, p.is_commander])
	for peer_id: int in players:
		_net.send_roster(peer_id, entries)


func _broadcast_notice(text: String) -> void:
	for peer_id: int in players:
		_net.send_notice(peer_id, text)


func _broadcast_team_notice(team: int, text: String) -> void:
	for peer_id: int in _peers_of_team(team):
		_net.send_notice(peer_id, text)


func _peers_of_team(team: int) -> PackedInt32Array:
	var teams: Dictionary[int, int] = {}
	for peer_id: int in players:
		teams[peer_id] = players[peer_id].team
	return OrderRules.waypoint_recipients(team, teams)


func _team_counts() -> PackedInt32Array:
	var counts := PackedInt32Array([0, 0])
	for peer_id: int in players:
		counts[players[peer_id].team] += 1
	return counts


func _unique_name(base: String) -> String:
	var taken: Dictionary[String, bool] = {}
	for peer_id: int in players:
		taken[players[peer_id].name] = true
	if not taken.has(base):
		return base
	for i: int in range(2, 100):
		var candidate: String = "%s(%d)" % [base, i]
		if not taken.has(candidate):
			return candidate
	return "%s(%d)" % [base, randi() % 10000]


func _vehicle_by_id(id: int) -> ServerVehicle:
	for v: ServerVehicle in vehicles:
		if v.id == id:
			return v
	return null


func _building_by_id(id: int) -> BuildRules.Building:
	for b: BuildRules.Building in buildings:
		if b.id == id:
			return b
	return null


func _team_vehicle_count(team: int) -> int:
	var count: int = 0
	for v: ServerVehicle in vehicles:
		if v.team == team:
			count += 1
	return count


## Drops `pos` onto the first surface below a point slightly above it (so a spot inside the
## factory snaps to its floor, not its roof).
func _ground_point(pos: Vector3, search_up: float = 2.0) -> Vector3:
	_ray.from = Vector3(pos.x, pos.y + search_up, pos.z)
	_ray.to = Vector3(pos.x, pos.y - 40.0, pos.z)
	var hit: Dictionary = _world.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return pos
	return hit["position"]


## Same raycast, returning NAN on a void miss so placement validation rejects off-ground spots.
func _ground_height_or_nan(pos: Vector3, search_up: float = 20.0) -> float:
	_ray.from = Vector3(pos.x, pos.y + search_up, pos.z)
	_ray.to = Vector3(pos.x, pos.y - 40.0, pos.z)
	var hit: Dictionary = _world.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return NAN
	return (hit["position"] as Vector3).y


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
