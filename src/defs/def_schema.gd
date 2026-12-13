class_name DefSchema
extends RefCounted
## Strict schema validation helpers and deterministic canonical SHA-256 manifest hashing
## for pure JSON definition files under res://defs/.


static func _as_float(v: Variant) -> float:
	if typeof(v) == TYPE_INT:
		var iv: int = v
		return float(iv)
	var fv: float = v
	return fv


static func req_schema_version(src: Dictionary, expected: int, ctx: String, errors: Array[String]) -> void:
	var ver: int = req_int(src, "schema_version", ctx, errors, 1)
	if ver != expected and src.has("schema_version"):
		errors.append("%s.schema_version: expected %d, got %d" % [ctx, expected, ver])


static func req_dict(src: Dictionary, key: String, ctx: String, errors: Array[String]) -> Dictionary:
	if not src.has(key):
		errors.append("%s.%s: missing required object" % [ctx, key])
		return {}
	var v: Variant = src[key]
	if not (v is Dictionary):
		errors.append("%s.%s: expected object" % [ctx, key])
		return {}
	return v as Dictionary


static func req_int(src: Dictionary, key: String, ctx: String, errors: Array[String], min_val: int = -2147483648, max_val: int = 2147483647) -> int:
	if not src.has(key):
		errors.append("%s.%s: missing required integer" % [ctx, key])
		return min_val
	var v: Variant = src[key]
	var t: int = typeof(v)
	if t != TYPE_INT and t != TYPE_FLOAT:
		errors.append("%s.%s: expected integer" % [ctx, key])
		return min_val
	var fv: float = _as_float(v)
	if not is_finite(fv) or not is_equal_approx(fv, roundf(fv)):
		errors.append("%s.%s: expected whole integer, got %s" % [ctx, key, str(v)])
		return min_val
	var iv: int = roundi(fv)
	if iv < min_val or iv > max_val:
		errors.append("%s.%s: value %d out of range [%d..%d]" % [ctx, key, iv, min_val, max_val])
	return iv


static func req_float(src: Dictionary, key: String, ctx: String, errors: Array[String], min_val: float = -INF, exclusive_min: bool = false) -> float:
	if not src.has(key):
		errors.append("%s.%s: missing required number" % [ctx, key])
		return 0.0
	var v: Variant = src[key]
	var t: int = typeof(v)
	if t != TYPE_INT and t != TYPE_FLOAT:
		errors.append("%s.%s: expected number" % [ctx, key])
		return 0.0
	var fv: float = _as_float(v)
	if not is_finite(fv):
		errors.append("%s.%s: must be finite" % [ctx, key])
		return 0.0
	if (exclusive_min and fv <= min_val) or (not exclusive_min and fv < min_val):
		var op: String = ">" if exclusive_min else ">="
		errors.append("%s.%s: value %s must be %s %s" % [ctx, key, str(fv), op, str(min_val)])
	return fv


static func req_bool(src: Dictionary, key: String, ctx: String, errors: Array[String]) -> bool:
	if not src.has(key):
		errors.append("%s.%s: missing required bool" % [ctx, key])
		return false
	var v: Variant = src[key]
	if typeof(v) != TYPE_BOOL:
		errors.append("%s.%s: expected bool" % [ctx, key])
		return false
	var bv: bool = v
	return bv


static func req_str(src: Dictionary, key: String, ctx: String, errors: Array[String], non_empty: bool = true) -> String:
	if not src.has(key):
		errors.append("%s.%s: missing required string" % [ctx, key])
		return ""
	var v: Variant = src[key]
	if typeof(v) != TYPE_STRING:
		errors.append("%s.%s: expected string" % [ctx, key])
		return ""
	var sv: String = v
	if non_empty and sv.strip_edges() == "":
		errors.append("%s.%s: must not be empty" % [ctx, key])
	return sv


static func req_vec3(src: Dictionary, key: String, ctx: String, errors: Array[String], positive_only: bool = false) -> Vector3:
	if not src.has(key):
		errors.append("%s.%s: missing required [x, y, z] array" % [ctx, key])
		return Vector3.ZERO
	var v: Variant = src[key]
	if not (v is Array):
		errors.append("%s.%s: expected [x, y, z] array" % [ctx, key])
		return Vector3.ZERO
	var arr: Array = v as Array
	if arr.size() != 3:
		errors.append("%s.%s: expected length 3, got %d" % [ctx, key, arr.size()])
		return Vector3.ZERO
	var coords: PackedFloat32Array = PackedFloat32Array()
	for i: int in range(3):
		var elem: Variant = arr[i]
		var et: int = typeof(elem)
		if et != TYPE_INT and et != TYPE_FLOAT:
			errors.append("%s.%s[%d]: expected number" % [ctx, key, i])
			return Vector3.ZERO
		var f: float = _as_float(elem)
		if not is_finite(f) or (positive_only and f <= 0.0):
			errors.append("%s.%s[%d]: invalid coordinate %s" % [ctx, key, i, str(elem)])
		coords.append(f)
	return Vector3(coords[0], coords[1], coords[2])


static func req_str_array(src: Dictionary, key: String, ctx: String, errors: Array[String]) -> PackedStringArray:
	var out := PackedStringArray()
	if not src.has(key):
		errors.append("%s.%s: missing required string array" % [ctx, key])
		return out
	var v: Variant = src[key]
	if not (v is Array):
		errors.append("%s.%s: expected array" % [ctx, key])
		return out
	var arr: Array = v as Array
	for i: int in range(arr.size()):
		var elem: Variant = arr[i]
		if typeof(elem) != TYPE_STRING:
			errors.append("%s.%s[%d]: expected non-empty string" % [ctx, key, i])
		else:
			var s: String = elem
			if s.strip_edges() == "":
				errors.append("%s.%s[%d]: expected non-empty string" % [ctx, key, i])
			else:
				out.append(s)
	return out


## Canonical JSON serialization with sorted keys and normalized numbers for deterministic hashing.
static func canonical_json(value: Variant) -> String:
	match typeof(value):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			var bv: bool = value
			return "true" if bv else "false"
		TYPE_INT:
			var iv: int = value
			return str(iv)
		TYPE_FLOAT:
			var f: float = value
			if is_finite(f) and f == floorf(f) and absf(f) < 9007199254740992.0:
				return str(int(f))
			return JSON.stringify(f)
		TYPE_STRING, TYPE_STRING_NAME:
			return JSON.stringify(str(value))
		TYPE_ARRAY:
			var arr: Array = value as Array
			var parts := PackedStringArray()
			for elem: Variant in arr:
				parts.append(canonical_json(elem))
			return "[%s]" % ",".join(parts)
		TYPE_DICTIONARY:
			var d: Dictionary = value as Dictionary
			var keys: Array[String] = []
			for k: Variant in d.keys():
				keys.append(str(k))
			keys.sort()
			var parts := PackedStringArray()
			for k: String in keys:
				parts.append("%s:%s" % [JSON.stringify(k), canonical_json(d[k])])
			return "{%s}" % ",".join(parts)
	return JSON.stringify(value)


## Computes lowercase SHA-256 hex digest over sorted filename -> canonical JSON pairs.
static func sha256_manifest(file_payloads: Dictionary) -> String:
	var names: Array[String] = []
	for k: Variant in file_payloads.keys():
		names.append(str(k))
	names.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for file_name: String in names:
		var chunk: String = "%s\n%s\n" % [file_name, canonical_json(file_payloads[file_name])]
		ctx.update(chunk.to_utf8_buffer())
	return ctx.finish().hex_encode()
