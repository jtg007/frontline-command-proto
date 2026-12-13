extends TestCase
## Verifies res://defs/*.json schema validation, invalid-data rejection,
## deterministic SHA-256 manifest_hash, and handshake mismatch rejection (Contract 7).


func _load_raw_defs() -> Dictionary:
	var raw: Dictionary = {}
	for file_name: String in GameDefs.REQUIRED_FILES:
		var path: String = "%s/%s" % [GameDefs.DEFS_DIR, file_name]
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		raw[file_name] = parsed
	return raw


func test_loads_valid_repo_defs_and_values() -> void:
	var defs: GameDefs = GameDefs.load_from_dir()
	check(defs.is_valid(), "repo defs/*.json pass schema validation: %s" % [", ".join(PackedStringArray(defs.errors))])
	check_eq(defs.manifest_hash.length(), 64, "manifest_hash is 64-char SHA-256 hex")

	check_eq(defs.economy_data.starting_resources, 150, "starting_resources")
	check_eq(defs.economy_data.refinery_payout, 50, "refinery_payout")
	check_near(defs.economy_data.refinery_payout_interval_sec, 3.0, 0.0001, "refinery_payout_interval_sec")

	check_eq(defs.buildings_data.refinery.cost, 100, "refinery cost")
	check_eq(defs.buildings_data.factory.cost, 300, "factory cost")
	check(defs.buildings_data.refinery.max_hp > 0.0, "refinery placeholder max_hp > 0")
	check(defs.buildings_data.factory.max_hp > 0.0, "factory placeholder max_hp > 0")

	var light: VehicleDefs.VehicleSpec = defs.vehicles_data.get_spec(&"light_tank")
	var med: VehicleDefs.VehicleSpec = defs.vehicles_data.get_spec(&"medium_tank")
	var cv: VehicleDefs.VehicleSpec = defs.vehicles_data.get_spec(&"command_vehicle")
	check(light != null and med != null and cv != null, "all 3 chassis loaded")
	check_eq(defs.vehicles_data.default_chassis, &"medium_tank", "default chassis is medium_tank")
	check_eq(med.cost, 200, "medium_tank cost")
	check_near(med.max_forward_speed, 15.5, 0.0001, "medium_tank max_forward_speed")
	check(med.base_weight <= med.max_weight and med.armor.front > 0, "weight budget & 4-side armor slots populated")
	check(cv.hull_hp > med.hull_hp and cv.armor.front >= 4, "command vehicle armor & hull_hp populated")

	check_near(defs.infantry_data.walk_speed, 6.0, 0.0001, "infantry walk_speed")
	check_near(defs.infantry_data.respawn_delay_sec, 3.0, 0.0001, "infantry respawn_delay_sec")
	check_near(defs.infantry_data.build_edge_range, 5.5, 0.0001, "infantry build_edge_range")


func test_manifest_hash_is_deterministic_and_sensitive() -> void:
	var a: GameDefs = GameDefs.load_from_dir()
	var b: GameDefs = GameDefs.load_from_dir()
	check_eq(a.manifest_hash, b.manifest_hash, "identical files produce identical manifest_hash")

	# Reversing dictionary key insertion order must yield the exact same canonical hash.
	var raw: Dictionary = _load_raw_defs()
	var econ_orig: Dictionary = raw["economy.json"] as Dictionary
	var econ_reordered: Dictionary = {}
	var keys: Array = econ_orig.keys()
	keys.reverse()
	for k: Variant in keys:
		econ_reordered[k] = econ_orig[k]
	raw["economy.json"] = econ_reordered
	var reordered: GameDefs = GameDefs.load_from_dicts(raw)
	check(reordered.is_valid(), "reordered keys still valid")
	check_eq(reordered.manifest_hash, a.manifest_hash, "canonical hash ignores key order")

	# Changing a single gameplay value must change the manifest_hash.
	var mutated: Dictionary = _load_raw_defs()
	(mutated["economy.json"] as Dictionary)["starting_resources"] = 999
	var c: GameDefs = GameDefs.load_from_dicts(mutated)
	check(c.is_valid(), "mutated defs still schema-valid")
	check(c.manifest_hash != a.manifest_hash, "value edit changes manifest_hash")


func test_schema_validation_rejects_invalid_defs() -> void:
	var missing_dir: GameDefs = GameDefs.load_from_dir("res://defs_does_not_exist")
	check(not missing_dir.is_valid(), "missing defs directory fails")
	check_eq(missing_dir.manifest_hash, "", "invalid defs produce empty hash")

	var raw_missing_field: Dictionary = _load_raw_defs()
	(raw_missing_field["economy.json"] as Dictionary).erase("refinery_payout")
	check(not GameDefs.load_from_dicts(raw_missing_field).is_valid(), "missing required field rejected")

	var raw_bad_range: Dictionary = _load_raw_defs()
	(raw_bad_range["infantry.json"] as Dictionary)["walk_speed"] = -2.0
	check(not GameDefs.load_from_dicts(raw_bad_range).is_valid(), "negative walk_speed rejected")

	var raw_bad_type: Dictionary = _load_raw_defs()
	(raw_bad_type["economy.json"] as Dictionary)["starting_resources"] = "lots"
	check(not GameDefs.load_from_dicts(raw_bad_type).is_valid(), "string for int field rejected")

	var raw_non_int: Dictionary = _load_raw_defs()
	(raw_non_int["economy.json"] as Dictionary)["refinery_payout"] = 50.5
	check(not GameDefs.load_from_dicts(raw_non_int).is_valid(), "fractional float for int field rejected")

	var raw_bad_weight: Dictionary = _load_raw_defs()
	var vehicles: Dictionary = (raw_bad_weight["vehicles.json"] as Dictionary)["vehicles"] as Dictionary
	(vehicles["medium_tank"] as Dictionary)["base_weight"] = 9999.0
	check(not GameDefs.load_from_dicts(raw_bad_weight).is_valid(), "base_weight > max_weight rejected")

	var raw_bad_ver: Dictionary = _load_raw_defs()
	(raw_bad_ver["buildings.json"] as Dictionary)["schema_version"] = 99
	check(not GameDefs.load_from_dicts(raw_bad_ver).is_valid(), "unsupported schema_version rejected")


func test_handshake_rejects_manifest_mismatch() -> void:
	var server_hash: String = GameDefs.get_manifest_hash()
	check_eq(NetProtocol.check_hello(NetProtocol.PROTOCOL_VERSION, "dev", server_hash, "dev", server_hash), "", "matching protocol + manifest_hash accepted")

	var proto_err: String = NetProtocol.check_hello(NetProtocol.PROTOCOL_VERSION - 1, "dev", server_hash, "dev", server_hash)
	check(proto_err.contains("Version mismatch"), "protocol mismatch rejected clearly")

	var mutated: Dictionary = _load_raw_defs()
	var vehicles: Dictionary = (mutated["vehicles.json"] as Dictionary)["vehicles"] as Dictionary
	(vehicles["medium_tank"] as Dictionary)["max_forward_speed"] = 99.0
	var client_bad_hash: String = GameDefs.load_from_dicts(mutated).manifest_hash
	var hash_err: String = NetProtocol.check_hello(NetProtocol.PROTOCOL_VERSION, "dev", client_bad_hash, "dev", server_hash)
	check(hash_err.contains("Def manifest mismatch"), "modified client defs rejected with clear message")

	var empty_err: String = NetProtocol.check_hello(NetProtocol.PROTOCOL_VERSION, "dev", "", "dev", server_hash)
	check(empty_err.contains("Def manifest mismatch"), "empty client manifest_hash rejected")
