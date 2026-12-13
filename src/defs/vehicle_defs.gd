class_name VehicleDefs
extends RefCounted
## Typed schema records for res://defs/vehicles.json (drive, suspension, and prepared
## Contract 6/7 slots for 4-side directional armor, HullHP, WeightBudget, and weapons).

var default_chassis: StringName = &""
var specs: Dictionary[StringName, VehicleSpec] = {}


class SuspensionSpec:
	var half_width: float = 0.0
	var half_length: float = 0.0
	var ray_up: float = 0.0
	var ray_down: float = 0.0
	var tilt_smooth_rate: float = 0.0
	var height_smooth_rate: float = 0.0


class ArmorSlots:
	var front: int = 0
	var left: int = 0
	var right: int = 0
	var rear: int = 0
	var hp_per_plate: float = 0.0


class VehicleSpec:
	var id: StringName = &""
	var display_name: String = ""
	var cost: int = 0
	var hull_hp: float = 0.0
	var base_weight: float = 0.0
	var max_weight: float = 0.0
	var resistance_class: String = ""
	var max_forward_speed: float = 0.0
	var max_reverse_speed: float = 0.0
	var acceleration: float = 0.0
	var brake_deceleration: float = 0.0
	var coast_deceleration: float = 0.0
	var turn_rate_standing: float = 0.0
	var turn_rate_at_speed: float = 0.0
	var gravity: float = 0.0
	var driver_seat_offset: Vector3 = Vector3.ZERO
	var skid_radius: float = 0.0
	var hull_size: Vector3 = Vector3.ONE
	var hull_clearance: float = 0.0
	var suspension: SuspensionSpec = SuspensionSpec.new()
	var armor: ArmorSlots = ArmorSlots.new()
	var weapon_slots: PackedStringArray = PackedStringArray()


func get_spec(id: StringName = &"") -> VehicleSpec:
	var key: StringName = default_chassis if id == &"" else id
	return specs.get(key)


static func from_dict(data: Dictionary, errors: Array[String]) -> VehicleDefs:
	var ctx: String = "vehicles.json"
	DefSchema.req_schema_version(data, 1, ctx, errors)
	var out := VehicleDefs.new()
	out.default_chassis = StringName(DefSchema.req_str(data, "default_chassis", ctx, errors))
	var entries: Dictionary = DefSchema.req_dict(data, "vehicles", ctx, errors)
	for raw_id: Variant in entries.keys():
		var id_str: String = str(raw_id)
		var vctx: String = "%s.vehicles.%s" % [ctx, id_str]
		var raw_spec: Variant = entries[raw_id]
		if not (raw_spec is Dictionary):
			errors.append("%s: expected object" % vctx)
			continue
		var spec: VehicleSpec = _parse_spec(id_str, raw_spec as Dictionary, vctx, errors)
		out.specs[spec.id] = spec

	for req_id: StringName in [&"light_tank", &"medium_tank", &"command_vehicle"]:
		if not out.specs.has(req_id):
			errors.append("%s.vehicles: missing required chassis '%s'" % [ctx, String(req_id)])
	if out.default_chassis != &"" and not out.specs.has(out.default_chassis):
		errors.append("%s.default_chassis: unknown chassis '%s'" % [ctx, String(out.default_chassis)])
	return out


static func _parse_spec(id_str: String, d: Dictionary, ctx: String, errors: Array[String]) -> VehicleSpec:
	var s := VehicleSpec.new()
	s.id = StringName(id_str)
	s.display_name = DefSchema.req_str(d, "display_name", ctx, errors)
	s.cost = DefSchema.req_int(d, "cost", ctx, errors, 0)
	s.hull_hp = DefSchema.req_float(d, "hull_hp", ctx, errors, 0.0, true)
	s.base_weight = DefSchema.req_float(d, "base_weight", ctx, errors, 0.0, true)
	s.max_weight = DefSchema.req_float(d, "max_weight", ctx, errors, 0.0, true)
	if s.base_weight > s.max_weight:
		errors.append("%s: base_weight (%.1f) exceeds max_weight (%.1f)" % [ctx, s.base_weight, s.max_weight])
	s.resistance_class = DefSchema.req_str(d, "resistance_class", ctx, errors)
	s.max_forward_speed = DefSchema.req_float(d, "max_forward_speed", ctx, errors, 0.0, true)
	s.max_reverse_speed = DefSchema.req_float(d, "max_reverse_speed", ctx, errors, 0.0, true)
	s.acceleration = DefSchema.req_float(d, "acceleration", ctx, errors, 0.0, true)
	s.brake_deceleration = DefSchema.req_float(d, "brake_deceleration", ctx, errors, 0.0, true)
	s.coast_deceleration = DefSchema.req_float(d, "coast_deceleration", ctx, errors, 0.0, true)
	s.turn_rate_standing = DefSchema.req_float(d, "turn_rate_standing", ctx, errors, 0.0, true)
	s.turn_rate_at_speed = DefSchema.req_float(d, "turn_rate_at_speed", ctx, errors, 0.0, true)
	s.gravity = DefSchema.req_float(d, "gravity", ctx, errors, 0.0, true)
	s.driver_seat_offset = DefSchema.req_vec3(d, "driver_seat_offset", ctx, errors, false)
	s.skid_radius = DefSchema.req_float(d, "skid_radius", ctx, errors, 0.0, true)
	s.hull_size = DefSchema.req_vec3(d, "hull_size", ctx, errors, true)
	s.hull_clearance = DefSchema.req_float(d, "hull_clearance", ctx, errors, 0.0, false)

	var susp_d: Dictionary = DefSchema.req_dict(d, "suspension", ctx, errors)
	var sctx: String = ctx + ".suspension"
	s.suspension.half_width = DefSchema.req_float(susp_d, "half_width", sctx, errors, 0.0, true)
	s.suspension.half_length = DefSchema.req_float(susp_d, "half_length", sctx, errors, 0.0, true)
	s.suspension.ray_up = DefSchema.req_float(susp_d, "ray_up", sctx, errors, 0.0, true)
	s.suspension.ray_down = DefSchema.req_float(susp_d, "ray_down", sctx, errors, 0.0, true)
	s.suspension.tilt_smooth_rate = DefSchema.req_float(susp_d, "tilt_smooth_rate", sctx, errors, 0.0, true)
	s.suspension.height_smooth_rate = DefSchema.req_float(susp_d, "height_smooth_rate", sctx, errors, 0.0, true)

	var arm_d: Dictionary = DefSchema.req_dict(d, "armor_plates", ctx, errors)
	var actx: String = ctx + ".armor_plates"
	s.armor.front = DefSchema.req_int(arm_d, "front", actx, errors, 0)
	s.armor.left = DefSchema.req_int(arm_d, "left", actx, errors, 0)
	s.armor.right = DefSchema.req_int(arm_d, "right", actx, errors, 0)
	s.armor.rear = DefSchema.req_int(arm_d, "rear", actx, errors, 0)
	s.armor.hp_per_plate = DefSchema.req_float(arm_d, "hp_per_plate", actx, errors, 0.0, true)
	s.weapon_slots = DefSchema.req_str_array(d, "weapon_slots", ctx, errors)
	return s
