class_name ServerSeats
extends RefCounted
## Atomic server-side seat and life-cycle transitions backed by ActionOwner.
##
## All vehicle entry/exit, Commander seat enter/leave, kill, and respawn state
## transitions run here so seat collision, roster sync, and latched input clearing
## stay consistent across session, commands, and tick phases.


static func enter_vehicle(state: ServerState, p: ServerState.ServerPlayer, v: ServerState.ServerVehicle) -> void:
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.enter_vehicle(p.seat, v.id, ActionOwner.SeatRole.DRIVER)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	v.driver = p.peer_id
	BodyFactory.set_player_collision(p.body, false)
	p.body.velocity = Vector3.ZERO
	state.events.add("SEAT", "%s entered tank %d as driver" % [p.name, v.id], p.team)


static func exit_vehicle(state: ServerState, p: ServerState.ServerPlayer) -> void:
	var vehicle_id: int = p.seat.vehicle_id
	var v: ServerState.ServerVehicle = state.vehicle_by_id(vehicle_id)
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.exit_vehicle(p.seat)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	if v == null:
		return
	v.driver = 0
	p.body.global_position = _find_exit_spot(state, v)
	p.body.velocity = Vector3.ZERO
	BodyFactory.set_player_collision(p.body, true)
	state.events.add("SEAT", "%s left tank %d" % [p.name, v.id], p.team)


static func enter_command(state: ServerState, p: ServerState.ServerPlayer) -> void:
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.enter_command(p.seat)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	state.commanders[p.team] = p.peer_id
	p.body.velocity = Vector3.ZERO
	BodyFactory.set_player_collision(p.body, false)
	state.events.add("COMMAND", "%s took command of %s" % [p.name, Teams.name_of(p.team)], p.team)
	ServerTickSnapshots.broadcast_roster(state)
	ServerTickSnapshots.broadcast_team_notice(state, p.team, "%s is now your Commander." % p.name)


static func leave_command(state: ServerState, p: ServerState.ServerPlayer) -> void:
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.leave_command(p.seat)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	if state.commanders[p.team] == p.peer_id:
		state.commanders[p.team] = 0
	if ActionOwner.is_alive_mode(p.seat.mode):
		BodyFactory.set_player_collision(p.body, true)
	state.events.add("COMMAND", "%s left the Commander seat" % p.name, p.team)
	ServerTickSnapshots.broadcast_roster(state)


static func leave_seats(state: ServerState, p: ServerState.ServerPlayer) -> void:
	if ActionOwner.can_exit_vehicle(p.seat.mode):
		exit_vehicle(state, p)
	if ActionOwner.can_leave_command_seat(p.seat.mode):
		leave_command(state, p)


static func respawn(state: ServerState, p: ServerState.ServerPlayer) -> void:
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.mark_alive(p.seat)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	p.respawn_at_tick = -1
	var a: float = float(p.peer_id % 8) * TAU / 8.0
	var spot: Vector3 = state.map.spawns[p.team] + Vector3(cos(a), 0.0, sin(a)) * 2.5 + Vector3.UP * 0.2
	p.body.global_position = spot
	p.body.velocity = Vector3.ZERO
	p.yaw = PlayerMotor.yaw_towards(-spot)  # face the map centre
	BodyFactory.set_player_collision(p.body, true)


static func kill(state: ServerState, p: ServerState.ServerPlayer, why: String) -> void:
	leave_seats(state, p)
	var prev: ActionOwner.Mode = p.seat.mode
	var next: ActionOwner.Mode = ActionOwner.mark_dead(p.seat)
	p.buttons = ActionOwner.clear_latched_inputs(p.buttons, prev, next)
	p.respawn_at_tick = state.tick + TickConfig.seconds_to_ticks(GameDefs.infantry().respawn_delay_sec)
	BodyFactory.set_player_collision(p.body, false)
	p.body.velocity = Vector3.ZERO
	state.events.add("DEATH", "%s died (%s)" % [p.name, why], p.team)


## Left side, right side, rear, front — first spot with room for a standing player.
static func _find_exit_spot(state: ServerState, v: ServerState.ServerVehicle) -> Vector3:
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
		var spot: Vector3 = state.ground_point(v.body.global_position + b * off + Vector3.UP * 0.5)
		q.transform = Transform3D(Basis(), spot + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
		if space.intersect_shape(q, 1).is_empty():
			return spot
	return v.body.global_position + Vector3.UP * 3.0
