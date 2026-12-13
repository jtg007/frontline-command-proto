class_name GameDefs
extends RefCounted
## Central immutable registry of validated gameplay definitions loaded from res://defs/*.json
## plus deterministic SHA-256 manifest_hash used to gate client/server joins (Contract 7).

const DEFS_DIR: String = "res://defs"
const REQUIRED_FILES: Array[String] = [
	"economy.json",
	"buildings.json",
	"vehicles.json",
	"infantry.json",
]

static var _current: GameDefs = null

var economy_data: EconomyDef = null
var buildings_data: BuildingDefs = null
var vehicles_data: VehicleDefs = null
var infantry_data: InfantryDef = null
var manifest_hash: String = ""
var errors: Array[String] = []


func is_valid() -> bool:
	return errors.is_empty() and manifest_hash != ""


static func load_from_dir(dir_path: String = DEFS_DIR) -> GameDefs:
	var raw_files: Dictionary = {}
	var read_errors: Array[String] = []
	for file_name: String in REQUIRED_FILES:
		var path: String = "%s/%s" % [dir_path.trim_suffix("/"), file_name]
		if not FileAccess.file_exists(path):
			read_errors.append("%s: file not found (%s)" % [file_name, path])
			continue
		var text: String = FileAccess.get_file_as_string(path)
		var parsed: Variant = JSON.parse_string(text)
		if not (parsed is Dictionary):
			read_errors.append("%s: invalid JSON root (expected object)" % file_name)
			continue
		raw_files[file_name] = parsed as Dictionary
	var defs: GameDefs = load_from_dicts(raw_files)
	if not read_errors.is_empty():
		var combined: Array[String] = []
		combined.append_array(read_errors)
		combined.append_array(defs.errors)
		defs.errors = combined
		defs.manifest_hash = ""
	return defs


static func load_from_dicts(raw_files: Dictionary) -> GameDefs:
	var defs := GameDefs.new()
	for file_name: String in REQUIRED_FILES:
		if not raw_files.has(file_name):
			defs.errors.append("%s: missing definition payload" % file_name)
		elif not (raw_files[file_name] is Dictionary):
			defs.errors.append("%s: payload must be a Dictionary" % file_name)

	if raw_files.has("economy.json") and raw_files["economy.json"] is Dictionary:
		defs.economy_data = EconomyDef.from_dict(raw_files["economy.json"] as Dictionary, defs.errors)
	if raw_files.has("buildings.json") and raw_files["buildings.json"] is Dictionary:
		defs.buildings_data = BuildingDefs.from_dict(raw_files["buildings.json"] as Dictionary, defs.errors)
	if raw_files.has("vehicles.json") and raw_files["vehicles.json"] is Dictionary:
		defs.vehicles_data = VehicleDefs.from_dict(raw_files["vehicles.json"] as Dictionary, defs.errors)
	if raw_files.has("infantry.json") and raw_files["infantry.json"] is Dictionary:
		defs.infantry_data = InfantryDef.from_dict(raw_files["infantry.json"] as Dictionary, defs.errors)

	if defs.errors.is_empty():
		var canonical_subset: Dictionary = {}
		for file_name: String in REQUIRED_FILES:
			canonical_subset[file_name] = raw_files[file_name]
		defs.manifest_hash = DefSchema.sha256_manifest(canonical_subset)
	return defs


static func ensure_loaded(dir_path: String = DEFS_DIR) -> Error:
	if _current != null and _current.is_valid():
		return OK
	_current = load_from_dir(dir_path)
	if not _current.is_valid():
		push_error("GameDefs validation failed:\n  - " + "\n  - ".join(PackedStringArray(_current.errors)))
		return ERR_INVALID_DATA
	return OK


static func current() -> GameDefs:
	if _current == null:
		ensure_loaded()
	assert(_current != null and _current.is_valid(), "GameDefs failed validation: %s" % [", ".join(PackedStringArray(_current.errors) if _current != null else PackedStringArray())])
	return _current


static func last_errors() -> Array[String]:
	return _current.errors if _current != null else []


static func economy() -> EconomyDef:
	return current().economy_data


static func buildings() -> BuildingDefs:
	return current().buildings_data


static func vehicles() -> VehicleDefs:
	return current().vehicles_data


static func default_vehicle() -> VehicleDefs.VehicleSpec:
	return current().vehicles_data.get_spec()


static func infantry() -> InfantryDef:
	return current().infantry_data


static func get_manifest_hash() -> String:
	return current().manifest_hash
