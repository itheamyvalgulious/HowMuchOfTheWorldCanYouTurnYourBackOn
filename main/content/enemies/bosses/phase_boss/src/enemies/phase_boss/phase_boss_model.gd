extends Node3D
## Phase Boss (折相) — Unified Aethel Hard-Surface Military Overhaul (v1).
## Shot-peened military titanium-slate, cold ceramic-ash tactical ID plates,
## phosphate gunmetal chassis, twin chrome hydraulic cylinders, tungsten hydraulic shear mandibles,
## and Boss-tier Triple-Optic Maxwell's Eye Fire-Control Array.

const Kit = preload("res://scripts/mech/mesh_kit.gd")
const Palette = preload("res://scripts/mech/materials.gd")
const Loft = preload("res://src/geometry/loft_shell.gd")
const Armor = preload("res://src/geometry/armor_panel.gd")
const Cannon = preload("res://src/enemies/phase_boss/phase_boss_cannon.gd")
const OpticMesh = preload("res://content/enemies/bosses/leviathan/scripts/kit/mesh_kit.gd")
const MaxwellEye = preload("res://content/enemies/bosses/leviathan/materials/maxwell_eye.tres")
const AETHEL_SHADER = preload("res://shaders/aethel_pbr.gdshader")

enum LightZone { TAIL_TIP, TAIL_ROOT, HIPS, BACK, REAR_RIBS, FRONT_RIBS, SHOULDERS, EYES }

var chest: Node3D
var pelvis: Node3D
var neck: Node3D
var head: Node3D
var jaw: Node3D
var cannon: Cannon
var legs: Array[Dictionary] = []
var tail: Array[Node3D] = []
var tail_fin: Node3D
var emitters: Array[Node3D] = []
var _actuators: Array[Dictionary] = []
var _plate: Material
var _cut: Material
var _dark: Material
var _steel: Material
var _copper: Material
var _joint: Material
var _glass: Material
var _ceramic: Material
var _chrome: Material
var _tungsten: Material
var _motion_lamps: Array[StandardMaterial3D] = []
var _amber: StandardMaterial3D
var _charge_lights: Array[StandardMaterial3D] = []
var _red_eye := MaxwellEye.duplicate() as ShaderMaterial


static func _make_aethel_mat(mat_name: String, coat: Color, edge_c: Color, met: float,
		rough: float, mode: float, wear := 0.28, nrm := 0.22, clear := 0.05) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_name = mat_name
	m.shader = AETHEL_SHADER
	m.set_shader_parameter("coating", coat)
	m.set_shader_parameter("edge_tint", edge_c)
	m.set_shader_parameter("grime_tint", Color(0.08, 0.09, 0.11, 1.0))
	m.set_shader_parameter("metalness", met)
	m.set_shader_parameter("finish_roughness", rough)
	m.set_shader_parameter("surface_mode", mode)
	m.set_shader_parameter("edge_wear", wear)
	m.set_shader_parameter("normal_strength", nrm)
	m.set_shader_parameter("clearcoat_amt", clear)
	return m


func _ready() -> void:
	var _cooked_pb := TurnCookedAssets.instantiate_cooked_subtree(
		TurnCookedAssets.enemy_scene_path("phase_boss"),
		TurnCookedAssets.enemy_meta_path("phase_boss"), self)
	if bool(_cooked_pb.get("__ok__", false)):
		set_jaw_open(0)
		update_actuators()
		return

	_plate = _make_aethel_mat("pb_titanium_slate", Color("363e48"), Color("c2cbd6"), 0.34, 0.58, 0.0, 0.48, 0.32, 0.02)
	_ceramic = _make_aethel_mat("pb_ceramic_ash", Color("525c68"), Color("9ea8b4"), 0.24, 0.56, 0.0, 0.34, 0.26, 0.02)
	_cut = _make_aethel_mat("pb_cnc_bevel", Color("66717e"), Color("d4dce6"), 0.86, 0.26, 1.0, 0.42, 0.20, 0.05)
	_steel = _make_aethel_mat("pb_structural_steel", Color("505966"), Color("b8c2ce"), 0.82, 0.32, 1.0, 0.36, 0.24, 0.04)
	_dark = _make_aethel_mat("pb_gunmetal_frame", Color("1b2027"), Color("7e8996"), 0.78, 0.40, 1.0, 0.38, 0.26, 0.02)
	_tungsten = _make_aethel_mat("pb_tungsten_cutter", Color("8a95a3"), Color("e2e8f0"), 0.94, 0.16, 3.0, 0.52, 0.16, 0.08)
	_copper = _make_aethel_mat("pb_phosphor_bronze", Color("9e6e3c"), Color("d8ab78"), 0.86, 0.26, 1.0, 0.28, 0.20, 0.04)
	_joint = _make_aethel_mat("pb_aramid_gaiter", Color("0f1216"), Color("282e38"), 0.02, 0.92, 2.0, 0.08, 0.30, 0.0)
	_chrome = _make_aethel_mat("pb_chrome_rod", Color("dce4ec"), Color("f5f9fd"), 0.98, 0.07, 3.0, 0.16, 0.10, 0.08)

	var sm_glass := StandardMaterial3D.new()
	sm_glass.albedo_color = Color(0.05, 0.07, 0.09, 1.0)
	sm_glass.metallic = 0.25
	sm_glass.roughness = 0.10
	_glass = sm_glass

	_red_eye.set_shader_parameter("intensity", 2.45)
	_red_eye.set_shader_parameter("alert", 0.28)

	for i in LightZone.size():
		var tint := Color("38bdf8") if i == LightZone.EYES else Color("2dd4bf")
		var energy := 0.72 if i == LightZone.EYES else 0.58
		_motion_lamps.append(Palette.emissive(tint, energy).duplicate())
	_amber = Palette.emissive(Color("2dd4bf"), 0.42).duplicate()
	for i in 5:
		_charge_lights.append(Palette.emissive(Color("2dd4bf"), 0.45).duplicate())

	chest = Kit.pivot(self, Vector3(0, 3.73, -1.27), "Chest")
	pelvis = Kit.pivot(chest, Vector3(0, 0.04, 3.64), "Pelvis")
	_build_body()
	cannon = Cannon.new()
	cannon.name = "DorsalCannon"
	cannon.position = Vector3(0, 2.12, 0.02)
	cannon.scale = Vector3(1.26, 1.24, 1.26)
	chest.add_child(cannon)
	cannon.build(_plate, _cut, _dark, _steel, _copper, _motion_lamps[LightZone.BACK], _ceramic)
	_build_head()
	for side: float in [-1.0, 1.0]:
		_build_leg(side, true)
		_build_leg(side, false)
		_build_emitter(side)
	_build_tail()
	set_jaw_open(0)
	update_actuators()


func _build_body() -> void:
	_hull(chest, [[-2.86, 1.04, 0.85, -0.20], [-2.39, 1.57, 1.27, -0.09],
		[-1.65, 2.08, 1.61, 0.19], [-0.71, 2.39, 1.80, 0.14],
		[0.27, 2.25, 1.62, 0.04], [1.32, 1.84, 1.36, -0.04],
		[2.32, 1.56, 1.13, -0.07], [2.96, 1.51, 0.90, -0.14]], _joint, Vector2i(2, 5))
	_hull(pelvis, [[-1.25, 1.51, 0.95, 0.22], [-0.65, 1.81, 1.15, 0.18],
		[0.32, 1.85, 1.27, 0.26], [1.18, 1.63, 1.05, 0.25],
		[1.77, 1.11, 0.70, 0.21], [2.14, 0.69, 0.56, 0.17]], _joint)
	_hull(chest, [[-2.25, 0.72, 0.42, -1.19], [-1.53, 1.05, 0.52, -1.37],
		[-0.66, 1.35, 0.55, -1.53], [0.32, 1.39, 0.49, -1.45],
		[1.10, 1.08, 0.41, -1.30], [1.63, 0.78, 0.34, -1.10]], _joint)
	# Ventral keel truss armor + heavy braided synthetic myomer cable bundles & lateral rib radiator exhausts (covers 100% of bare cylindrical core!)
	for sl in 7:
		Kit.add(chest, Kit.slab(1.48 - sl * 0.08, 0.34, 0.22, 0.028), _plate if sl % 2 == 0 else _dark,
			Vector3(0, -1.56 + sl * 0.05, -1.85 + sl * 0.52), Vector3(14.0, 0, 0))
	for side_m: float in [-1.0, 1.0]:
		for cb_i in 4:
			var cy_off := -0.35 + float(cb_i) * 0.42
			_line(chest, Vector3(side_m * (1.28 + float(cb_i) * 0.12), cy_off, -2.25),
				Vector3(side_m * (1.76 - float(cb_i) * 0.08), cy_off + 0.18, 1.45), 0.135, _dark if cb_i % 2 == 0 else _joint)
			_bearing(chest, Vector3(side_m * (1.52 + float(cb_i) * 0.04), cy_off + 0.08, -0.65 + float(cb_i) * 0.45),
				Vector3.BACK, 0.155, 0.12, _steel)
		for ex_i in 4:
			var ez := -1.15 + float(ex_i) * 0.68
			_line(chest, Vector3(side_m * 1.45, -0.85, ez), Vector3(side_m * 1.98, -0.42, ez + 0.34), 0.085, _steel)
			_bearing(chest, Vector3(side_m * 1.98, -0.42, ez + 0.34), (Vector3(side_m * 0.53, 0.43, 0.34)).normalized(), 0.102, 0.09, _copper)
	for side: float in [-1.0, 1.0]:
		_build_flank(side)
		_swept_scale(chest, side, Vector3(1.18, 1.45, -0.43), 1.31, _ceramic)
		_swept_scale(chest, side, Vector3(1.12, 1.38, 0.68), 1.14, _plate)
		_swept_scale(pelvis, side, Vector3(0.94, 1.09, -0.30), 0.89, _ceramic)
		_side_panel(pelvis, side, [Vector3(1.51, 0.66, -0.88), Vector3(1.62, 1.26, -0.49),
			Vector3(1.91, 1.38, 0.43), Vector3(1.95, 0.89, 1.28), Vector3(1.41, 0.41, 1.82),
			Vector3(1.48, -0.28, 1.32), Vector3(1.87, -0.44, 0.64),
			Vector3(1.87, 0.14, -0.25)], 0.31, _plate, _dark, 0.61)
		_line(pelvis, Vector3(side * 1.98, 0.86, 0.38), Vector3(side * 1.98, 0.96, 0.48),
			0.018, _motion_lamps[LightZone.HIPS])
		_side_panel(pelvis, side, [Vector3(1.12, 0.63, 1.70), Vector3(1.40, 0.41, 1.51),
			Vector3(1.35, -0.21, 1.52), Vector3(0.84, -0.32, 2.06),
			Vector3(0.71, 0.25, 2.16)], 0.22, _joint)
		_line(chest, Vector3(side * 0.72, 0.42, 1.95), Vector3(side * 0.68, 0.38, 3.35), 0.088, _dark)
		_line(chest, Vector3(side * 0.72, 0.42, 2.55), Vector3(side * 0.68, 0.38, 3.35), 0.054, _chrome)
		_bearing(chest, Vector3(side * 0.70, 0.40, 2.55), Vector3.BACK, 0.105, 0.11, _copper)
	# Continuous overlapping dorsal cervical-thoracic armor carapace & hydraulic conduits (100% eliminates bare smooth black hump!)
	for ch_sp in [[-2.48, 0.98, 0.92], [-1.96, 1.38, 1.24], [-1.42, 1.72, 1.52], [-0.88, 1.92, 1.66], [1.56, 1.52, 1.28], [2.18, 1.32, 1.12]]:
		_spine_plate(chest, ch_sp[0], ch_sp[1], ch_sp[2], false, null, _plate)
	for side_d: float in [-1.0, 1.0]:
		for dc_i in 3:
			var dx := side_d * (0.52 + float(dc_i) * 0.34)
			_line(chest, Vector3(dx, 0.95 - float(dc_i) * 0.14, -2.55), Vector3(dx * 1.18, 1.58 - float(dc_i) * 0.16, -0.65), 0.115, _steel if dc_i == 1 else _dark)
	for i in 3:
		_spine_plate(pelvis, -0.44 + i * 0.83, [1.36, 1.44, 1.09][i], [1.03, 1.13, 0.76][i], i == 1,
			null, _ceramic if i == 1 else null)


func _build_flank(side: float) -> void:
	_side_panel(chest, side, [Vector3(1.88, 0.76, -2.03), Vector3(2.29, 0.76, -1.35),
		Vector3(2.40, 0.52, -0.34), Vector3(2.07, 0.41, 0.91), Vector3(1.50, 0.30, 2.21),
		Vector3(1.45, -0.66, 2.27), Vector3(1.72, -1.38, 1.03), Vector3(1.83, -1.66, 0.03),
		Vector3(1.66, -1.44, -1.02), Vector3(1.38, -0.86, -2.31)], 0.27, _dark)
	for i in 3:
		var z := 0.05 + i * 0.74
		var w: float = [2.37, 2.14, 1.91][i]
		var high: float = [1.27, 1.14, 1.08][i]
		_side_panel(chest, side, [Vector3(w * 0.71, high, z - 0.39),
			Vector3(w * 0.87, high - 0.12, z + 0.03), Vector3(w, 0.86, z + 0.29),
			Vector3(w * 1.10, 0.50, z + 0.72), Vector3(w * 1.01, 0.39, z + 0.31),
			Vector3(w * 0.98, -0.37, z + 0.30), Vector3(w * 0.89, -0.92 + i * 0.12, z + 0.51),
			Vector3(w * 0.80, -1.30 + i * 0.16, z - 0.05),
			Vector3(w * 0.86, -0.89 + i * 0.16, z - 0.30), Vector3(w * 0.96, -0.10, z - 0.42)],
			0.26, _ceramic if i == 0 else _plate, _dark, 0.57)
		_side_panel(chest, side, [Vector3(w * 0.92 + 0.15, 0.67, z - 0.19),
			Vector3(w * 1.02 + 0.13, 0.64, z + 0.17), Vector3(w * 1.11 + 0.04, 0.52, z + 0.56),
			Vector3(w * 1.01 + 0.115, 0.41, z + 0.23), Vector3(w * 0.94 + 0.14, 0.41, z - 0.08)],
			0.09, _dark, _copper, 0.32)
		_line(chest, Vector3(side * (w * 1.03 + 0.14), 0.53, z + 0.18),
			Vector3(side * (w * 1.05 + 0.12), 0.49, z + 0.29), 0.016,
			_motion_lamps[LightZone.FRONT_RIBS if i == 0 else LightZone.REAR_RIBS])
		_bearing(chest, Vector3(side * (w * 1.01 + 0.12), -0.34, z + 0.14),
			Vector3(side, 0, 0), 0.072, 0.075, _cut)
		_bearing(chest, Vector3(side * (w * 1.01 + 0.16), -0.34, z + 0.14),
			Vector3(side, 0, 0), 0.036, 0.045, _copper)
	_side_panel(chest, side, [Vector3(1.49, -1.20, -1.55), Vector3(1.88, -1.08, -0.77),
		Vector3(1.89, -1.25, 0.20), Vector3(1.70, -1.38, 0.96), Vector3(1.23, -1.72, 0.94),
		Vector3(1.18, -1.99, -0.13), Vector3(1.06, -1.76, -1.16)], 0.30, _plate, _dark, 0.55)


func _spine_plate(parent: Node3D, z: float, y: float, width: float, powered := false,
		marker_light: Material = null, override_face: Material = null) -> void:
	var fmat: Material = override_face if override_face != null else _plate
	Armor.panel(parent, PackedVector3Array([
		Vector3(-width * 0.74, y - 0.17, z - 0.29), Vector3(0, y + 0.20, z - 0.42),
		Vector3(width * 0.74, y - 0.17, z - 0.29), Vector3(width, y - 0.14, z + 0.08),
		Vector3(width * 0.52, y + 0.11, z + 0.28), Vector3(0, y + 0.27, z + 0.26),
		Vector3(-width * 0.52, y + 0.11, z + 0.28), Vector3(-width, y - 0.14, z + 0.08),
	]), Vector3.UP, 0.21, fmat, _cut)
	if powered:
		var housing := Kit.slab(width * 0.49, 0.47, 0.115, 0.04)
		Kit.add(parent, housing, _dark, Vector3(0, y + 0.29, z - 0.055))
		for side: float in [-1.0, 1.0]:
			var strip := Kit.slab(width * 0.07, 0.18, 0.024, 0.008)
			Kit.add(parent, strip, _motion_lamps[LightZone.HIPS], Vector3(side * width * 0.12, y + 0.348, z - 0.035))
	else:
		Kit.add(parent, Kit.slab(0.24, 0.38, 0.095, 0.035), _dark, Vector3(0, y + 0.34, z - 0.05))
		_line(parent, Vector3(0, y + 0.395, z - 0.08), Vector3(0, y + 0.395, z + 0.02),
			0.016, _amber if marker_light == null else marker_light)


func _swept_scale(parent: Node3D, side: float, at: Vector3, size: float, override_face: Material = null) -> void:
	var fmat: Material = override_face if override_face != null else _plate
	var well := Vector3(side * at.x, at.y, at.z)
	var points := PackedVector3Array()
	for point: Vector3 in [Vector3(-0.20, -0.06, -0.33), Vector3(0.26, 0.01, -0.36),
		Vector3(0.52, 0.21, -0.04), Vector3(0.97, 0.47, 0.78),
		Vector3(0.46, 0.28, 0.56), Vector3(0.24, 0.21, 0.64),
		Vector3(-0.15, 0.13, 0.18)]:
		points.append(well + Vector3(side * point.x, point.y, point.z) * size)
	Armor.panel(parent, points, Vector3(side * 0.43, 1, -0.2), size * 0.24, fmat, _cut)


func _build_head() -> void:
	neck = Kit.pivot(chest, Vector3(0, -0.49, -2.32), "Neck")
	_hull(neck, [[-2.08, 0.90, 0.57, -0.53], [-1.49, 1.21, 0.74, -0.34],
		[-0.89, 1.39, 1.01, 0.05], [-0.08, 1.65, 1.29, 0.28],
		[0.44, 1.60, 1.22, 0.30]], _joint)
	# 5 Overlapping Heavy Cervical Vertebrae Armor Shells + Dorsal Cable Bundles (zero exposed smooth black neck tube!)
	for nk_i in 5:
		var t_nk := float(nk_i) / 4.0
		var nz := lerpf(-1.88, 0.28, t_nk)
		var ny := lerpf(0.08, 1.32, t_nk)
		var nw := lerpf(0.96, 1.58, t_nk)
		Armor.panel(neck, PackedVector3Array([
			Vector3(-nw, ny - 0.26, nz - 0.30), Vector3(0, ny + 0.34, nz - 0.42),
			Vector3(nw, ny - 0.26, nz - 0.30), Vector3(nw * 1.08, ny - 0.30, nz + 0.28),
			Vector3(0, ny + 0.40, nz + 0.26), Vector3(-nw * 1.08, ny - 0.30, nz + 0.28),
		]), Vector3(0, 0.94, -0.34).normalized(), 0.26, _plate if nk_i != 2 else _ceramic, _cut)
	for nk_s: float in [-1.0, 1.0]:
		_line(neck, Vector3(nk_s * 0.48, -0.05, -1.92), Vector3(nk_s * 0.72, 1.08, 0.25), 0.11, _steel)
		_line(neck, Vector3(nk_s * 0.78, -0.22, -1.85), Vector3(nk_s * 1.12, 0.82, 0.22), 0.095, _dark)
	for side: float in [-1.0, 1.0]:
		_side_panel(neck, side, [Vector3(0.81, -0.19, -1.86),
			Vector3(1.05, 0.29, -1.26), Vector3(1.37, 1.18, -0.49),
			Vector3(1.57, 1.31, 0.07), Vector3(1.62, 0.21, 0.36),
			Vector3(1.49, -0.39, 0.07), Vector3(1.13, -0.87, -0.73),
			Vector3(0.94, -0.76, -1.57)], 0.34, _dark, _steel, 0.52)
		_swept_scale(neck, side, Vector3(0.53, 0.31, -1.70), 0.89, _plate)
		_swept_scale(neck, side, Vector3(0.77, 0.93, -0.84), 1.07, _ceramic)
		_add_actuator(chest, neck, Vector3(side * 1.18, 0.45, -2.05),
			Vector3(side * 0.86, 0.10, -1.42), 0.135)
	head = Kit.pivot(neck, Vector3(0, -0.70, -1.68), "Head")
	for side: float in [-1.0, 1.0]:
		_add_actuator(neck, head, Vector3(side * 0.78, -0.25, -0.92),
			Vector3(side * 0.68, 0.22, -0.35), 0.105)
	_build_skull()
	_build_red_eye()
	_build_jaw()


func _build_skull() -> void:
	_hull(head, [[-2.04, 0.28, 0.10, -0.055], [-1.79, 0.60, 0.20, 0.01],
		[-1.37, 0.78, 0.38, 0.10], [-0.81, 0.98, 0.58, 0.19],
		[-0.27, 1.12, 0.72, 0.21], [0.39, 0.86, 0.62, 0.11]], _dark)
	Armor.panel(head, PackedVector3Array([
		Vector3(-0.46, 0.84, -1.38), Vector3(0.0, 0.90, -1.56),
		Vector3(0.46, 0.84, -1.38), Vector3(0.58, 1.02, -0.24),
		Vector3(0.0, 1.08, 0.20), Vector3(-0.58, 1.02, -0.24),
	]), Vector3(0, 1, -0.22), 0.18, _plate, _cut, _dark, 0.62)
	Armor.panel(head, PackedVector3Array([
		Vector3(-0.44, 0.68, -1.48), Vector3(-0.26, 0.78, -1.82),
		Vector3(0.26, 0.78, -1.82), Vector3(0.44, 0.68, -1.48),
		Vector3(0.36, 0.82, -1.32), Vector3(-0.36, 0.82, -1.32),
	]), Vector3(0, 0.72, -0.68), 0.16, _ceramic, _cut)

	for side: float in [-1.0, 1.0]:
		Armor.panel(head, PackedVector3Array([
			Vector3(side * 0.08, 0.12, -2.24), Vector3(side * 0.50, 0.14, -2.10),
			Vector3(side * 0.84, 0.34, -1.60), Vector3(side * 1.12, 0.62, -0.88),
			Vector3(side * 1.18, 0.86, -0.22), Vector3(side * 0.64, 1.02, -0.02),
			Vector3(side * 0.32, 0.82, -0.62), Vector3(side * 0.30, 0.52, -1.44),
		]), Vector3(side * 0.34, 1, -0.22), 0.26, _plate, _cut)
		_side_panel(head, side, [Vector3(0.43, 0.06, -2.14),
			Vector3(0.76, 0.29, -1.66), Vector3(1.07, 0.62, -0.91),
			Vector3(1.27, 0.85, -0.26), Vector3(1.22, 0.50, 0.25),
			Vector3(1.21, 0.47, -0.50), Vector3(1.04, 0.17, -1.25),
			Vector3(0.67, -0.19, -1.84)], 0.20, _dark)
		Armor.panel(head, PackedVector3Array([
			Vector3(side * 0.66, -0.035, -1.81), Vector3(side * 0.90, 0.15, -1.42),
			Vector3(side * 1.18, 0.42, -0.82), Vector3(side * 1.21, 0.25, -0.77),
			Vector3(side * 1.02, -0.055, -1.24), Vector3(side * 0.83, -0.16, -1.72),
		]), Vector3(side, 0, -0.33), 0.17, _dark, _steel, _glass, 0.34)
		_bearing(head, Vector3(side * 0.94, 0.09, -1.45), Vector3(side * 0.85, 0.1, -0.5).normalized(),
			0.028, 0.04, _copper)
		_side_panel(head, side, [Vector3(0.87, -0.16, -1.49),
			Vector3(1.16, 0.095, -0.96), Vector3(1.42, 0.33, -0.33),
			Vector3(1.40, 0.72, 0.35), Vector3(1.31, 0.34, 0.58),
			Vector3(1.32, -0.18, 0.37), Vector3(1.15, -0.53, -0.03),
			Vector3(1.02, -0.41, -0.71)], 0.32, _plate, _dark, 0.57)
		for i in 3:
			var z := -0.24 + i * 0.17
			_line(head, Vector3(side * (1.44 + i * 0.010), 0.28 + i * 0.065, z),
				Vector3(side * (1.43 + i * 0.010), 0.13 + i * 0.07, z + 0.10), 0.029, _copper if i == 1 else _steel)
		# Non-clipping staggered outer-row tungsten carnassial saber fangs (interlocks cleanly outside lower jaw!)
		for i in 5:
			var cutter_pos := Vector3(0.44 + i * 0.122, -0.18 - i * 0.020, -1.98 + i * 0.32)
			var fang_h := -0.40 if i == 0 else (-0.30 if i == 2 else -0.23)
			_shear_blade(head, side, cutter_pos, fang_h, 0.22 if i > 0 else 0.26)
	Armor.panel(head, PackedVector3Array([
		Vector3(-0.38, -0.13, -2.14), Vector3(-0.50, 0.10, -2.14),
		Vector3(0, 0.15, -2.29), Vector3(0.50, 0.10, -2.14),
		Vector3(0.38, -0.13, -2.14), Vector3(0, -0.25, -2.28),
	]), Vector3.FORWARD, 0.16, _steel, _cut)


func _build_red_eye() -> void:
	# Sloped F-22 Armored Radar Prow Crest along Nasal Bridge + Fierce TWIN Recessed Lateral Predator Optical Pods!
	var eye_root := Kit.pivot(head, Vector3(0, 0.52, -1.68), "MaxwellEye")
	Armor.panel(head, PackedVector3Array([
		Vector3(-0.34, 0.32, -2.14), Vector3(0.0, 0.30, -2.26), Vector3(0.34, 0.32, -2.14),
		Vector3(0.48, 0.72, -1.42), Vector3(0.0, 0.84, -1.24), Vector3(-0.48, 0.72, -1.42),
	]), Vector3(0, 0.74, -0.67).normalized(), 0.20, _plate, _cut, _dark, 0.65)
	Armor.panel(head, PackedVector3Array([
		Vector3(-0.52, 0.86, -1.16), Vector3(-0.28, 0.96, -1.46),
		Vector3(0.28, 0.96, -1.46), Vector3(0.52, 0.86, -1.16),
		Vector3(0.42, 1.08, -0.16), Vector3(-0.42, 1.08, -0.16),
	]), Vector3(0, 0.96, -0.28).normalized(), 0.16, _plate, _cut)

	var pb_glass := StandardMaterial3D.new()
	pb_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pb_glass.albedo_color = Color(0.03, 0.05, 0.08, 0.16)
	pb_glass.metallic = 0.15
	pb_glass.roughness = 0.03
	pb_glass.clearcoat_enabled = true
	pb_glass.clearcoat = 0.98

	# Fierce Twin Deep-Socketed Predator Optical Sensors (replaces comical forehead cyclops dot & eliminates clashing cyan side dots!)
	for side: float in [-1.0, 1.0]:
		var sub := Kit.pivot(eye_root, Vector3(side * 0.56, -0.10, 0.08),
			"SubOpticL" if side < 0 else "SubOpticR")
		sub.quaternion = Quaternion(Vector3.UP, Vector3(side * 0.44, 0.22, -0.87).normalized())
		Kit.add(sub, Kit.prism(24, 0.25, 0.22, 0.22), _dark, Vector3.DOWN * 0.04)
		Kit.add(sub, OpticMesh.ring(0.155, 0.225, 0.055, 32, 0.010), _steel, Vector3.UP * 0.048)
		Kit.add(sub, OpticMesh.ring(0.132, 0.162, 0.042, 32, 0.006), _copper, Vector3.UP * 0.045)
		Kit.add(sub, OpticMesh.dome(0.136, 0.032, 36, 10), _red_eye, Vector3.UP * 0.030)
		var g_mi := Kit.add(sub, OpticMesh.dome(0.152, 0.048, 36, 10), pb_glass, Vector3.UP * 0.048)
		g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Angled ballistic brow hood aggressively overhanging each predator eye socket!
		Kit.add(sub, Kit.slab(0.36, 0.045, 0.18, 0.010), _plate, Vector3(0.0, 0.085, -0.105), Vector3(22, 0, -side * 16.0))


func _build_jaw() -> void:
	jaw = Kit.pivot(head, Vector3(0, -0.43, 0.13), "Jaw")
	_hull(jaw, [[-2.02, 0.31, 0.082, -0.13], [-1.73, 0.58, 0.11, -0.15],
		[-1.29, 0.74, 0.17, -0.17], [-0.56, 0.90, 0.23, -0.13],
		[0.19, 0.76, 0.27, 0.016]], _dark)
	for side: float in [-1.0, 1.0]:
		var normal := Vector3(side, 0, 0)
		_side_panel(jaw, side, [Vector3(0.29, -0.05, -2.13),
			Vector3(0.63, -0.015, -1.78), Vector3(0.88, 0.04, -1.15),
			Vector3(1.03, 0.28, -0.32), Vector3(1.10, 0.39, 0.13),
			Vector3(1.10, 0.02, 0.35), Vector3(0.98, -0.38, 0.06),
			Vector3(0.91, -0.47, -0.72), Vector3(0.63, -0.37, -1.50),
			Vector3(0.24, -0.22, -2.04)], 0.30, _plate)
		Armor.panel(jaw, PackedVector3Array([
			Vector3(side * 0.10, -0.19, -2.14), Vector3(side * 0.52, -0.29, -1.73),
			Vector3(side * 0.80, -0.44, -1.03), Vector3(side * 0.46, -0.40, -0.93),
			Vector3(side * 0.17, -0.32, -1.41),
		]), Vector3(side * 0.61, -1, 0), 0.17, _dark, _cut)
		var hinge := Vector3(side * 1.04, 0.015, 0.0)
		_bearing(jaw, hinge + normal * 0.11, normal, 0.29, 0.24, _dark)
		_bearing(jaw, hinge + normal * 0.24, normal, 0.19, 0.12, _steel)
		_bearing(jaw, hinge + normal * 0.30, normal, 0.095, 0.072, _copper)
		_add_actuator(head, jaw, Vector3(side * 1.16, 0.06, -0.30),
			Vector3(side * 0.96, -0.14, -0.78), 0.082)
		for i in 4:
			var cutter := Vector3(0.36 + i * 0.118, 0.02 + i * 0.026, -1.82 + i * 0.32)
			var l_fang_h := 0.31 if i == 0 else (0.23 if i == 2 else 0.18)
			_shear_blade(jaw, side, cutter, l_fang_h, 0.21)
	# Upper mechanical palate armor plate + continuous dark-steel alveolar tooth-socket rail + internal plasma throat!
	Kit.add(head, Kit.slab(0.92, 1.48, 0.14, 0.03), _dark, Vector3(0, -0.16, -1.28))
	for jaw_s: float in [-1.0, 1.0]:
		Kit.add(head, Kit.slab(0.16, 1.38, 0.12, 0.025), _steel, Vector3(jaw_s * 0.56, -0.20, -1.34), Vector3(0, jaw_s * -10.0, 0))
		Kit.add(jaw, Kit.slab(0.16, 1.24, 0.12, 0.025), _steel, Vector3(jaw_s * 0.54, 0.04, -1.32), Vector3(0, jaw_s * -10.0, 0))
		_add_actuator(head, jaw, Vector3(jaw_s * 0.86, -0.04, -0.68), Vector3(jaw_s * 0.76, -0.08, -1.18), 0.076)
	_bearing(head, Vector3(0, -0.26, -0.92), Vector3.FORWARD, 0.24, 0.78, _dark)
	for th_i in 4:
		_bearing(head, Vector3(0, -0.26, -0.66 - float(th_i) * 0.16), Vector3.FORWARD, 0.27, 0.045, _copper)
	_bearing(head, Vector3(0, -0.26, -1.30), Vector3.FORWARD, 0.15, 0.08, _steel)


func _shear_blade(parent: Node3D, side: float, base: Vector3, height: float, span: float) -> void:
	# Swept triangular serrated carnassial shear fang with dark steel root clamp & sharp raked apex!
	_side_panel(parent, side, [
		base + Vector3(0.02, 0.0, -span * 0.48),
		base + Vector3(0.02, 0.0, span * 0.48),
		base + Vector3(-0.018, height * 0.48, span * 0.36),
		base + Vector3(-0.048, height, span * 0.22),
		base + Vector3(-0.036, height * 0.62, -span * 0.18),
	], span * 0.26, _tungsten)
	_side_panel(parent, side, [
		base + Vector3(0.03, 0.0, -span * 0.42),
		base + Vector3(0.03, 0.0, span * 0.42),
		base + Vector3(0.01, height * 0.30, span * 0.28),
		base + Vector3(0.01, height * 0.28, -span * 0.28),
	], span * 0.32, _dark)


func _build_leg(side: float, front: bool) -> void:
	var name_suffix := "L" if side < 0 else "R"
	var stagger := side * (-0.70 if front else -0.46)
	var anchor := Vector3(side * 1.96, 0.28, -1.64) if front else Vector3(side * 1.64, -0.14, 0.86)
	var root := Kit.pivot(chest if front else pelvis, anchor,
		("Shoulder" if front else "Hip") + name_suffix)
	var normal := Vector3(side, 0, 0)
	var upper := Vector3(side * 0.54, -1.44, 0.68 + stagger * 0.48) if front else (
		Vector3(side * 0.51, -1.37, -1.16 + stagger * 0.48))
	var middle := Vector3(side * 0.31, -1.50, -1.62 + stagger * 0.31) if front else (
		Vector3(side * 0.28, -1.10, 1.29 + stagger * 0.31))
	var lower := Vector3(side * 0.10, -0.65, -0.55 + stagger * 0.21) if front else (
		Vector3(side * 0.11, -0.74, -0.49 + stagger * 0.21))
	var joint := Kit.pivot(root, upper, ("Elbow" if front else "Knee") + name_suffix)
	var distal := Kit.pivot(joint, middle, ("Wrist" if front else "Hock") + name_suffix)
	var paw := Kit.pivot(distal, lower, "Paw" + name_suffix)
	legs.append({"front": front, "side": side, "root": root, "joint": joint, "distal": distal, "paw": paw})
	_limb_shell(root, upper, normal, 1.73 if front else 1.51, 1.21, null, not front)
	_limb_shell(joint, middle, normal, 1.56 if front else 1.24, 1.04 if front else 0.94, null)
	_limb_shell(distal, lower, normal, 1.02, 0.74)
	# Braided hydraulic hose bundle & parallel wishbone linkage rod
	_line(joint, middle * 0.12 - normal * 0.26 + Vector3.BACK * 0.18, middle * 0.88 - normal * 0.22 + Vector3.BACK * 0.14, 0.068, _joint)
	_line(distal, lower * 0.10 + normal * 0.20 - Vector3.BACK * 0.16, lower * 0.88 + normal * 0.16 - Vector3.BACK * 0.12, 0.062, _steel)
	_joint_stack(root, normal, 0.78 if front else 0.72, 0.47)
	_joint_stack(joint, normal, 0.49 if front else 0.52, 0.33)
	_joint_stack(distal, normal, 0.29 if front else 0.41, 0.30)
	_add_actuator(root, joint, upper * 0.46 - normal * 0.38 + Vector3.BACK * 0.26,
		middle * 0.64 - normal * 0.30 + Vector3.BACK * 0.22, 0.165 if front else 0.14)
	_add_actuator(root, joint, upper * 0.34 + normal * 0.42 + Vector3.BACK * 0.30,
		middle * 0.52 + normal * 0.34 + Vector3.BACK * 0.24, 0.135 if front else 0.115)
	_add_actuator(joint, distal, middle * 0.28 + normal * 0.28 + Vector3.FORWARD * 0.32,
		lower * 0.56 + normal * 0.18 + Vector3.FORWARD * 0.19, 0.11)
	_build_foot(paw, side, front)
	if front:
		_build_shoulder_armor(root, side)
	else:
		_leg_armor(root, upper, side, 1.49)


func _build_shoulder_armor(root: Node3D, side: float) -> void:
	Armor.panel(root, PackedVector3Array([
		Vector3(side * -0.42, 1.10, -1.15), Vector3(side * 0.39, 1.32, -1.01),
		Vector3(side * 0.97, 1.50, -0.57), Vector3(side * 1.55, 1.81, 0.98),
		Vector3(side * 0.95, 1.56, 0.69), Vector3(side * 0.74, 1.38, 1.24),
		Vector3(side * 0.05, 1.39, 0.65), Vector3(side * -0.52, 1.32, 0.08),
	]), Vector3(side * 0.34, 1, 0), 0.36, _ceramic, _cut)
	_side_panel(root, side, [Vector3(0.51, 1.06, -1.20), Vector3(1.01, 1.26, -0.68),
		Vector3(1.27, 1.46, -0.03), Vector3(1.51, 1.51, 0.88), Vector3(1.31, 0.71, 0.48),
		Vector3(1.38, 0.23, 1.04), Vector3(1.13, -0.18, 0.43),
		Vector3(1.04, -0.68, 0.20), Vector3(0.96, -0.79, -0.14),
		Vector3(0.64, -0.24, -0.92)], 0.38, _plate, _dark, 0.50)
	_side_panel(root, side, [Vector3(1.08, 0.10, -0.55), Vector3(1.39, 0.40, -0.16),
		Vector3(1.43, 0.34, 0.24), Vector3(1.33, 0.11, 0.88),
		Vector3(1.16, -0.47, 0.50), Vector3(1.14, -0.78, -0.02),
		Vector3(1.01, -0.45, -0.41)], 0.24, _dark, _steel, 0.58)
	_side_panel(root, side, [Vector3(1.24, 0.91, -0.38), Vector3(1.43, 1.14, 0.14),
		Vector3(1.54, 1.38, 0.69), Vector3(1.43, 1.02, 0.31),
		Vector3(1.32, 0.60, -0.16)], 0.09, _steel)
	Armor.panel(root, PackedVector3Array([
		Vector3(side * 0.49, 0.96, -1.17),
		Vector3(side * 0.80, 0.86, -1.06),
		Vector3(side * 1.01, 0.29, -0.91),
		Vector3(side * 0.85, 0.11, -0.96),
		Vector3(side * 0.65, 0.26, -1.09),
		Vector3(side * 0.57, 0.55, -1.16),
	]), Vector3(side * 0.31, 0, -1), 0.17, _dark, _steel, _copper, 0.32)
	_line(root, Vector3(side * 1.45, 0.44, 0.54),
		Vector3(side * 1.44, 0.50, 0.66), 0.018, _motion_lamps[LightZone.SHOULDERS])
	_bearing(root, Vector3(side * 1.41, -0.11, 0.31), Vector3(side, 0, 0), 0.098, 0.09, _cut)


func _limb_shell(parent: Node3D, delta: Vector3, normal: Vector3, wide: float, narrow: float,
		insert_light: Material = null, use_ceramic := false) -> void:
	var length := delta.length()
	var axis := delta / length
	var flat := (normal.slide(axis)).normalized()
	var edge := flat.cross(axis).normalized()
	var frame := Basis(axis, edge, axis.cross(edge))
	Kit.add(parent, Kit.beam_x(length * 0.88, wide * 0.82, wide * 0.72, narrow * 0.76,
		narrow * 0.68), _dark, delta * 0.055).basis = frame
	Kit.add(parent, Kit.beam_x(length * 0.62, wide * 1.12, wide * 0.78, narrow * 0.94,
		narrow * 0.84), _joint, delta * 0.16).basis = frame
	# 3D Wrap-Around Front & Rear Armored Greave/Thigh Shells + Parallel Chrome Hydraulic Muscle Rods (eliminates flat 2D hex cutout look!)
	for e_s: float in [-1.0, 1.0]:
		var fa := delta * 0.18 + edge * (e_s * wide * 0.44)
		var fb_pt := delta * 0.78 + edge * (e_s * narrow * 0.38)
		Armor.panel(parent, PackedVector3Array([
			fa - flat * wide * 0.28, fa + flat * wide * 0.34,
			fb_pt + flat * narrow * 0.30, fb_pt - flat * narrow * 0.24,
		]), edge * e_s, wide * 0.16, _plate if e_s > 0.0 else _steel, _cut)
		_line(parent, delta * 0.16 + edge * (e_s * wide * 0.32) - flat * wide * 0.22,
			delta * 0.82 + edge * (e_s * narrow * 0.28) - flat * narrow * 0.18, wide * 0.042, _chrome if e_s > 0.0 else _copper)
	var a := delta * 0.14 + flat * wide * 0.50
	var b := delta * 0.80 + flat * narrow * 0.44
	Armor.panel(parent, PackedVector3Array([
		a - edge * wide * 0.47, a - axis * wide * 0.12 + edge * wide * 0.10,
		a + axis * wide * 0.14 + edge * wide * 0.50,
		b + edge * narrow * 0.38, b + axis * narrow * 0.13 - edge * narrow * 0.19,
		b - edge * narrow * 0.41, a + axis * wide * 0.27 - edge * wide * 0.53,
	]), flat, wide * 0.25, _ceramic if use_ceramic else _plate, _cut,
		_dark if insert_light == null else insert_light, 0.41)
	_line(parent, a - edge * wide * 0.32 + flat * wide * 0.06,
		b - edge * narrow * 0.28 + flat * narrow * 0.06, wide * 0.028, _copper)
	for i in 3:
		var bolt := a.lerp(b, 0.18 + i * 0.28) + edge * lerpf(wide, narrow, i * 0.32) * 0.33
		_bearing(parent, bolt + flat * wide * 0.10, flat, wide * 0.045, wide * 0.088, _steel)


func _leg_armor(parent: Node3D, delta: Vector3, side: float, width: float) -> void:
	var normal := Vector3(side, 0, 0)
	var axis := delta.normalized()
	var back := axis.cross(normal).normalized() * side
	var root := delta * 0.18 + normal * width * 0.32
	var middle := delta * 0.42 + normal * width * 0.43
	var tip := delta * 0.81 + normal * width * 0.37
	Armor.panel(parent, PackedVector3Array([
		root + back * width * 0.21,
		root + back * width * 0.46,
		middle + back * width * 0.60,
		tip + back * width * 0.34,
		tip + back * width * 0.15,
		middle + back * width * 0.27,
	]), normal, width * 0.18, _plate, _cut)
	var start := root + back * width * 0.51 + normal * width * 0.075
	var finish := tip + back * width * 0.41 + normal * width * 0.075
	_line(parent, start, finish, width * 0.041, _copper)
	for index in 3:
		var point := start.lerp(finish, 0.20 + 0.21 * index)
		_bearing(parent, point, back, width * 0.063, width * 0.22, _steel)


func _joint_stack(parent: Node3D, normal: Vector3, radius: float, length: float) -> void:
	# High-Detail Planetary Servo Drum with 7 Radial Cooling-Fin Rings, Front Clevis Shield & 10-Bolt Flange (100% eliminates smooth black shoulder cylinders!)
	_bearing(parent, normal * length * 0.14, normal, radius * 0.90, length * 1.88, _dark)
	for fin_i in 7:
		var f_ax := lerpf(-0.62, 0.72, float(fin_i) / 6.0) * length
		_bearing(parent, normal * f_ax, normal, radius * (1.03 if fin_i % 2 == 0 else 0.98), length * 0.085,
			_steel if fin_i % 2 == 0 else _copper)
	# Forward & dorsal armored clevis collar wrapping the inner half of the servo drum
	Kit.add(parent, Kit.slab(length * 1.25, radius * 0.55, radius * 1.75, 0.04), _plate,
		-normal * length * 0.12 + Vector3(0, 0.12, -radius * 0.78))
	_bearing(parent, normal * length * 0.82, normal, radius * 0.84, length * 0.48, _steel)
	_bearing(parent, normal * length * 1.08, normal, radius * 0.65, length * 0.24, _cut)
	_bearing(parent, normal * length * 1.22, normal, radius * 0.50, length * 0.16, _dark)
	_bearing(parent, normal * length * 1.32, normal, radius * 0.25, length * 0.11, _copper)
	for i in 10:
		var angle := TAU * float(i) / 10.0
		var point := normal * length * 1.12 + Vector3(0, cos(angle), sin(angle)) * radius * 0.70
		_bearing(parent, point, normal, radius * 0.068, length * 0.22, _cut)
		if i % 2 == 0:
			var rib_pt := Vector3(0, cos(angle), sin(angle)) * radius * 0.96
			_line(parent, -normal * length * 0.64 + rib_pt, normal * length * 0.74 + rib_pt, radius * 0.065, _steel)


func _build_foot(parent: Node3D, side: float, front: bool) -> void:
	var foot := Kit.pivot(parent, Vector3.ZERO, "Foot")
	foot.rotation.y = -side * 0.08
	Kit.add(foot, Kit.slab(1.63 if front else 1.44, 1.12, 0.32, 0.09), _dark, Vector3(0, -0.16, -0.21))
	Kit.add(foot, Kit.slab(1.28 if front else 1.12, 0.91, 0.25, 0.055), _plate, Vector3(0, 0.03, -0.25))
	for i in 3:
		var x := (i - 1) * (0.49 if front else 0.43)
		var toe := Kit.pivot(foot, Vector3(x, -0.16, -0.49), "Toe%d" % (i + 1))
		toe.rotation.y = -x * 0.55
		var length := 0.94 if i == 1 else 0.80
		Kit.add(toe, Kit.slab(0.28, length * 0.52, 0.22, 0.04), _plate, Vector3(0, 0.02, -length * 0.22), Vector3(14, 0, 0))
		_bearing(toe, Vector3(0, -0.04, -length * 0.46), Vector3.RIGHT, 0.105, 0.26, _dark)
		_hull(toe, [[-length, 0.032, 0.045, -0.24], [-length * 0.68, 0.115, 0.095, -0.15],
			[-0.36, 0.155, 0.135, -0.060], [0.06, 0.145, 0.128, 0.018]], _tungsten)
		_bearing(toe, Vector3(0, 0, 0.065), Vector3.RIGHT, 0.125, 0.30, _steel)
		_bearing(toe, Vector3(0, 0, 0.065), Vector3.RIGHT, 0.062, 0.33, _copper)
	var heel := Kit.pivot(foot, Vector3(0, -0.16, 0.22), "HeelClaw")
	_hull(heel, [[-0.10, 0.28, 0.14, 0.09], [0.29, 0.24, 0.12, -0.02],
		[0.56, 0.11, 0.076, -0.15], [0.68, 0.06, 0.042, -0.19]], _tungsten)


func _build_emitter(side: float) -> void:
	var normal := Vector3(side, 0, 0)
	var pivot := Kit.pivot(chest, Vector3(side * 0.86, 1.51, 0.67 + side * 0.22),
		"PhaseVane" + ("L" if side < 0 else "R"))
	pivot.rotation_degrees = Vector3(-12, -side * 6.0, -side * 6.0)
	emitters.append(pivot)
	_bearing(pivot, normal * 0.12, normal, 0.33, 0.81, _dark)
	_bearing(pivot, normal * 0.54, normal, 0.22, 0.10, _copper)
	_side_panel(pivot, side, [Vector3(0.10, 0.08, -0.55), Vector3(0.26, 0.50, -0.35),
		Vector3(0.49, 0.88, 0.31), Vector3(0.91, 0.81, 1.58),
		Vector3(0.48, 0.41, 1.19), Vector3(0.35, 0.13, 0.63),
		Vector3(0.20, -0.12, 0.21)], 0.37, _dark, _steel, 0.42)
	Armor.panel(pivot, PackedVector3Array([
		Vector3(side * 0.03, 0.38, -0.44), Vector3(side * 0.36, 0.47, -0.31),
		Vector3(side * 0.64, 0.84, 0.33), Vector3(side * 0.94, 0.81, 1.62),
		Vector3(side * 0.23, 0.57, 0.88), Vector3(side * 0.06, 0.47, 0.25),
	]), Vector3(0, 1, -0.10), 0.20, _plate, _cut, _copper, 0.53)
	# Deployable 3-Vane Symmetric Phase-Capacitor Radiator Wing Array with copper busbars & subtle ion slits!
	for v_idx in 3:
		var vy := 0.48 + float(v_idx) * 0.22
		var vz := -0.10 + float(v_idx) * 0.36
		var vx := side * (0.34 + float(v_idx) * 0.18)
		Kit.add(pivot, Kit.slab(0.11, 1.32 - float(v_idx) * 0.14, 0.22, 0.022),
			_ceramic if v_idx == 1 else _plate, Vector3(vx, vy, vz + 0.42),
			Vector3(16.0 + float(v_idx) * 4.0, side * 12.0, -side * (18.0 + float(v_idx) * 8.0)))
		Kit.add(pivot, Kit.slab(0.045, 1.16 - float(v_idx) * 0.14, 0.06, 0.008),
			_copper, Vector3(vx + side * 0.04, vy - 0.05, vz + 0.40),
			Vector3(16.0 + float(v_idx) * 4.0, side * 12.0, -side * (18.0 + float(v_idx) * 8.0)))
	for i in 5:
		var z := -0.12 + i * 0.22
		var at := Vector3(side * (0.46 + i * 0.042), 0.36 + i * 0.046, z)
		Kit.add(pivot, Kit.slab(0.14, 0.028, 0.15, 0.005), _copper, at + Vector3(-side * 0.04, 0.04, 0.0))
		_line(pivot, at, at + Vector3(side * 0.02, 0.035, 0.065), 0.018, _charge_lights[i])


func _build_tail() -> void:
	var parent := pelvis
	var next := Vector3(0, 0.31, 1.95)
	for i in 9:
		var ratio := float(i) / 8.0
		var height := lerpf(0.55, 0.095, ratio)
		var width := lerpf(0.70, 0.15, ratio)
		var length := lerpf(0.78, 0.53, ratio)
		var segment := Kit.pivot(parent, next, "Tail%02d" % (i + 1))
		segment.rotation_degrees.x = [12.0, 6.0, -5.0, -6.0, -6.0, -7.0, -8.0, -5.0, -3.0][i]
		tail.append(segment)
		_bearing(segment, Vector3(0, 0, -0.01), Vector3.BACK, width * 0.75, 0.34, _steel)
		_bearing(segment, Vector3(0, 0, 0.03), Vector3.BACK, width * 0.56, 0.14, _copper)
		_hull(segment, [[-0.08, width * 0.80, height * 0.74, 0], [0.21, width, height, 0.04],
			[length * 0.63, width * 0.92, height * 0.77, 0.02],
			[length - 0.07, width * 0.63, height * 0.60, 0.01]], _joint)
		for side: float in [-1.0, 1.0]:
			_side_panel(segment, side, [Vector3(width * 0.76, height * 0.60, 0.06),
				Vector3(width * 1.04, height * 0.45, length * 0.27),
				Vector3(width * 0.94, -height * 0.33, length * 0.39),
				Vector3(width * 0.65, -height * 0.52, length * 0.86),
				Vector3(width * 0.70, height * 0.48, length * 0.75)],
				lerpf(0.20, 0.08, ratio), _ceramic if i == 2 or i == 5 else _plate)
			_line(segment, Vector3(side * width * 0.68, -height * 0.22, 0.05),
				Vector3(side * width * 0.54, -height * 0.22, length * 0.88),
				lerpf(0.044, 0.016, ratio), _chrome if i % 2 == 0 else _copper)
			if i % 2 == 0 and i < 7:
				Kit.add(segment, Kit.slab(width * 0.52, length * 0.44, height * 0.16, 0.015), _steel,
					Vector3(side * width * 1.08, height * 0.12, length * 0.42), Vector3(0, side * 18.0, -side * 12.0))
		_spine_plate(segment, length * 0.44, height * 0.83, width * 0.74, false,
			_motion_lamps[LightZone.TAIL_TIP if i >= 5 else LightZone.TAIL_ROOT])
		parent = segment
		next = Vector3(0, 0, length)
	tail_fin = Kit.pivot(parent, next * 0.72, "TailFin")
	# High-frequency twin-edged tungsten whip-blade stinger tip!
	Armor.panel(tail_fin, PackedVector3Array([
		Vector3(0.0, -0.06, -0.22), Vector3(0.0, 0.18, -0.12),
		Vector3(0.0, 0.38, 0.52), Vector3(0.0, 0.14, 1.18),
		Vector3(0.0, -0.08, 0.64),
	]), Vector3.RIGHT, 0.085, _tungsten, _cut)
	for side: float in [-1.0, 1.0]:
		Armor.panel(tail_fin, PackedVector3Array([Vector3(side * 0.10, -0.02, -0.24),
			Vector3(side * 0.28, 0.04, 0.12), Vector3(side * 0.46, 0.24, 0.86),
			Vector3(side * 0.22, 0.22, 0.94), Vector3(side * 0.08, 0.08, 0.35)]),
			Vector3(side * 0.18, 1, 0), 0.12, _plate, _cut)
		_line(tail_fin, Vector3(side * 0.20, 0.19, 0.33), Vector3(side * 0.28, 0.21, 0.62),
			0.015, _motion_lamps[LightZone.TAIL_TIP])


func tail_contact_path() -> PackedVector3Array:
	var points := PackedVector3Array()
	for joint: Node3D in tail:
		points.append(joint.global_position)
	points.append(tail_fin.global_position)
	points.append(tail_fin.to_global(Vector3(0, 0.26, 0.74)))
	return points


func replay_nodes() -> Array:
	var nodes: Array = [self, chest, pelvis, neck, head, jaw]
	for leg: Dictionary in legs:
		nodes.append_array([leg["root"], leg["joint"], leg["distal"], leg["paw"]])
	nodes.append_array(tail)
	nodes.append(tail_fin)
	nodes.append_array(emitters)
	nodes.append_array(cannon.replay_nodes())
	return nodes


func set_motion_lights(charge: float, flash: float, burst: float, cannon_heat := 0.0,
		phase := 0.0, lamp_power := 1.0) -> void:
	var eye_power := smoothstep(0.30, 0.82, lamp_power) * lerpf(1.0, 0.28, phase)
	_red_eye.set_shader_parameter("intensity", lerpf(2.65, 4.2, flash) * eye_power)
	_red_eye.set_shader_parameter("alert", lerpf(0.46, 0.72, flash) * eye_power)
	var heating := clampf(charge, 0.0, 1.0)
	var white := Color("f1faff")
	var dormant := Color("101820")
	var teal_idle := Color("2dd4bf").darkened(0.45)
	var marker_power := smoothstep(0.32, 0.88, lamp_power)
	_amber.albedo_color = dormant.lerp(teal_idle, marker_power)
	_amber.emission = Color("2dd4bf").lerp(Color("ff6b00"), maxf(heating, flash))
	_amber.emission_energy_multiplier = (0.42 + heating * 2.2 + flash * 1.8) * marker_power
	for i in _charge_lights.size():
		var lamp := _charge_lights[i]
		var segment := clampf(charge * _charge_lights.size() - i, 0.0, 1.0)
		var lit := smoothstep(0.35 + i * 0.05, 0.74 + i * 0.05, lamp_power)
		lamp.albedo_color = dormant.lerp(teal_idle, lit)
		lamp.emission_energy_multiplier = (lerpf(0.45, 7.2, segment) + burst * 7.0) * lit
		lamp.emission = Color("2dd4bf").lerp(white, maxf(segment, burst))
	for i in _motion_lamps.size():
		var eyes := i == LightZone.EYES
		var base := Color("38bdf8") if eyes else Color("2dd4bf")
		var heated := base.lerp(white, maxf(heating, 0.64 * phase))
		var warning := Color("ff2417") if eyes else Color("ff311d")
		var onset := float(i) * 0.116
		var wave := smoothstep(onset, onset + 0.18, cannon_heat)
		var lamp := _motion_lamps[i]
		var start := float(LightZone.EYES - i) * 0.083
		var lit := smoothstep(start, start + 0.40, lamp_power)
		lamp.albedo_color = dormant.lerp(heated.lerp(warning, wave).darkened(0.55), lit)
		lamp.emission = heated.lerp(warning, flash * (1.0 if eyes else 0.93)).lerp(white, burst).lerp(warning, wave)
		var energy := (0.72 if eyes else 0.58) + 3.0 * heating
		lamp.emission_energy_multiplier = lerpf(energy, 4.2 if eyes else 3.8, flash) + burst * (7.0 if eyes else 9.0)
		lamp.emission_energy_multiplier = (lamp.emission_energy_multiplier + wave * 1.7) * lit


func set_jaw_open(amount: float) -> void:
	jaw.rotation.x = lerpf(deg_to_rad(-12.0), deg_to_rad(-34.0), clampf(amount, 0.0, 1.0))


func _add_actuator(mount: Node3D, next: Node3D, start: Vector3, end: Vector3, radius: float) -> void:
	_actuators.append({
		"start": Kit.pivot(mount, start, "CylinderAnchor"),
		"end": Kit.pivot(next, end, "RodAnchor"),
		"barrel": _unit_cylinder(mount, radius, _dark),
		"rod": _unit_cylinder(mount, radius * 0.56, _chrome if _chrome != null else _cut),
		"collar": _unit_cylinder(mount, radius * 1.14, _copper),
	})


func update_actuators() -> void:
	for actuator in _actuators:
		var barrel: MeshInstance3D = actuator["barrel"]
		var rod: MeshInstance3D = actuator["rod"]
		var base: Vector3 = barrel.get_parent().to_local(actuator["start"].global_position)
		var end: Vector3 = barrel.get_parent().to_local(actuator["end"].global_position)
		var split := base.lerp(end, 0.58)
		_set_cylinder(barrel, base, split)
		_set_cylinder(rod, split, end)
		if actuator.has("collar") and actuator["collar"] != null:
			var dir := (end - base).normalized()
			_set_cylinder(actuator["collar"], split - dir * 0.055, split + dir * 0.035)


func _hull(parent: Node3D, profiles: Array, material: Material, dorsal_opening := Vector2i.ZERO) -> void:
	var rings := []
	for profile in profiles:
		rings.append([profile[0], profile[1], profile[2], 0.0, -profile[3]])
	Kit.add(parent, Loft.loft(rings, dorsal_opening), material, Vector3.ZERO, Vector3(90, 0, 0))


func _side_panel(parent: Node3D, side: float, points: Array[Vector3], depth: float,
		face: Material, insert: Material = null, insert_margin := 0.36) -> void:
	var mirrored := PackedVector3Array()
	for point in points:
		mirrored.append(Vector3(side * point.x, point.y, point.z))
	Armor.panel(parent, mirrored, Vector3(side, 0, 0), depth, face, _cut, insert, insert_margin)


func _bearing(parent: Node3D, at: Vector3, axis: Vector3, radius: float, depth: float, mat: Material) -> void:
	_line(parent, at - axis * depth * 0.5, at + axis * depth * 0.5, radius, mat)


func _unit_cylinder(parent: Node3D, radius: float, mat: Material, tip := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.height = 1.0
	mesh.radial_segments = 16
	mesh.rings = 0
	mesh.bottom_radius = radius
	mesh.top_radius = radius if tip < 0.0 else tip
	return Kit.add(parent, mesh, mat)


func _line(parent: Node3D, start: Vector3, end: Vector3, radius: float, mat: Material, tip := -1.0) -> void:
	_set_cylinder(_unit_cylinder(parent, radius, mat, tip), start, end)


func _set_cylinder(mesh: MeshInstance3D, start: Vector3, end: Vector3) -> void:
	var delta := end - start
	if delta.length_squared() < 1e-7:
		return
	var direction := delta.normalized()
	var reference := Vector3.BACK if absf(direction.dot(Vector3.UP)) > 0.94 else Vector3.UP
	var x := direction.cross(reference).normalized()
	mesh.transform = Transform3D(Basis(x, delta, x.cross(direction)), (start + end) * 0.5)
