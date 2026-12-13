class_name ServerTickInputs
extends RefCounted
## Tick Phase 1 (Contract 1): client input sanitization, ActionOwner mode sync,
## respawn timer expiration, and silent pending-peer timeout cleanup.


static func ingest_input(
	state: ServerState,
	peer_id: int,
	seq: int,
	move: Vector2,
	yaw: float,
	pitch: float,
	buttons: int
) -> void:
	if not state.players.has(peer_id):
		return
	var p: ServerState.ServerPlayer = state.players[peer_id]
	if seq <= p.input_seq:
		return
	if not (is_finite(move.x) and is_finite(move.y) and is_finite(yaw) and is_finite(pitch)):
		return
	p.input_seq = seq
	p.move = move.limit_length(1.0)
	p.yaw = wrapf(yaw, -PI, PI)
	p.pitch = clampf(pitch, -1.5, 1.5)
	p.buttons = buttons


static func step(state: ServerState) -> void:
	_sync_modes_and_respawns(state)
	_drop_silent_peers(state)


static func _sync_modes_and_respawns(state: ServerState) -> void:
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		var prev: ActionOwner.Mode = p.seat.mode
		var next: ActionOwner.Mode = ActionOwner.sync_context(p.seat)
		p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
		if not ActionOwner.is_alive_mode(p.seat.mode) and p.respawn_at_tick >= 0 and state.tick >= p.respawn_at_tick:
			ServerSeats.respawn(state, p)


static func _drop_silent_peers(state: ServerState) -> void:
	if state.pending_peers.is_empty():
		return
	var now: float = ServerState.now_sec()
	for peer_id: int in state.pending_peers.keys():
		if now - state.pending_peers[peer_id] > NetProtocol.HELLO_TIMEOUT_SEC:
			state.events.add("NET", "peer %d never sent hello — disconnecting" % peer_id)
			state.pending_peers.erase(peer_id)
			if state.disconnect_peer_cb.is_valid():
				state.disconnect_peer_cb.call(peer_id)
