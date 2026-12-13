class_name ServerGame
extends Node
## Slim authoritative server orchestrator (Contract 1).
##
## Owns the ENet lifecycle, wires NetBridge signals to ServerSession / ServerCommands /
## ServerTickInputs, and steps the seven flat deterministic tick-phase modules in fixed
## order every simulation tick. All authoritative runtime state lives in ServerState.

var state: ServerState = ServerState.new()


func start(args: LaunchArgs, net: NetBridge, world: Node3D) -> Error:
	state.args = args
	state.net = net
	state.world = world
	state.start_msec = Time.get_ticks_msec()
	state.disconnect_peer_cb = _kick
	state.schedule_kick_cb = _schedule_kick
	if GameDefs.ensure_loaded() != OK:
		return ERR_INVALID_DATA
	var start_res: int = GameDefs.economy().starting_resources
	state.team_resources = PackedInt32Array([start_res, start_res])
	state.map = MapInfo.load_into(world)
	if state.map == null:
		return ERR_FILE_NOT_FOUND
	state.forbidden_points = BuildRules.map_forbidden_points(state.map)
	state.forbidden_radii = BuildRules.map_forbidden_radii(state.map)
	if args.starter_tank:
		for i: int in range(state.map.vehicle_spawns.size()):
			state.spawn_vehicle(state.map.vehicle_spawn_teams[i], state.map.vehicle_spawns[i])

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(args.port, args.max_players, NetProtocol.ENET_CHANNELS)
	if err != OK:
		state.events.add("ERROR", "Could not listen on UDP port %d (%s). Is another server running?" % [args.port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	net.hello_received.connect(_on_hello)
	net.input_received.connect(_on_input)
	net.action_received.connect(_on_action)
	net.debug_tail_requested.connect(_on_debug_tail_requested)

	state.ray.collision_mask = BodyFactory.LAYER_WORLD
	state.events.add(
		"SERVER",
		"%s on UDP port %d, map %s, max %d players, defs %s" % [
			BuildInfo.watermark(), args.port, state.map.map_id, args.max_players, GameDefs.get_manifest_hash().left(12)
		]
	)
	print("SERVER_READY port=%d" % args.port)
	return OK


# ======================== transport / NetBridge hooks =======================

func _on_peer_connected(peer_id: int) -> void:
	ServerSession.on_peer_connected(state, peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	ServerSession.on_peer_disconnected(state, peer_id)


func _on_hello(peer_id: int, protocol: int, build_id: String, player_name: String, team: int, manifest_hash: String) -> void:
	ServerSession.on_hello(state, peer_id, protocol, build_id, player_name, team, manifest_hash)


func _on_input(peer_id: int, seq: int, move: Vector2, yaw: float, pitch: float, buttons: int) -> void:
	ServerTickInputs.ingest_input(state, peer_id, seq, move, yaw, pitch, buttons)


func _on_action(peer_id: int, request_id: int, action: int, pos: Vector3, yaw: float, target_id: int) -> void:
	ServerCommands.on_action(state, peer_id, request_id, action, pos, yaw, target_id)


func _on_debug_tail_requested(peer_id: int, bug_id: String) -> void:
	ServerSession.on_debug_tail_requested(state, peer_id, bug_id)


func _schedule_kick(peer_id: int, delay_sec: float) -> void:
	get_tree().create_timer(delay_sec).timeout.connect(_kick.bind(peer_id))


func _kick(peer_id: int) -> void:
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp != null and mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		mp.disconnect_peer(peer_id)


# ======================== 7-phase deterministic tick ========================

func _physics_process(delta: float) -> void:
	if state.map == null:
		return
	state.tick += 1
	state.events.current_tick = state.tick
	ServerTickInputs.step(state)
	ServerTickMovement.step(state, delta)
	ServerTickVehicles.step(state, delta)
	ServerTickCombat.step(state, delta)
	ServerTickEconomyBuild.step(state, delta)
	ServerTickMatchState.step(state, delta)
	ServerTickSnapshots.step(state)
	var exit_code: int = ServerSession.check_test_exit(state)
	if exit_code >= 0:
		set_physics_process(false)
		get_tree().quit(exit_code)
