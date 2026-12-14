class_name ArcSwordFX2
extends MeshInstance3D
## High-Voltage Industrial Arc Discharger: physical 3-skirt ceramic HV insulators,
## copper induction coil core, and twin tapered tungsten-steel discharge prongs
## constraining the plasma arc ribbon cleanly between real electrodes.

const VARIANTS: MeshLibrary = preload("res://assets/vfx/arc_ribbon_variants.res")
const RIBBON_SHADER: Shader = preload("res://shaders/arc_ribbon.gdshader")
const MK := preload("res://scripts/kit/mesh_kit.gd")
const SK := preload("res://scripts/kit/shape_kit.gd")
const AM := preload("res://scripts/ch/arc_materials.gd")
const SHAPE_INTERVAL_MIN := 0.044
const SHAPE_INTERVAL_MAX := 0.067
const REFERENCE_BLADE_LENGTH := 2.24

static var _variant_ids := VARIANTS.get_item_list()
static var _ribbon_material: ShaderMaterial

@export_range(0.05, 2.0, 0.01) var blade_scale := 0.46

@export var external_intensity := 1.0:
	set(value):
		if is_equal_approx(external_intensity, value):
			return
		external_intensity = value
		if is_node_ready():
			set_instance_shader_parameter("arc_intensity", external_intensity)

var _rng := RandomNumberGenerator.new()
var _shape := -1
var _shape_left := 0.0
var _hw_built := false


func _ready() -> void:
	if _ribbon_material == null:
		_ribbon_material = ShaderMaterial.new()
		_ribbon_material.shader = RIBBON_SHADER
	material_override = _ribbon_material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	extra_cull_margin = 0.15
	_build_hv_electrodes()
	_apply_scale()
	set_instance_shader_parameter("arc_intensity", external_intensity)
	_rng.randomize()
	set_instance_shader_parameter("arc_phase", _rng.randf_range(0.0, TAU))
	_select_shape()


func _build_hv_electrodes() -> void:
	if _hw_built:
		return
	_hw_built = true
	var holder := Node3D.new()
	holder.name = "HVElectrodeAssembly"
	holder.set_meta(&"vision_ignore", true)
	add_child(holder)

	var ceramic := AM.orange_panel()
	var copper := AM.orange_deep()
	var tungsten := AM.steel()
	var gunmetal := AM.steel_dark()

	var parts: Array = []
	# Base mounting yoke & copper induction core (in unscaled 2.24m blade space)
	parts.append({"mesh": MK.plate(0.24, 0.075, 0.11, 0.016), "mat": gunmetal,
		"xf": Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.07, 0))})
	parts.append({"mesh": MK.prism(14, 0.048, 0.042, 0.28), "mat": copper,
		"xf": Transform3D(Basis.IDENTITY, Vector3(0, 0.20, 0))})
	for c_i in 5:
		parts.append({"mesh": MK.ring(0.042, 0.062, 0.018, 18, 0.003), "mat": copper,
			"xf": Transform3D(Basis.IDENTITY, Vector3(0, 0.11 + float(c_i) * 0.044, 0))})

	# Twin High-Voltage 3-Skirt Ribbed Ceramic Insulators + Tapered Tungsten Prongs
	for sx: float in [-1.0, 1.0]:
		var px := sx * 0.096
		parts.append({"mesh": MK.prism(14, 0.036, 0.030, 0.24), "mat": ceramic,
			"xf": Transform3D(Basis.IDENTITY, Vector3(px, 0.19, 0))})
		for sk in 3:
			parts.append({"mesh": MK.disc(0.056 - float(sk) * 0.004, 0.022, 18, 0.005), "mat": ceramic,
				"xf": Transform3D(Basis.IDENTITY, Vector3(px, 0.12 + float(sk) * 0.062, 0))})
		# Tapered tungsten-steel discharge electrode rail (reaches 78% of arc length)
		var p0 := Vector3(px, 0.30, 0.0)
		var p1 := Vector3(sx * 0.036, REFERENCE_BLADE_LENGTH * 0.88, 0.0)
		parts.append({"mesh": SK.beam(p0, p1, 0.042, 0.058, 0.016, 0.026, 0.30, Vector3.FORWARD, 0.005),
			"mat": tungsten, "xf": Transform3D.IDENTITY})
		# Crossbar spacer insulator near base
		parts.append({"mesh": MK.ring(0.018, 0.032, 0.026, 14, 0.004), "mat": copper,
			"xf": Transform3D(Basis.IDENTITY, Vector3(px * 0.92, 0.44, 0))})

	for e in SK.bake(parts):
		var mi := MeshInstance3D.new()
		mi.mesh = e["mesh"]
		mi.material_override = e["mat"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		holder.add_child(mi)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or external_intensity <= 0.001:
		return
	_shape_left -= delta
	if _shape_left <= 0.0:
		_select_shape()


func _select_shape() -> void:
	var index := _rng.randi_range(0, _variant_ids.size() - 1)
	if index == _shape:
		index = (index + 1) % _variant_ids.size()
	_shape = index
	mesh = VARIANTS.get_item_mesh(_variant_ids[index])
	_shape_left = _rng.randf_range(SHAPE_INTERVAL_MIN, SHAPE_INTERVAL_MAX)


func set_blade_scale(value: float) -> void:
	var clamped := clampf(value, 0.05, 2.0)
	if is_equal_approx(blade_scale, clamped):
		return
	blade_scale = clamped
	_apply_scale()


func _apply_scale() -> void:
	# Constrain lateral arc spread inside the twin tungsten prongs while preserving exact Y blade tip reach
	scale = Vector3(blade_scale * 0.19, blade_scale, blade_scale * 0.19)
	if has_node("HVElectrodeAssembly"):
		var hw := get_node("HVElectrodeAssembly") as Node3D
		hw.scale = Vector3(1.0 / 0.19, 1.0, 1.0 / 0.19)
	set_instance_shader_parameter("arc_mesh_scale", blade_scale)


func blade_tip_y() -> float:
	return REFERENCE_BLADE_LENGTH * blade_scale
