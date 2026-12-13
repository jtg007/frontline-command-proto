class_name EconomyDef
extends RefCounted
## Typed schema record for res://defs/economy.json.

var starting_resources: int = 0
var refinery_payout: int = 0
var refinery_payout_interval_sec: float = 0.0
var max_factories_per_team: int = 0
var max_vehicles_per_team: int = 0


static func from_dict(data: Dictionary, errors: Array[String]) -> EconomyDef:
	var ctx: String = "economy.json"
	DefSchema.req_schema_version(data, 1, ctx, errors)
	var d := EconomyDef.new()
	d.starting_resources = DefSchema.req_int(data, "starting_resources", ctx, errors, 0)
	d.refinery_payout = DefSchema.req_int(data, "refinery_payout", ctx, errors, 1)
	d.refinery_payout_interval_sec = DefSchema.req_float(data, "refinery_payout_interval_sec", ctx, errors, 0.0, true)
	d.max_factories_per_team = DefSchema.req_int(data, "max_factories_per_team", ctx, errors, 1)
	d.max_vehicles_per_team = DefSchema.req_int(data, "max_vehicles_per_team", ctx, errors, 1)
	return d
