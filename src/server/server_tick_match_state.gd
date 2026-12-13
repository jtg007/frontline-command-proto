class_name ServerTickMatchState
extends RefCounted
## Tick Phase 6 (Contract 1): team waypoint arrival detection and prepared
## match / round lifecycle hook for Stage 4 ticket bleed, victory, and reset_round().

const WAYPOINT_CHECK_INTERVAL_SEC: float = 0.15


static func step(state: ServerState, delta: float) -> void:
	if state.tick % TickConfig.seconds_to_ticks(WAYPOINT_CHECK_INTERVAL_SEC) == 0:
		_check_waypoints_reached(state)
	_step_round_lifecycle(state, delta)


static func _check_waypoints_reached(state: ServerState) -> void:
	var radius: float = GameDefs.infantry().waypoint_reached_radius
	for team: int in range(Teams.COUNT):
		var w: ServerState.TeamWaypoint = state.waypoints[team]
		if not w.active or w.reached:
			continue
		for peer_id: int in state.players:
			var p: ServerState.ServerPlayer = state.players[peer_id]
			if p.team != team or not ActionOwner.can_reach_waypoint(p.seat.mode):
				continue
			if ServerState.flat_distance(p.body.global_position, w.pos) <= radius:
				w.reached = true
				var how: String = "in the tank" if ActionOwner.is_in_vehicle(p.seat.mode) else "on foot"
				state.events.add("ORDER", "waypoint #%d reached by %s %s" % [w.serial, p.name, how], team)
				ServerTickSnapshots.broadcast_team_notice(state, team, "Waypoint reached by %s (%s)." % [p.name, how])
				break


## Prepared Stage-4 hook (tickets, dual victory, in-place residue-free reset_round).
static func _step_round_lifecycle(_state: ServerState, _delta: float) -> void:
	pass
