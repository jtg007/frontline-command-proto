class_name ServerState
extends RefCounted
## Authoritative server runtime data core (Contract 1).
##
## Owns all server collections, physics helpers, rate limiters, request ledger,
## and diagnostic counters. No _physics_process, no @rpc, and zero imports from
## other src/server/* modules so all phase/command modules stay strictly acyclic.


class ServerPlayer:
	var peer_id: int = 0
	var name: String = ""
	var team: int = Teams.BLUE
	var body: CharacterBody3D
	var seat: ActionOwner.SeatContext = ActionOwner.make_context(true)
	var respawn_at_tick: int = -1
	var input_seq: int = -1
	var move: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var pitch: float = 0.0
	var buttons: int = 0


class ServerVehicle:
	var id: int = 0
	var team: int = Teams.BLUE
	var body: CharacterBody3D
	var driver: int = 0
	var speed: float = 0.0
	var yaw: float = 0.0
	var pitch: float = 0.0
	var roll: float = 0.0
	var hull_y: float = 0.0
	var spawn: Transform3D = Transform3D.IDENTITY


class TeamWaypoint:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var placed_by: String = ""
	var serial: int = 0
	var reached: bool = false


var events: EventLog = EventLog.new(true)
var tick: int = 0
var map: MapInfo
var net: NetBridge
var world: Node3D
var args: LaunchArgs

var players: Dictionary[int, ServerPlayer] = {}
var vehicles: Array[ServerVehicle] = []
var commanders: PackedInt32Array = PackedInt32Array([0, 0])
var waypoints: Array[TeamWaypoint] = [TeamWaypoint.new(), TeamWaypoint.new()]
var team_resources: PackedInt32Array = PackedInt32Array([0, 0])
var buildings: Array[BuildRules.Building] = []
var building_bodies: Dictionary[int, StaticBody3D] = {}
var builders_by_id: Dictionary[int, int] = {}
var forbidden_points: Array[Vector3] = []
var forbidden_radii: PackedFloat32Array = PackedFloat32Array()

var pending_peers: Dictionary[int, float] = {}
var ledger: RequestLedger = RequestLedger.new()
var action_limiter: RateLimiter = RateLimiter.new(8.0, 4.0)
var waypoint_limiter: RateLimiter = RateLimiter.new(6.0, 3.0)
var debug_limiter: RateLimiter = RateLimiter.new(2.0, 0.2)
var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()

## Diagnostics / CI: how many team-private messages each peer received, split by team.
var waypoint_sends: Dictionary[int, PackedInt32Array] = {}
var economy_sends: Dictionary[int, PackedInt32Array] = {}
var refinery_payout_count: PackedInt32Array = PackedInt32Array([0, 0])
var tank_purchases: PackedInt32Array = PackedInt32Array([0, 0])

var next_building_id: int = 1
var next_vehicle_id: int = 1
var buildings_dirty: bool = false
var had_players: bool = false
var start_msec: int = 0

## Transport hooks wired once by ServerGame (avoids phase -> ServerGame cycles).
var disconnect_peer_cb: Callable
var schedule_kick_cb: Callable


func peers_of_team(team: int) -> PackedInt32Array:
	var teams: Dictionary[int, int] = {}
	for peer_id: int in players:
		teams[peer_id] = players[peer_id].team
	return OrderRules.waypoint_recipients(team, teams)


func team_counts() -> PackedInt32Array:
	var counts := PackedInt32Array([0, 0])
	for peer_id: int in players:
		counts[players[peer_id].team] += 1
	return counts


func unique_name(base: String) -> String:
	var taken: Dictionary[String, bool] = {}
	for peer_id: int in players:
		taken[players[peer_id].name] = true
	if not taken.has(base):
		return base
	for i: int in range(2, 100):
		var candidate: String = "%s(%d)" % [base, i]
		if not taken.has(candidate):
			return candidate
	return "%s(%d)" % [base, randi() % 10000]


func vehicle_by_id(id: int) -> ServerVehicle:
	for v: ServerVehicle in vehicles:
		if v.id == id:
			return v
	return null


func building_by_id(id: int) -> BuildRules.Building:
	for b: BuildRules.Building in buildings:
		if b.id == id:
			return b
	return null


func team_vehicle_count(team: int) -> int:
	var count: int = 0
	for v: ServerVehicle in vehicles:
		if v.team == team:
			count += 1
	return count


func spawn_vehicle(team: int, spawn: Transform3D) -> ServerVehicle:
	var v := ServerVehicle.new()
	v.id = next_vehicle_id
	next_vehicle_id += 1
	v.team = team
	v.spawn = spawn
	v.body = BodyFactory.make_tank_body()
	v.body.name = "Vehicle_%d" % v.id
	world.add_child(v.body)
	vehicles.append(v)
	reset_vehicle(v)
	return v


func reset_vehicle(v: ServerVehicle) -> void:
	v.body.global_position = v.spawn.origin
	v.yaw = v.spawn.basis.get_euler().y
	v.body.rotation = Vector3(0.0, v.yaw, 0.0)
	v.body.velocity = Vector3.ZERO
	v.speed = 0.0
	v.pitch = 0.0
	v.roll = 0.0
	v.hull_y = v.spawn.origin.y


## Drops `pos` onto the first surface below a point slightly above it (so a spot inside the
## factory snaps to its floor, not its roof).
func ground_point(pos: Vector3, search_up: float = 2.0) -> Vector3:
	ray.from = Vector3(pos.x, pos.y + search_up, pos.z)
	ray.to = Vector3(pos.x, pos.y - 40.0, pos.z)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return pos
	return hit["position"]


## Same raycast, returning NAN on a void miss so placement validation rejects off-ground spots.
func ground_height_or_nan(pos: Vector3, search_up: float = 20.0) -> float:
	ray.from = Vector3(pos.x, pos.y + search_up, pos.z)
	ray.to = Vector3(pos.x, pos.y - 40.0, pos.z)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return NAN
	return (hit["position"] as Vector3).y


func safe_player_spot(preferred: Vector3, fallback: Vector3) -> Vector3:
	var shape := CapsuleShape3D.new()
	shape.radius = GameDefs.infantry().capsule_radius
	shape.height = GameDefs.infantry().capsule_height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = BodyFactory.LAYER_WORLD | BodyFactory.LAYER_VEHICLES
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	q.transform = Transform3D(Basis(), preferred + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
	if space.intersect_shape(q, 1).is_empty():
		return preferred
	q.transform = Transform3D(Basis(), fallback + Vector3.UP * (GameDefs.infantry().capsule_height * 0.5 + 0.05))
	if space.intersect_shape(q, 1).is_empty():
		return fallback
	return fallback + Vector3.UP * 2.0


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func now_sec() -> float:
	return Time.get_ticks_msec() / 1000.0
