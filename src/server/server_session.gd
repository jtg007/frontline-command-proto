class_name ServerSession
extends RefCounted
## Server peer lifecycle, join handshake, disconnect cleanup, F8 debug tail export,
## and automated CI test-exit / JSON summary reporting.


static func on_peer_connected(state: ServerState, peer_id: int) -> void:
	state.pending_peers[peer_id] = ServerState.now_sec()
	state.events.add("NET", "peer %d connected, waiting for hello" % peer_id)


static func on_peer_disconnected(state: ServerState, peer_id: int) -> void:
	state.pending_peers.erase(peer_id)
	state.ledger.forget(peer_id)
	state.action_limiter.forget(peer_id)
	state.waypoint_limiter.forget(peer_id)
	state.debug_limiter.forget(peer_id)
	if not state.players.has(peer_id):
		return
	var p: ServerState.ServerPlayer = state.players[peer_id]
	state.players.erase(peer_id)  # First, so seat broadcasts below never target the departed peer.
	ServerSeats.leave_seats(state, p)
	p.body.queue_free()
	state.events.add("LEAVE", "%s (peer %d) left %s" % [p.name, peer_id, Teams.name_of(p.team)])
	ServerTickSnapshots.broadcast_roster(state)
	ServerTickSnapshots.broadcast_notice(state, "%s left the game." % p.name)


static func on_hello(
	state: ServerState,
	peer_id: int,
	protocol: int,
	build_id: String,
	player_name: String,
	team: int,
	manifest_hash: String
) -> void:
	if not state.pending_peers.has(peer_id):
		return  # Already joined (or unknown peer): ignore repeated hellos.
	state.pending_peers.erase(peer_id)
	var reason: String = NetProtocol.check_hello(protocol, build_id, manifest_hash, BuildInfo.build_id(), GameDefs.get_manifest_hash())
	if reason != "":
		state.events.add("REJECT", "peer %d: %s" % [peer_id, reason])
		state.net.send_reject(peer_id, reason)
		if state.schedule_kick_cb.is_valid():
			state.schedule_kick_cb.call(peer_id, 0.5)
		return
	var p := ServerState.ServerPlayer.new()
	p.peer_id = peer_id
	p.name = state.unique_name(OrderRules.sanitize_name(player_name, "Player%d" % (peer_id % 1000)))
	p.team = team if Teams.is_valid(team) else Teams.auto_assign(state.team_counts())
	p.body = BodyFactory.make_player_body()
	p.body.name = "Player_%d" % peer_id
	state.world.add_child(p.body)
	state.players[peer_id] = p
	state.had_players = true
	ServerSeats.respawn(state, p)
	if build_id != BuildInfo.build_id():
		state.events.add("WARN", "%s joined with build %s (server %s)" % [p.name, build_id, BuildInfo.build_id()])
	state.events.add("JOIN", "%s (peer %d) joined %s" % [p.name, peer_id, Teams.name_of(p.team)])
	state.net.send_welcome(peer_id, p.team, BuildInfo.build_id(), state.map.map_id, state.tick, GameDefs.get_manifest_hash())
	ServerTickSnapshots.send_waypoint_to(state, peer_id, p.team)
	ServerTickSnapshots.send_economy_to(state, peer_id, p.team)
	ServerTickSnapshots.send_buildings_to(state, peer_id)
	ServerTickSnapshots.broadcast_roster(state)
	ServerTickSnapshots.broadcast_notice(state, "%s joined %s." % [p.name, Teams.name_of(p.team)])


static func on_debug_tail_requested(state: ServerState, peer_id: int, bug_id: String) -> void:
	if not state.players.has(peer_id) or not state.debug_limiter.allow(peer_id, ServerState.now_sec()):
		return
	var p: ServerState.ServerPlayer = state.players[peer_id]
	var safe_id: String = _safe_file_id(bug_id)
	var lines: PackedStringArray = state.events.tail(p.team)
	state.events.add("BUG", "%s saved a bug report (%s)" % [p.name, safe_id])
	state.net.send_debug_tail(peer_id, bug_id, lines)
	# Keep a server-side copy (all teams) for the host.
	DirAccess.make_dir_recursive_absolute("user://bug_reports")
	var f := FileAccess.open("user://bug_reports/server_%s.log" % safe_id, FileAccess.WRITE)
	if f != null:
		f.store_string("%s\nreported by %s (peer %d)\n\n%s\n" % [BuildInfo.watermark(), p.name, peer_id, "\n".join(state.events.tail())])


## Returns exit code (0 or 2) when headless CI run should quit, or -1 to continue.
static func check_test_exit(state: ServerState) -> int:
	var elapsed: float = (Time.get_ticks_msec() - state.start_msec) / 1000.0
	var timed_out: bool = state.args.test_timeout > 0.0 and elapsed > state.args.test_timeout
	var empty_done: bool = state.args.exit_when_empty and state.had_players and state.players.is_empty() and state.pending_peers.is_empty()
	if not (timed_out or empty_done):
		return -1
	state.events.add("SERVER", "test exit (%s)" % ("timeout" if timed_out else "all players left"))
	write_test_output(state, not timed_out)
	return 2 if timed_out else 0


static func write_test_output(state: ServerState, ok: bool) -> void:
	if state.args.test_out == "":
		return
	var sends: Dictionary = {}
	for peer_id: int in state.waypoint_sends:
		sends[str(peer_id)] = Array(state.waypoint_sends[peer_id])
	var econ_sends: Dictionary = {}
	for peer_id: int in state.economy_sends:
		econ_sends[str(peer_id)] = Array(state.economy_sends[peer_id])
	var b_out: Array = []
	for b: BuildRules.Building in state.buildings:
		b_out.append({"id": b.id, "kind": b.kind, "team": b.team, "built": b.built, "progress": snappedf(b.progress, 0.01)})
	var out: Dictionary = {
		"role": "server",
		"passed": ok,
		"build_id": BuildInfo.build_id(),
		"waypoint_sends_by_peer": sends,
		"economy_sends_by_peer": econ_sends,
		"team_resources": Array(state.team_resources),
		"refinery_payout_count": Array(state.refinery_payout_count),
		"tank_purchases": Array(state.tank_purchases),
		"vehicle_count": state.vehicles.size(),
		"buildings": b_out,
		"events": Array(state.events.tail()),
	}
	var f := FileAccess.open(state.args.test_out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))


static func _safe_file_id(raw: String) -> String:
	var out: String = ""
	for i: int in range(mini(raw.length(), 64)):
		var c: String = raw[i]
		if c.is_valid_identifier() or c.is_valid_int() or c == "-":
			out += c
	return out if out != "" else "unnamed"
