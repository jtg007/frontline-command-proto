class_name ServerTickMovement
extends RefCounted
## Tick Phase 2 (Contract 1): authoritative on-foot infantry movement via
## PlayerMotor and world-floor kill-plane checks, strictly gated by ActionOwner.


static func step(state: ServerState, delta: float) -> void:
	var kill_y: float = GameDefs.infantry().kill_y
	for peer_id: int in state.players:
		var p: ServerState.ServerPlayer = state.players[peer_id]
		if not ActionOwner.can_move_on_foot(p.seat.mode):
			continue
		var b: CharacterBody3D = p.body
		var jump_pressed: bool = (p.buttons & NetProtocol.BUTTON_JUMP) != 0
		b.velocity = PlayerMotor.compute_velocity(b.velocity, p.move, p.yaw, b.is_on_floor(), jump_pressed, delta)
		b.move_and_slide()
		if b.global_position.y < kill_y:
			ServerSeats.kill(state, p, "fell out of the world")
