class_name ServerTickEconomyBuild
extends RefCounted
## Tick Phase 5 (Contract 1): infantry blueprint construction, building completion
## (collider activation + safe player/vehicle nudging), and periodic Refinery payouts.

const BUILD_PROGRESS_SYNC_SEC: float = 0.10


static func step(state: ServerState, delta: float) -> void:
	if state.buildings.is_empty():
		return
	var has_unbuilt: bool = false
	for b: BuildRules.Building in state.buildings:
		if not b.built:
			has_unbuilt = true
			break
	if has_unbuilt:
		state.builders_by_id.clear()
		for peer_id: int in state.players:
			var p: ServerState.ServerPlayer = state.players[peer_id]
			if not ActionOwner.can_construct_blueprint(p.seat.mode):
				continue
			if (p.buttons & NetProtocol.BUTTON_BUILD) == 0:
				continue
			var target: BuildRules.Building = _nearest_unbuilt_for(state, p)
			if target != null:
				state.builders_by_id[target.id] = state.builders_by_id.get(target.id, 0) + 1

	var completed_any: bool = false
	var paid_blue: int = 0
	var paid_red: int = 0
	for b: BuildRules.Building in state.buildings:
		if not b.built:
			var count: int = state.builders_by_id.get(b.id, 0) if has_unbuilt else 0
			if count > 0:
				var before: float = b.progress
				b.progress = BuildRules.step_build_progress(b.progress, b.kind, count, delta)
				if b.progress > before:
					state.buildings_dirty = true
				if b.progress >= 1.0:
					_complete_building(state, b)
					completed_any = true
		else:
			var payout: int = BuildRules.step_refinery_payout(b, state.tick)
			if payout > 0:
				state.team_resources[b.team] += payout
				if b.team == Teams.BLUE:
					paid_blue += payout
				else:
					paid_red += payout
				state.refinery_payout_count[b.team] += 1

	if paid_blue > 0:
		state.events.add("ECON", "%s received +%d res (balance %d)" % [Teams.name_of(Teams.BLUE), paid_blue, state.team_resources[Teams.BLUE]], Teams.BLUE)
		ServerTickSnapshots.broadcast_economy(state, Teams.BLUE)
	if paid_red > 0:
		state.events.add("ECON", "%s received +%d res (balance %d)" % [Teams.name_of(Teams.RED), paid_red, state.team_resources[Teams.RED]], Teams.RED)
		ServerTickSnapshots.broadcast_economy(state, Teams.RED)

	if completed_any:
		ServerTickSnapshots.broadcast_buildings(state)
		state.buildings_dirty = false
	elif state.buildings_dirty and state.tick % TickConfig.seconds_to_ticks(BUILD_PROGRESS_SYNC_SEC) == 0:
		ServerTickSnapshots.broadcast_buildings(state)
		state.buildings_dirty = false


static func _complete_building(state: ServerState, b: BuildRules.Building) -> void:
	b.progress = 1.0
	b.built = true
	if state.building_bodies.has(b.id):
		BodyFactory.set_building_collision(state.building_bodies[b.id], true)
	if b.kind == BuildRules.Kind.REFINERY:
		b.next_payout_tick = state.tick + BuildRules.refinery_interval_ticks()
		_nudge_entities_out_of_refinery(state, b)
		ServerTickSnapshots.broadcast_economy(state, b.team)
		ServerTickSnapshots.broadcast_team_notice(
			state, b.team,
			"Refinery complete — earning +%d res every %d s." % [GameDefs.economy().refinery_payout, roundi(BuildRules.payout_interval_sec())]
		)
	elif b.kind == BuildRules.Kind.FACTORY:
		_nudge_entities_out_of_factory_walls(state, b)
		ServerTickSnapshots.broadcast_team_notice(
			state, b.team,
			"Vehicle Factory complete — walk up and press B to buy a tank (%d res)." % GameDefs.default_vehicle().cost
		)
	state.events.add("BUILD", "%s #%d completed for %s" % [BuildRules.name_of(b.kind), b.id, Teams.name_of(b.team)], b.team)


static func _nearest_unbuilt_for(state: ServerState, p: ServerState.ServerPlayer) -> BuildRules.Building:
	var best: BuildRules.Building = null
	var best_d: float = GameDefs.infantry().build_edge_range
	for b: BuildRules.Building in state.buildings:
		if b.built or b.team != p.team:
			continue
		var d: float = BuildRules.distance_to_footprint(p.body.global_position, b.pos, b.yaw, BuildRules.half_extents_of(b.kind))
		if d <= best_d:
			best = b
			best_d = d
	return best


static func _nudge_entities_out_of_refinery(state: ServerState, b: BuildRules.Building) -> void:
	var half: Vector3 = GameDefs.buildings().refinery.half_extents
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		if not ActionOwner.is_on_foot(p.seat.mode):
			continue
		var candidate: Vector3 = BuildRules.nudge_outside_footprint(p.body.global_position, b.pos, b.yaw, half)
		if not candidate.is_equal_approx(p.body.global_position):
			p.body.global_position = state.safe_player_spot(candidate, b.pos + Vector3.UP * 4.5)
	for v: ServerState.ServerVehicle in state.vehicles:
		if BuildRules.distance_to_footprint(v.body.global_position, b.pos, b.yaw, half) < 3.4:
			v.body.global_position = BuildRules.nudge_outside_footprint(v.body.global_position, b.pos, b.yaw, half, 3.6)
			v.speed = 0.0
			v.body.velocity = Vector3.ZERO


static func _nudge_entities_out_of_factory_walls(state: ServerState, b: BuildRules.Building) -> void:
	var rot := Basis(Vector3.UP, b.yaw)
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		if not ActionOwner.is_on_foot(p.seat.mode):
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
			p.body.global_position = state.safe_player_spot(dest, bay_fallback)
	# Also ensure any tank parked across a Factory wall blueprint is pushed cleanly into the open bay or outside.
	for v: ServerState.ServerVehicle in state.vehicles:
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
