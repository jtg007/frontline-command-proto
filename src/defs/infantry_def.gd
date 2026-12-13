class_name InfantryDef
extends RefCounted
## Typed schema record for res://defs/infantry.json.

var walk_speed: float = 0.0
var ground_accel: float = 0.0
var air_accel: float = 0.0
var gravity: float = 0.0
var jump_speed: float = 0.0
var eye_height: float = 0.0
var capsule_radius: float = 0.0
var capsule_height: float = 0.0
var respawn_delay_sec: float = 0.0
var build_edge_range: float = 0.0
var enter_vehicle_range: float = 0.0
var command_post_range: float = 0.0
var waypoint_reached_radius: float = 0.0
var kill_y: float = 0.0
var max_hp: float = 0.0
var resistance_class: String = ""


static func from_dict(data: Dictionary, errors: Array[String]) -> InfantryDef:
	var ctx: String = "infantry.json"
	DefSchema.req_schema_version(data, 1, ctx, errors)
	var d := InfantryDef.new()
	d.walk_speed = DefSchema.req_float(data, "walk_speed", ctx, errors, 0.0, true)
	d.ground_accel = DefSchema.req_float(data, "ground_accel", ctx, errors, 0.0, true)
	d.air_accel = DefSchema.req_float(data, "air_accel", ctx, errors, 0.0, true)
	d.gravity = DefSchema.req_float(data, "gravity", ctx, errors, 0.0, true)
	d.jump_speed = DefSchema.req_float(data, "jump_speed", ctx, errors, 0.0, true)
	d.eye_height = DefSchema.req_float(data, "eye_height", ctx, errors, 0.0, true)
	d.capsule_radius = DefSchema.req_float(data, "capsule_radius", ctx, errors, 0.0, true)
	d.capsule_height = DefSchema.req_float(data, "capsule_height", ctx, errors, 0.0, true)
	d.respawn_delay_sec = DefSchema.req_float(data, "respawn_delay_sec", ctx, errors, 0.0, true)
	d.build_edge_range = DefSchema.req_float(data, "build_edge_range", ctx, errors, 0.0, true)
	d.enter_vehicle_range = DefSchema.req_float(data, "enter_vehicle_range", ctx, errors, 0.0, true)
	d.command_post_range = DefSchema.req_float(data, "command_post_range", ctx, errors, 0.0, true)
	d.waypoint_reached_radius = DefSchema.req_float(data, "waypoint_reached_radius", ctx, errors, 0.0, true)
	d.kill_y = DefSchema.req_float(data, "kill_y", ctx, errors)
	d.max_hp = DefSchema.req_float(data, "max_hp", ctx, errors, 0.0, true)
	d.resistance_class = DefSchema.req_str(data, "resistance_class", ctx, errors)
	return d
