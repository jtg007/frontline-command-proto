class_name ServerTickSnapshots
extends RefCounted
## Tick Phase 7 (Contract 1): binary snapshot encoding & emission plus all
## team-private order/economy broadcasts and global roster/building sync via NetBridge.


static func step(state: ServerState) -> void:
	if state.tick % TickConfig.SNAPSHOT_INTERVAL_TICKS == 0:
		broadcast_snapshots(state)


static func broadcast_snapshots(state: ServerState) -> void:
	if state.players.is_empty():
		return
	var plist: Array[SnapshotCodec.PlayerSnap] = []
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		var s := SnapshotCodec.PlayerSnap.new()
		s.id = peer_id
		s.team = p.team
		s.flags = (SnapshotCodec.FLAG_ALIVE if ActionOwner.is_alive_mode(p.seat.mode) else 0) \
			| (SnapshotCodec.FLAG_IN_VEHICLE if ActionOwner.is_in_vehicle(p.seat.mode) else 0) \
			| (SnapshotCodec.FLAG_COMMANDER if ActionOwner.is_commander(p.seat.mode) else 0)
		s.pos = p.body.global_position
		s.yaw = p.yaw
		s.pitch = p.pitch
		plist.append(s)
	var vlist: Array[SnapshotCodec.VehicleSnap] = []
	for v: ServerState.ServerVehicle in state.vehicles:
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
	for peer_id: int in state.players:
		state.net.send_snapshot(peer_id, SnapshotCodec.encode(state.tick, state.players[peer_id].input_seq, body))


static func send_waypoint_to(state: ServerState, peer_id: int, team: int) -> void:
	var w: ServerState.TeamWaypoint = state.waypoints[team]
	state.net.send_waypoint(peer_id, team, w.active, w.pos, w.placed_by, w.serial)
	var counts: PackedInt32Array = state.waypoint_sends.get(peer_id, PackedInt32Array([0, 0]))
	counts[team] += 1
	state.waypoint_sends[peer_id] = counts


static func broadcast_waypoint(state: ServerState, team: int) -> void:
	for peer_id: int in state.peers_of_team(team):
		send_waypoint_to(state, peer_id, team)


static func send_economy_to(state: ServerState, peer_id: int, team: int) -> void:
	var income: int = BuildRules.team_income_per_interval(team, state.buildings)
	state.net.send_economy(peer_id, team, state.team_resources[team], income, BuildRules.payout_interval_sec())
	var counts: PackedInt32Array = state.economy_sends.get(peer_id, PackedInt32Array([0, 0]))
	counts[team] += 1
	state.economy_sends[peer_id] = counts


static func broadcast_economy(state: ServerState, team: int) -> void:
	for peer_id: int in state.peers_of_team(team):
		send_economy_to(state, peer_id, team)


static func encode_buildings(state: ServerState) -> Array:
	var entries: Array = []
	for b: BuildRules.Building in state.buildings:
		entries.append([b.id, b.kind, b.team, b.pos, b.yaw, b.progress, b.built, b.node_index])
	return entries


static func send_buildings_to(state: ServerState, peer_id: int) -> void:
	state.net.send_buildings(peer_id, encode_buildings(state))


static func broadcast_buildings(state: ServerState) -> void:
	var entries: Array = encode_buildings(state)
	for peer_id: int in state.players:
		state.net.send_buildings(peer_id, entries)


static func broadcast_roster(state: ServerState) -> void:
	var entries: Array = []
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		entries.append([peer_id, p.name, p.team, ActionOwner.is_commander(p.seat.mode)])
	for peer_id: int in state.players:
		state.net.send_roster(peer_id, entries)


static func broadcast_notice(state: ServerState, text: String) -> void:
	for peer_id: int in state.players:
		state.net.send_notice(peer_id, text)


static func broadcast_team_notice(state: ServerState, team: int, text: String) -> void:
	for peer_id: int in state.peers_of_team(team):
		state.net.send_notice(peer_id, text)
