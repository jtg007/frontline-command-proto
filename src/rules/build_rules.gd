class_name BuildRules
extends RefCounted
## Pure single source of truth for Steps D–F: team resources, Refineries, Vehicle Factories,
## construction progress, exit-lane clearance, and tank purchases.
## Every check returns "" when allowed, otherwise a plain-English reason shown as-is.
## All tuning values come from GameDefs (res://defs/*.json) and TickConfig.

enum Kind {
	REFINERY = 1,
	FACTORY = 2,
}


class Building:
	var id: int = 0
	var kind: int = 0
	var team: int = Teams.BLUE
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0
	var progress: float = 0.0
	var built: bool = false
	var node_index: int = -1
	var next_payout_tick: int = -1


static func cost_of(kind: int) -> int:
	var spec: BuildingDefs.BuildingSpec = GameDefs.buildings().spec_by_kind(kind)
	return spec.cost if spec != null else 0


static func build_time_of(kind: int) -> float:
	var spec: BuildingDefs.BuildingSpec = GameDefs.buildings().spec_by_kind(kind)
	return spec.build_time_sec if spec != null else 1.0


static func name_of(kind: int) -> String:
	var spec: BuildingDefs.BuildingSpec = GameDefs.buildings().spec_by_kind(kind)
	return spec.display_name if spec != null else "Building"


static func half_extents_of(kind: int) -> Vector3:
	var spec: BuildingDefs.BuildingSpec = GameDefs.buildings().spec_by_kind(kind)
	return spec.half_extents if spec != null else Vector3.ONE


static func payout_interval_sec() -> float:
	return GameDefs.economy().refinery_payout_interval_sec


static func refinery_interval_ticks(hz: int = TickConfig.SIM_TICK_HZ) -> int:
	return TickConfig.seconds_to_ticks(payout_interval_sec(), hz)


static func normalize_yaw(yaw: float) -> float:
	return atan2(sin(yaw), cos(yaw))


## Shared map keep-out zones (Command Vehicles, spawns, Resource Nodes) used by server and client ghost.
static func map_forbidden_points(map: MapInfo) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for cp: Vector3 in map.command_posts:
		pts.append(cp)
	for sp: Vector3 in map.spawns:
		pts.append(sp)
	for rn: Vector3 in map.resource_nodes:
		pts.append(rn)
	return pts


static func map_forbidden_radii(map: MapInfo) -> PackedFloat32Array:
	var bd: BuildingDefs = GameDefs.buildings()
	var radii := PackedFloat32Array()
	for _cp: Vector3 in map.command_posts:
		radii.append(bd.forbidden_cp_radius)
	for _sp: Vector3 in map.spawns:
		radii.append(bd.forbidden_spawn_radius)
	for _rn: Vector3 in map.resource_nodes:
		radii.append(bd.forbidden_node_radius)
	return radii


## Transforms `point` into local XZ coordinates of an entity at `origin` rotated by `yaw` (Y-up, -Z forward).
static func to_local_xz(point: Vector3, origin: Vector3, yaw: float) -> Vector2:
	var dx: float = point.x - origin.x
	var dz: float = point.z - origin.z
	var c: float = cos(yaw)
	var s: float = sin(yaw)
	return Vector2(dx * c - dz * s, dx * s + dz * c)


## Flat XZ distance from `point` to an oriented footprint box (0.0 if inside).
static func distance_to_footprint(point: Vector3, b_pos: Vector3, b_yaw: float, half_extents: Vector3) -> float:
	var local: Vector2 = to_local_xz(point, b_pos, b_yaw)
	var ox: float = maxf(absf(local.x) - half_extents.x, 0.0)
	var oz: float = maxf(absf(local.y) - half_extents.z, 0.0)
	return Vector2(ox, oz).length()


static func factory_spawn_transform(pos: Vector3, yaw: float) -> Transform3D:
	var b := Basis(Vector3.UP, yaw)
	return Transform3D(b, pos + b * GameDefs.buildings().factory.spawn_local)


## Center, four footprint corners, and front exit midpoint — used for flat-ground verification.
static func factory_sample_points(pos: Vector3, yaw: float) -> Array[Vector3]:
	var f: BuildingDefs.BuildingSpec = GameDefs.buildings().factory
	var b := Basis(Vector3.UP, yaw)
	var hx: float = f.half_extents.x
	var hz: float = f.half_extents.z
	return [
		pos,
		pos + b * Vector3(-hx, 0.0, -hz),
		pos + b * Vector3(hx, 0.0, -hz),
		pos + b * Vector3(-hx, 0.0, hz),
		pos + b * Vector3(hx, 0.0, hz),
		pos + b * Vector3(0.0, 0.0, -(hz + f.exit_lane_length * 0.5)),
	]


static func nearest_resource_node(pos: Vector3, nodes: Array[Vector3]) -> int:
	var best: int = -1
	var best_d: float = GameDefs.buildings().node_snap_radius
	for i: int in range(nodes.size()):
		var d: float = Vector2(pos.x - nodes[i].x, pos.z - nodes[i].z).length()
		if d <= best_d:
			best = i
			best_d = d
	return best


static func is_node_occupied(node_index: int, buildings: Array[Building]) -> bool:
	for b: Building in buildings:
		if b.kind == Kind.REFINERY and b.node_index == node_index:
			return true
	return false


static func team_factory_count(team: int, buildings: Array[Building]) -> int:
	var count: int = 0
	for b: Building in buildings:
		if b.kind == Kind.FACTORY and b.team == team:
			count += 1
	return count


static func team_income_per_interval(team: int, buildings: Array[Building]) -> int:
	var payout: int = GameDefs.economy().refinery_payout
	var total: int = 0
	for b: Building in buildings:
		if b.kind == Kind.REFINERY and b.team == team and b.built:
			total += payout
	return total


static func is_point_in_factory_vehicle_bay(point: Vector3, factory_pos: Vector3, factory_yaw: float) -> bool:
	var f: BuildingDefs.BuildingSpec = GameDefs.buildings().factory
	var local: Vector2 = to_local_xz(point, factory_pos, factory_yaw)
	return absf(local.x) <= f.bay_half_x and local.y >= f.bay_z_min and local.y <= f.bay_z_max


static func is_point_in_factory_player_bay(point: Vector3, factory_pos: Vector3, factory_yaw: float) -> bool:
	var f: BuildingDefs.BuildingSpec = GameDefs.buildings().factory
	var local: Vector2 = to_local_xz(point, factory_pos, factory_yaw)
	return absf(local.x) <= f.player_bay_half_x and local.y >= f.player_bay_z_min and local.y <= f.player_bay_z_max


## 2D OBB Separating Axis Theorem check on the XZ plane.
static func footprints_overlap(pos_a: Vector3, yaw_a: float, half_a: Vector3, pos_b: Vector3, yaw_b: float, half_b: Vector3, pad: float = 0.0) -> bool:
	var ax_r := Vector2(cos(yaw_a), -sin(yaw_a))
	var ax_f := Vector2(sin(yaw_a), cos(yaw_a))
	var bx_r := Vector2(cos(yaw_b), -sin(yaw_b))
	var bx_f := Vector2(sin(yaw_b), cos(yaw_b))
	var ha_x: float = half_a.x + pad
	var ha_z: float = half_a.z + pad
	var diff := Vector2(pos_b.x - pos_a.x, pos_b.z - pos_a.z)
	for axis: Vector2 in [ax_r, ax_f, bx_r, bx_f]:
		var proj_a: float = absf(axis.dot(ax_r)) * ha_x + absf(axis.dot(ax_f)) * ha_z
		var proj_b: float = absf(axis.dot(bx_r)) * half_b.x + absf(axis.dot(bx_f)) * half_b.z
		if absf(diff.dot(axis)) > proj_a + proj_b:
			return false
	return true


static func check_place_refinery(is_commander: bool, pos: Vector3, bounds: AABB, nodes: Array[Vector3], buildings: Array[Building], team_resources: int) -> String:
	if not is_commander:
		return "Only the Commander can place buildings. Walk to your Command Vehicle and press C."
	if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z)):
		return "Invalid building position."
	if pos.x < bounds.position.x or pos.x > bounds.end.x or pos.z < bounds.position.z or pos.z > bounds.end.z:
		return "That spot is outside the map."
	var node_idx: int = nearest_resource_node(pos, nodes)
	if node_idx < 0:
		return "Place Refineries on a green Resource Node."
	if is_node_occupied(node_idx, buildings):
		return "That Resource Node already has a Refinery."
	var cost: int = GameDefs.buildings().refinery.cost
	if team_resources < cost:
		return "Need %d more team resources to place a Refinery (cost %d, have %d)." % [cost - team_resources, cost, team_resources]
	return ""


static func check_place_factory(is_commander: bool, pos: Vector3, yaw: float, bounds: AABB, buildings: Array[Building], team: int, team_resources: int, forbidden_points: Array[Vector3], forbidden_radii: PackedFloat32Array) -> String:
	var bd: BuildingDefs = GameDefs.buildings()
	var f: BuildingDefs.BuildingSpec = bd.factory
	var max_fac: int = GameDefs.economy().max_factories_per_team
	if not is_commander:
		return "Only the Commander can place buildings. Walk to your Command Vehicle and press C."
	if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z) and is_finite(yaw)) or absf(yaw) > bd.max_raw_yaw:
		return "Invalid building position."
	var clean_yaw: float = normalize_yaw(yaw)
	if team_factory_count(team, buildings) >= max_fac:
		return "Your team already has the maximum number of Vehicle Factories (%d)." % max_fac
	if team_resources < f.cost:
		return "Need %d more team resources to place a Vehicle Factory (cost %d, have %d)." % [f.cost - team_resources, f.cost, team_resources]
	var margin: float = bd.placement_margin
	for pt: Vector3 in factory_sample_points(pos, clean_yaw):
		if pt.x < bounds.position.x + margin or pt.x > bounds.end.x - margin \
				or pt.z < bounds.position.z + margin or pt.z > bounds.end.z - margin:
			return "Too close to the map edge for a Vehicle Factory."
	var b := Basis(Vector3.UP, clean_yaw)
	var exit_center: Vector3 = pos + b * Vector3(0.0, 0.0, -(f.half_extents.z + f.exit_lane_length * 0.5))
	var exit_half := Vector3(f.half_extents.x - 0.5, 2.0, f.exit_lane_length * 0.5)
	for existing: Building in buildings:
		var eh: Vector3 = half_extents_of(existing.kind)
		if footprints_overlap(pos, clean_yaw, f.half_extents, existing.pos, existing.yaw, eh, margin):
			return "Space is blocked by an existing %s." % name_of(existing.kind)
		if footprints_overlap(exit_center, clean_yaw, exit_half, existing.pos, existing.yaw, eh, 0.5):
			return "Factory exit would be blocked by an existing %s — rotate (R) or move it." % name_of(existing.kind)
		if existing.kind == Kind.FACTORY:
			var eb := Basis(Vector3.UP, existing.yaw)
			var ex_exit: Vector3 = existing.pos + eb * Vector3(0.0, 0.0, -(f.half_extents.z + f.exit_lane_length * 0.5))
			if footprints_overlap(pos, clean_yaw, f.half_extents, ex_exit, existing.yaw, exit_half, 0.5):
				return "That would block an existing Vehicle Factory's exit lane."
	for i: int in range(mini(forbidden_points.size(), forbidden_radii.size())):
		var fp: Vector3 = forbidden_points[i]
		var r: float = forbidden_radii[i]
		if distance_to_footprint(fp, pos, clean_yaw, f.half_extents) < r:
			return "Too close to a base structure, spawn pad, or Resource Node."
		if distance_to_footprint(fp, exit_center, clean_yaw, exit_half) < r * 0.8:
			return "Factory exit lane is blocked — rotate (R) or move it."
	return ""


static func check_flat_ground(heights: PackedFloat32Array) -> String:
	if heights.is_empty():
		return "No solid ground here."
	for h: float in heights:
		if not is_finite(h):
			return "No solid ground here."
	var lo: float = heights[0]
	var hi: float = heights[0]
	for h: float in heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if hi - lo > GameDefs.buildings().max_ground_slope_diff:
		return "Ground is too uneven here — pick a flatter spot."
	return ""


static func step_build_progress(progress: float, kind: int, builder_count: int, delta: float) -> float:
	if builder_count <= 0 or delta <= 0.0:
		return clampf(progress, 0.0, 1.0)
	return clampf(progress + float(builder_count) * delta / maxf(build_time_of(kind), 0.1), 0.0, 1.0)


## Credits refinery_payout once per payout interval, ONLY after the Refinery is built.
static func step_refinery_payout(b: Building, current_tick: int, hz: int = TickConfig.SIM_TICK_HZ) -> int:
	if b.kind != Kind.REFINERY or not b.built:
		return 0
	var interval: int = refinery_interval_ticks(hz)
	if b.next_payout_tick < 0:
		b.next_payout_tick = current_tick + interval
		return 0
	if current_tick >= b.next_payout_tick:
		b.next_payout_tick += interval
		return GameDefs.economy().refinery_payout
	return 0


static func check_buy_vehicle(
	alive: bool,
	is_commander: bool,
	in_vehicle: bool,
	has_factory: bool,
	same_team: bool,
	distance: float,
	factory_built: bool,
	factory_progress: float,
	team_vehicle_count: int,
	team_resources: int,
	blocked_reason: String
) -> String:
	var max_veh: int = GameDefs.economy().max_vehicles_per_team
	var tank_cost: int = GameDefs.default_vehicle().cost
	if not alive:
		return "You can't buy a tank while dead."
	if is_commander:
		return "Leave the Commander seat first (press C)."
	if in_vehicle:
		return "Leave your current vehicle first (press E)."
	if not has_factory:
		return "Your team has no Vehicle Factory yet. Ask your Commander to place one."
	if not same_team:
		return "That Vehicle Factory belongs to the enemy team."
	if distance > GameDefs.buildings().buy_edge_range:
		return "Walk closer to your Vehicle Factory to buy a tank (%d m away)." % roundi(distance)
	if not factory_built:
		return "Vehicle Factory is still under construction (%d%%). Build it to 100%% first." % roundi(factory_progress * 100.0)
	if team_vehicle_count >= max_veh:
		return "Your team already has the maximum number of tanks (%d)." % max_veh
	if team_resources < tank_cost:
		return "Need %d more team resources to buy a tank (cost %d, have %d)." % [tank_cost - team_resources, tank_cost, team_resources]
	if blocked_reason != "":
		return blocked_reason
	return ""


## If `pos` is inside a newly solid footprint box, moves it cleanly outside the nearest side.
static func nudge_outside_footprint(pos: Vector3, b_pos: Vector3, b_yaw: float, half_extents: Vector3, clearance: float = 0.9) -> Vector3:
	var local: Vector2 = to_local_xz(pos, b_pos, b_yaw)
	var lim_x: float = half_extents.x + clearance
	var lim_z: float = half_extents.z + clearance
	if absf(local.x) >= lim_x or absf(local.y) >= lim_z:
		return pos
	var pen_x: float = lim_x - absf(local.x)
	var pen_z: float = lim_z - absf(local.y)
	var nudged := local
	if pen_x <= pen_z:
		nudged.x = lim_x if local.x >= 0.0 else -lim_x
	else:
		nudged.y = lim_z if local.y >= 0.0 else -lim_z
	var world_off: Vector3 = Basis(Vector3.UP, b_yaw) * Vector3(nudged.x, 0.0, nudged.y)
	return Vector3(b_pos.x + world_off.x, pos.y, b_pos.z + world_off.z)
