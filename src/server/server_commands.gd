class_name ServerCommands
extends RefCounted
## Authoritative dispatcher for discrete numbered player actions: idempotent via
## RequestLedger, throttled via RateLimiter, and permission-gated via ActionOwner.


static func on_action(
	state: ServerState,
	peer_id: int,
	request_id: int,
	action: int,
	pos: Vector3,
	yaw: float,
	target_id: int
) -> void:
	if not state.players.has(peer_id):
		return
	var now: float = ServerState.now_sec()
	var limiter: RateLimiter = state.waypoint_limiter if action == NetProtocol.Action.PLACE_WAYPOINT else state.action_limiter
	var verdict: RequestLedger.Verdict = state.ledger.classify(peer_id, request_id)
	match verdict:
		RequestLedger.Verdict.DUPLICATE:
			if not limiter.allow(peer_id, now):
				return  # Rate-limit duplicate spam without polluting logs or changing ledger state.
			state.events.add("DUP", "peer %d repeated request %d — not executed again" % [peer_id, request_id], state.players[peer_id].team)
			state.net.send_action_result(peer_id, request_id, state.ledger.cached_ok(peer_id), state.ledger.cached_message(peer_id))
			return
		RequestLedger.Verdict.STALE:
			return
	if not limiter.allow(peer_id, now):
		_finish(state, peer_id, request_id, false, "Slow down — too many requests.")
		return
	var p: ServerState.ServerPlayer = state.players[peer_id]
	var reason: String
	match action:
		NetProtocol.Action.USE_VEHICLE:
			reason = _do_use_vehicle(state, p)
		NetProtocol.Action.TOGGLE_COMMAND:
			reason = _do_toggle_command(state, p)
		NetProtocol.Action.PLACE_WAYPOINT:
			reason = _do_place_waypoint(state, p, pos)
		NetProtocol.Action.RESPAWN:
			reason = _do_respawn_request(state, p)
		NetProtocol.Action.SWITCH_TEAM:
			reason = _do_switch_team(state, p)
		NetProtocol.Action.PLACE_REFINERY:
			reason = ServerBuildCommands.do_place_refinery(state, p, pos)
		NetProtocol.Action.PLACE_FACTORY:
			reason = ServerBuildCommands.do_place_factory(state, p, pos, yaw)
		NetProtocol.Action.BUY_VEHICLE:
			reason = ServerBuildCommands.do_buy_vehicle(state, p, target_id)
		_:
			reason = "Unknown action."
	_finish(state, peer_id, request_id, reason == "", reason)


static func _finish(state: ServerState, peer_id: int, request_id: int, ok: bool, message: String) -> void:
	state.ledger.remember(peer_id, request_id, ok, message)
	state.net.send_action_result(peer_id, request_id, ok, message)


static func _do_use_vehicle(state: ServerState, p: ServerState.ServerPlayer) -> String:
	if ActionOwner.can_exit_vehicle(p.seat.mode):
		ServerSeats.exit_vehicle(state, p)
		return ""
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.ENTER_VEHICLE)
	if gate != "":
		return gate
	var best: ServerState.ServerVehicle = null
	var best_dist: float = INF
	for v: ServerState.ServerVehicle in state.vehicles:
		var d: float = ServerState.flat_distance(p.body.global_position, v.body.global_position)
		if d < best_dist:
			best = v
			best_dist = d
	var driver_name: String = ""
	if best != null and best.driver != 0 and state.players.has(best.driver):
		driver_name = state.players[best.driver].name
	var same_team: bool = best != null and best.team == p.team
	var reason: String = OrderRules.check_enter_vehicle(true, false, same_team, best_dist, driver_name)
	if reason != "":
		return reason
	ServerSeats.enter_vehicle(state, p, best)
	return ""


static func _do_toggle_command(state: ServerState, p: ServerState.ServerPlayer) -> String:
	if ActionOwner.can_leave_command_seat(p.seat.mode):
		ServerSeats.leave_command(state, p)
		return ""
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.ENTER_COMMAND_SEAT)
	if gate != "":
		return gate
	var current: int = state.commanders[p.team]
	var commander_name: String = state.players[current].name if current != 0 and state.players.has(current) else ""
	var dist: float = ServerState.flat_distance(p.body.global_position, state.map.command_posts[p.team])
	var reason: String = OrderRules.check_take_command(true, false, dist, commander_name)
	if reason != "":
		return reason
	ServerSeats.enter_command(state, p)
	return ""


static func _do_place_waypoint(state: ServerState, p: ServerState.ServerPlayer, pos: Vector3) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.ISSUE_RTS_ORDER)
	if gate != "":
		return gate
	var reason: String = OrderRules.check_place_waypoint(true, pos, state.map.bounds)
	if reason != "":
		return reason
	var w: ServerState.TeamWaypoint = state.waypoints[p.team]
	w.active = true
	w.pos = state.ground_point(pos)
	w.placed_by = p.name
	w.serial += 1
	w.reached = false
	state.events.add("ORDER", "%s placed waypoint #%d at (%.1f, %.1f, %.1f)" % [p.name, w.serial, w.pos.x, w.pos.y, w.pos.z], p.team)
	ServerTickSnapshots.broadcast_waypoint(state, p.team)
	return ""


static func _do_respawn_request(state: ServerState, p: ServerState.ServerPlayer) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.SELF_RESPAWN)
	if gate != "":
		return gate
	ServerSeats.kill(state, p, "respawn requested")
	return ""


static func _do_switch_team(state: ServerState, p: ServerState.ServerPlayer) -> String:
	var gate: String = ActionOwner.refusal_reason(p.seat.mode, ActionOwner.Capability.SWITCH_TEAM)
	if gate != "":
		return gate
	ServerSeats.leave_seats(state, p)
	p.team = Teams.other(p.team)
	ServerSeats.respawn(state, p)
	state.events.add("TEAM", "%s switched to %s" % [p.name, Teams.name_of(p.team)])
	# Roster MUST go first on reliable channel 0 so the client updates my_team before team-scoped updates arrive.
	ServerTickSnapshots.broadcast_roster(state)
	ServerTickSnapshots.send_waypoint_to(state, p.peer_id, p.team)
	ServerTickSnapshots.send_economy_to(state, p.peer_id, p.team)
	ServerTickSnapshots.broadcast_notice(state, "%s switched to %s." % [p.name, Teams.name_of(p.team)])
	return ""
