class_name Hud
extends Control
## In-game HUD, built in code. Pure presentation: ClientGame pushes text/state in.

signal resume_pressed()
signal disconnect_pressed()
signal quit_pressed()
signal commander_tool_selected(tool: int)
signal sensitivity_changed(value: float)

const TOAST_SECONDS: float = 5.0
const WARN_COLOR: Color = Color(1.0, 0.62, 0.25)

var _crosshair: Label
var _status: Label
var _economy: Label
var _hint: Label
var _help: Label
var _perf: Label
var _watermark: Label
var _toasts: VBoxContainer
var _center: Label
var _menu: PanelContainer
var _sens_label: Label
var _sens_slider: HSlider
var _cmd_bar: HBoxContainer
var _cmd_buttons: Array[Button] = []
var _cmd_bar_visible: bool = false
var _cmd_bar_tool: int = -1
var _cmd_bar_resources: int = -1
var _indicator: WaypointIndicator


class WaypointIndicator:
	extends Control
	var active: bool = false
	var screen_pos: Vector2 = Vector2.ZERO
	var behind: bool = false
	var text: String = ""
	var font: Font = ThemeDB.fallback_font

	func _draw() -> void:
		if not active:
			return
		var rect: Rect2 = get_viewport_rect()
		var margin: float = 48.0
		var center: Vector2 = rect.size * 0.5
		var p: Vector2 = screen_pos
		if behind:
			p = center - (p - center) * 1000.0  # mirror: target is behind the camera
		var inner := Rect2(Vector2(margin, margin), rect.size - Vector2(margin, margin) * 2.0)
		var on_screen: bool = not behind and inner.has_point(p)
		var col: Color = VisualFactory.ORDER_COLOR
		if on_screen:
			draw_arc(p, 14.0, 0.0, TAU, 24, col, 3.0)
			return
		# Off-screen: clamp to the screen edge and point toward the order.
		var dir: Vector2 = (p - center).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2.UP
		var half: Vector2 = inner.size * 0.5
		var scale: float = minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
		var edge: Vector2 = center + dir * scale
		var tip: Vector2 = edge + dir * 18.0
		var side: Vector2 = Vector2(-dir.y, dir.x) * 12.0
		draw_colored_polygon(PackedVector2Array([tip, edge - dir * 6.0 + side, edge - dir * 6.0 - side]), col)
		draw_string(font, edge - dir * 34.0 + Vector2(-60.0, 6.0), text, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 18, col)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_indicator = WaypointIndicator.new()
	_indicator.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_indicator)

	_crosshair = _label("+", 28, Control.PRESET_CENTER)
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.position -= Vector2(10, 20)

	_status = _label("", 20, Control.PRESET_TOP_LEFT)
	_status.position = Vector2(16, 12)
	_economy = _label("", 22, Control.PRESET_TOP_LEFT)
	_economy.position = Vector2(16, 70)
	_economy.modulate = Color(0.55, 1.0, 0.72)
	_hint = _label("", 22, Control.PRESET_CENTER_BOTTOM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.position.y -= 150
	_help = _label("", 15, Control.PRESET_BOTTOM_LEFT)
	_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help.position += Vector2(16, -12)
	_perf = _label("", 15, Control.PRESET_TOP_RIGHT)
	_perf.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_perf.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_perf.position += Vector2(-16, 12)
	_watermark = _label(BuildInfo.watermark(), 13, Control.PRESET_BOTTOM_RIGHT)
	_watermark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_watermark.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_watermark.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_watermark.position += Vector2(-12, -8)
	_watermark.modulate = Color(1, 1, 1, 0.6)
	_center = _label("", 30, Control.PRESET_CENTER)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.position.y += 60

	_toasts = VBoxContainer.new()
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toasts.offset_top = 64.0

	_build_commander_bar()
	_build_menu()


func set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.modulate = color


func set_economy(text: String) -> void:
	_economy.text = text


func set_hint(text: String, color: Color = Color.WHITE) -> void:
	_hint.text = text
	_hint.modulate = color


func set_commander_bar(show_bar: bool, active_tool: int, resources: int) -> void:
	if show_bar == _cmd_bar_visible and (not show_bar or (active_tool == _cmd_bar_tool and resources == _cmd_bar_resources)):
		return
	_cmd_bar_visible = show_bar
	_cmd_bar.visible = show_bar
	if not show_bar:
		return
	_cmd_bar_tool = active_tool
	_cmd_bar_resources = resources
	var ref_cost: int = BuildRules.cost_of(BuildRules.Kind.REFINERY)
	var fac_cost: int = BuildRules.cost_of(BuildRules.Kind.FACTORY)
	var labels: Array[String] = [
		"[1] Waypoint",
		"[2] Refinery (%d)" % ref_cost,
		"[3] Factory (%d)" % fac_cost,
	]
	var costs: Array[int] = [0, ref_cost, fac_cost]
	for i: int in range(_cmd_buttons.size()):
		var b: Button = _cmd_buttons[i]
		b.text = ("> " + labels[i] + " <") if i == active_tool else labels[i]
		if i == active_tool:
			b.modulate = VisualFactory.ORDER_COLOR
		elif costs[i] > resources:
			b.modulate = Color(0.65, 0.65, 0.65)
		else:
			b.modulate = Color.WHITE


func set_help(text: String) -> void:
	_help.text = text


func set_perf(text: String) -> void:
	_perf.text = text


func set_center(text: String) -> void:
	_center.text = text


func set_crosshair_visible(v: bool) -> void:
	_crosshair.visible = v


func set_waypoint_indicator(active: bool, screen_pos: Vector2, behind: bool, text: String) -> void:
	_indicator.active = active
	_indicator.screen_pos = screen_pos
	_indicator.behind = behind
	_indicator.text = text
	_indicator.queue_redraw()


func toast(text: String, color: Color = Color.WHITE) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = color
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_toasts.add_child(l)
	while _toasts.get_child_count() > 5:
		_toasts.get_child(0).free()
	var tw: Tween = l.create_tween()
	tw.tween_interval(TOAST_SECONDS)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func is_menu_open() -> bool:
	return _menu.visible


func set_menu_open(open: bool) -> void:
	_menu.visible = open


func set_mouse_sensitivity(value: float) -> void:
	var clamped: float = ClientInput.clamp_sensitivity(value)
	var scale_val: float = clamped / ClientInput.MOUSE_SENSITIVITY
	_sens_slider.set_value_no_signal(scale_val)
	_sens_label.text = "Mouse sensitivity: %.2fx" % scale_val


func _build_commander_bar() -> void:
	_cmd_bar = HBoxContainer.new()
	_cmd_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_cmd_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_cmd_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_cmd_bar.position.y -= 64
	_cmd_bar.add_theme_constant_override("separation", 12)
	_cmd_bar.visible = false
	add_child(_cmd_bar)
	for i: int in range(3):
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(170, 38)
		b.pressed.connect(commander_tool_selected.emit.bind(i))
		_cmd_bar.add_child(b)
		_cmd_buttons.append(b)


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.custom_minimum_size = Vector2(320, 0)
	_menu.visible = false
	add_child(_menu)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_menu.add_child(box)
	var title := Label.new()
	title.text = "Paused (game keeps running)"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_sens_label = Label.new()
	_sens_label.text = "Mouse sensitivity: 1.00x"
	box.add_child(_sens_label)
	_sens_slider = HSlider.new()
	_sens_slider.min_value = ClientInput.MIN_MOUSE_SENSITIVITY / ClientInput.MOUSE_SENSITIVITY
	_sens_slider.max_value = ClientInput.MAX_MOUSE_SENSITIVITY / ClientInput.MOUSE_SENSITIVITY
	_sens_slider.step = 0.05
	_sens_slider.value = 1.0
	_sens_slider.value_changed.connect(func(scale_val: float) -> void:
		var raw: float = ClientInput.clamp_sensitivity(scale_val * ClientInput.MOUSE_SENSITIVITY)
		_sens_label.text = "Mouse sensitivity: %.2fx" % (raw / ClientInput.MOUSE_SENSITIVITY)
		sensitivity_changed.emit(raw)
	)
	box.add_child(_sens_slider)
	var buttons: Array[Array] = [["Resume", resume_pressed], ["Disconnect", disconnect_pressed], ["Quit game", quit_pressed]]
	for entry: Array in buttons:
		var b := Button.new()
		b.text = entry[0]
		var sig: Signal = entry[1]
		b.pressed.connect(sig.emit)
		box.add_child(b)


func _label(text: String, size: int, preset: Control.LayoutPreset) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	l.set_anchors_and_offsets_preset(preset)
	return l
