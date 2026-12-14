extends Node3D
## Model front is local -Z. Travel and aiming have separate pivots.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const BodyColliders = preload("res://core/body_colliders.gd")
const BodyVision = preload("res://core/body_vision.gd")
const Materials = preload("res://src/vesper/materials.gd")
const Casing = preload("res://src/geometry/armor_panel.gd")
const Shell = preload("res://src/geometry/loft_shell.gd")
const OpticMesh = preload("res://content/enemies/bosses/leviathan/scripts/kit/mesh_kit.gd")
const MaxwellEye = preload("res://content/enemies/bosses/leviathan/materials/maxwell_eye.tres")
const AETHEL_SHADER = preload("res://gfx/aethel_pbr.gdshader")
const WHEEL_RADIUS := 1.32
const AXLE_HEIGHT := WHEEL_RADIUS
const UPPER_LINK := 1.00
const LOWER_LINK := 1.04
const BRACE_MOUNT_HEIGHT := 2.02

var wheel_frame: Node3D
var wheel: Node3D
var turret: Node3D
var shot_origin: Marker3D
var intercept_origin: Marker3D
var is_attacking := false
var deployment := 0.0
var support_ground: Callable

var _shutters: Array[Node3D] = []
var _supports: Array[Dictionary] = []
var _charge: Node3D
var _launch_light: OmniLight3D
var _drive_plates: Array[Node3D] = []
var _wheel_lamps: Dictionary = {}
var _side_covers: Array[Node3D] = []
var _rear_covers: Array[Node3D] = []
var _side_trim: Array[Node3D] = []
var _optic_bezel: Node3D
var _turret_column: Node3D
var _armor: Material
var _edge: Material
var _inset: Material
var _accent: Material
var _ceramic: Material
var _chrome: Material
var _rubber_tread: Material
var _purple: StandardMaterial3D
var _cyan: StandardMaterial3D
var _red_eye: ShaderMaterial

static func _make_aethel(nm: String, coat: Color, edge_c: Color, met: float, rough: float, mode: float, wear := 0.28) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_name = nm
	m.shader = AETHEL_SHADER
	m.set_shader_parameter("coating", coat)
	m.set_shader_parameter("edge_tint", edge_c)
	m.set_shader_parameter("grime_tint", Color(0.08, 0.09, 0.11, 1.0))
	m.set_shader_parameter("metalness", met)
	m.set_shader_parameter("finish_roughness", rough)
	m.set_shader_parameter("surface_mode", mode)
	m.set_shader_parameter("edge_wear", wear)
	return m


func _ready() -> void:
	var _cooked_ws := TurnCookedAssets.instantiate_cooked_subtree(
		TurnCookedAssets.enemy_scene_path("wheel_sentry"),
		TurnCookedAssets.enemy_meta_path("wheel_sentry"), self)
	if bool(_cooked_ws.get("__ok__", false)):
		set_deployment(0.0)
		return
	_armor = _make_aethel("ws_titanium_slate", Color("363e48"), Color("c2cbd6"), 0.34, 0.58, 0.0, 0.48)
	_ceramic = _make_aethel("ws_ceramic_ash", Color("545e6b"), Color("9ea8b4"), 0.24, 0.56, 0.0, 0.34)
	_edge = _make_aethel("ws_cnc_steel", Color("646e7b"), Color("d2dae4"), 0.86, 0.28, 1.0, 0.40)
	_inset = _make_aethel("ws_gunmetal", Color("1b2027"), Color("7e8996"), 0.78, 0.40, 1.0, 0.38)
	_accent = _make_aethel("ws_bronze", Color("9e6e3c"), Color("d8ab78"), 0.86, 0.26, 1.0, 0.28)
	_chrome = _make_aethel("ws_chrome", Color("dce4ec"), Color("f5f9fd"), 0.98, 0.07, 3.0, 0.16)
	_rubber_tread = _make_aethel("ws_vulcanized_rubber", Color("0e1115"), Color("262c34"), 0.02, 0.93, 2.0, 0.10)
	_purple = (Materials.emissive(Color("2dd4bf"), 0.22) as StandardMaterial3D).duplicate()
	_cyan = (Materials.emissive(Color("38bdf8"), 0.26) as StandardMaterial3D).duplicate()
	_red_eye = MaxwellEye.duplicate() as ShaderMaterial
	_red_eye.set_shader_parameter("intensity", 2.45)
	_red_eye.set_shader_parameter("alert", 0.28)
	_build_wheel()
	_build_suspension()
	_build_turret()
	set_deployment(0.0)
	# 同一枢轴下的静态零件合并成单网格：动画枢轴全部保留，视觉不变。
	MeshKit.merge_child_meshes(self)
	# 轮子整体绕 RollingWheel 旋转，轮内除可击飞装甲板外都是刚体，可整树合并。
	MeshKit.merge_subtree_meshes(wheel, _drive_plates)


func set_deployment(amount: float) -> void:
	var pose := clampf(amount, 0.0, 1.0)
	deployment = pose
	var opening := smoothstep(0.27, 0.94, pose)
	for shutter in _shutters:
		var side: float = shutter.get_meta(&"side")
		shutter.position.x = side * (0.255 + 0.125 * opening)
		shutter.rotation.y = side * opening * 0.23
	for support in _supports:
		_place_support(support, smoothstep(0.0, 0.78, pose))
	_set_gun_elevation(turret.rotation.x)
	_charge.visible = false
	_launch_light.light_energy = 0.0
	_launch_light.light_color = Color("38bdf8")


func gun_height(pitch: float) -> float:
	return 3.04 - 0.12 * deployment + absf(sin(pitch)) * 0.60


func set_aim(yaw: float, pitch: float) -> void:
	turret.rotation = Vector3(pitch, yaw, 0.0)
	_set_gun_elevation(pitch)


func _set_gun_elevation(pitch: float) -> void:
	turret.position.y = gun_height(pitch)
	_turret_column.scale.y = (turret.position.y - _turret_column.position.y) / 0.6


func set_attack_charge(power: float, heavy: bool) -> void:
	_charge.visible = power > 0.0 and not heavy
	_charge.scale = Vector3.ONE * lerpf(0.38, 1.0, power)
	_launch_light.light_color = Color("ff5518") if heavy else Color("38bdf8")
	_launch_light.light_energy = power * (2.2 if heavy else 0.72)


func in_hit_window() -> bool:
	return false


func replay_nodes() -> Array:
	var nodes: Array = [self, wheel_frame, wheel, turret, _turret_column]
	for shutter in _shutters:
		nodes.append(shutter)
	for support: Dictionary in _supports:
		nodes.append_array([support["root"], support["arm"], support["rail"], support["shoe"]])
	return nodes


var _body_colliders: Dictionary = {}
var _body_vision: Dictionary = {}

## 多圆柱体受击判定件（requirement #2）：沿 wheel/turret/液压支撑关节
## 在关节局部空间拟合，并集完全包含机身网格顶点（verify_body_parts.gd 逐顶点验证）。
## 每帧只做局部→世界变换。蓄力弹(_charge)是 FX 不参与。
func body_colliders() -> Array:
	if _body_colliders.is_empty():
		_body_colliders = _build_body_colliders()
	return BodyColliders.world_parts(_body_colliders)["parts"]


func _body_anchors() -> Array:
	var anchors: Array = [self, wheel_frame, wheel, turret, _turret_column]
	anchors.append_array(_shutters)
	for support: Dictionary in _supports:
		for k in ["root", "arm", "rail", "shoe"]:
			if support.get(k) != null:
				anchors.append(support[k])
	return anchors


func _body_mesh_filter(mi: MeshInstance3D) -> bool:
	var n: Node = mi
	while n != null and n != self:
		if n == _charge or n.name == "SpaceThrusterPack" or bool(n.get_meta(&"vision_ignore", false)):      # 蓄力弹与推进器尾焰是 FX，不是机身
			return false
		n = n.get_parent()
	return true


func _build_body_colliders() -> Dictionary:
	return BodyColliders.build({
		"root": self,
		"anchors": _body_anchors(),
		"k_max": 3,
		"budget": 30,
		"mesh_filter": _body_mesh_filter,
	})


func _ensure_body_vision() -> Dictionary:
	if _body_vision.is_empty():
		_body_vision = BodyVision.build({
			"root": self,
			"anchors": _body_anchors(),
			"mesh_filter": _body_mesh_filter,
		})
	return _body_vision


func body_bounding_sphere() -> Dictionary:
	return BodyVision.bounding_sphere(_ensure_body_vision(), 0.02)


func body_in_view(camera: Camera3D) -> bool:
	return BodyVision.body_in_view(camera, _ensure_body_vision(), self)


func armor_to_release(part: String, point: Vector3) -> Array[Node3D]:
	var side := 0 if turret.to_local(point).x < 0.0 else 1
	var released: Array[Node3D] = []
	match part:
		"wheel":
			var plates := _drive_plates.duplicate()
			plates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
				return a.global_position.distance_squared_to(point) < b.global_position.distance_squared_to(point))
			released.assign(plates.slice(0, 2))
		"optic":
			released.append(_optic_bezel if turret.to_local(point).y > 0.22 else _shutters[side])
		"shoe_left", "shoe_right":
			var cover: Node3D = _supports[0 if part == "shoe_left" else 1]["cover"]
			released.append(cover)
		"turret":
			if turret.to_local(point).z > 0.50:
				released.append(_rear_covers[side])
			else:
				released.append_array([_side_covers[side], _side_trim[side]])
	return released


func set_defeat_power(time: float) -> void:
	var head_power := 1.0 - smoothstep(0.018, 0.16, time)
	var wheel_power := 1.0 - smoothstep(0.30, 0.62, time)
	_purple.emission_energy_multiplier = 0.58 * head_power
	_cyan.emission_energy_multiplier = 0.65 * head_power
	_red_eye.set_shader_parameter("intensity", float(MaxwellEye.get_shader_parameter("intensity")) * head_power)
	_red_eye.set_shader_parameter("alert", float(MaxwellEye.get_shader_parameter("alert")) * head_power)
	for lamp: StandardMaterial3D in _wheel_lamps:
		lamp.emission_energy_multiplier = _wheel_lamps[lamp] * wheel_power * (0.74 + 0.26 * cos(time * 64.0))


func fold_failed_support(side: float, amount: float) -> void:
	for support in _supports:
		if support["side"] == side:
			_place_support(support, amount)


func _build_wheel() -> void:
	wheel_frame = MeshKit.pivot(self, Vector3.ZERO, "WheelHeading")
	wheel = MeshKit.pivot(wheel_frame, Vector3.UP * AXLE_HEIGHT, "RollingWheel")
	_build_airless_tire()
	for side: float in [-1.0, 1.0]:
		_build_wheel_face(side)


func _build_airless_tire() -> void:
	var tire := MeshKit.pivot(wheel, Vector3.ZERO, "AirlessTire")
	var shoulder: Material = _inset
	# The open lattice carries the drive surface and its optical channels.
	# Continuous thick molded carbon-black rubber tire carcass + full sidewalls + 24-bolt Beadlock retaining flange!
	var shear_band: Array[Vector2] = [
		Vector2(-0.415, 1.035), Vector2(-0.448, 1.125), Vector2(-0.442, 1.245),
		Vector2(-0.365, 1.282), Vector2(-0.120, 1.292), Vector2(0.120, 1.292),
		Vector2(0.365, 1.282), Vector2(0.442, 1.245), Vector2(0.448, 1.125),
		Vector2(0.415, 1.035), Vector2(-0.415, 1.035),
	]
	MeshKit.add(tire, _wheel_shell(shear_band, 96), _rubber_tread)
	for bd_s: float in [-1.0, 1.0]:
		_ring(tire, Vector3.RIGHT * (bd_s * 0.432), 0.995, 1.058, _edge, Vector3(0, 0, 90))
		for bl_i in 24:
			var bla := TAU * float(bl_i) / 24.0
			_disk(tire, Vector3.RIGHT * (bd_s * 0.448) + _radial(bla, 1.026), 0.016, 0.024, _inset, Vector3(0, 0, 90), 6)
	const CELL_COUNT := 20
	var pitch := TAU / CELL_COUNT
	var cell_guide: Material = _accent
	for side: float in [-1.0, 1.0]:
		_build_tire_web(tire, side, CELL_COUNT, shoulder)
		var bead := Vector3.RIGHT * side
		_ring(tire, bead * 0.416, 1.064, 1.091, _inset, Vector3(0, 0, 90))
		_ring(tire, bead * 0.389, 1.256, 1.279, shoulder, Vector3(0, 0, 90))
		_ring(tire, bead * 0.225, 1.125, 1.174, _inset, Vector3(0, 0, 90))
		for i in CELL_COUNT:
			var angle := pitch * i
			if i % 5 != 4:
				_wheel_strip(tire, 0.254, side, 1.138, 1.163, angle - pitch * 0.32, pitch * 0.61, cell_guide)
	for i in CELL_COUNT:
		var cross_pin := _radial((float(i) + 0.5) * pitch, 1.149)
		_rod(tire, cross_pin - Vector3.RIGHT * 0.382, cross_pin + Vector3.RIGHT * 0.382, 0.026, _inset)
	_build_drive_surface(tire, shoulder)


func _build_tire_web(tire: Node3D, side: float, cells: int, shoulder: Material) -> void:
	# Vector2 stores the angle within a cell and the radius. The hexagonal opening has depth.
	var cell := PackedVector2Array([
		Vector2(-0.53, 1.149), Vector2(-0.35, 1.018), Vector2(0.34, 1.018),
		Vector2(0.53, 1.149), Vector2(0.30, 1.257), Vector2(-0.30, 1.257),
	])
	var vent := PackedVector2Array([
		Vector2(-0.35, 1.149), Vector2(-0.224, 1.091), Vector2(0.205, 1.091),
		Vector2(0.365, 1.149), Vector2(0.203, 1.217), Vector2(-0.184, 1.217),
	])
	var web := SurfaceTool.new()
	web.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pitch := TAU / cells
	var face := Vector3.RIGHT * side
	for index in cells:
		var angle := pitch * index
		var center := _radial(angle, 1.153)
		for i in cell.size():
			var next := (i + 1) % cell.size()
			var outer_a := _tire_web_point(cell[i], side, angle, pitch, 0.0)
			var outer_b := _tire_web_point(cell[next], side, angle, pitch, 0.0)
			var lip_a := _tire_web_point(vent[i], side, angle, pitch, 0.0)
			var lip_b := _tire_web_point(vent[next], side, angle, pitch, 0.0)
			var floor_a := _tire_web_point(vent[i].lerp(Vector2(0, 1.153), 0.13), side, angle, pitch, 0.075)
			var floor_b := _tire_web_point(vent[next].lerp(Vector2(0, 1.153), 0.13), side, angle, pitch, 0.075)
			Shell.tri(web, outer_a, outer_b, lip_b, face)
			Shell.tri(web, outer_a, lip_b, lip_a, face)
			var inward := (center - (lip_a + lip_b) * 0.5).slide(face).normalized()
			Shell.tri(walls, lip_a, lip_b, floor_b, inward)
			Shell.tri(walls, lip_a, floor_b, floor_a, inward)
	MeshKit.add(tire, web.commit(), shoulder)
	MeshKit.add(tire, walls.commit(), _inset)


func _tire_web_point(section: Vector2, side: float, angle: float, pitch: float, setback: float) -> Vector3:
	var width := lerpf(0.408, 0.437, inverse_lerp(1.018, 1.257, section.y)) - setback
	return Vector3.RIGHT * (width * side) + _radial(angle + section.x * pitch, section.y)


func _build_drive_surface(tire: Node3D, shoulder: Material) -> void:
	var ceramic: Material = _rubber_tread
	var outer_plate: Material = _rubber_tread
	var panel_insert: Material = _rubber_tread
	# Deep non-emissive vulcanized rubber drainage sipes (ZERO glowing cyan RGB tire tread!)
	_build_drive_channel(tire, 0.0, 1.268, 0.028, _rubber_tread)
	for side: float in [-1.0, 1.0]:
		_build_drive_channel(tire, side * 0.276, 1.260, 0.036, _rubber_tread)

	# The two strips of contact plates curve around the ring and leave the light channels recessed.
	var contact := PackedVector3Array([
		Vector3(0.042, 0.0, -0.193), Vector3(0.166, 0.0, -0.210),
		Vector3(0.246, -0.008, -0.128), Vector3(0.245, -0.008, 0.149),
		Vector3(0.185, 0.0, 0.205), Vector3(0.050, 0.0, 0.178),
		Vector3(0.031, 0.0, 0.055), Vector3(0.031, 0.0, -0.131),
	])
	var shoulder_plate := PackedVector3Array([
		Vector3(0.310, -0.014, -0.171), Vector3(0.380, -0.024, -0.194),
		Vector3(0.429, -0.056, -0.115), Vector3(0.429, -0.056, 0.133),
		Vector3(0.384, -0.026, 0.183), Vector3(0.308, -0.014, 0.145),
	])
	const PLATE_COUNT := 18
	var pitch := TAU / PLATE_COUNT
	var seat_radius := WHEEL_RADIUS - 0.025
	var ceramic_tab := MeshKit.slab(0.185, 0.072, 0.028, 0.006)
	var tab_light: Material = _rubber_tread
	for i in PLATE_COUNT:
		var angle := pitch * i
		for side: float in [-1.0, 1.0]:
			var offset := angle + side * pitch * 0.075
			var tag := "WheelTread%02d%s" % [i, "R" if side > 0.0 else "L"]
			var sector := MeshKit.pivot(tire, _radial(offset, seat_radius), tag)
			_drive_plates.append(sector)
			sector.rotation.x = offset
			Casing.panel(sector, _curved_drive_plate(contact, side, seat_radius), Vector3.UP,
				0.056, _rubber_tread, _rubber_tread)
			Casing.panel(sector, _curved_drive_plate(shoulder_plate, side, seat_radius), Vector3.UP,
				0.052, _rubber_tread, _rubber_tread)
			MeshKit.add(sector, ceramic_tab, tab_light, Vector3(side * 0.165, 0.022, 0.025), Vector3(0.0, side * 26.0, 0))


func _curved_drive_plate(outline: PackedVector3Array, side: float, radius: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for point in outline:
		var tangency := sqrt(radius * radius - point.z * point.z) - radius
		points.append(Vector3(point.x * side, point.y + tangency, point.z))
	return points


func _build_drive_channel(tire: Node3D, axial: float, radius: float, width: float, lamp: Material) -> void:
	var base: Array[Vector2] = [
		Vector2(axial - width * 0.96, radius - 0.013), Vector2(axial - width * 0.82, radius),
		Vector2(axial + width * 0.82, radius), Vector2(axial + width * 0.96, radius - 0.013),
	]
	MeshKit.add(tire, _wheel_shell(base, 96), _inset)
	var glass: Array[Vector2] = [
		Vector2(axial - width * 0.53, radius + 0.001), Vector2(axial - width * 0.42, radius + 0.005),
		Vector2(axial + width * 0.42, radius + 0.005), Vector2(axial + width * 0.53, radius + 0.001),
	]
	MeshKit.add(tire, _wheel_shell(glass, 96), lamp)


func _build_wheel_face(side: float) -> void:
	var axle := Vector3(0, 0, 90)
	var outward := Vector3.RIGHT * side
	var driver: Material = _edge
	var status: Material = _accent
	# Cross-drilled ventilated steel brake rotor disc inside wheel hub
	_ring(wheel, outward * 0.468, 0.42, 0.64, _edge, axle)
	for br_i in 12:
		var bra := TAU * float(br_i) / 12.0
		_disk(wheel, outward * 0.474 + _radial(bra, 0.53), 0.018, 0.02, _inset, axle, 8)
	var alloy: Material = _armor
	_disk(wheel, outward * 0.259, 0.839, 0.106, _inset, axle, 48)
	_ring(wheel, outward * 0.306, 0.768, 0.813, _inset, axle)
	var rim_profile: Array[Vector2] = [
		Vector2(-0.043, 0.843), Vector2(-0.046, 0.865), Vector2(-0.046, 1.014),
		Vector2(-0.026, 1.031), Vector2(0.026, 1.031), Vector2(0.044, 1.013),
		Vector2(0.044, 0.865), Vector2(0.021, 0.843), Vector2(-0.043, 0.843),
	]
	MeshKit.add(wheel, _wheel_shell(rim_profile, 72), alloy, outward * 0.385)
	_ring(wheel, outward * 0.440, 1.012, 1.043, _edge, axle)
	_ring(wheel, outward * 0.451, 1.048, 1.068, _inset, axle)

	# Each armoured sector leaves an exposed motor winding between its edges.
	var plate := PackedVector3Array([
		outward * 0.390 + Vector3(0, 0.27, -0.10),
		outward * 0.372 + Vector3(0, 0.43, -0.24),
		outward * 0.394 + Vector3(0, 0.70, -0.24),
		outward * 0.412 + Vector3(0, 0.889, -0.095),
		outward * 0.414 + Vector3(0, 0.905, 0.119),
		outward * 0.401 + Vector3(0, 0.805, 0.170),
		outward * 0.380 + Vector3(0, 0.476, 0.135),
		outward * 0.386 + Vector3(0, 0.290, 0.08),
	])
	for i in 6:
		var angle := TAU * float(i) / 6.0
		var sector := MeshKit.pivot(wheel, Vector3.ZERO)
		sector.rotation.x = angle
		Casing.panel(sector, plate, outward, 0.066, _ceramic if i % 3 == 0 else alloy, _edge, _inset, 0.41)
		var copper := _accent
		for winding in 4:
			var row := 0.574 + winding * 0.066
			_rod(sector, outward * 0.374 + Vector3(0, row, 0.172),
				outward * 0.374 + Vector3(0, row + 0.016, 0.310 + winding * 0.022),
				0.027, copper)
		for radius: float in [0.486, 0.768]:
			_disk(sector, outward * 0.432 + _radial(-0.08, radius),
				0.023, 0.027, _edge, axle, 6)
		_wheel_strip(sector, 0.433, side, 0.885, 0.972, -0.265, 0.535, _inset)
		_wheel_strip(sector, 0.439, side, 0.910, 0.943, -0.234, 0.440, driver)
		_wheel_strip(sector, 0.443, side, 0.960, 0.985, 0.29, 0.105, status if i % 3 == 0 else alloy)
		for angle_offset: float in [-0.30, 0.25]:
			_disk(sector, outward * 0.436 + _radial(angle_offset, 0.986),
				0.030, 0.045, _inset, axle, 6)
	_disk(wheel, outward * 0.350, 0.364, 0.179, _inset, axle, 12)
	_ring(wheel, outward * 0.446, 0.260, 0.290, _accent, axle)
	for i in 6:
		_wheel_strip(wheel, 0.461, side, 0.286, 0.302, i * TAU / 6.0 + 0.08, 0.36, driver)
	_disk(wheel, outward * 0.483, 0.224, 0.20, alloy, axle, 16)
	_disk(wheel, outward * 0.603, 0.119, 0.064, _inset, axle, 8)


func _wheel_strip(parent: Node3D, axial: float, side: float, inner: float, outer: float,
		start: float, sweep: float, mat: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outward := Vector3.RIGHT * side
	var base := outward * axial
	const SEGMENTS := 10
	for index in SEGMENTS:
		var angle := start + sweep * float(index) / SEGMENTS
		var next := start + sweep * float(index + 1) / SEGMENTS
		var a := base + _radial(angle, inner)
		var b := base + _radial(angle, outer)
		var c := base + _radial(next, outer)
		var d := base + _radial(next, inner)
		Shell.tri(surface, a, b, c, outward)
		Shell.tri(surface, a, c, d, outward)
	MeshKit.add(parent, surface.commit(), mat)


func _build_suspension() -> void:
	var frame := wheel_frame
	# Raised portal suspension crown (+16cm suspension travel clearance!) + curved military fender armor arch
	_plate(frame, Vector3(0, 2.68, 0.08), 1.34, 1.46, 0.26, _inset)
	_disk(frame, Vector3(0, 2.83, 0.075), 0.59, 0.22, _armor)
	_ring(frame, Vector3(0, 2.88, 0.075), 0.56, 0.61, _edge)
	for fd_i in 5:
		var f_ang := deg_to_rad(-34.0 + float(fd_i) * 17.0)
		var f_pos := Vector3(0, AXLE_HEIGHT + cos(f_ang) * 1.44, sin(f_ang) * 1.44)
		MeshKit.add(frame, MeshKit.slab(0.96, 0.44, 0.048, 0.012), _armor if fd_i != 2 else _ceramic,
			f_pos, Vector3(rad_to_deg(f_ang), 0, 0))
	for side: float in [-1.0, 1.0]:
		var name_suffix := "R" if side > 0 else "L"
		var axle := Vector3(side * 0.64, AXLE_HEIGHT, 0)
		var mount := Vector3(side * 0.655, 2.66, 0.13)
		# Heavy portal dual-wishbone fork struts + twin-piston hydraulic brake caliper + external nitrogen shock reservoir
		_link(frame, axle + Vector3(0, 0, -0.14), mount + Vector3(0, 0, -0.16), 0.22, 0.16, _armor)
		_link(frame, axle + Vector3(0, 0, 0.14), mount + Vector3(0, 0, 0.16), 0.22, 0.16, _inset)
		_plate(frame, Vector3(side * 0.505, AXLE_HEIGHT + 0.46, -0.26), 0.16, 0.28, 0.22, _accent, 0.025)
		_disk(frame, Vector3(side * 0.68, 2.34, -0.18), 0.076, 0.28, _accent, Vector3(16, 0, 0), 14)
		var out := Vector3.RIGHT * side
		_disk(frame, axle, 0.28, 0.14, _inset, Vector3(0, 0, 90), 10)
		_disk(frame, axle + out * 0.083, 0.19, 0.085, _armor, Vector3(0, 0, 90), 10)
		_ring(frame, axle + out * 0.131, 0.105, 0.135, _edge, Vector3(0, 0, 90))
		_disk(frame, axle + out * 0.14, 0.075, 0.03, _inset, Vector3(0, 0, 90), 6)
		var sh_p0 := Vector3(side * 0.702, 1.46, -0.20)
		var sh_p1 := Vector3(side * 0.692, 2.60, 0.14)
		var sh_mid := sh_p0.lerp(sh_p1, 0.54)
		_rod(frame, sh_p0, sh_mid, 0.076, _inset)
		_rod(frame, sh_p0.lerp(sh_p1, 0.48), sh_p1, 0.044, _chrome)
		_disk(frame, sh_p0.lerp(sh_p1, 0.48), 0.096, 0.036, _edge, Vector3(17, 0, 0), 20)
		_disk(frame, sh_p0.lerp(sh_p1, 0.92), 0.096, 0.036, _edge, Vector3(17, 0, 0), 20)
		for sp_i in 8:
			var sp_t := float(sp_i) / 7.0
			var sp_p := sh_p0.lerp(sh_p1, lerpf(0.50, 0.90, sp_t))
			_ring(frame, sp_p, 0.056, 0.082, _accent, Vector3(17, 0, 0))
		_side_panel(frame, side, [
			Vector3(0.62, 1.50, -0.22), Vector3(0.69, 1.64, -0.40),
			Vector3(0.72, 2.29, -0.36), Vector3(0.67, 2.58, -0.02),
			Vector3(0.67, 2.42, 0.66), Vector3(0.72, 2.14, 0.72),
			Vector3(0.69, 1.98, 0.29), Vector3(0.63, 1.67, 0.23),
		], 0.15, _armor, _armor)
		var vent := MeshKit.slab(0.12, 0.052, 0.022, 0.007)
		for i in 4:
			MeshKit.add(frame, vent, _inset, Vector3(side * 0.786, 2.23 - i * 0.080, 0.10),
				Vector3(-24, 0, 90))
		_link(frame, Vector3(side * 0.778, 2.28, -0.26), Vector3(side * 0.764, 2.36, -0.19),
			0.022, 0.022, _accent)
		_build_support(side, name_suffix)


func _build_support(side: float, suffix: String) -> void:
	var root := MeshKit.pivot(wheel_frame, Vector3(side * 0.69, BRACE_MOUNT_HEIGHT, 0.38), "BraceMount" + suffix)
	var arm := MeshKit.pivot(root, Vector3.ZERO, "BraceArm")
	var rail := MeshKit.pivot(root, Vector3.ZERO, "BraceRail")
	var shoe := MeshKit.pivot(root, Vector3.ZERO, "BraceShoe")
	var shoe_cover := MeshKit.pivot(shoe, Vector3(0, -0.115, -0.06), "BraceShoeArmor")
	_disk(root, Vector3(side * 0.03, 0, 0), 0.148, 0.165, _inset, Vector3(0, 0, 90), 12)
	_disk(root, Vector3(side * 0.128, 0, 0), 0.105, 0.067, _edge, Vector3(0, 0, 90), 8)
	# Upper open-truss armored boom + hydraulic lock actuator + bolted clevis knee joint
	for tr_z: float in [-0.105, 0.105]:
		_link(arm, Vector3(0, 0.06, tr_z), Vector3(0, UPPER_LINK - 0.06, tr_z), 0.145, 0.082, _inset)
	for br_i in 3:
		var by := 0.22 + float(br_i) * 0.26
		_plate(arm, Vector3(0, by, 0), 0.165, 0.24, 0.055, _edge, 0.012)
	# Triangular perforated structural gusset web & knee-lock clevis linkage
	_side_panel(arm, side, [
		Vector3(0.08, 0.08, -0.14), Vector3(0.08, 0.44, -0.24),
		Vector3(0.08, 0.88, -0.14), Vector3(0.08, 0.90, 0.12),
		Vector3(0.08, 0.10, 0.12),
	], 0.045, _inset, _edge, 0.45)
	_plate(arm, Vector3(side * 0.095, UPPER_LINK * 0.48, 0), 0.095, 0.26, UPPER_LINK * 0.72, _armor, 0.024)
	_rod(arm, Vector3(0, 0.12, -0.185), Vector3(0, 0.64, -0.185), 0.068, _inset)
	_rod(arm, Vector3(0, 0.58, -0.185), Vector3(0, 0.95, -0.185), 0.042, _chrome)
	_disk(arm, Vector3(0, 0.62, -0.185), 0.078, 0.055, _accent)
	_disk(arm, Vector3(0, UPPER_LINK, 0), 0.155, 0.33, _inset, Vector3(0, 0, 90), 24)
	_disk(arm, Vector3(side * 0.182, UPPER_LINK, 0), 0.102, 0.056, _edge, Vector3(0, 0, 90), 20)
	# Lower telescoping heavy hydraulic cylinder barrel + exposed mirror-chrome piston shaft + guide rails
	_rod(rail, Vector3(0, 0.04, 0), Vector3(0, LOWER_LINK * 0.58, 0), 0.118, _inset)
	_disk(rail, Vector3(0, LOWER_LINK * 0.58, 0), 0.132, 0.075, _accent)
	_rod(rail, Vector3(0, LOWER_LINK * 0.54, 0), Vector3(0, LOWER_LINK, 0), 0.076, _chrome)
	for gr_s: float in [-1.0, 1.0]:
		_rod(rail, Vector3(gr_s * 0.105, 0.08, gr_s * 0.045), Vector3(gr_s * 0.105, LOWER_LINK * 0.92, gr_s * 0.045), 0.028, _edge)
	# Articulated multi-claw artillery ground-anchor spade foot!
	_disk(shoe, Vector3.ZERO, 0.120, 0.24, _inset, Vector3(0, 0, 90), 24)
	_plate(shoe_cover, Vector3(0, 0.02, 0.02), 0.48, 0.52, 0.145, _armor, 0.032)
	for cl_x: float in [-0.155, 0.0, 0.155]:
		MeshKit.add(shoe_cover, MeshKit.slab(0.092, 0.28, 0.068, 0.012), _edge,
			Vector3(cl_x, -0.055, -0.26), Vector3(24, 0, 0))
		MeshKit.add(shoe_cover, MeshKit.slab(0.086, 0.22, 0.064, 0.012), _edge,
			Vector3(cl_x, -0.055, 0.28), Vector3(-22, 0, 0))
		_plate(shoe, Vector3(cl_x, -0.180, -0.08), 0.112, 0.58, 0.048, _rubber_tread)
	_supports.append({"root": root, "arm": arm, "rail": rail, "shoe": shoe, "cover": shoe_cover, "side": side})


func _place_support(support: Dictionary, amount: float) -> void:
	var side: float = support["side"]
	var arm: Node3D = support["arm"]
	var rail: Node3D = support["rail"]
	var shoe: Node3D = support["shoe"]
	var closed := Vector3(side * 0.219, -0.12, 0.70)
	var open := Vector3(side * 0.786, -1.82, 0.17)
	var mount: Node3D = support["root"]
	mount.position.y = BRACE_MOUNT_HEIGHT
	if support_ground.is_valid():
		var world := mount.to_global(open)
		var floor_y: float = support_ground.call(world, global_position.y + 0.44)
		var height := clampf(floor_y - global_position.y, -0.34, 0.34)
		var extension := minf(0.0, height) * 0.94
		mount.position.y += extension * amount
		open.y += height - extension
	var end := closed.lerp(open, amount)
	var span := end.length()
	var axis := end / span
	# The two links keep their lengths from the tucked pose to floor contact.
	var along := (UPPER_LINK ** 2 - LOWER_LINK ** 2 + span ** 2) / (2.0 * span)
	var pole := Vector3(side * 0.57, -1, 0.12).slide(axis).normalized()
	var knee := axis * along + pole * sqrt(maxf(0.0, UPPER_LINK ** 2 - along ** 2))
	arm.basis = _brace_basis(knee)
	rail.position = knee
	rail.basis = _brace_basis(end - knee)
	shoe.position = end
	shoe.rotation_degrees = Vector3(lerpf(-65.0, 0.0, amount), side * -13.0 * amount, 0)


func _build_turret() -> void:
	_turret_column = MeshKit.pivot(self, Vector3(0, 2.74, 0), "AimingLift")
	_disk(_turret_column, Vector3(0, 0.28, 0), 0.33, 0.62, _inset)
	_disk(_turret_column, Vector3(0, 0.54, 0), 0.39, 0.10, _edge)
	turret = MeshKit.pivot(self, Vector3(0, 3.04, 0), "AimingRing")
	var hull := turret
	_plate(hull, Vector3(0, 0.035, -0.16), 1.33, 2.03, 0.35, _inset, 0.072)
	_plate(hull, Vector3(0, 0.24, -0.25), 1.35, 1.73, 0.425, _inset, 0.081)
	_plate(hull, Vector3(0, 0.37, 0.38), 1.32, 1.22, 0.53, _armor, 0.091)
	# The low rear casing overhangs the tire, counterbalancing the optical pod.
	Casing.panel(hull, PackedVector3Array([
		Vector3(-0.63, 0.59, -0.52), Vector3(-0.42, 0.61, -0.96), Vector3(0.42, 0.61, -0.96),
		Vector3(0.63, 0.59, -0.52), Vector3(0.65, 0.58, 0.12), Vector3(0.61, 0.50, 0.90),
		Vector3(0.38, 0.44, 1.14), Vector3(-0.38, 0.44, 1.14), Vector3(-0.61, 0.50, 0.90),
		Vector3(-0.65, 0.58, 0.12),
	]), Vector3.UP, 0.15, _armor, _edge, _inset, 0.48)
	# Flush armored radiator louver deck + folded tactical comms blade (zero floating white roof sheet!)
	_plate(hull, Vector3(0, 0.615, 0.34), 0.62, 0.74, 0.064, _inset, 0.018)
	for i in 7:
		_plate(hull, Vector3(0, 0.648, 0.12 + 0.074 * i), 0.48, 0.030, 0.024,
			_edge if i == 0 or i == 6 else _armor)
	# 48-segment machined rear turbine exhaust nozzle & bronze heat-exchanger hub (eliminates 6-sided hexes & clashing cyan ring!)
	_disk(hull, Vector3(0, 0.315, 1.025), 0.335, 0.22, _inset, Vector3(90, 0, 0), 32)
	_ring(hull, Vector3(0, 0.315, 1.145), 0.225, 0.305, _edge, Vector3(90, 0, 0))
	_disk(hull, Vector3(0, 0.315, 1.165), 0.215, 0.045, _inset, Vector3(90, 0, 0), 28)
	_ring(hull, Vector3(0, 0.315, 1.192), 0.128, 0.172, _accent, Vector3(90, 0, 0))
	_disk(hull, Vector3(0, 0.315, 1.198), 0.105, 0.048, _inset, Vector3(90, 0, 0), 24)
	for side: float in [-1.0, 1.0]:
		_build_body_side(hull, side)
	_build_face(hull)


func _build_body_side(hull: Node3D, side: float) -> void:
	var outer := Vector3.RIGHT * side
	var suffix := "R" if side > 0.0 else "L"
	var side_cover := MeshKit.pivot(hull, Vector3.ZERO, "TurretSideArmor" + suffix)
	var rear_cover := MeshKit.pivot(hull, Vector3.ZERO, "TurretRearArmor" + suffix)
	var trim_origin := Vector3(side * 0.61, 0.475, -0.56)
	var side_trim := MeshKit.pivot(hull, trim_origin, "TurretSideTrim" + suffix)
	_side_covers.append(side_cover)
	_rear_covers.append(rear_cover)
	_side_trim.append(side_trim)
	_side_panel(side_cover, side, [
		Vector3(0.54, 0.53, -0.67), Vector3(0.64, 0.54, -0.28),
		Vector3(0.79, 0.48, 0.14), Vector3(0.74, 0.22, 0.50),
		Vector3(0.69, 0.10, 0.13), Vector3(0.59, 0.11, -0.57), Vector3(0.48, 0.30, -0.90),
	], 0.128, _armor, _armor, 0.40)
	_side_panel(rear_cover, side, [
		Vector3(0.69, 0.49, 0.37), Vector3(0.65, 0.49, 0.79), Vector3(0.54, 0.36, 1.04),
		Vector3(0.54, 0.17, 1.02), Vector3(0.70, 0.12, 0.77), Vector3(0.77, 0.19, 0.51),
	], 0.09, _inset, _accent)
	var port := Vector3(side * 0.725, 0.327, 0.727)
	_disk(hull, port, 0.123, 0.079, _inset, Vector3(0, 0, 90), 10)
	_ring(hull, port + outer * 0.054, 0.066, 0.085, _edge, Vector3(0, 0, 90))
	_disk(hull, port + outer * 0.065, 0.041, 0.02, _accent, Vector3(0, 0, 90), 18)
	for i in 4:
		var rib := Vector3(side * (0.682 + i * 0.015), 0.18 + i * 0.060, -0.178)
		_rod(hull, rib - Vector3.BACK * 0.28, rib + Vector3.BACK * 0.32, 0.024,
			_accent if i == 0 else _inset)
	_link(side_trim, Vector3(side * 0.566, 0.475, -0.70) - trim_origin,
		Vector3(side * 0.655, 0.474, -0.42) - trim_origin,
		0.034, 0.038, _accent)
	var heel := Vector3(side * 0.42, 0.10, 1.10)
	_rod(hull, heel, heel + Vector3(side * 0.17, 0.035, -0.29), 0.035, _accent)
	_disk(hull, heel + Vector3(side * 0.14, 0.027, -0.24), 0.054, 0.060, _inset,
		Vector3(70, 0, -13 * side), 8)
	for mark: Vector3 in [Vector3(0.596, 0.40, -0.65), Vector3(0.730, 0.40, 0.43), Vector3(0.641, 0.27, 0.97)]:
		_disk(hull, Vector3(side * mark.x, mark.y, mark.z), 0.034, 0.06, _edge, Vector3(0, 0, 90), 6)


func _build_red_eye(hull: Node3D) -> void:
	# Compact Military CROWS Armored Fire-Control Doghouse + Recessed Multi-Element Laser Sight (-26% radius, zero cartoon cyclops eye!)
	var eye := Vector3(-0.06, 0.405, -1.075)
	var front_axis := Vector3(90, 0, 0)
	_plate(hull, eye + Vector3(0.06, 0.01, 0.06), 0.72, 0.36, 0.36, _armor, 0.032)
	_plate(hull, eye + Vector3(0.06, 0.18, -0.04), 0.74, 0.42, 0.055, _edge, 0.014)
	_disk(hull, eye, 0.245, 0.24, _inset, front_axis, 32)
	_optic_bezel = MeshKit.pivot(hull, eye + Vector3.FORWARD * 0.165, "OpticBezel")
	_ring(_optic_bezel, Vector3.ZERO, 0.168, 0.214, _edge, front_axis)
	_ring(_optic_bezel, Vector3.FORWARD * 0.036, 0.154, 0.180, _inset, front_axis)
	for i in 8:
		var angle := TAU * (float(i) + 0.5) / 8.0
		_disk(_optic_bezel, Vector3(cos(angle) * 0.192, sin(angle) * 0.192, -0.020),
			0.012, 0.014, _inset, front_axis, 6)
	var scanner := MeshKit.pivot(hull, eye + Vector3.FORWARD * 0.205, "MaxwellEye")
	_disk(scanner, Vector3.BACK * 0.036, 0.168, 0.080, _inset, front_axis, 32)
	for ir_i in 8:
		var ia := TAU * float(ir_i) / 8.0
		MeshKit.add(scanner, MeshKit.slab(0.064, 0.006, 0.034, 0.002), _inset,
			Vector3(cos(ia) * 0.125, sin(ia) * 0.125, -0.014), Vector3(0, 12.0, rad_to_deg(ia) - 60.0))
	MeshKit.add(scanner, OpticMesh.dome(0.152, 0.032, 48, 12), _red_eye, Vector3(0, 0, 0.010), -front_axis)
	var ws_glass := StandardMaterial3D.new()
	ws_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ws_glass.albedo_color = Color(0.03, 0.05, 0.08, 0.16)
	ws_glass.metallic = 0.15
	ws_glass.roughness = 0.03
	ws_glass.clearcoat_enabled = true
	ws_glass.clearcoat = 0.98
	var ws_gmi := MeshKit.add(scanner, OpticMesh.dome(0.162, 0.048, 44, 12), ws_glass, Vector3(0, 0, -0.010), -front_axis)
	ws_gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Coaxial auxiliary FLIR sub-lens inside the right half of the armored CROWS doghouse
	var aux_p := eye + Vector3(0.245, 0.015, -0.145)
	_ring(hull, aux_p, 0.056, 0.082, _edge, front_axis)
	_ring(hull, aux_p + Vector3.FORWARD * 0.018, 0.044, 0.060, _accent, front_axis)
	MeshKit.add(hull, OpticMesh.dome(0.048, 0.016, 28, 8), ws_glass, aux_p + Vector3.FORWARD * 0.016, -front_axis)


func _build_face(hull: Node3D) -> void:
	var front_axis := Vector3(90, 0, 0)
	_build_red_eye(hull)
	# Flush sloped forward glacis brow cap (integrated seamlessly into roof armor — zero floating white sheet!)
	_plate(hull, Vector3(0, 0.585, -0.92), 0.92, 0.42, 0.085, _armor, 0.024)
	for side: float in [-1.0, 1.0]:
		_side_panel(hull, side, [
			Vector3(0.22, 0.651, -1.153), Vector3(0.41, 0.690, -1.102),
			Vector3(0.51, 0.552, -0.930), Vector3(0.460, 0.357, -1.048),
			Vector3(0.327, 0.43, -1.127),
		], 0.066, _inset, _armor, 0.51)
	var chamber := MeshKit.pivot(hull, Vector3(0, -0.024, -1.11), "LaunchChamber")
	_plate(chamber, Vector3(0, -0.046, 0.095), 0.584, 0.515, 0.386, _inset, 0.047)
	_disk(chamber, Vector3(0, -0.032, -0.04), 0.195, 0.48, _armor, Vector3(0, 0, 90), 32)
	_plate(chamber, Vector3(0, -0.215, -0.07), 0.68, 0.54, 0.142, _inset, 0.031)
	for side: float in [-1.0, 1.0]:
		# Heavy Air-Cooled 30mm Twin Autocannons: perforated cooling shrouds + cylindrical fluted muzzle brakes + underside ammo drum pods + trunnion bearings!
		var bx := side * 0.128
		_disk(chamber, Vector3(side * 0.265, -0.025, -0.04), 0.115, 0.095, _inset, Vector3(0, 0, 90), 28)
		_disk(chamber, Vector3(side * 0.315, -0.025, -0.04), 0.072, 0.045, _edge, Vector3(0, 0, 90), 24)
		# Underside cylindrical drum magazine & feed chute
		_disk(chamber, Vector3(side * 0.195, -0.195, 0.02), 0.135, 0.28, _armor, front_axis, 28)
		_ring(chamber, Vector3(side * 0.195, -0.195, -0.11), 0.085, 0.138, _inset, front_axis)
		# Perforated cylindrical cooling jacket + cooling vent slots + pneumatic recoil piston
		_rod(chamber, Vector3(bx, -0.032, 0.08), Vector3(bx, -0.032, -0.60), 0.068, _inset)
		for sh_i in 6:
			var sz_p := -0.12 - float(sh_i) * 0.076
			_ring(chamber, Vector3(bx, -0.032, sz_p), 0.056, 0.074, _armor if sh_i % 2 == 0 else _edge, front_axis)
		_rod(chamber, Vector3(bx, -0.032, -0.58), Vector3(bx, -0.032, -0.92), 0.038, _edge)
		_rod(chamber, Vector3(bx, 0.048, 0.04), Vector3(bx, 0.048, -0.44), 0.022, _chrome)
		_disk(chamber, Vector3(bx, 0.048, -0.18), 0.034, 0.06, _accent, front_axis, 20)
		# Flexible ribbed steel 30mm ammunition feed chute linking drum magazine to breech!
		for fc_i in 5:
			var fc_t := float(fc_i) / 4.0
			var fc_p := Vector3(side * 0.225, -0.175, -0.02).lerp(Vector3(bx + side * 0.035, -0.038, -0.06), fc_t)
			_plate(chamber, fc_p + Vector3(side * 0.025 * sin(fc_t * PI), 0, 0), 0.062, 0.078, 0.024, _edge if fc_i % 2 == 0 else _inset, 0.004)
		# Multi-port cylindrical artillery muzzle brake + true recessed hollow pitch-black bore!
		_disk(chamber, Vector3(bx, -0.032, -0.89), 0.056, 0.145, _inset, front_axis, 28)
		for mb_i in 3:
			_ring(chamber, Vector3(bx, -0.032, -0.835 - float(mb_i) * 0.046), 0.044, 0.062, _edge, front_axis)
		_ring(chamber, Vector3(bx, -0.032, -0.962), 0.028, 0.048, _edge, front_axis)
		var bore_mat := StandardMaterial3D.new()
		bore_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bore_mat.albedo_color = Color(0.004, 0.005, 0.007)
		_disk(chamber, Vector3(bx, -0.032, -0.960), 0.028, 0.016, bore_mat, front_axis, 24)
		var shutter := MeshKit.pivot(chamber, Vector3(side * 0.235, 0, -0.180), "LaunchShutter")
		shutter.set_meta(&"side", side)
		_shutters.append(shutter)
		Casing.panel(shutter, PackedVector3Array([
			Vector3(side * -0.045, 0.145, 0.012), Vector3(side * 0.095, 0.135, 0.038),
			Vector3(side * 0.135, 0.058, 0.052), Vector3(side * 0.122, -0.125, 0.054),
			Vector3(side * 0.058, -0.175, 0.032), Vector3(side * -0.042, -0.152, 0.012),
		]), Vector3(side * 0.45, 0.0, -0.89).normalized(), 0.072, _armor, _edge)
	# Twin-barrel machined front trunnion tie-bar yoke
	_plate(chamber, Vector3(0.0, -0.032, -0.46), 0.34, 0.065, 0.088, _edge, 0.014)
	# Secondary Coaxial Laser Rangefinder / FLIR Sub-Sight Pod (dark coated sapphire glass lens, ZERO solid cyan ring!)
	var side_emitter := Vector3(0.475, 0.174, -1.017)
	_disk(hull, side_emitter, 0.114, 0.28, _inset, front_axis, 24)
	_ring(hull, side_emitter + Vector3.FORWARD * 0.165, 0.074, 0.104, _edge, front_axis)
	_ring(hull, side_emitter + Vector3.FORWARD * 0.188, 0.062, 0.078, _accent, front_axis)
	var sub_lens_mat := StandardMaterial3D.new()
	sub_lens_mat.albedo_color = Color(0.012, 0.028, 0.036)
	sub_lens_mat.metallic = 0.25
	sub_lens_mat.roughness = 0.04
	sub_lens_mat.clearcoat_enabled = true
	sub_lens_mat.clearcoat = 0.98
	MeshKit.add(hull, OpticMesh.dome(0.064, 0.020, 32, 10), sub_lens_mat, side_emitter + Vector3.FORWARD * 0.185, -front_axis)
	intercept_origin = Marker3D.new()
	intercept_origin.name = "InterceptMuzzle"
	intercept_origin.position = side_emitter + Vector3.FORWARD * 0.22
	hull.add_child(intercept_origin)
	shot_origin = Marker3D.new()
	shot_origin.name = "PrimaryMuzzle"
	shot_origin.position = Vector3(0, -0.068, -1.47)
	hull.add_child(shot_origin)
	_charge = MeshKit.pivot(shot_origin, Vector3(0, 0, 0.04), "LoadedBolt")
	MeshKit.add(_charge, MeshKit.gem(0.085, 3, 5), Materials.emissive(Color("ff6b00"), 4.2),
		Vector3.FORWARD * 0.333, Vector3(90, 0, 0), Vector3(0.65, 1.85, 0.65))
	_rod(_charge, Vector3(0, 0, -0.315), Vector3(0, 0, 0.09), 0.033, _purple)
	_launch_light = OmniLight3D.new()
	_launch_light.position = Vector3.FORWARD * 0.27
	_launch_light.light_color = Color("b17efa")
	_launch_light.omni_range = 1.2
	shot_origin.add_child(_launch_light)


func _side_panel(parent: Node3D, side: float, outline: Array[Vector3], thickness: float,
		face: Material, inlay: Material, margin := 0.45) -> void:
	var points := PackedVector3Array()
	for point in outline:
		points.append(Vector3(side * point.x, point.y, point.z))
	Casing.panel(parent, points, Vector3.RIGHT * side, thickness, face, _edge, inlay, margin)


func _plate(parent: Node3D, at: Vector3, width: float, depth: float, height: float,
		mat: Material, bevel := 0.018) -> void:
	MeshKit.add(parent, MeshKit.slab(width, depth, height, bevel), mat, at)


func _disk(parent: Node3D, at: Vector3, radius: float, depth: float, mat: Material,
		rotation := Vector3.ZERO, sides := 48) -> void:
	if sides >= 10:
		var cyl := CylinderMesh.new()
		cyl.top_radius = radius * 0.96
		cyl.bottom_radius = radius
		cyl.height = depth
		cyl.radial_segments = maxi(sides * 2, 36)
		cyl.rings = 1
		MeshKit.add(parent, cyl, mat, at, rotation)
	else:
		MeshKit.add(parent, MeshKit.prism(sides, radius, radius * 0.94, depth), mat, at, rotation)


func _ring(parent: Node3D, at: Vector3, inner: float, outer: float, mat: Material,
		rotation := Vector3.ZERO) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 56
	mesh.ring_segments = 16
	MeshKit.add(parent, mesh, mat, at, rotation)


func _link(parent: Node3D, start: Vector3, end: Vector3, width: float, depth: float, mat: Material) -> void:
	var delta := end - start
	var part := MeshKit.add(parent, MeshKit.slab(width, depth, delta.length() + 0.035, 0.028),
		mat, (start + end) * 0.5)
	part.basis = _length_basis(delta)


func _rod(parent: Node3D, start: Vector3, end: Vector3, radius: float, mat: Material) -> void:
	var delta := end - start
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = delta.length()
	cyl.radial_segments = 32
	cyl.rings = 1
	var part := MeshKit.add(parent, cyl, mat, (start + end) * 0.5)
	part.basis = _length_basis(delta)


func _length_basis(delta: Vector3) -> Basis:
	var y := delta.normalized()
	var reference := Vector3.BACK if absf(y.z) < 0.90 else Vector3.UP
	var z := reference.slide(y).normalized()
	return Basis(y.cross(z), y, z)


func _brace_basis(delta: Vector3) -> Basis:
	var y := delta.normalized()
	var x := Vector3.RIGHT.slide(y).normalized()
	return Basis(x, y, x.cross(y))


func _radial(angle: float, radius: float) -> Vector3:
	return Vector3(0, cos(angle) * radius, sin(angle) * radius)


func _wheel_shell(profile: Array[Vector2], steps: int) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var p := profile[i]
		var q := profile[i + 1]
		var p_tangent := q - profile[maxi(0, i - 1)]
		var q_tangent := profile[mini(i + 2, profile.size() - 1)] - p
		var pn := Vector2(-p_tangent.y, p_tangent.x).normalized()
		var qn := Vector2(-q_tangent.y, q_tangent.x).normalized()
		for j in steps:
			var a := TAU * float(j) / float(steps)
			var b := TAU * float(j + 1) / float(steps)
			var p0 := Vector3(p.x, 0, 0) + _radial(a, p.y)
			var p1 := Vector3(p.x, 0, 0) + _radial(b, p.y)
			var q0 := Vector3(q.x, 0, 0) + _radial(a, q.y)
			var q1 := Vector3(q.x, 0, 0) + _radial(b, q.y)
			var np0 := Vector3(pn.x, 0, 0) + _radial(a, pn.y)
			var np1 := Vector3(pn.x, 0, 0) + _radial(b, pn.y)
			var nq0 := Vector3(qn.x, 0, 0) + _radial(a, qn.y)
			var nq1 := Vector3(qn.x, 0, 0) + _radial(b, qn.y)
			Shell.soft_tri(surface, p0, p1, q1, np0, np1, nq1)
			Shell.soft_tri(surface, p0, q1, q0, np0, nq1, nq0)
	return surface.commit()
