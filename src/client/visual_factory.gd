class_name VisualFactory
extends RefCounted
## Builds greybox placeholder visuals in code (no art assets yet). Meshes and materials
## are cached and shared between instances so draw calls stay batched.

static var _materials: Dictionary[String, Material] = {}
static var _meshes: Dictionary[String, Mesh] = {}

const ORDER_COLOR: Color = Color(1.0, 0.82, 0.12)
const RESOURCE_COLOR: Color = Color(0.18, 0.85, 0.58)
const GHOST_OK_COLOR: Color = Color(0.2, 0.95, 0.45)
const GHOST_BAD_COLOR: Color = Color(0.98, 0.25, 0.22)


static func make_player(team: int) -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _capsule()
	body.material_override = _team_material(team)
	body.position = Vector3(0.0, 0.9, 0.0)
	root.add_child(body)
	var visor := MeshInstance3D.new()
	visor.mesh = _box("visor", Vector3(0.5, 0.16, 0.2))
	visor.material_override = _flat("visor", Color(0.08, 0.09, 0.1), 0.3)
	visor.position = Vector3(0.0, 1.55, -0.33)
	root.add_child(visor)
	return root


static func make_tank(team: int) -> Node3D:
	var root := Node3D.new()
	var dark: Material = _flat("track", Color(0.12, 0.12, 0.12), 0.9)
	var team_mat: Material = _team_material(team)
	for side: int in [-1, 1]:
		_add(root, _box("track", Vector3(0.8, 1.0, 6.2)), dark, Vector3(1.45 * side, 0.5, 0.0))
	_add(root, _box("hull", Vector3(2.6, 0.9, 5.6)), team_mat, Vector3(0.0, 1.25, 0.0))
	_add(root, _box("glacis", Vector3(2.6, 0.5, 1.0)), team_mat, Vector3(0.0, 1.0, -3.0))
	_add(root, _box("turret", Vector3(2.2, 0.75, 2.6)), team_mat, Vector3(0.0, 2.07, 0.4))
	var barrel := MeshInstance3D.new()
	barrel.mesh = _cylinder("barrel", 0.12, 3.6)
	barrel.material_override = dark
	barrel.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	barrel.position = Vector3(0.0, 2.1, -2.7)
	root.add_child(barrel)
	return root


static func make_refinery(team: int, built: bool) -> Node3D:
	var root := Node3D.new()
	var base_mat: Material = _flat("concrete", Color(0.58, 0.58, 0.56), 0.9) if built else _blueprint_material(team, 0.38)
	var team_mat: Material = _team_material(team) if built else _blueprint_material(team, 0.52)
	var dark_mat: Material = _flat("track", Color(0.16, 0.17, 0.18), 0.8) if built else _blueprint_material(team, 0.45)
	var accent_mat: Material = _flat("res_accent", RESOURCE_COLOR, 0.4) if built else _blueprint_material(team, 0.6)
	var shadow: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if built else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_ex(root, _box("ref_base", Vector3(5.6, 0.5, 5.6)), base_mat, Vector3(0.0, 0.25, 0.0), shadow)
	_add_ex(root, _box("ref_core", Vector3(3.4, 2.8, 3.4)), dark_mat, Vector3(0.0, 1.9, 0.0), shadow)
	_add_ex(root, _box("ref_cap", Vector3(3.8, 0.5, 3.8)), team_mat, Vector3(0.0, 3.55, 0.0), shadow)
	for side: int in [-1, 1]:
		_add_ex(root, _cylinder("ref_silo", 0.55, 2.6), accent_mat, Vector3(2.0 * side, 1.8, 0.0), shadow)
	if built:
		root.add_child(BodyFactory.make_refinery_body(true))
	return root


static func make_factory(team: int, built: bool) -> Node3D:
	var root := Node3D.new()
	var wall_mat: Material = _flat("concrete", Color(0.58, 0.58, 0.56), 0.9) if built else _blueprint_material(team, 0.36)
	var roof_mat: Material = _team_material(team) if built else _blueprint_material(team, 0.52)
	var lane_mat: Material = _flat("lane", Color(0.95, 0.78, 0.1), 0.7) if built else _translucent("lane_ghost", Color(0.95, 0.78, 0.1), 0.45)
	var term_mat: Material = _flat("terminal", Color(0.16, 0.85, 0.55), 0.4) if built else _blueprint_material(team, 0.55)
	var shadow: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if built else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_ex(root, _box("fac_wall_side", Vector3(0.5, 6.0, 14.0)), wall_mat, Vector3(-4.75, 3.0, 0.0), shadow)
	_add_ex(root, _box("fac_wall_side", Vector3(0.5, 6.0, 14.0)), wall_mat, Vector3(4.75, 3.0, 0.0), shadow)
	_add_ex(root, _box("fac_wall_back", Vector3(10.0, 6.0, 0.5)), wall_mat, Vector3(0.0, 3.0, 7.25), shadow)
	_add_ex(root, _box("fac_roof", Vector3(10.0, 0.5, 14.5)), roof_mat, Vector3(0.0, 6.25, 0.0), shadow)
	# Buy terminal console outside the front-left corner (clear of the tank spawn bay).
	_add_ex(root, _box("fac_term", Vector3(1.1, 1.5, 1.1)), term_mat, Vector3(-5.6, 0.75, -5.8), shadow)
	# Painted exit lane pointing out the open front (-Z).
	for side: int in [-1, 1]:
		_add_ex(root, _box("fac_stripe", Vector3(0.38, 0.04, 14.0)), lane_mat, Vector3(3.0 * side, 0.03, -12.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	for i: int in range(3):
		var z: float = -8.5 - i * 3.5
		for side: int in [-1, 1]:
			var mi := MeshInstance3D.new()
			mi.mesh = _box("fac_chev", Vector3(0.35, 0.04, 2.0))
			mi.material_override = lane_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.transform = Transform3D(Basis(Vector3.UP, side * deg_to_rad(40.0)), Vector3(0.65 * side, 0.035, z))
			root.add_child(mi)
	if built:
		root.add_child(BodyFactory.make_factory_body(true))
	return root


static func make_placement_ghost(kind: int) -> Node3D:
	var root := Node3D.new()
	var mat: Material = _ghost_material(true)
	if kind == BuildRules.Kind.REFINERY:
		_add_ex(root, _box("ghost_ref", Vector3(5.8, 3.6, 5.8)), mat, Vector3(0.0, 1.8, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	else:
		_add_ex(root, _box("fac_wall_side", Vector3(0.5, 6.0, 14.0)), mat, Vector3(-4.75, 3.0, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_ex(root, _box("fac_wall_side", Vector3(0.5, 6.0, 14.0)), mat, Vector3(4.75, 3.0, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_ex(root, _box("fac_wall_back", Vector3(10.0, 6.0, 0.5)), mat, Vector3(0.0, 3.0, 7.25), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_add_ex(root, _box("fac_roof", Vector3(10.0, 0.5, 14.5)), mat, Vector3(0.0, 6.25, 0.0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		# Exit lane arrow so the Commander immediately sees where tanks will roll out.
		_add_ex(root, _box("ghost_lane", Vector3(6.4, 0.08, 10.0)), mat, Vector3(0.0, 0.08, -12.25), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	return root


static func set_ghost_valid(ghost: Node3D, valid: bool) -> void:
	var mat: Material = _ghost_material(valid)
	for child: Node in ghost.get_children():
		var mi := child as MeshInstance3D
		if mi != null:
			mi.material_override = mat


static func make_waypoint() -> Node3D:
	var root := Node3D.new()
	var beam := MeshInstance3D.new()
	beam.mesh = _cylinder("beam", 0.35, 80.0)
	beam.material_override = _order_material("beam", 0.32, true)
	beam.position = Vector3(0.0, 40.0, 0.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	var wp_r: float = GameDefs.infantry().waypoint_reached_radius
	torus.inner_radius = wp_r - 0.35
	torus.outer_radius = wp_r
	ring.mesh = torus
	ring.material_override = _order_material("ring", 0.85, false)
	ring.position = Vector3(0.0, 0.15, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	return root


static func make_tag(font_size: int, through_walls: bool) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0012
	l.font_size = font_size
	l.outline_size = 10
	l.no_depth_test = through_walls
	return l


static func _add(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> void:
	_add_ex(parent, mesh, mat, pos, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


static func _add_ex(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, shadow: GeometryInstance3D.ShadowCastingSetting) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = shadow
	parent.add_child(mi)


static func _team_material(team: int) -> Material:
	return _flat("team%d" % team, Teams.color_of(team), 0.55)


static func _blueprint_material(team: int, alpha: float) -> Material:
	var key: String = "bp_%d_%d" % [team, roundi(alpha * 100.0)]
	return _translucent(key, Teams.color_of(team).lightened(0.2), alpha)


static func _ghost_material(valid: bool) -> Material:
	return _translucent("ghost_ok" if valid else "ghost_bad", GHOST_OK_COLOR if valid else GHOST_BAD_COLOR, 0.42)


static func _translucent(key: String, color: Color, alpha: float) -> Material:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(color, alpha)
		_materials[key] = m
	return _materials[key]


static func _flat(key: String, color: Color, roughness: float) -> Material:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = roughness
		_materials[key] = m
	return _materials[key]


static func _order_material(key: String, alpha: float, through_walls: bool) -> Material:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = through_walls
		m.albedo_color = Color(ORDER_COLOR, alpha)
		_materials[key] = m
	return _materials[key]


static func _box(key: String, size: Vector3) -> Mesh:
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = size
		_meshes[key] = m
	return _meshes[key]


static func _cylinder(key: String, radius: float, height: float) -> Mesh:
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = radius
		m.bottom_radius = radius
		m.height = height
		m.radial_segments = 12
		_meshes[key] = m
	return _meshes[key]


static func _capsule() -> Mesh:
	if not _meshes.has("capsule"):
		var m := CapsuleMesh.new()
		var inf: InfantryDef = GameDefs.infantry()
		m.radius = inf.capsule_radius
		m.height = inf.capsule_height
		_meshes["capsule"] = m
	return _meshes["capsule"]
