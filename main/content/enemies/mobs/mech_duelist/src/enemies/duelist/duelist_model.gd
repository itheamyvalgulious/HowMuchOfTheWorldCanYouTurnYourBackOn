extends Node3D
## 人形刀客的机体几何 — Unified Aethel Hard-Surface Military Overhaul (v1).
## Supports --scheme=A|B|C for Flagship 3-Scheme Exploration, defaulting to Master Scheme A+.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const Blade = preload("res://src/enemies/duelist/duelist_blade.gd")
const Shell = preload("res://src/enemies/duelist/duelist_shell.gd")
const Parts = preload("res://src/enemies/duelist/duelist_parts.gd")
const Fuselage = preload("res://src/enemies/duelist/duelist_fuselage.gd")
const Casing = preload("res://src/enemies/duelist/duelist_casing.gd")
const Armor = preload("res://src/enemies/duelist/duelist_armor.gd")
const Rig = preload("res://src/enemies/duelist/duelist_rig.gd")
const Hand = preload("res://src/enemies/duelist/duelist_hand.gd")
const Hardware = preload("res://src/enemies/duelist/duelist_hardware.gd")
const Charge = preload("res://src/enemies/duelist/duelist_charge.gd")
const COMPOSITE = preload("res://gfx/duelist_composite.gdshader")
const CHARGE_INLAY = preload("res://gfx/duelist_charge_inlay.gdshader")
const MaxwellEye = preload("res://content/enemies/bosses/leviathan/materials/maxwell_eye.tres")
const DisplayPose = preload("res://src/enemies/duelist/duelist_display_pose.gd")
const Pace = preload("res://src/enemies/duelist/duelist_pace.gd")
const BLADE_START := 0.22
const BLADE_LENGTH := 2.42
const SWEEP_EXTENSION := 0.85
const BLADE_END := BLADE_START + BLADE_LENGTH
const SWEEP_END := BLADE_END + SWEEP_EXTENSION
const BLADE_WIDTH := 0.210
const HIP_HEIGHT := 2.51
const THIGH := 1.19
const SHIN := 1.25
const UPPER_ARM := 0.89
const FOREARM := 0.87
const OPTIC_TINT := Color("2dd4bf")
const SIGNAL_TINT := Color("ff2417")
## Head Maxwell's Eye monopolizes crimson-orange (#FF2A00); standby micro-LEDs use dim cold-teal (#2DD4BF)
const CHEST_IDLE := Color("ff3b14")
const CHEST_ATTACK := Color("ff1e08")
const STATUS_TINT := Color("2dd4bf")
const ARM_TINT := Color("2dd4bf")
const SHOULDER_TINT := Color("38bdf8")
const EXHAUST_TINT := Color("38bdf8")

var body: Node3D
var torso: Node3D
var head: Node3D
var weapon_root: Node3D
var weapon_spin: Node3D
var sword_grip_cant := 0.0
var armor_breached := false
var kerb := Vector2(INF, 0.0)
var ground_sampler: Callable
var ground_support_normal: Callable
var attack_ground_move: Callable
var player_avoid_move: Callable
var stair_lane: Callable
var blade_effect_endpoint: Callable
var sampling_attack := false
var legs: Array[Dictionary] = []
var arms: Array[Dictionary] = []
var blade_discs: Array = []
var blade_proxy: BladeProxy
var _lamp: Node3D
var _warning_spill: OmniLight3D
var _core_spill: OmniLight3D
var _visor_spill: OmniLight3D
var _blade_spill: OmniLight3D
var _blade_mount: Node3D
var _thrusters: Array[Node3D] = []
var _skeleton := Rig.new()
var _lumbar: Array[Node3D] = []
var _neck: Array[Node3D] = []
var _armor: Material = ShaderMaterial.new()
var _dark: Material = ShaderMaterial.new()
var _alloy: Material = ShaderMaterial.new()
var _trim: Material = ShaderMaterial.new()
var _signal := StandardMaterial3D.new()
var _blade: Material = ShaderMaterial.new()
var _blade_inlay := ShaderMaterial.new()
var _warm: Material = ShaderMaterial.new()
var _edge: Material = ShaderMaterial.new()
var _titanium: Material = ShaderMaterial.new()
var _ceramic := ShaderMaterial.new()
var _hood := ShaderMaterial.new()
var _gaiter := ShaderMaterial.new()
var _chrome := ShaderMaterial.new()
var _sensor := StandardMaterial3D.new()
var _optic := StandardMaterial3D.new()
var _temple := StandardMaterial3D.new()
var _status := StandardMaterial3D.new()
var _core := MaxwellEye.duplicate() as ShaderMaterial
var _arm_power := StandardMaterial3D.new()
var _shoulder_power := StandardMaterial3D.new()
var _exhaust_glow := StandardMaterial3D.new()


static func _detect_scheme() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scheme="):
			return a.trim_prefix("--scheme=").to_upper()
	return "MASTER"


func _setup_pbr(mat: ShaderMaterial, coat: Color, edge_c: Color, met: float, rough: float,
		mode: float, wear := 0.30, nrm := 0.22, clear := 0.05) -> void:
	mat.shader = COMPOSITE
	mat.set_shader_parameter("coating", coat)
	mat.set_shader_parameter("edge_tint", edge_c)
	mat.set_shader_parameter("grime_tint", Color(0.08, 0.09, 0.11, 1.0))
	mat.set_shader_parameter("metalness", met)
	mat.set_shader_parameter("finish_roughness", rough)
	mat.set_shader_parameter("surface_mode", mode)
	mat.set_shader_parameter("edge_wear", wear)
	mat.set_shader_parameter("normal_strength", nrm)
	mat.set_shader_parameter("clearcoat_amt", clear)


func _ready() -> void:
	var _cooked_dm := TurnCookedAssets.instantiate_cooked_subtree(
		TurnCookedAssets.enemy_scene_path("mech_duelist"),
		TurnCookedAssets.enemy_meta_path("mech_duelist"), self)
	if bool(_cooked_dm.get("__ok__", false)):
		set_effects(0.0, 0.0)
		set_charge_state(-1.0)
		DisplayPose.apply(self)
		_skeleton.sync(true)
		return

	var scheme := _detect_scheme()
	if scheme == "B":
		# Scheme B: F-22 RAM Basalt-Carbon Stealth & Anodized Bronze
		_setup_pbr(_armor as ShaderMaterial, Color("22272f"), Color("8e99a6"), 0.42, 0.62, 0.0, 0.46, 0.30, 0.02)
		_setup_pbr(_hood as ShaderMaterial, Color("252b34"), Color("94a0ad"), 0.44, 0.60, 0.0, 0.44, 0.28, 0.03)
		_setup_pbr(_ceramic, Color("3c444f"), Color("8c97a4"), 0.28, 0.58, 0.0, 0.30, 0.24, 0.02)
		_setup_pbr(_titanium as ShaderMaterial, Color("48515c"), Color("a4aeb8"), 0.86, 0.32, 1.0, 0.38, 0.24, 0.04)
		_setup_pbr(_warm as ShaderMaterial, Color("b6783e"), Color("e4b07c"), 0.90, 0.24, 1.0, 0.30, 0.20, 0.05)
	elif scheme == "C":
		# Scheme C: Orbital Ash-Ceramic & Industrial Hazard-Trim
		_setup_pbr(_armor as ShaderMaterial, Color("6c747e"), Color("cfd7e0"), 0.18, 0.58, 0.0, 0.38, 0.26, 0.02)
		_setup_pbr(_hood as ShaderMaterial, Color("646c76"), Color("c6cfd8"), 0.22, 0.56, 0.0, 0.36, 0.26, 0.03)
		_setup_pbr(_ceramic, Color("b85624"), Color("e28858"), 0.16, 0.54, 0.0, 0.34, 0.22, 0.03)
		_setup_pbr(_titanium as ShaderMaterial, Color("5e6772"), Color("9ca6b0"), 0.88, 0.34, 1.0, 0.30, 0.22, 0.05)
		_setup_pbr(_warm as ShaderMaterial, Color("a67449"), Color("d4a476"), 0.90, 0.28, 1.0, 0.24, 0.20, 0.05)
	else:
		# Master Scheme A+ v4 (70/20/10 High-Contrast Military Charcoal-Slate, Ceramic-Ash ID & Bare-Steel Chamfers)
		_setup_pbr(_armor as ShaderMaterial, Color("363e48"), Color("c2cbd6"), 0.34, 0.58, 0.0, 0.48, 0.32, 0.02)
		_setup_pbr(_hood as ShaderMaterial, Color("3b4450"), Color("c6cfd9"), 0.36, 0.56, 0.0, 0.46, 0.30, 0.03)
		_setup_pbr(_ceramic, Color("56606d"), Color("a4aeb8"), 0.24, 0.56, 0.0, 0.34, 0.26, 0.02)
		_setup_pbr(_titanium as ShaderMaterial, Color("5e6875"), Color("c4cdd8"), 0.84, 0.30, 1.0, 0.40, 0.26, 0.04)
		_setup_pbr(_warm as ShaderMaterial, Color("9e6e3c"), Color("d8ab78"), 0.86, 0.26, 1.0, 0.28, 0.20, 0.04)

	# Shared 20% deep gunmetal sub-chassis + ultra-matte carbon-black Kevlar gaiter + 10% mirror-chrome shafts
	_setup_pbr(_dark as ShaderMaterial, Color("1b2027"), Color("7c8794"), 0.78, 0.40, 1.0, 0.38, 0.26, 0.02)
	_setup_pbr(_gaiter, Color("101318"), Color("282e38"), 0.02, 0.92, 2.0, 0.08, 0.32, 0.0)
	_setup_pbr(_chrome, Color("dce4ec"), Color("f5f9fd"), 0.98, 0.07, 3.0, 0.16, 0.10, 0.08)
	_setup_pbr(_alloy as ShaderMaterial, Color("8a95a2"), Color("d4dce6"), 0.88, 0.24, 1.0, 0.32, 0.18, 0.05)
	_setup_pbr(_trim as ShaderMaterial, Color("262d36"), Color("828d9a"), 0.78, 0.38, 1.0, 0.32, 0.22, 0.02)
	_setup_pbr(_blade as ShaderMaterial, Color("242b34"), Color("94a0ad"), 0.90, 0.24, 1.0, 0.38, 0.20, 0.05)
	_setup_pbr(_edge as ShaderMaterial, Color("e0e7ef"), Color("ffffff"), 0.98, 0.07, 3.0, 0.24, 0.10, 0.08)

	_metal(_sensor, Color("0b0f14"), 0.30, 0.14)
	_emissive(_signal, Color(1.0, 0.045, 0.02), 4.2)
	_emissive(_optic, OPTIC_TINT, 0.75)
	_emissive(_temple, OPTIC_TINT, 0.65)
	_emissive(_status, STATUS_TINT, 0.68)
	_emissive(_arm_power, ARM_TINT, 0.72)
	_emissive(_shoulder_power, SHOULDER_TINT, 0.68)
	_emissive(_exhaust_glow, EXHAUST_TINT, 1.45)

	_blade_inlay.shader = CHARGE_INLAY
	_blade_inlay.set_shader_parameter("blade_length", BLADE_LENGTH)

	_build_core()
	for side in [-1.0, 1.0]:
		_build_leg(side)
		_build_arm(side)
	var surfaces := _casing_materials()
	for leg in legs:
		Hardware.build_leg(leg, surfaces)
	for arm in arms:
		Hardware.build_arm(arm, surfaces)
	_build_sword()
	_rig_geometry()
	set_effects(0.0, 0.0)
	set_charge_state(-1.0)
	DisplayPose.apply(self)
	_skeleton.sync(true)


func _metal(material: StandardMaterial3D, color: Color, metal: float, rough: float) -> void:
	material.albedo_color = color
	material.metallic = metal
	material.roughness = rough


func _emissive(material: StandardMaterial3D, color: Color, energy: float) -> void:
	material.albedo_color = color.darkened(0.45)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy


func _light(parent: Node3D, label: String, at: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var glow := OmniLight3D.new()
	glow.name = label
	glow.position = at
	glow.light_color = color
	glow.light_energy = energy
	glow.light_specular = 0.20
	glow.omni_range = reach
	glow.omni_attenuation = 1.85
	parent.add_child(glow)
	return glow


func _plate(parent: Node3D, size: Vector3, at: Vector3, material: Material, rotation_deg := Vector3.ZERO) -> MeshInstance3D:
	return MeshKit.add(parent, MeshKit.slab(size.x, size.z, size.y, 0.040), material, at, rotation_deg)


func _shell(parent: Node3D, sections: Array, at: Vector3, material: Material, rotation_deg := Vector3.ZERO) -> MeshInstance3D:
	return MeshKit.add(parent, Shell.loft(sections), material, at, rotation_deg)


func _joint(parent: Node3D, radius: float, breadth: float) -> void:
	# Ribbed ballistic Kevlar dust-gaiter core + machined U-clevis yoke housing (eliminates bare primitive spheres!)
	for rib_i in 5:
		var rx := (-2.0 + float(rib_i)) * breadth * 0.155
		var rr := radius * (0.94 if rib_i % 2 == 0 else 0.82)
		Parts.axle(parent, Vector3(rx, 0, 0), rr, breadth * 0.135, _gaiter, Vector3.RIGHT)
	# Heavy CNC Clevis Yoke collar & protective saddle bridge
	_plate(parent, Vector3(breadth * 0.86, radius * 0.64, radius * 1.98), Vector3(0, 0, radius * 0.14), _dark)
	_plate(parent, Vector3(breadth * 0.56, radius * 1.88, radius * 0.62), Vector3(0, 0, -radius * 0.18), _titanium)
	for side: float in [-1.0, 1.0]:
		var axial := side * breadth * 0.38
		_plate(parent, Vector3(breadth * 0.15, radius * 1.56, radius * 1.56), Vector3(axial, 0, 0), _dark)
		Parts.axle(parent, Vector3(axial + side * breadth * 0.06, 0, 0), radius * 0.80, breadth * 0.14, _titanium, Vector3.RIGHT)
		Parts.axle(parent, Vector3(axial + side * breadth * 0.12, 0, 0), radius * 0.52, breadth * 0.08, _dark, Vector3.RIGHT)
		Parts.axle(parent, Vector3(axial + side * breadth * 0.16, 0, 0), radius * 0.23, breadth * 0.06, _warm, Vector3.RIGHT)
		for i in range(4):
			var angle := PI * (float(i) * 0.5 + 0.25)
			var point := Vector3(axial + side * breadth * 0.10, sin(angle) * radius * 0.66, cos(angle) * radius * 0.66)
			_fastener(parent, point, radius * 0.090, side * Vector3.RIGHT)


func _vents(parent: Node3D, at: Vector3, count: int, width: float, depth: float, spacing: float,
		rotation := Vector3.ZERO) -> void:
	var housing := MeshKit.pivot(parent, at)
	housing.set_meta(&"joint_detail", true)
	housing.rotation_degrees = rotation
	_plate(housing, Vector3(width + 0.032, count * spacing + 0.018, depth), Vector3.ZERO, _dark)
	for i in count:
		var height := (float(i) - float(count - 1) * 0.5) * spacing
		_plate(housing, Vector3(width, spacing * 0.39, depth * 0.68), Vector3(0, height, -depth * 0.57),
			_titanium, Vector3(21, 0, 0))


func _fastener(parent: Node3D, at: Vector3, radius: float, axis := Vector3.FORWARD) -> void:
	Parts.axle(parent, at, radius, radius * 0.72, _alloy, axis)
	Parts.axle(parent, at + axis * radius * 0.37, radius * 0.47, radius * 0.16, _dark, axis)


func _piston(parent: Node3D, mount: Vector3, end: Vector3, radius: float) -> void:
	var span := end - mount
	var direction := span.normalized()
	var travel := span.length()
	# Lathe-turned mirror-chrome piston rod + gunmetal cylinder barrel + phosphor-bronze gland seal
	Parts.axle(parent, mount + span * 0.50, radius * 0.45, travel, _chrome, direction)
	Parts.axle(parent, mount + span * 0.27, radius, travel * 0.55, _dark, direction)
	Parts.axle(parent, mount + span * 0.54, radius * 1.16, radius * 0.68, _warm, direction)
	Parts.axle(parent, mount, radius * 1.28, radius * 0.88, _titanium, direction)
	Parts.axle(parent, end, radius * 0.84, radius * 0.72, _titanium, direction)


func _casing_materials() -> Dictionary:
	return {"frame": _dark, "steel": _titanium, "coat": _armor, "gaiter": _gaiter, "chrome": _chrome,
		"ceramic": _ceramic, "hood": _hood, "sensor": _sensor, "optic": _optic, "status": _status,
		"warm": _warm, "core": _core, "arm_power": _arm_power,
		"shoulder_power": _shoulder_power, "temple": _temple}


func _build_core() -> void:
	body = MeshKit.pivot(self, Vector3(0, HIP_HEIGHT, 0), "Pelvis")
	_shell(body, [
		[-0.174, 0.175, 0.130, 0, 0.028], [-0.122, 0.294, 0.173, 0, 0.028],
		[-0.054, 0.353, 0.190, 0, 0.027], [0.029, 0.371, 0.202, 0, 0.028],
		[0.092, 0.308, 0.177, 0, 0.022], [0.160, 0.221, 0.137, 0, 0.024],
	], Vector3.ZERO, _gaiter)
	Fuselage.pelvis(body, _casing_materials())
	torso = MeshKit.pivot(body, Vector3(0, 0.25, 0.0), "Chest")
	# Solid sealed inner Kevlar & hydraulic spinal core (100% eliminates see-through waist rib-cage gap!)
	_shell(torso, [
		[-0.185, 0.212, 0.156, 0, 0.016], [-0.085, 0.232, 0.172, 0, 0.018],
		[0.055, 0.236, 0.176, 0, 0.020], [0.192, 0.244, 0.182, 0, 0.026],
		[0.31, 0.268, 0.186, 0, 0.034], [0.435, 0.318, 0.196, 0, 0.042],
		[0.557, 0.390, 0.212, 0, 0.046], [0.711, 0.441, 0.222, 0, 0.050],
		[0.856, 0.448, 0.194, 0, 0.061], [0.969, 0.350, 0.152, 0, 0.053],
		[1.095, 0.152, 0.144, 0, 0.009],
	], Vector3.ZERO, _gaiter)
	Fuselage.thorax(torso, _casing_materials())
	Hardware.build_chest(torso, _casing_materials())
	for i in 4:
		var y := -0.035 + 0.086 * i
		var size := 0.208 + 0.015 * i
		var ring := MeshKit.pivot(torso, Vector3(0, y, 0), "Lumbar%d" % (i + 1))
		_lumbar.append(ring)
		for side: float in [-1.0, 1.0]:
			Armor.fit(ring, [
				[-0.036, size - 0.01, 0.155 + 0.008 * i, 0, -0.014, 7, 86, 0.043],
				[0.002, size + 0.029, 0.172 + 0.009 * i, 0, -0.010, 5, 121, 0.053],
				[0.039, size + 0.018, 0.163 + 0.009 * i, 0, -0.007, 8, 131, 0.037],
			], _dark if i % 2 == 1 else _armor, _dark, _dark, 0.018, side)
			Armor.fit(ring, [
				[-0.043, size - 0.003, 0.150 + 0.006 * i, 0, 0.016, 136, 174, -0.015],
				[0.009, size + 0.019, 0.157 + 0.010 * i, 0, 0.020, 135, 175, -0.026],
				[0.041, size + 0.001, 0.153 + 0.009 * i, 0, 0.012, 145, 174, -0.018],
			], _titanium, _dark, _dark, 0.012, side)
	for side: float in [-1.0, 1.0]:
		_piston(torso, Vector3(side * 0.204, -0.103, 0.125), Vector3(side * 0.277, 0.312, 0.132), 0.028)
		_piston(torso, Vector3(side * 0.157, -0.083, 0.159), Vector3(side * 0.215, 0.271, 0.186), 0.021)
		# Front-flank oblique abdominal hydraulic stabilizer pistons (Titanfall-style mechanical core!)
		_piston(torso, Vector3(side * 0.155, -0.075, -0.145), Vector3(side * 0.245, 0.365, -0.122), 0.031)
		_piston(torso, Vector3(side * 0.088, -0.055, -0.172), Vector3(side * 0.142, 0.325, -0.158), 0.024)

	# Upper-sternum machined gunmetal louver block (replaces dead RGB(0,0,0) unlit sensor block!)
	_lamp = MeshKit.pivot(torso, Vector3(0, 0.971, -0.243), "DashWarning")
	_vents(torso, Vector3(0, 0.968, -0.214), 3, 0.092, 0.024, 0.018)
	_plate(_lamp, Vector3(0.042, 0.024, 0.012), Vector3.ZERO, _signal)
	_warning_spill = _light(_lamp, "WarningSpill", Vector3(0, 0.005, -0.112), Color("ff3e29"), 0.0, 2.35)

	# Reinforced +30% thicker neck column + turret collar ring + throat gorget + 4 chrome hydraulic dampers
	_shell(torso, [
		[0.995, 0.178, 0.176, 0, 0.004], [1.108, 0.156, 0.154, 0, -0.014],
		[1.218, 0.138, 0.138, 0, -0.030],
	], Vector3.ZERO, _gaiter)
	Parts.axle(torso, Vector3(0, 1.018, -0.006), 0.166, 0.036, _dark, Vector3.UP)
	Parts.axle(torso, Vector3(0, 1.036, -0.008), 0.148, 0.022, _titanium, Vector3.UP)
	Casing.panel(torso, PackedVector3Array([
		Vector3(-0.082, 1.005, -0.176), Vector3(0.082, 1.005, -0.176),
		Vector3(0.088, 1.106, -0.162), Vector3(-0.088, 1.106, -0.162),
	]), Vector3(0, 0.24, -0.97), 0.024, _armor, _titanium)
	Parts.axle(torso, Vector3(0, 0.13, 0.005), 0.168, 0.48, _dark, Vector3.UP)
	for side: float in [-1.0, 1.0]:
		# Sternocleidomastoid hydraulic actuators wrapped in dark ribbed rubber dust-bellows + ball-joint clevis caps
		var np0 := Vector3(side * 0.182, 0.962, -0.118)
		var np1 := Vector3(side * 0.108, 1.192, -0.056)
		_piston(torso, np0, np1, 0.026)
		for nb_i in 4:
			var nbp := np0.lerp(np1, 0.24 + float(nb_i) * 0.15)
			Parts.axle(torso, nbp, 0.031 if nb_i % 2 == 0 else 0.026, 0.022, _gaiter, (np1 - np0).normalized())
		_piston(torso, Vector3(side * 0.138, 0.988, 0.086), Vector3(side * 0.090, 1.188, 0.048), 0.022)
		Casing.panel(torso, PackedVector3Array([
			Vector3(side * 0.118, 0.988, -0.128), Vector3(side * 0.184, 0.972, -0.025),
			Vector3(side * 0.162, 1.088, 0.012), Vector3(side * 0.106, 1.095, -0.096),
		]), Vector3(side * 0.88, 0.22, -0.42), 0.022, _armor, _titanium)
	for i in 3:
		var y := 1.052 + i * 0.052
		var segment := MeshKit.pivot(torso, Vector3(0, y, -0.015 - i * 0.007), "Neck%d" % (i + 1))
		_neck.append(segment)
		Armor.fit(segment, [
			[-0.020, 0.152 - i * 0.007, 0.154, 0, 0.005, 36, 324, 0.0],
			[0.004, 0.160 - i * 0.006, 0.162, 0, 0.005, 32, 328, 0.0],
			[0.030, 0.146 - i * 0.006, 0.150, 0, 0.003, 40, 320, 0.0],
		], _armor if i == 0 else _dark, _titanium, _dark, 0.022)

	head = MeshKit.pivot(torso, Vector3(0, 1.148, -0.036), "Helmet")
	Fuselage.helmet(head, _casing_materials())
	Hardware.build_helmet(head, _casing_materials())
	# Head Maxwell's Eye crimson spill light!
	_core_spill = _light(head, "ReactorSpill", Vector3(0, 0.29, -0.48), CHEST_IDLE, 0.0, 0.42)
	_visor_spill = _light(head, "OpticBounce", Vector3(0, 0.28, -0.44), Color("ff4418"), 0.0, 0.32)


func _build_leg(side: float) -> void:
	var hip := MeshKit.pivot(self, Vector3.ZERO, "Hip")
	var knee := MeshKit.pivot(self, Vector3.ZERO, "Knee")
	var ankle := MeshKit.pivot(self, Vector3.ZERO, "Foot")
	var thigh_armor := MeshKit.pivot(hip, Vector3.ZERO, "ThighArmor")
	var thigh_flank := MeshKit.pivot(hip, Vector3.ZERO, "ThighFlank")
	var shin_armor := MeshKit.pivot(knee, Vector3.ZERO, "ShinArmor")
	thigh_armor.set_meta(&"joint_detail", true)
	thigh_flank.set_meta(&"joint_detail", true)
	shin_armor.set_meta(&"joint_detail", true)
	_joint(hip, 0.131, 0.254)
	_shell(hip, [
		[-1.156, 0.081, 0.088, 0, 0.0], [-1.020, 0.112, 0.121, 0, 0.015],
		[-0.824, 0.150, 0.146, 0, 0.017], [-0.607, 0.176, 0.162, 0, 0.014],
		[-0.365, 0.187, 0.169, 0, 0.022], [-0.179, 0.151, 0.135, 0, 0.026],
		[-0.081, 0.119, 0.115, 0, 0.0],
	], Vector3.ZERO, _gaiter)
	Armor.fit_split(thigh_armor, [
		[-1.055, 0.124, 0.128, -0.014, -0.005, -39, 45, 0.061],
		[-0.913, 0.164, 0.177, -0.009, -0.012, -44, 70, 0.082],
		[-0.683, 0.206, 0.206, -0.003, -0.012, -49, 83, 0.109],
		[-0.459, 0.221, 0.212, 0.006, -0.013, -44, 85, 0.139],
		[-0.292, 0.214, 0.193, 0.009, -0.011, -29, 81, 0.166],
		[-0.195, 0.146, 0.136, 0.014, -0.014, 3, 57, 0.114],
	], _armor, _titanium, _alloy, _dark, 0.029, side)
	Armor.fit(thigh_flank, [
		[-1.008, 0.111, 0.128, -0.014, 0.004, -61, -46, -0.027],
		[-0.855, 0.169, 0.178, -0.008, 0.002, -101, -51, -0.069],
		[-0.642, 0.189, 0.197, -0.013, 0.001, -116, -54, -0.092],
		[-0.416, 0.199, 0.192, -0.005, 0.008, -122, -52, -0.076],
		[-0.248, 0.172, 0.157, -0.002, 0.008, -105, -60, -0.059],
	], _armor, _titanium, _dark, 0.023, side)
	Armor.fit(thigh_flank, [
		[-0.544, 0.201, 0.180, 0.002, 0.006, 88, 119, 0.088],
		[-0.434, 0.219, 0.193, 0.008, 0.013, 91, 147, 0.065],
		[-0.319, 0.214, 0.190, 0.010, 0.015, 98, 165, 0.051],
		[-0.198, 0.173, 0.146, 0.011, 0.013, 79, 154, 0.038],
		[-0.130, 0.135, 0.130, 0.008, 0.015, 87, 117, 0.025],
	], _titanium, _alloy, _dark, 0.022, side)
	Armor.fit(thigh_flank, [
		[-0.889, 0.150, 0.151, 0, 0.017, 99, 132, 0.073],
		[-0.721, 0.201, 0.181, 0.004, 0.020, 92, 151, 0.072],
		[-0.465, 0.213, 0.192, 0.009, 0.022, 98, 166, 0.046],
		[-0.299, 0.161, 0.164, 0.008, 0.027, 115, 167, 0.044],
	], _titanium, _dark, _dark, 0.023, side)
	_piston(hip, Vector3(side * 0.108, -0.259, 0.144), Vector3(side * 0.086, -1.030, 0.100), 0.040)
	_piston(hip, Vector3(side * -0.075, -0.344, 0.140), Vector3(side * -0.065, -1.049, 0.076), 0.029)

	_joint(knee, 0.137, 0.231)
	_shell(knee, [
		[-1.200, 0.058, 0.062, 0, 0.0], [-1.090, 0.079, 0.080, 0, 0.030],
		[-0.851, 0.097, 0.108, 0, 0.055], [-0.628, 0.129, 0.133, 0, 0.082],
		[-0.406, 0.144, 0.141, 0, 0.076], [-0.211, 0.114, 0.110, 0, 0.032],
		[-0.074, 0.094, 0.095, 0, 0.014],
	], Vector3.ZERO, _gaiter)
	Armor.fit_split(shin_armor, [
		[-1.122, 0.080, 0.082, -0.008, -0.016, -29, 36, 0.030],
		[-0.983, 0.098, 0.115, -0.006, -0.010, -42, 49, 0.062],
		[-0.775, 0.116, 0.137, 0.002, -0.004, -48, 61, 0.086],
		[-0.521, 0.138, 0.161, 0.005, -0.002, -49, 70, 0.100],
		[-0.291, 0.155, 0.175, 0.003, -0.011, -46, 73, 0.092],
		[-0.157, 0.121, 0.165, 0.001, -0.014, -44, 66, 0.025],
	], _armor, _titanium, _alloy, _dark, 0.026, side)
	var patella := MeshKit.pivot(knee, Vector3.ZERO, "Patella")
	var patella_armor := MeshKit.pivot(patella, Vector3.ZERO, "KneeCover")
	patella_armor.set_meta(&"joint_detail", true)
	Armor.fit(patella_armor, [
		[-0.187, 0.103, 0.143, 0, -0.010, -39, 45, 0.029],
		[-0.110, 0.123, 0.149, 0, -0.026, -57, 62, 0.055],
		[-0.019, 0.136, 0.152, 0, -0.026, -62, 68, 0.041],
		[0.046, 0.102, 0.125, 0, -0.015, -48, 55, 0.021],
	], _ceramic, _alloy, _dark, 0.021, side)
	Armor.fit(knee, [
		[-0.937, 0.101, 0.119, 0.004, 0.057, 108, 149, 0.109],
		[-0.725, 0.149, 0.145, 0.007, 0.087, 98, 163, 0.099],
		[-0.518, 0.179, 0.153, 0.007, 0.083, 91, 169, 0.083],
		[-0.307, 0.166, 0.138, 0.004, 0.072, 98, 158, 0.096],
		[-0.196, 0.116, 0.105, 0.003, 0.052, 111, 148, 0.069],
	], _armor, _titanium, _dark, 0.027, side)
	Armor.fit(knee, [
		[-0.934, 0.096, 0.102, 0, 0.046, -123, -79, -0.039],
		[-0.718, 0.149, 0.137, -0.003, 0.076, -161, -71, -0.060],
		[-0.481, 0.163, 0.145, -0.004, 0.080, -169, -66, -0.066],
		[-0.302, 0.142, 0.129, -0.005, 0.065, -153, -82, -0.053],
	], _titanium, _armor, _dark, 0.021, side)
	_piston(knee, Vector3(side * 0.052, -0.273, 0.192), Vector3(side * 0.059, -1.077, 0.100), 0.036)
	_vents(knee, Vector3(side * 0.056, -0.52, 0.231), 4, 0.065, 0.019, 0.043, Vector3(0, side * 162, 0))
	_plate(knee, Vector3(0.065, 0.113, 0.027), Vector3(0, -0.666, 0.236), _trim)
	_plate(knee, Vector3(0.020, 0.008, 0.008), Vector3(0, -0.699, 0.252), _status)
	var exhaust := MeshKit.pivot(knee, Vector3(0, -0.58, 0.242), "Booster")
	_plate(exhaust, Vector3(0.043, 0.066, 0.018), Vector3(0, -0.070, 0.011), _exhaust_glow)
	_light(exhaust, "ExhaustSpill", Vector3(0, -0.11, 0.18), Color("38bdf8"), 0.95, 1.50)
	_thrusters.append(exhaust)

	_joint(ankle, 0.082, 0.145)
	_shell(ankle, [
		[-0.172, 0.128, 0.205, 0, -0.032], [-0.142, 0.134, 0.214, 0, -0.030],
		[-0.108, 0.126, 0.202, 0, -0.028], [-0.068, 0.114, 0.182, 0, -0.035],
		[-0.018, 0.092, 0.156, 0, -0.048], [0.036, 0.076, 0.106, 0, -0.012],
	], Vector3.ZERO, _dark)
	# Twin ankle hydraulic shock dampers + rear articulated heel stabilizer spur
	for f_s: float in [-1.0, 1.0]:
		_piston(ankle, Vector3(f_s * 0.078, 0.045, 0.042), Vector3(f_s * 0.088, -0.125, 0.118), 0.018)
	_plate(ankle, Vector3(0.198, 0.052, 0.165), Vector3(0, -0.144, 0.155), _titanium, Vector3(-12, 0, 0))
	_plate(ankle, Vector3(0.176, 0.024, 0.096), Vector3(0, -0.163, 0.152), _gaiter)

	var toe := MeshKit.pivot(ankle, Rig.TOE_HINGE, "Forefoot")
	var toe_cover := MeshKit.pivot(toe, Vector3.ZERO, "ToeCover")
	toe_cover.set_meta(&"joint_detail", true)
	# Split twin-claw tactical forefoot + armored instep bridge (+35% stance footprint!)
	for t_s: float in [-1.0, 1.0]:
		var tx := t_s * 0.074
		_plate(toe, Vector3(0.122, 0.052, 0.255), Vector3(tx * 1.08, -0.042, -0.112), _dark, Vector3(6, t_s * -6.0, 0))
		_plate(toe, Vector3(0.076, 0.024, 0.185), Vector3(tx, -0.062, -0.112), _gaiter, Vector3(0, t_s * -5.0, 0))
		_plate(toe_cover, Vector3(0.098, 0.034, 0.205), Vector3(tx, -0.012, -0.098), _armor, Vector3(14, t_s * -5.0, 0))
		_plate(toe_cover, Vector3(0.056, 0.022, 0.062), Vector3(tx * 1.06, -0.045, -0.196), _titanium, Vector3(24, t_s * -5.0, 0))
	Casing.panel(toe_cover, PackedVector3Array([
		Vector3(-0.096, 0.002, -0.095), Vector3(-0.084, 0.036, -0.012),
		Vector3(0.084, 0.036, -0.012), Vector3(0.096, 0.002, -0.095),
		Vector3(0.042, -0.010, -0.145), Vector3(-0.042, -0.010, -0.145),
	]), Vector3(0, 0.90, -0.42), 0.028, _ceramic if side > 0.0 else _armor, _titanium)
	for z: float in [-0.085, 0.042]:
		_plate(ankle, Vector3(0.192, 0.020, 0.068), Vector3(0, -0.164, z), _gaiter)
	legs.append({"hip": hip, "knee": knee, "ankle": ankle, "toe": toe, "patella": patella, "side": side,
		"thigh_armor": thigh_armor, "thigh_flank": thigh_flank, "shin_armor": shin_armor,
		"patella_armor": patella_armor, "toe_cover": toe_cover})


func _build_arm(side: float) -> void:
	var shoulder := MeshKit.pivot(self, Vector3.ZERO, "Shoulder")
	var elbow := MeshKit.pivot(self, Vector3.ZERO, "Elbow")
	var wrist := MeshKit.pivot(self, Vector3.ZERO, "Hand")
	var clavicle := MeshKit.pivot(torso, Vector3(side * 0.36, 0.86, 0.02), "Clavicle")
	var scapula := MeshKit.pivot(torso, Vector3(side * 0.30, 0.74, 0.194), "Scapula")
	var cap := MeshKit.pivot(shoulder, Vector3.ZERO, "ShoulderCap")
	var cap_cover := MeshKit.pivot(cap, Vector3.ZERO, "PauldronCover")
	cap_cover.set_meta(&"joint_detail", true)
	var twist := MeshKit.pivot(elbow, Vector3.ZERO, "ForearmTwist")
	Armor.fit(scapula, [
		[-0.259, 0.058, 0.070, -0.148, 0.017, 135, 172, -0.055],
		[-0.139, 0.132, 0.108, -0.124, 0.018, 115, 192, -0.067],
		[-0.035, 0.179, 0.140, -0.111, 0.015, 107, 207, -0.061],
		[0.080, 0.182, 0.140, -0.116, 0.008, 102, 205, -0.053],
		[0.160, 0.159, 0.107, -0.118, 0.001, 112, 194, -0.038],
		[0.208, 0.087, 0.051, -0.104, 0.010, 126, 170, -0.025],
	], _armor, _titanium, _dark, 0.029, side)
	Casing.panel(scapula, PackedVector3Array([
		Vector3(side * -0.150, -0.119, 0.129), Vector3(side * -0.133, 0.044, 0.149),
		Vector3(side * -0.061, 0.146, 0.126), Vector3(side * 0.001, 0.118, 0.121),
		Vector3(side * -0.028, 0.012, 0.151), Vector3(side * -0.114, -0.160, 0.127),
	]), Vector3(side * -0.18, 0, 1), 0.018, _titanium, _alloy)
	# Clavicle structural armor bridge + piston linking torso shoulder socket cleanly
	Casing.panel(clavicle, PackedVector3Array([
		Vector3(side * -0.145, 0.042, -0.075), Vector3(side * 0.145, 0.052, -0.065),
		Vector3(side * 0.155, 0.028, 0.075), Vector3(side * -0.135, 0.035, 0.082),
	]), Vector3(0, 1, -0.15), 0.028, _titanium, _alloy)
	_piston(clavicle, Vector3(side * -0.14, -0.026, 0.038), Vector3(side * 0.13, 0.012, 0.028), 0.034)
	# 3-Tier Spherical Shoulder Gimbal Actuator Housing + Twin Hydraulic Damper (eliminates boxy grey shoulder block!)
	var gim_pos := Vector3(side * 0.155, 0.008, 0.004)
	Parts.axle(clavicle, gim_pos, 0.096, 0.145, _dark, Vector3.FORWARD)
	Parts.axle(clavicle, gim_pos, 0.104, 0.056, _titanium, Vector3.RIGHT)
	Parts.axle(clavicle, gim_pos + Vector3(0, 0, -0.058), 0.068, 0.032, _warm, Vector3.FORWARD)
	_piston(clavicle, Vector3(side * -0.04, 0.058, -0.042), Vector3(side * 0.185, 0.034, -0.036), 0.024)
	Casing.panel(clavicle, PackedVector3Array([
		Vector3(side * 0.035, 0.076, -0.112), Vector3(side * 0.225, 0.052, -0.098),
		Vector3(side * 0.242, -0.032, 0.092), Vector3(side * 0.045, 0.035, 0.108),
	]), Vector3(side * 0.35, 0.85, -0.35), 0.034, _armor, _titanium)
	_joint(shoulder, 0.126, 0.236)
	_shell(shoulder, [
		[-0.853, 0.055, 0.055, 0, 0.005], [-0.726, 0.080, 0.081, 0, 0.013],
		[-0.494, 0.110, 0.107, 0, 0.021], [-0.270, 0.123, 0.117, 0, 0.022],
		[-0.116, 0.106, 0.104, 0, 0.009], [0.062, 0.081, 0.081, 0, 0],
	], Vector3.ZERO, _gaiter)
	var cap_shift := 0.020 if side < 0.0 else 0.0
	Armor.fit(cap_cover, [
		[-0.505, 0.102, 0.102, cap_shift, -0.006, 26, 83, 0.101],
		[-0.342, 0.148, 0.151, cap_shift, 0, -12, 121, 0.143],
		[-0.206, 0.168, 0.174, cap_shift, 0.007, -24, 147, 0.111],
		[-0.082, 0.153, 0.152, cap_shift, 0.010, -16, 147, 0.067],
		[0.017, 0.113, 0.115, cap_shift, 0.009, 1, 124, 0.053],
		[0.084, 0.057, 0.064, cap_shift, 0.006, 32, 95, 0.023],
	], _armor, _alloy, _dark, 0.027, side)
	if side < 0.0:
		Armor.fit(cap_cover, [
			[-0.380, 0.124, 0.140, 0.035, 0.004, 90, 129, 0.083],
			[-0.262, 0.154, 0.161, 0.030, 0.009, 62, 142, 0.106],
			[-0.154, 0.167, 0.170, 0.027, 0.012, 47, 130, 0.060],
			[-0.092, 0.143, 0.154, 0.028, 0.008, 68, 119, 0.042],
		], _ceramic, _alloy, _dark, 0.021, side)
		_fastener(cap_cover, Vector3(-0.179, -0.194, 0.010), 0.018, Vector3.LEFT)
	Armor.fit(shoulder, [
		[-0.738, 0.081, 0.070, 0, 0.004, 4, 42, 0.028],
		[-0.598, 0.120, 0.111, 0.003, 0.003, -27, 68, 0.083],
		[-0.439, 0.130, 0.124, 0.005, 0.001, -29, 62, 0.064],
		[-0.358, 0.111, 0.094, 0.005, 0.002, -12, 31, 0.051],
	], _armor, _titanium, _dark, 0.018, side)
	Armor.fit(shoulder, [
		[-0.746, 0.080, 0.092, 0, 0.019, 133, 178, 0.024],
		[-0.585, 0.111, 0.122, 0.003, 0.021, 103, 198, 0.061],
		[-0.436, 0.122, 0.133, 0.005, 0.030, 108, 206, 0.051],
		[-0.289, 0.114, 0.123, 0.002, 0.032, 128, 192, 0.055],
	], _titanium, _armor, _dark, 0.021, side)
	Parts.tube(shoulder, PackedVector3Array([
		Vector3(side * 0.058, -0.752, 0.056), Vector3(side * 0.061, -0.528, 0.081),
		Vector3(side * 0.074, -0.390, 0.108), Vector3(side * 0.082, -0.301, 0.108),
	]), 0.017, _warm)

	_joint(elbow, 0.090, 0.175)
	_shell(elbow, [
		[-0.824, 0.047, 0.052, 0, 0.002], [-0.748, 0.058, 0.064, 0, 0.004],
		[-0.624, 0.082, 0.083, 0, 0.007], [-0.429, 0.100, 0.098, 0, 0.018],
		[-0.245, 0.105, 0.104, 0, 0.022], [-0.104, 0.077, 0.079, 0, 0.006],
	], Vector3.ZERO, _gaiter)
	Armor.fit_split(twist, [
		[-0.742, 0.066, 0.073, 0, -0.002, -22, 65, 0.055],
		[-0.609, 0.088, 0.103, 0.003, -0.007, -37, 83, 0.093],
		[-0.482, 0.118, 0.130, 0.003, -0.013, -38, 93, 0.113],
		[-0.335, 0.136, 0.136, 0.009, -0.010, -31, 97, 0.122],
		[-0.232, 0.115, 0.108, 0.009, -0.005, -10, 86, 0.089],
		[-0.157, 0.089, 0.090, 0.005, 0.0, 29, 69, 0.072],
	], _armor, _titanium, _alloy, _dark, 0.025, side)
	Armor.fit(twist, [
		[-0.696, 0.078, 0.073, 0.001, 0.016, 110, 147, 0.056],
		[-0.570, 0.092, 0.100, 0.004, 0.026, 107, 158, 0.071],
		[-0.396, 0.106, 0.113, 0.005, 0.029, 112, 165, 0.063],
		[-0.275, 0.102, 0.100, 0.005, 0.022, 123, 166, 0.044],
	], _titanium, _alloy, _dark, 0.022, side)
	_piston(elbow, Vector3(side * -0.058, -0.199, 0.095), Vector3(side * -0.039, -0.721, 0.052), 0.026)
	_fastener(twist, Vector3(side * 0.108, -0.419, -0.065), 0.017, Vector3(side * 0.80, 0.0, -0.60))
	_shell(twist, [
		[-0.834, 0.049, 0.048, 0, 0], [-0.808, 0.062, 0.057, 0, 0],
		[-0.775, 0.062, 0.057, 0, 0], [-0.759, 0.053, 0.052, 0, 0],
	], Vector3.ZERO, _titanium)
	_joint(wrist, 0.046, 0.071)
	var fingers := Hand.build(wrist, side > 0.0, _casing_materials())
	arms.append({"shoulder": shoulder, "elbow": elbow, "wrist": wrist, "side": side,
		"clavicle": clavicle, "scapula": scapula, "cap": cap, "twist": twist, "fingers": fingers,
		"breakaway_cap": cap_cover})


func _build_sword() -> void:
	weapon_root = MeshKit.pivot(self, Vector3.ZERO, "SwordGrip")
	weapon_spin = MeshKit.pivot(weapon_root, Vector3.ZERO, "SwordBlade")
	_mesh_blade()
	# Skeletonized Slotted CNC Tactical Tsuba (open lightening window + twin side rails + blade-catch lugs + brass locking pins!)
	for ts_z: float in [-0.040, 0.040]:
		_plate(weapon_spin, Vector3(0.214, 0.026, 0.022), Vector3(0.014, 0.148, ts_z), _dark, Vector3(0, 0, -10))
		_plate(weapon_spin, Vector3(0.162, 0.012, 0.016), Vector3(0.014, 0.162, ts_z), _titanium, Vector3(0, 0, -10))
	_plate(weapon_spin, Vector3(0.042, 0.068, 0.106), Vector3(-0.078, 0.168, 0), _titanium, Vector3(0, 0, -10))
	_plate(weapon_spin, Vector3(0.036, 0.058, 0.102), Vector3(0.106, 0.140, 0), _dark, Vector3(0, 0, -10))
	_plate(weapon_spin, Vector3(0.118, 0.056, 0.058), Vector3(0.018, 0.202, 0), _titanium, Vector3(0, 0, -5))
	Parts.axle(weapon_spin, Vector3(-0.032, 0.152, 0), 0.011, 0.112, _warm, Vector3.BACK)
	Parts.axle(weapon_spin, Vector3(0.052, 0.208, 0), 0.018, 0.074, _warm, Vector3.BACK)
	for side: float in [-1.0, 1.0]:
		var z := side * 0.034
		var toward := Vector3.BACK * side
		Casing.panel(weapon_spin, PackedVector3Array([
			Vector3(-0.048, 0.182, z), Vector3(-0.042, 0.285, z),
			Vector3(0.012, 0.395, z * 0.78), Vector3(0.066, 0.335, z * 0.85),
			Vector3(0.072, 0.188, z),
		]), toward, 0.014, _dark, _alloy)
		_fastener(weapon_spin, Vector3(0.026, 0.256, side * 0.042), 0.008, toward)
	# Slimmed ergonomic oval tactical tsuka hilt (-26% girth) + compact forged kashira pommel (zero sausage hilt!)
	var h_w := Hand.GRIP_WIDTH * 0.74
	var h_d := Hand.GRIP_DEPTH * 0.72
	_plate(weapon_spin, Vector3(h_w, 0.348, h_d), Vector3(0, -0.032, 0), _gaiter)
	_plate(weapon_spin, Vector3(0.082, 0.052, 0.072), Vector3(0, -0.218, 0), _dark)
	_plate(weapon_spin, Vector3(0.062, 0.018, 0.056), Vector3(0, -0.250, 0), _warm)
	for i in range(9):
		_plate(weapon_spin, Vector3(h_w + 0.004, 0.009, h_d + 0.004),
			Vector3(0, 0.100 - i * 0.033, 0), _dark if i % 2 == 0 else _titanium, Vector3(0, 0, 7 if i % 2 == 0 else -7))


func _mesh_blade() -> void:
	var mesh := Blade.body(BLADE_LENGTH, BLADE_WIDTH)
	_blade_mount = MeshKit.pivot(weapon_spin, Vector3(0, BLADE_START, 0), "ResonatingBlade")
	_blade_mount.set_meta(&"joint_detail", true)
	var sword := MeshKit.add(_blade_mount, mesh, null)
	sword.set_surface_override_material(0, _blade)
	sword.set_surface_override_material(1, _edge)
	MeshKit.add(_blade_mount, Blade.channels(BLADE_LENGTH, BLADE_WIDTH), _dark)
	var inlay := MeshKit.add(_blade_mount, Blade.inlays(BLADE_LENGTH, BLADE_WIDTH), _blade_inlay)
	inlay.name = "BladeInlay"
	inlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var energized_edge := MeshKit.add(_blade_mount, Blade.charge_edge(BLADE_LENGTH, BLADE_WIDTH), _blade_inlay)
	energized_edge.name = "EnergizedEdge"
	energized_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blade_spill = _light(_blade_mount, "BladeSpill", Vector3(0.015, 0.45, 0), Color("38bdf8"), 0.0, 1.4)
	var radii := PackedFloat32Array()
	radii.resize(Blade.SLICES + 1)
	for surface in mesh.get_surface_count():
		var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var index := clampi(roundi(vertex.y * Blade.SLICES / BLADE_LENGTH), 0, Blade.SLICES)
			radii[index] = maxf(radii[index], Vector2(vertex.x, vertex.z).length())
	for i in range(radii.size()):
		blade_discs.append({"y": BLADE_START + BLADE_LENGTH * float(i) / Blade.SLICES, "r": radii[i]})


func _rig_geometry() -> void:
	_skeleton.name = "DuelistSkeleton"
	add_child(_skeleton)
	var pelvis := _skeleton.attach(body, "Pelvis", -1)
	var lower := pelvis
	for i in _lumbar.size():
		lower = _skeleton.attach(_lumbar[i], "Lumbar_%d" % (i + 1), lower)
	var chest := _skeleton.attach(torso, "Chest", lower)
	var cervical := chest
	for i in _neck.size():
		cervical = _skeleton.attach(_neck[i], "Cervical_%d" % (i + 1), cervical)
	_skeleton.attach(head, "Head", cervical)
	for leg in legs:
		var suffix := "_L" if leg["side"] < 0.0 else "_R"
		var thigh := _skeleton.attach(leg["hip"], "Thigh" + suffix, pelvis)
		var shin := _skeleton.attach(leg["knee"], "Shin" + suffix, thigh)
		_skeleton.attach(leg["patella"], "Patella" + suffix, shin)
		var ankle := _skeleton.attach(leg["ankle"], "Ankle" + suffix, shin)
		_skeleton.attach(leg["toe"], "Forefoot" + suffix, ankle)
	for arm in arms:
		var suffix := "_L" if arm["side"] < 0.0 else "_R"
		var clavicle := _skeleton.attach(arm["clavicle"], "Clavicle" + suffix, chest)
		_skeleton.attach(arm["scapula"], "Scapula" + suffix, clavicle)
		var shoulder := _skeleton.attach(arm["shoulder"], "UpperArm" + suffix, clavicle)
		_skeleton.attach(arm["cap"], "Pauldron" + suffix, shoulder)
		var elbow := _skeleton.attach(arm["elbow"], "Elbow" + suffix, shoulder)
		var roll := _skeleton.attach(arm["twist"], "ForearmRoll" + suffix, elbow)
		var wrist := _skeleton.attach(arm["wrist"], "Wrist" + suffix, roll)
		var palm := _skeleton.attach(arm["wrist"].get_meta(&"palm"), "Palm" + suffix, wrist)
		for finger: Dictionary in arm["fingers"]:
			var joint := palm
			var links: Array[Node3D] = finger["joints"]
			for index in links.size():
				joint = _skeleton.attach(links[index], "%s_%d%s" % [finger["label"], index + 1, suffix], joint)
		if arm["side"] > 0.0:
			_skeleton.attach(weapon_spin, "Blade", wrist)


func shoulder_anchor(arm: Dictionary, hand_target: Vector3) -> Vector3:
	var side: float = arm["side"]
	var trunk := body.transform * torso.transform
	var local := trunk.affine_inverse() * hand_target
	var lift := smoothstep(0.27, 1.43, local.y)
	var reach := smoothstep(0.15, 1.35, -local.z)
	var clavicle := arm["clavicle"] as Node3D
	clavicle.position = Vector3(side * (0.34 + reach * 0.032), 0.861 + lift * 0.060, 0.02 - reach * 0.063)
	clavicle.rotation_degrees = Vector3(0, side * reach * 10.0, side * lift * 17.0)
	var scapula := arm["scapula"] as Node3D
	scapula.position = Vector3(side * (0.30 + reach * 0.035), 0.74 + lift * 0.046, 0.194 - reach * 0.014)
	scapula.rotation_degrees = Vector3(-8.0 * lift, side * 11.0 * reach, side * 15.0 * lift)
	var cap := arm["cap"] as Node3D
	cap.rotation_degrees = Vector3(-9.0 * reach, side * 10.0 * reach, side * -16.0 * lift)
	return trunk * (clavicle.transform * Vector3(side * 0.195, 0, 0))


func sword_wrist_basis(arm: Dictionary, forearm_roll_deg: float, ulnar_deviation_deg := 0.0) -> Basis:
	var elbow := arm["elbow"] as Node3D
	var forearm_axis := elbow.basis.y
	var upper_arm: Vector3 = arm["shoulder"].position - elbow.position
	var neutral := upper_arm.slide(forearm_axis).normalized()
	var roll := deg_to_rad(clampf(forearm_roll_deg, -76.0, 76.0))
	var thumb_axis := neutral.rotated(forearm_axis, roll)
	return Basis(thumb_axis, forearm_axis, thumb_axis.cross(forearm_axis)) * sword_wrist_offset(ulnar_deviation_deg)


func sword_wrist_offset(ulnar_deviation_deg: float, flexion_deg := -14.0) -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(flexion_deg)) * Basis(Vector3.BACK, deg_to_rad(-ulnar_deviation_deg))


func sword_wrist_deviation() -> float:
	var arm := arms[1]
	var proximal: Vector3 = arm["wrist"].basis.inverse() * arm["elbow"].basis.y
	return rad_to_deg(atan2(-proximal.x, proximal.y))


func sword_wrist_flexion() -> float:
	var arm := arms[1]
	var proximal: Vector3 = arm["wrist"].basis.inverse() * arm["elbow"].basis.y
	return rad_to_deg(-asin(clampf(proximal.z, -1.0, 1.0)))


func sword_arm_angles(deviation: float, flexion_deg := -14.0) -> Vector2:
	var arm := arms[1]
	var wrist := arm["wrist"] as Node3D
	var elbow := arm["elbow"] as Node3D
	var upper: Vector3 = (elbow.position - arm["shoulder"].position).normalized()
	var forearm := wrist.basis * sword_wrist_offset(deviation, flexion_deg).inverse()
	var neutral := (-upper).slide(forearm.y).normalized()
	return Vector2(upper.angle_to(-forearm.y), neutral.signed_angle_to(forearm.x, forearm.y))


func pose_sword_arm(weapon_basis: Basis, flex: float, roll: float, deviation: float,
		flexion_deg := -14.0, grip_cant := 0.0) -> void:
	var arm := arms[1]
	var wrist := arm["wrist"] as Node3D
	var wrist_basis := weapon_basis * Hand.sword_socket(grip_cant).basis.inverse()
	var forearm := wrist_basis * sword_wrist_offset(deviation, flexion_deg).inverse()
	var lower := -forearm.y
	var neutral := forearm.x.rotated(forearm.y, -roll)
	var upper := lower * cos(flex) - neutral * sin(flex)
	_position_sword_arm(arm, upper, lower)
	wrist.basis = wrist_basis


func pose_sword_links(upper: Vector3, lower: Vector3, roll: float, deviation: float) -> void:
	var arm := arms[1]
	_position_sword_arm(arm, upper, lower)
	arm["wrist"].basis = sword_wrist_basis(arm, rad_to_deg(roll), deviation)


func _position_sword_arm(arm: Dictionary, upper: Vector3, lower: Vector3) -> void:
	var wrist := arm["wrist"] as Node3D
	var reach := upper * UPPER_ARM + lower * FOREARM
	var near_shoulder := shoulder_anchor(arm, body.transform * torso.transform * Vector3(0.53, 0.88, 0) + reach)
	var shoulder := shoulder_anchor(arm, near_shoulder + reach)
	DisplayPose.solve_chain(arm["shoulder"], arm["elbow"], wrist, shoulder, shoulder + reach, upper, UPPER_ARM, FOREARM)


func floor_height(point: Vector3, height_limit := INF) -> float:
	if ground_sampler.is_valid():
		var ceiling := height_limit if is_finite(height_limit) else global_position.y + 0.74
		return ground_sampler.call(point, ceiling)
	return kerb.y if absf(point.x) >= kerb.x else 0.0


func keep_sole_above_floor(foot: Transform3D) -> Transform3D:
	var heel := foot * Pace.HEEL
	var toe := foot * Pace.TOE
	if ground_support_normal.is_valid() and foot.origin.y - floor_height(foot.origin) < 0.42:
		var normal: Vector3 = ground_support_normal.call(foot.origin, global_position.y + 0.74)
		var tilt := Quaternion.IDENTITY.slerp(Quaternion(Vector3.UP, normal), 0.78)
		foot.basis = Basis(tilt) * foot.basis
		heel = foot * Pace.HEEL
		toe = foot * Pace.TOE
	foot.origin.y += maxf(0.0, maxf(floor_height(heel) - heel.y, floor_height(toe) - toe.y))
	return foot


func has_attack_lane(point: Vector3) -> bool:
	return stair_lane.is_valid() and (stair_lane.call(point) as Vector2).is_finite()


func attack_step(from: Vector3, to: Vector3) -> Vector3:
	if sampling_attack:
		return to
	if player_avoid_move.is_valid():
		to = player_avoid_move.call(from, to)
	if not attack_ground_move.is_valid():
		return to
	return attack_ground_move.call(from, to)


func finish_attack_pose(hand_open := 0.24, toes := Vector2.ZERO, support_roll := 0.0,
		armor_clearance := 0.0, grip_cant := 0.0, reach := BLADE_END) -> void:
	if stair_lane.is_valid():
		var lane: Vector2 = stair_lane.call(global_position)
		if lane.is_finite():
			_fit_stair_sword(lane, reach, grip_cant)
	finish_pose(hand_open, 1.0, toes, support_roll, armor_clearance, grip_cant)


func _fit_stair_sword(lane: Vector2, reach: float, grip_cant: float) -> void:
	var arm := arms[1]
	var shoulder := arm["shoulder"] as Node3D
	var wrist := arm["wrist"] as Node3D
	var socket := Hand.sword_socket(grip_cant)
	var sword := wrist.transform * socket
	var across := global_basis.orthonormalized().inverse() * Vector3.RIGHT
	var model_scale := global_basis.get_scale().x
	var tip := sword * (Vector3.UP * reach)
	var world_tip := to_global(tip)
	var room := clampf(world_tip.x, lane.x, lane.y)
	if is_equal_approx(room, world_tip.x):
		return
	var arm_to_tip := tip - shoulder.position
	var length := arm_to_tip.length()
	var planar := arm_to_tip.slide(across).normalized()
	if planar.is_zero_approx():
		planar = global_basis.orthonormalized().inverse() * Vector3.UP
	var sideways := clampf((room - shoulder.global_position.x) / model_scale, -length, length)
	var aim := planar * sqrt(maxf(0.0, length * length - sideways * sideways)) + across * sideways
	var rotation := Quaternion(arm_to_tip.normalized(), aim.normalized())
	rotation = Quaternion.IDENTITY.slerp(rotation, minf(1.0, 0.55 / maxf(rotation.get_angle(), 0.001)))
	var deviation := sword_wrist_deviation()
	var flexion := sword_wrist_flexion()
	var flex_roll := sword_arm_angles(deviation, flexion)
	pose_sword_arm(Basis(rotation) * sword.basis, flex_roll.x, flex_roll.y, deviation, flexion, grip_cant)


func apply_terrain_blade(pose: Transform3D, recoil: Vector3) -> void:
	var arm := arms[1]
	var wrist := arm["wrist"] as Node3D
	var local_recoil := global_basis.orthonormalized().inverse() * recoil
	torso.rotate(Vector3.UP, -local_recoil.x * 0.18)
	torso.rotate(Vector3.RIGHT, local_recoil.z * 0.11)
	var grip := Hand.sword_socket(sword_grip_cant)
	var target := (global_transform.affine_inverse() * pose * weapon_spin.transform.affine_inverse()
		* grip.affine_inverse()).orthonormalized()
	var shoulder := shoulder_anchor(arm, target.origin)
	var axis := (target.origin - shoulder).normalized()
	var forearm_basis := target.basis * sword_wrist_offset(sword_wrist_deviation(), sword_wrist_flexion()).inverse()
	var pole := (target.origin + forearm_basis.y * FOREARM - shoulder).slide(axis)
	if pole.length_squared() < 0.0001:
		pole = (arm["elbow"].position - shoulder).slide(axis)
	DisplayPose.solve_chain(arm["shoulder"], arm["elbow"], wrist, shoulder, target.origin, pole, UPPER_ARM, FOREARM)
	wrist.basis = target.basis
	_seat_sword_arm(arm, sword_grip_cant)
	_skeleton.sync()


func _seat_sword_arm(arm: Dictionary, grip_cant: float, armor_clearance := 0.0) -> void:
	var upper := arm["shoulder"] as Node3D
	var forearm := arm["elbow"] as Node3D
	var wrist := arm["wrist"] as Node3D
	var hinge := upper.basis.y.cross(forearm.basis.y).normalized()
	if not hinge.is_zero_approx():
		upper.basis = Basis(hinge, upper.basis.y, hinge.cross(upper.basis.y))
		forearm.basis = Basis(hinge, forearm.basis.y, hinge.cross(forearm.basis.y))
	var outward := (body.basis * torso.basis).x * armor_clearance
	arm["cap"].position = upper.basis.inverse() * outward
	var thumb := wrist.basis.x.slide(forearm.basis.y).normalized()
	arm["twist"].rotation.y = forearm.basis.x.signed_angle_to(thumb, forearm.basis.y)
	weapon_root.transform = wrist.transform * Hand.sword_socket(grip_cant)


func finish_pose(hand_open := 0.24, blade_grip := 1.0, toe_angles := Vector2.ZERO,
		support_roll := 0.0, shoulder_armor_clearance := 0.0, grip_cant := 0.0) -> void:
	sword_grip_cant = grip_cant
	var waist_rotation := torso.quaternion
	for i in _lumbar.size():
		var share := 0.38 + 0.14 * i
		_lumbar[i].quaternion = waist_rotation.inverse().slerp(Quaternion.IDENTITY, share)
	var head_rotation := head.quaternion
	for i in _neck.size():
		_neck[i].quaternion = Quaternion.IDENTITY.slerp(head_rotation, 0.21 + 0.24 * i)
	for i in legs.size():
		var leg := legs[i]
		var thigh := leg["hip"] as Node3D
		var shin := leg["knee"] as Node3D
		var flex := 1.0 - thigh.basis.y.dot(shin.basis.y)
		leg["patella"].position = Vector3(0, 0.046 * flex, -0.031 * flex)
		leg["patella"].rotation_degrees.x = 13.0 * flex
		leg["toe"].rotation_degrees.x = toe_angles[i]
	for i in arms.size():
		var arm := arms[i]
		var gripping: bool = arm["side"] > 0.0
		if gripping:
			_seat_sword_arm(arm, grip_cant, shoulder_armor_clearance)
		else:
			arm["twist"].rotation_degrees.y = support_roll
		Hand.curl(arm["fingers"], blade_grip if gripping else hand_open, gripping, grip_cant if gripping else 0.0)
	_skeleton.sync()


func set_effects(warning: float, thrust: float) -> void:
	var cue := clampf(warning, 0.0, 1.0)
	var boost := clampf(thrust, 0.0, 1.0)
	_lamp.visible = cue > 0.0
	_lamp.scale = Vector3.ONE * lerpf(0.42, 1.0, cue)
	_warning_spill.light_energy = cue * 2.2
	for jet in _thrusters:
		jet.visible = boost > 0.0
		jet.scale = Vector3.ONE * lerpf(0.45, 1.0, boost)


func set_charge_state(age: float, blade_discharge := 0.0, attack_glow := 0.0) -> void:
	if age >= Charge.BLADE_FILLED_AT and age < Charge.DURATION:
		attack_glow = 1.0
	var remaining := 1.0 - smoothstep(Charge.DURATION + Charge.FLASH_DURATION, Charge.DURATION + 0.86, age)
	var contact := smoothstep(0.0, 0.035, age) * remaining
	var dip := contact * (1.0 - smoothstep(0.05, 0.21, age))
	var feed := smoothstep(0.10, 0.535, age) * remaining
	var shoulder := smoothstep(0.33, 0.715, age) * remaining
	var arm := smoothstep(0.47, 0.915, age) * remaining
	var red_heat := smoothstep(1.11, 1.81, age) * remaining
	var flash := Charge.red_flash_at(age)

	var signal_mix := maxf(attack_glow, flash)
	var front := smoothstep(0.465, Charge.BLADE_FILLED_AT, age)
	var core_pulse := 0.25 * sin(TAU * (3.6 * age + 1.44 * age * age)) * feed * (1.0 - smoothstep(1.74, Charge.QUIET_AT, age))

	_tint_lamp(_optic, OPTIC_TINT, signal_mix)
	_tint_lamp(_temple, OPTIC_TINT.lerp(Color("ad211a"), red_heat), signal_mix)
	_tint_lamp(_shoulder_power, SHOULDER_TINT, attack_glow)
	_tint_lamp(_arm_power, ARM_TINT, attack_glow)
	_tint_lamp(_status, STATUS_TINT, attack_glow)
	_tint_lamp(_exhaust_glow, EXHAUST_TINT, attack_glow)
	var core_idle := 2.45 - dip * 1.4 + feed * 1.8 + core_pulse
	var core_intensity := lerpf(lerpf(core_idle, 6.4, attack_glow), 8.2, flash)
	_core.set_shader_parameter("intensity", core_intensity)
	_core.set_shader_parameter("alert", lerpf(0.44, 0.72, maxf(attack_glow, flash)))
	_shoulder_power.emission_energy_multiplier = lerpf(0.68, 4.2, maxf(shoulder, attack_glow))
	_arm_power.emission_energy_multiplier = lerpf(0.72, 5.4, maxf(arm, attack_glow))
	_temple.emission_energy_multiplier = lerpf(lerpf(0.65, 4.2, maxf(red_heat * 0.43, attack_glow)), 7.5, flash)
	_optic.emission_energy_multiplier = lerpf(lerpf(0.75, 5.2, attack_glow), 10.0, flash)
	var active_spill := maxf(contact, maxf(attack_glow, flash))
	_core_spill.light_energy = active_spill * lerpf(lerpf(0.45 + feed * 0.45, 1.5, attack_glow), 2.8, flash)
	var eye_col := CHEST_IDLE.lerp(CHEST_ATTACK, attack_glow)
	_core_spill.light_color = eye_col
	_core_spill.omni_range = lerpf(2.8, 4.2, attack_glow)
	_core.set_shader_parameter("iris_color", eye_col)
	_visor_spill.light_color = eye_col
	_visor_spill.light_energy = active_spill * lerpf(lerpf(0.18, 0.95, attack_glow), 2.1, flash)

	_blade_inlay.set_shader_parameter("baseline", lerpf(lerpf(0.03, 0.38, contact), 0.75, blade_discharge))
	_blade_inlay.set_shader_parameter("leading_edge", lerpf(0.14, 1.12, front))
	_blade_inlay.set_shader_parameter("charged_power", (4.2 + red_heat * 4.3) * contact * lerpf(1.0, 0.20, blade_discharge))
	_blade_inlay.set_shader_parameter("white_heat", red_heat * 0.82)
	_blade_inlay.set_shader_parameter("moving_wave", arm * (1.0 - smoothstep(0.90, 1.0, front)))
	_blade_inlay.set_shader_parameter("attack_glow", attack_glow)
	_blade_spill.light_energy = contact * (0.15 + (front * front) * lerpf(2.1, 0.90, blade_discharge))
	_blade_spill.light_color = Color("38bdf8").lerp(Color("c7fff4"), red_heat).lerp(SIGNAL_TINT, attack_glow)
	_blade_spill.position.y = lerpf(0.88, lerpf(0.25, 1.35, front), contact)
	_blade_mount.rotation_degrees = Charge.vibration_at(age)


func set_knockdown_power(power: float) -> void:
	set_effects(0.0, 0.0)
	set_charge_state(-1.0)
	for lamp in [_optic, _temple, _status, _arm_power, _shoulder_power, _exhaust_glow]:
		lamp.emission_energy_multiplier *= power
		if armor_breached:
			lamp.albedo_color = Color("242c31").lerp(lamp.albedo_color, power)
	_core_spill.light_energy *= power
	_core.set_shader_parameter("intensity", 4.4 * power)
	_core.set_shader_parameter("alert", 0.44 * power)
	_visor_spill.light_energy *= power
	_blade_spill.light_energy *= power
	_blade_inlay.set_shader_parameter("baseline", 1.15 * power)


func restore_power() -> void:
	armor_breached = false
	set_effects(0.0, 0.0)
	set_charge_state(-1.0)
	_emissive(_optic, OPTIC_TINT, 0.75)
	_emissive(_temple, OPTIC_TINT, 0.65)
	_emissive(_status, STATUS_TINT, 0.68)
	_emissive(_arm_power, ARM_TINT, 0.72)
	_emissive(_shoulder_power, SHOULDER_TINT, 0.68)
	_emissive(_exhaust_glow, EXHAUST_TINT, 1.45)
	if _core_spill != null:
		_core_spill.light_energy = 0.0
	if _visor_spill != null:
		_visor_spill.light_energy = 0.0
	if _blade_spill != null:
		_blade_spill.light_energy = 0.0
		_blade_spill.light_color = Color("38bdf8")
	_blade_inlay.set_shader_parameter("baseline", 0.03)


func _tint_lamp(material: StandardMaterial3D, idle: Color, red: float) -> void:
	var color := idle.lerp(SIGNAL_TINT, red)
	material.albedo_color = color.darkened(0.45)
	material.emission = color


func cue_origin() -> Vector3:
	return _lamp.global_position


func replay_nodes() -> Array:
	var nodes: Array = [self, body, torso, head, weapon_root, weapon_spin, _lamp]
	for leg in legs:
		nodes.append_array([leg["hip"], leg["knee"], leg["ankle"]])
	for arm in arms:
		nodes.append_array([arm["shoulder"], arm["elbow"], arm["wrist"]])
	nodes.append_array(_thrusters)
	return nodes
