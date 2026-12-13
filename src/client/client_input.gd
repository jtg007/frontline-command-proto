class_name ClientInput
extends RefCounted
## Input actions registered in code (physical keys, so WASD works on any keyboard layout).

const MOUSE_SENSITIVITY: float = 0.0010
const MIN_MOUSE_SENSITIVITY: float = 0.0002
const MAX_MOUSE_SENSITIVITY: float = 0.0040
const SETTINGS_PATH: String = "user://settings.cfg"


static func clamp_sensitivity(value: float) -> float:
	if not is_finite(value):
		return MOUSE_SENSITIVITY
	return clampf(value, MIN_MOUSE_SENSITIVITY, MAX_MOUSE_SENSITIVITY)


static func load_mouse_sensitivity() -> float:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return MOUSE_SENSITIVITY
	var raw: Variant = cfg.get_value("input", "mouse_sensitivity", MOUSE_SENSITIVITY)
	if raw is float:
		return clamp_sensitivity(raw as float)
	if raw is int:
		return clamp_sensitivity(float(raw as int))
	return MOUSE_SENSITIVITY


static func save_mouse_sensitivity(value: float) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("input", "mouse_sensitivity", clamp_sensitivity(value))
	cfg.save(SETTINGS_PATH)


static func ensure_actions() -> void:
	_bind("move_forward", [KEY_W, KEY_UP])
	_bind("move_back", [KEY_S, KEY_DOWN])
	_bind("move_left", [KEY_A, KEY_LEFT])
	_bind("move_right", [KEY_D, KEY_RIGHT])
	_bind("jump", [KEY_SPACE])
	_bind("use", [KEY_E])
	_bind("build", [KEY_F])
	_bind("buy_vehicle", [KEY_B])
	_bind("command", [KEY_C])
	_bind("respawn", [KEY_K])
	_bind("switch_team", [KEY_F2])
	_bind("bug_report", [KEY_F8])
	_bind("menu", [KEY_ESCAPE])
	_bind("cmd_rotate_left", [KEY_Q])
	_bind("cmd_rotate_right", [KEY_E])
	_bind("cmd_tool_order", [KEY_1])
	_bind("cmd_tool_refinery", [KEY_2])
	_bind("cmd_tool_factory", [KEY_3])
	_bind("cmd_rotate_build", [KEY_R])


static func _bind(action: String, keys: Array[Key]) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k: Key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)
