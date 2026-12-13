class_name BuildingDefs
extends RefCounted
## Typed schema records for res://defs/buildings.json.

var node_snap_radius: float = 0.0
var buy_edge_range: float = 0.0
var placement_margin: float = 0.0
var max_ground_slope_diff: float = 0.0
var max_raw_yaw: float = 0.0
var forbidden_cp_radius: float = 0.0
var forbidden_spawn_radius: float = 0.0
var forbidden_node_radius: float = 0.0

var specs_by_id: Dictionary[StringName, BuildingSpec] = {}
var specs_by_kind: Dictionary[int, BuildingSpec] = {}
var refinery: BuildingSpec = null
var factory: BuildingSpec = null


class BuildingSpec:
	var id: StringName = &""
	var kind_id: int = 0
	var display_name: String = ""
	var cost: int = 0
	var build_time_sec: float = 0.0
	var max_hp: float = 0.0
	var resistance_class: String = ""
	var half_extents: Vector3 = Vector3.ONE
	var requires_resource_node: bool = false
	var exit_lane_length: float = 0.0
	var spawn_local: Vector3 = Vector3.ZERO
	var bay_half_x: float = 0.0
	var bay_z_min: float = 0.0
	var bay_z_max: float = 0.0
	var player_bay_half_x: float = 0.0
	var player_bay_z_min: float = 0.0
	var player_bay_z_max: float = 0.0


func spec_by_kind(kind_id: int) -> BuildingSpec:
	return specs_by_kind.get(kind_id)


func spec_by_id(id: StringName) -> BuildingSpec:
	return specs_by_id.get(id)


static func from_dict(data: Dictionary, errors: Array[String]) -> BuildingDefs:
	var ctx: String = "buildings.json"
	DefSchema.req_schema_version(data, 1, ctx, errors)
	var out := BuildingDefs.new()
	var pl: Dictionary = DefSchema.req_dict(data, "placement", ctx, errors)
	var pctx: String = ctx + ".placement"
	out.node_snap_radius = DefSchema.req_float(pl, "node_snap_radius", pctx, errors, 0.0, true)
	out.buy_edge_range = DefSchema.req_float(pl, "buy_edge_range", pctx, errors, 0.0, true)
	out.placement_margin = DefSchema.req_float(pl, "placement_margin", pctx, errors, 0.0, false)
	out.max_ground_slope_diff = DefSchema.req_float(pl, "max_ground_slope_diff", pctx, errors, 0.0, true)
	out.max_raw_yaw = DefSchema.req_float(pl, "max_raw_yaw", pctx, errors, 0.0, true)
	out.forbidden_cp_radius = DefSchema.req_float(pl, "forbidden_cp_radius", pctx, errors, 0.0, true)
	out.forbidden_spawn_radius = DefSchema.req_float(pl, "forbidden_spawn_radius", pctx, errors, 0.0, true)
	out.forbidden_node_radius = DefSchema.req_float(pl, "forbidden_node_radius", pctx, errors, 0.0, true)

	var entries: Dictionary = DefSchema.req_dict(data, "buildings", ctx, errors)
	for raw_id: Variant in entries.keys():
		var id_str: String = str(raw_id)
		var bctx: String = "%s.buildings.%s" % [ctx, id_str]
		var raw_spec: Variant = entries[raw_id]
		if not (raw_spec is Dictionary):
			errors.append("%s: expected object" % bctx)
			continue
		var spec: BuildingSpec = _parse_spec(id_str, raw_spec as Dictionary, bctx, errors)
		if out.specs_by_kind.has(spec.kind_id):
			errors.append("%s.kind_id: duplicate kind_id %d" % [bctx, spec.kind_id])
		out.specs_by_id[spec.id] = spec
		out.specs_by_kind[spec.kind_id] = spec

	out.refinery = out.specs_by_id.get(&"refinery")
	if out.refinery == null:
		errors.append("%s.buildings: missing required 'refinery'" % ctx)
	out.factory = out.specs_by_id.get(&"vehicle_factory")
	if out.factory == null:
		errors.append("%s.buildings: missing required 'vehicle_factory'" % ctx)
	return out


static func _parse_spec(id_str: String, d: Dictionary, ctx: String, errors: Array[String]) -> BuildingSpec:
	var s := BuildingSpec.new()
	s.id = StringName(id_str)
	s.kind_id = DefSchema.req_int(d, "kind_id", ctx, errors, 1)
	s.display_name = DefSchema.req_str(d, "display_name", ctx, errors)
	s.cost = DefSchema.req_int(d, "cost", ctx, errors, 1)
	s.build_time_sec = DefSchema.req_float(d, "build_time_sec", ctx, errors, 0.0, true)
	s.max_hp = DefSchema.req_float(d, "max_hp", ctx, errors, 0.0, true)
	s.resistance_class = DefSchema.req_str(d, "resistance_class", ctx, errors)
	s.half_extents = DefSchema.req_vec3(d, "half_extents", ctx, errors, true)
	s.requires_resource_node = DefSchema.req_bool(d, "requires_resource_node", ctx, errors)
	if id_str == "vehicle_factory":
		s.exit_lane_length = DefSchema.req_float(d, "exit_lane_length", ctx, errors, 0.0, true)
		s.spawn_local = DefSchema.req_vec3(d, "spawn_local", ctx, errors, false)
		var vb: Dictionary = DefSchema.req_dict(d, "vehicle_bay", ctx, errors)
		s.bay_half_x = DefSchema.req_float(vb, "half_x", ctx + ".vehicle_bay", errors, 0.0, true)
		s.bay_z_min = DefSchema.req_float(vb, "z_min", ctx + ".vehicle_bay", errors)
		s.bay_z_max = DefSchema.req_float(vb, "z_max", ctx + ".vehicle_bay", errors)
		if s.bay_z_min >= s.bay_z_max:
			errors.append("%s.vehicle_bay: z_min must be < z_max" % ctx)
		var pb: Dictionary = DefSchema.req_dict(d, "player_bay", ctx, errors)
		s.player_bay_half_x = DefSchema.req_float(pb, "half_x", ctx + ".player_bay", errors, 0.0, true)
		s.player_bay_z_min = DefSchema.req_float(pb, "z_min", ctx + ".player_bay", errors)
		s.player_bay_z_max = DefSchema.req_float(pb, "z_max", ctx + ".player_bay", errors)
		if s.player_bay_z_min >= s.player_bay_z_max:
			errors.append("%s.player_bay: z_min must be < z_max" % ctx)
	return s
