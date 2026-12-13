class_name ServerBuildCommands
extends RefCounted
## Authoritative server handlers for blueprint placement (Refinery, Vehicle Factory)
## and atomic tank purchases, gated centrally via ActionOwner and BuildRules.


static func do_place_refinery(state: ServerState, p: ServerState.ServerPlayer, pos: Vector3) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.PLACE_BLUEPRINT)
	if gate != "":
		return gate
	var reason: String = BuildRules.check_place_refinery(true, pos, state.map.bounds, state.map.resource_nodes, state.buildings, state.team_resources[p.team])
	if reason != "":
		return reason
	var node_idx: int = BuildRules.nearest_resource_node(pos, state.map.resource_nodes)
	var b_pos: Vector3 = state.ground_point(state.map.resource_nodes[node_idx])
	var ref_half: Vector3 = GameDefs.buildings().refinery.half_extents
	for v: ServerState.ServerVehicle in state.vehicles:
		if BuildRules.distance_to_footprint(v.body.global_position, b_pos, 0.0, ref_half) < 2.8:
			return "Clear the tank off the Resource Node before placing a Refinery."
	var cost: int = BuildRules.cost_of(BuildRules.Kind.REFINERY)
	state.team_resources[p.team] -= cost
	var b := BuildRules.Building.new()
	b.id = state.next_building_id
	state.next_building_id += 1
	b.kind = BuildRules.Kind.REFINERY
	b.team = p.team
	b.pos = b_pos
	b.yaw = 0.0
	b.progress = 0.0
	b.built = false
	b.node_index = node_idx
	b.next_payout_tick = -1
	state.buildings.append(b)
	var body: StaticBody3D = BodyFactory.make_refinery_body(false)
	body.name = "Building_%d" % b.id
	body.position = b.pos
	state.world.add_child(body)
	state.building_bodies[b.id] = body
	state.events.add("BUILD", "%s placed Refinery #%d on node %d (-%d res, balance %d)" % [p.name, b.id, node_idx, cost, state.team_resources[p.team]], p.team)
	ServerTickSnapshots.broadcast_economy(state, p.team)
	ServerTickSnapshots.broadcast_buildings(state)
	ServerTickSnapshots.broadcast_team_notice(state, p.team, "%s placed a Refinery blueprint (-%d res). Walk up and hold LMB or F to build it." % [p.name, cost])
	return ""


static func do_place_factory(state: ServerState, p: ServerState.ServerPlayer, pos: Vector3, yaw: float) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.PLACE_BLUEPRINT)
	if gate != "":
		return gate
	var reason: String = BuildRules.check_place_factory(true, pos, yaw, state.map.bounds, state.buildings, p.team, state.team_resources[p.team], state.forbidden_points, state.forbidden_radii)
	if reason != "":
		return reason
	var clean_yaw: float = BuildRules.normalize_yaw(yaw)
	var flat_pos := Vector3(pos.x, 0.0, pos.z)
	var heights := PackedFloat32Array()
	for sp: Vector3 in BuildRules.factory_sample_points(flat_pos, clean_yaw):
		heights.append(state.ground_height_or_nan(sp, 20.0))
	reason = BuildRules.check_flat_ground(heights)
	if reason != "":
		return reason
	var b_pos := Vector3(pos.x, heights[0], pos.z)
	reason = _check_factory_placement_clearance(state, b_pos, clean_yaw)
	if reason != "":
		return reason
	var cost: int = BuildRules.cost_of(BuildRules.Kind.FACTORY)
	state.team_resources[p.team] -= cost
	var b := BuildRules.Building.new()
	b.id = state.next_building_id
	state.next_building_id += 1
	b.kind = BuildRules.Kind.FACTORY
	b.team = p.team
	b.pos = b_pos
	b.yaw = clean_yaw
	b.progress = 0.0
	b.built = false
	b.node_index = -1
	state.buildings.append(b)
	var body: StaticBody3D = BodyFactory.make_factory_body(false)
	body.name = "Building_%d" % b.id
	body.transform = Transform3D(Basis(Vector3.UP, clean_yaw), b_pos)
	state.world.add_child(body)
	state.building_bodies[b.id] = body
	state.events.add("BUILD", "%s placed Vehicle Factory #%d at (%.1f, %.1f, %.1f) yaw %.2f (-%d res, balance %d)" % [p.name, b.id, b_pos.x, b_pos.y, b_pos.z, clean_yaw, cost, state.team_resources[p.team]], p.team)
	ServerTickSnapshots.broadcast_economy(state, p.team)
	ServerTickSnapshots.broadcast_buildings(state)
	ServerTickSnapshots.broadcast_team_notice(state, p.team, "%s placed a Vehicle Factory blueprint (-%d res). Walk up and hold LMB or F to build it." % [p.name, cost])
	return ""


static func do_buy_vehicle(state: ServerState, p: ServerState.ServerPlayer, target_id: int) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.BUY_VEHICLE)
	if gate != "":
		return gate
	var fac_half: Vector3 = GameDefs.buildings().factory.half_extents
	var factory: BuildRules.Building = null
	var dist: float = INF
	if target_id != 0:
		var candidate: BuildRules.Building = state.building_by_id(target_id)
		if candidate != null and candidate.kind == BuildRules.Kind.FACTORY:
			factory = candidate
			dist = BuildRules.distance_to_footprint(p.body.global_position, factory.pos, factory.yaw, fac_half)
	else:
		# Prefer the nearest own-team Factory; fall back to any Factory so enemy refusal is clear.
		for pass_idx: int in range(2):
			for b: BuildRules.Building in state.buildings:
				if b.kind != BuildRules.Kind.FACTORY:
					continue
				if pass_idx == 0 and b.team != p.team:
					continue
				var d: float = BuildRules.distance_to_footprint(p.body.global_position, b.pos, b.yaw, fac_half)
				if d < dist:
					factory = b
					dist = d
			if factory != null:
				break
	var has_factory: bool = factory != null
	var same_team: bool = has_factory and factory.team == p.team
	var factory_built: bool = has_factory and factory.built
	var factory_progress: float = factory.progress if has_factory else 0.0
	var blocked_reason: String = _check_factory_exit_clear(state, factory, p) if (has_factory and same_team and factory_built) else ""
	var reason: String = BuildRules.check_buy_vehicle(
		true, false, false,
		has_factory, same_team, dist, factory_built, factory_progress,
		state.team_vehicle_count(p.team), state.team_resources[p.team], blocked_reason
	)
	if reason != "":
		return reason
	var cost: int = GameDefs.default_vehicle().cost
	state.team_resources[p.team] -= cost
	var spawn_xf: Transform3D = BuildRules.factory_spawn_transform(factory.pos, factory.yaw)
	var v: ServerState.ServerVehicle = state.spawn_vehicle(p.team, spawn_xf)
	state.tank_purchases[p.team] += 1
	state.events.add("BUY", "%s bought tank #%d at Factory #%d (-%d res, balance %d)" % [p.name, v.id, factory.id, cost, state.team_resources[p.team]], p.team)
	ServerTickSnapshots.broadcast_economy(state, p.team)
	ServerTickSnapshots.broadcast_team_notice(state, p.team, "%s bought a tank (-%d res). Walk up and press E to drive." % [p.name, cost])
	return ""


static func _check_factory_placement_clearance(state: ServerState, pos: Vector3, yaw: float) -> String:
	var f: BuildingDefs.BuildingSpec = GameDefs.buildings().factory
	var space: PhysicsDirectSpaceState3D = state.world.get_world_3d().direct_space_state
	var rot := Basis(Vector3.UP, yaw)
	var hull := BoxShape3D.new()
	hull.size = Vector3(f.half_extents.x * 2.0, 5.4, f.half_extents.z * 2.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = hull
	q.collision_mask = BodyFactory.LAYER_WORLD | BodyFactory.LAYER_VEHICLES
	q.transform = Transform3D(rot, pos + Vector3.UP * 3.05)
	if not space.intersect_shape(q, 1).is_empty():
		return "Space is blocked — move the Factory to clear ground."
	var exit_box := BoxShape3D.new()
	exit_box.size = Vector3(f.half_extents.x * 2.0 - 1.2, 3.0, f.exit_lane_length)
	q.shape = exit_box
	q.collision_mask = BodyFactory.LAYER_WORLD
	var exit_offset: Vector3 = rot * Vector3(0.0, 1.85, -(f.half_extents.z + f.exit_lane_length * 0.5))
	q.transform = Transform3D(rot, pos + exit_offset)
	if not space.intersect_shape(q, 1).is_empty():
		return "Factory exit would be blocked by an obstacle — rotate (R) or move it."
	return ""


static func _check_factory_exit_clear(state: ServerState, factory: BuildRules.Building, buyer: ServerState.ServerPlayer) -> String:
	for v: ServerState.ServerVehicle in state.vehicles:
		if BuildRules.is_point_in_factory_vehicle_bay(v.body.global_position, factory.pos, factory.yaw):
			return "Factory exit is blocked by another tank. Drive it clear of the exit lane first."
	for peer_id: int in state.players:
		var other: ServerState.ServerPlayer = state.players[peer_id]
		if not ActionOwner.is_on_foot(other.seat.mode):
			continue
		if BuildRules.is_point_in_factory_player_bay(other.body.global_position, factory.pos, factory.yaw):
			if other.peer_id == buyer.peer_id:
				return "Step clear of the tank spawn bay before buying."
			return "Factory bay is blocked by %s — clear the exit lane first." % other.name
	var space: PhysicsDirectSpaceState3D = state.world.get_world_3d().direct_space_state
	var rot := Basis(Vector3.UP, factory.yaw)
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 2.0, 12.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = BodyFactory.LAYER_WORLD
	if state.building_bodies.has(factory.id):
		q.exclude = [state.building_bodies[factory.id].get_rid()]
	q.transform = Transform3D(rot, factory.pos + rot * Vector3(0.0, 1.4, -3.5))
	if not space.intersect_shape(q, 1).is_empty():
		return "Factory exit is blocked by an obstacle."
	return ""
