extends RefCounted
## Precision hard-surface military hardware v2:
## - Armored Core multi-plane sloped composite pectoral armor (kills "owl-face" white octagons!)
## - 3D recessed 8-blade mechanical iris + curved anti-reflective sapphire glass dome on HeadMaxwellEye
## - Tactical helmet mandible plates, ear comms/radiator pods with antenna vanes, rear braided conduits
## - Limb seam latch hardware, elbow/knee shock guards, and 1-2mm cold-teal micro-pins.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const Casing = preload("res://src/enemies/duelist/duelist_casing.gd")
const Parts = preload("res://src/enemies/duelist/duelist_parts.gd")
const OpticMesh = preload("res://content/enemies/bosses/leviathan/scripts/kit/mesh_kit.gd")


static func _make_lens_glass() -> StandardMaterial3D:
	var g := StandardMaterial3D.new()
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.albedo_color = Color(0.04, 0.06, 0.09, 0.17)
	g.metallic = 0.15
	g.roughness = 0.035
	g.metallic_specular = 0.95
	g.clearcoat_enabled = true
	g.clearcoat = 0.95
	g.clearcoat_roughness = 0.04
	return g


static func build_chest(torso: Node3D, mat: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		var cover := MeshKit.pivot(torso, Vector3(side * 0.26, 0.74, -0.32), "ChestCover")
		cover.set_meta(&"joint_detail", true)
		torso.set_meta(&"right_cover" if side > 0.0 else &"left_cover", cover)
		var pivot := MeshKit.pivot(cover, -cover.position)
		var outward := Vector3(0.28 * side, 0.10, -0.95).normalized()

		# Primary sloped Armored Core gunmetal-slate breastplate (no square black hole!)
		var main_pec := PackedVector3Array([
			Vector3(0.058, 0.545, -0.305), Vector3(0.245, 0.538, -0.342),
			Vector3(0.452, 0.648, -0.294), Vector3(0.478, 0.795, -0.248),
			Vector3(0.355, 0.916, -0.242), Vector3(0.118, 0.892, -0.288),
			Vector3(0.054, 0.775, -0.318),
		])
		Casing.panel(pivot, _mirror(main_pec, side), outward, 0.088, mat["coat"], mat["steel"])

		# Flush-recessed composite ERA pectoral sub-plate with countersunk dark bezel & corner bolts (no floating white sticker!)
		var upper_strike := PackedVector3Array([
			Vector3(0.155, 0.736, -0.326), Vector3(0.395, 0.724, -0.294),
			Vector3(0.456, 0.812, -0.252), Vector3(0.338, 0.916, -0.248),
			Vector3(0.144, 0.894, -0.292),
		])
		Casing.panel(pivot, _mirror(upper_strike, side), (outward + Vector3(0, 0.18, -0.15)).normalized(),
			0.032, mat["ceramic"], mat["frame"], mat["coat"], 0.72)

		# Lower pectoral angled turbine intake louver block + tie-down latch
		for sl_i in 3:
			var sy := 0.596 + float(sl_i) * 0.028
			_plate(pivot, Vector3(0.142, 0.012, 0.026), Vector3(side * 0.245, sy, -0.352),
				mat["steel"], Vector3(24, side * -15.0, side * 8.0))
		_plate(pivot, Vector3(0.048, 0.020, 0.018), Vector3(side * 0.398, 0.678, -0.312),
			mat["frame"], Vector3(0, side * -22.0, 0))
		Parts.axle(pivot, Vector3(side * 0.415, 0.835, -0.285), 0.014, 0.014, mat["steel"], outward)

		# Asymmetric left-chest auxiliary laser targeter pod (replaces symmetrical "owl eyes"!)
		if side < 0.0:
			var pod_pos := Vector3(-0.225, 0.808, -0.334)
			_plate(pivot, Vector3(0.104, 0.048, 0.022), pod_pos, mat["steel"], Vector3(6, 14, 0))
			_plate(pivot, Vector3(0.084, 0.034, 0.024), pod_pos + Vector3(0, 0, -0.004), mat["frame"], Vector3(6, 14, 0))
			Parts.axle(pivot, pod_pos + Vector3(-0.016, 0.0, -0.020), 0.016, 0.014, mat["steel"], Vector3(0, 0, -1))
			Parts.axle(pivot, pod_pos + Vector3(-0.016, 0.0, -0.027), 0.010, 0.008, mat["sensor"], Vector3(0, 0, -1))
			_insert(pivot, pod_pos + Vector3(0.024, 0.0, -0.018), Vector3(0.018, 0.006, 0.006),
				mat["status"], mat, Vector3(6, 14, 0))

		# Dorsal thruster / heat-exchanger pack with recessed radiator fins & copper heat pipes
		_plate(torso, Vector3(0.238, 0.45, 0.24), Vector3(side * 0.218, 0.704, 0.300), mat["frame"], Vector3(-6, 0, side * -12))
		_plate(torso, Vector3(0.196, 0.36, 0.132), Vector3(side * 0.228, 0.724, 0.432),
			mat["coat"], Vector3(-6, 0, side * -12))
		_plate(torso, Vector3(0.146, 0.11, 0.032), Vector3(side * 0.228, 0.815, 0.492),
			mat["steel"], Vector3(-6, 0, side * -12))
		for j in 5:
			var height := 0.598 + j * 0.050
			_plate(torso, Vector3(0.134, 0.022, 0.024), Vector3(side * 0.232, height, 0.498), mat["steel"], Vector3(16, 0, 0))
		_plate(torso, Vector3(0.036, 0.007, 0.006), Vector3(side * 0.232, 0.802, 0.506), mat["status"])
		# Dorsal vectored maneuvering thruster bell nozzle & armored shroud
		var bell_pos := Vector3(side * 0.225, 0.525, 0.425)
		var bell_dir := Vector3(side * 0.18, -0.78, 0.60).normalized()
		Parts.axle(torso, bell_pos, 0.068, 0.095, mat["frame"], bell_dir)
		Parts.axle(torso, bell_pos + bell_dir * 0.052, 0.056, 0.042, mat["steel"], bell_dir)
		Parts.axle(torso, bell_pos + bell_dir * 0.068, 0.038, 0.018, mat["warm"], bell_dir)
		Parts.tube(torso, PackedVector3Array([
			Vector3(side * 0.14, 0.502, 0.363), Vector3(side * 0.12, 0.445, 0.303),
			Vector3(side * 0.075, 0.409, 0.249),
		]), 0.021, mat["warm"])

	# Central armored sternum wedge keel & recessed vertical heat-exchanger slit (no round speaker grille!)
	Casing.panel(torso, PackedVector3Array([
		Vector3(-0.072, 0.560, -0.296), Vector3(0.072, 0.560, -0.296),
		Vector3(0.088, 0.745, -0.332), Vector3(0.048, 0.888, -0.295),
		Vector3(-0.048, 0.888, -0.295), Vector3(-0.088, 0.745, -0.332),
	]), Vector3(0, 0.08, -0.99), 0.052, mat["steel"], mat["frame"], mat["frame"], 0.46)
	for k_i in 5:
		MeshKit.add(torso, MeshKit.slab(0.064, 0.018, 0.011, 0.002), mat["coat"],
			Vector3(0, 0.625 + float(k_i) * 0.042, -0.356), Vector3(24, 0, 0))

	_reactor(torso, Vector3(0, 0.761, 0.392), Vector3.BACK, 0.082, mat, mat["warm"])


static func build_helmet(head: Node3D, mat: Dictionary) -> void:
	# Primary Head-Mounted 3-Tier Physical Optical Core ("Maxwell's Eye")
	var eye := MeshKit.pivot(head, Vector3(0, 0.286, -0.266), "HeadMaxwellEye")
	eye.quaternion = Quaternion(Vector3.UP, Vector3(0, -0.04, -1.0).normalized())
	# Tier 1: Anodized anti-glare sun-hood barrel + notched retaining bezel
	MeshKit.add(eye, MeshKit.prism(12, 0.114, 0.100, 0.076, PI / 12.0), mat["frame"], Vector3.DOWN * 0.014)
	MeshKit.add(eye, OpticMesh.ring(0.074, 0.102, 0.032, 36, 0.006), mat["steel"], Vector3.UP * 0.024)
	for b_i in 8:
		var ba := TAU * (float(b_i) + 0.5) / 8.0
		Parts.axle(eye, Vector3(cos(ba) * 0.088, 0.038, sin(ba) * 0.088), 0.0048, 0.008, mat["frame"], Vector3.UP)
	# Tier 2: 8 physical angled overlapping mechanical iris shutter blades + recessed bronze ring
	MeshKit.add(eye, OpticMesh.ring(0.056, 0.074, 0.024, 32, 0.003), mat["warm"], Vector3.UP * 0.018)
	for ir_i in 8:
		var ia := TAU * float(ir_i) / 8.0
		var leaf_pos := Vector3(cos(ia) * 0.056, 0.024, sin(ia) * 0.056)
		MeshKit.add(eye, MeshKit.slab(0.030, 0.016, 0.004, 0.001), mat["frame"],
			leaf_pos, Vector3(12.0, -rad_to_deg(ia) + 28.0, 8.0))
	# Recessed deep optical laser sensor core
	MeshKit.add(eye, OpticMesh.dome(0.056, 0.014, 44, 12), mat["core"], Vector3.UP * 0.012)
	# Tier 3: Outer curved anti-reflective sapphire glass dome (IOR specular reflection!)
	var glass_mi := MeshKit.add(eye, OpticMesh.dome(0.073, 0.024, 40, 12), _make_lens_glass(), Vector3.UP * 0.026)
	glass_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Faceted tactical brow sun-hood + lower anti-glare visor shelf + cranial sagittal crest armor (breaks smooth lightbulb & blocks downward red spill!)
	Casing.panel(head, PackedVector3Array([
		Vector3(-0.136, 0.356, -0.254), Vector3(-0.072, 0.398, -0.318),
		Vector3(0.072, 0.398, -0.318), Vector3(0.136, 0.356, -0.254),
		Vector3(0.098, 0.342, -0.326), Vector3(-0.098, 0.342, -0.326),
	]), Vector3(0, 0.35, -0.94), 0.032, mat["coat"], mat["steel"])
	Casing.panel(head, PackedVector3Array([
		Vector3(-0.112, 0.214, -0.258), Vector3(-0.062, 0.198, -0.306),
		Vector3(0.062, 0.198, -0.306), Vector3(0.112, 0.214, -0.258),
		Vector3(0.082, 0.226, -0.312), Vector3(-0.082, 0.226, -0.312),
	]), Vector3(0, -0.35, -0.94), 0.024, mat["frame"], mat["steel"])
	Casing.panel(head, PackedVector3Array([
		Vector3(-0.056, 0.402, -0.268), Vector3(0.056, 0.402, -0.268),
		Vector3(0.068, 0.515, -0.065), Vector3(0.048, 0.528, 0.145),
		Vector3(-0.048, 0.528, 0.145), Vector3(-0.068, 0.515, -0.065),
	]), Vector3(0, 0.94, -0.34), 0.026, mat["ceramic"], mat["steel"])

	# Chin & lower respirator armor guard
	Casing.panel(head, PackedVector3Array([
		Vector3(-0.066, 0.088, -0.238), Vector3(0.066, 0.088, -0.238),
		Vector3(0.082, 0.168, -0.266), Vector3(-0.082, 0.168, -0.266),
	]), Vector3(0, -0.22, -0.97), 0.026, mat["steel"], mat["frame"])

	for side: float in [-1.0, 1.0]:
		var cover := _breakaway(head, "TempleCover")
		head.set_meta(&"right_cover" if side > 0.0 else &"left_cover", cover)
		var temple := PackedVector3Array([
			Vector3(0.174, 0.214, 0.036), Vector3(0.222, 0.278, -0.084),
			Vector3(0.218, 0.404, -0.074), Vector3(0.178, 0.442, 0.034),
			Vector3(0.164, 0.382, 0.148), Vector3(0.148, 0.262, 0.132),
		])
		Casing.panel(cover, _mirror(temple, side), Vector3.RIGHT * side, 0.076,
			mat["coat"], mat["steel"])
		# Side ear comms transceiver pod + cooling slats + tactical swept blade antenna on right ear
		_reactor(cover, Vector3(side * 0.224, 0.326, 0.028), Vector3.RIGHT * side, 0.044, mat, mat["steel"])
		for v_i in 3:
			_plate(cover, Vector3(0.016, 0.008, 0.056),
				Vector3(side * 0.218, 0.262 + float(v_i) * 0.022, 0.095), mat["frame"])
		if side > 0.0:
			# Bolted cylindrical transceiver flange mount + swept blade whip antenna (eliminates bare toothpick!)
			Parts.axle(cover, Vector3(0.222, 0.388, 0.068), 0.032, 0.028, mat["frame"], Vector3.RIGHT)
			Parts.axle(cover, Vector3(0.232, 0.388, 0.068), 0.022, 0.022, mat["warm"], Vector3.RIGHT)
			_plate(cover, Vector3(0.018, 0.165, 0.048), Vector3(0.232, 0.462, 0.104),
				mat["frame"], Vector3(-28, 0, -4))
			_plate(cover, Vector3(0.012, 0.135, 0.024), Vector3(0.236, 0.532, 0.148),
				mat["steel"], Vector3(-28, 0, -4))
		# Faceted tactical cheek/mandible plate
		var jaw := PackedVector3Array([
			Vector3(0.056, 0.106, -0.248), Vector3(0.154, 0.148, -0.206),
			Vector3(0.194, 0.232, -0.114), Vector3(0.168, 0.264, -0.192),
			Vector3(0.088, 0.198, -0.264),
		])
		Casing.panel(head, _mirror(jaw, side), Vector3(0.48 * side, -0.14, -0.86), 0.040,
			mat["coat"], mat["steel"])
		# Rear cranial braided data/coolant cables feeding into neck
		Parts.tube(head, PackedVector3Array([
			Vector3(side * 0.068, 0.225, 0.205),
			Vector3(side * 0.076, 0.135, 0.192),
			Vector3(side * 0.058, 0.035, 0.142),
		]), 0.015, mat["gaiter"])


static func build_arm(arm: Dictionary, mat: Dictionary) -> void:
	var side: float = arm["side"]
	var cap := arm["breakaway_cap"] as Node3D
	var shoulder := PackedVector3Array([
		Vector3(0.095, -0.035, -0.151), Vector3(0.156, 0.079, -0.095),
		Vector3(0.222, 0.052, 0.075), Vector3(0.250, -0.096, 0.139),
		Vector3(0.240, -0.267, 0.131), Vector3(0.191, -0.356, 0.048),
		Vector3(0.170, -0.279, -0.132), Vector3(0.128, -0.140, -0.172),
	])
	Casing.panel(cap, _mirror(shoulder, side), Vector3(0.90 * side, 0.27, -0.20),
		0.088, mat["ceramic"] if side > 0 else mat["coat"], mat["steel"])
	_plate(cap, Vector3(0.026, 0.145, 0.092), Vector3(side * 0.242, -0.155, 0.015), mat["frame"], Vector3(-8, side * 12.0, side * -10.0))
	_insert(cap, Vector3(side * 0.238, -0.115, -0.089), Vector3(0.010, 0.014, 0.030),
		mat["shoulder_power"] if side > 0 else mat["status"], mat, Vector3(-10, side * 26.0, 0))
	Parts.axle(cap, Vector3(side * 0.268, -0.196, 0.073), 0.020, 0.014, mat["steel"], Vector3.RIGHT * side)

	# Multi-piece overlapping upper-arm deltoid & bicep armor shells with 3mm dark negative-space seam & bronze bolt array!
	var upper_arm := arm["shoulder"] as Node3D
	Casing.panel(upper_arm, _mirror(PackedVector3Array([
		Vector3(0.065, -0.325, -0.124), Vector3(0.138, -0.345, -0.055),
		Vector3(0.142, -0.535, -0.048), Vector3(0.062, -0.555, -0.118),
	]), side), Vector3(0.76 * side, 0.0, -0.65), 0.036, mat["coat"], mat["steel"], mat["frame"], 0.62)
	Casing.panel(upper_arm, _mirror(PackedVector3Array([
		Vector3(0.058, -0.585, -0.112), Vector3(0.132, -0.572, -0.044),
		Vector3(0.118, -0.725, -0.038), Vector3(0.052, -0.735, -0.098),
	]), side), Vector3(0.76 * side, 0.0, -0.65), 0.032, mat["ceramic"] if side > 0 else mat["coat"], mat["steel"])
	_plate(upper_arm, Vector3(0.028, 0.024, 0.105), Vector3(side * 0.122, -0.562, 0.008), mat["frame"])
	_plate(upper_arm, Vector3(0.016, 0.010, 0.054), Vector3(side * 0.134, -0.562, -0.022), mat["warm"])
	for uv_i in 3:
		_plate(upper_arm, Vector3(0.028, 0.012, 0.062),
			Vector3(side * 0.128, -0.42 - float(uv_i) * 0.042, 0.024), mat["steel"], Vector3(18, 0, 0))

	var forearm := arm["twist"] as Node3D
	var guard_cover := MeshKit.pivot(forearm, Vector3(side * 0.13, -0.46, -0.02), "ForearmCover")
	guard_cover.set_meta(&"joint_detail", true)
	arm["breakaway_forearm"] = guard_cover
	var guard_pivot := MeshKit.pivot(guard_cover, -guard_cover.position)
	var guard := PackedVector3Array([
		Vector3(0.092, -0.735, -0.068), Vector3(0.148, -0.685, 0.088),
		Vector3(0.166, -0.310, 0.102), Vector3(0.132, -0.225, -0.076),
		Vector3(0.116, -0.480, -0.134),
	])
	Casing.panel(guard_pivot, _mirror(guard, side), Vector3.RIGHT * side, 0.064,
		mat["coat"], mat["steel"])
	for gr_i in 3:
		_plate(guard_pivot, Vector3(0.024, 0.018, 0.095),
			Vector3(side * 0.168, -0.35 - float(gr_i) * 0.12, -0.01), mat["frame"])
	# Armored elbow bumper shield covering rear of elbow joint
	var elb_node := arm["elbow"] as Node3D
	Casing.panel(elb_node, _mirror(PackedVector3Array([
		Vector3(0.055, 0.085, 0.075), Vector3(0.095, 0.015, 0.125),
		Vector3(0.075, -0.105, 0.112), Vector3(-0.045, -0.095, 0.108),
		Vector3(-0.052, 0.065, 0.082),
	]), side), Vector3(0.25 * side, 0.0, 0.96), 0.036, mat["steel"], mat["frame"])
	_reactor(elb_node, Vector3(side * 0.110, 0, 0), Vector3.RIGHT * side, 0.064, mat, mat["steel"])


static func build_leg(leg: Dictionary, mat: Dictionary) -> void:
	var side: float = leg["side"]
	var thigh := leg["hip"] as Node3D
	var shin := leg["knee"] as Node3D
	var shoe := leg["ankle"] as Node3D
	var thigh_cover := _breakaway(thigh, "ThighCover")
	var hip_cover := leg["thigh_flank"] as Node3D
	var shin_cover := _breakaway(shin, "Greave")
	var heel_cover := _breakaway(shoe, "HeelCover")
	leg["thigh_cover"] = thigh_cover
	leg["greave"] = shin_cover
	leg["heel_cover"] = heel_cover
	_reactor(thigh, Vector3(side * 0.175, -0.082, 0.023), Vector3.RIGHT * side, 0.064, mat, mat["steel"])
	var hip_guard := PackedVector3Array([
		Vector3(0.154, -0.183, 0.054), Vector3(0.226, -0.292, -0.062),
		Vector3(0.244, -0.480, -0.042), Vector3(0.198, -0.595, 0.060),
		Vector3(0.184, -0.453, 0.131), Vector3(0.147, -0.245, 0.112),
	])
	Casing.panel(hip_cover, _mirror(hip_guard, side), Vector3.RIGHT * side, 0.068,
		mat["coat"], mat["steel"])

	# Segmented 2-piece thigh armor with recessed inspection latch channel & side cooling louvers (breaks balloon look!)
	var thigh_upper := PackedVector3Array([
		Vector3(0.032, -0.265, -0.232), Vector3(0.162, -0.285, -0.208),
		Vector3(0.224, -0.435, -0.168), Vector3(0.198, -0.555, -0.196),
		Vector3(0.022, -0.542, -0.232),
	])
	var thigh_lower := PackedVector3Array([
		Vector3(0.024, -0.578, -0.228), Vector3(0.192, -0.590, -0.194),
		Vector3(0.168, -0.755, -0.204), Vector3(0.098, -0.885, -0.206),
		Vector3(0.026, -0.835, -0.216),
	])
	Casing.panel(thigh_cover, _mirror(thigh_upper, side), Vector3(0.28 * side, 0.05, -0.96),
		0.082, mat["coat"], mat["steel"], mat["frame"], 0.68)
	Casing.panel(thigh_cover, _mirror(thigh_lower, side), Vector3(0.26 * side, -0.05, -0.96),
		0.078, mat["ceramic"] if side < 0.0 else mat["coat"], mat["steel"], mat["frame"], 0.68)
	# Recessed dark negative-space expansion seam + lateral armored cuisse split-plate + hex bolt & hazard-ochre micro-tab!
	_plate(thigh_cover, Vector3(0.178, 0.032, 0.042), Vector3(side * 0.108, -0.564, -0.212),
		mat["frame"], Vector3(0, side * -18.0, 0))
	_plate(thigh_cover, Vector3(0.058, 0.011, 0.018), Vector3(side * 0.145, -0.564, -0.232),
		mat["warm"], Vector3(0, side * -18.0, 0))
	Casing.panel(hip_cover, _mirror(PackedVector3Array([
		Vector3(0.198, -0.585, -0.085), Vector3(0.222, -0.605, 0.075),
		Vector3(0.196, -0.845, 0.068), Vector3(0.174, -0.865, -0.078),
	]), side), Vector3.RIGHT * side, 0.048, mat["coat"], mat["steel"], mat["frame"], 0.60)
	for tv_i in 3:
		_plate(hip_cover, Vector3(0.028, 0.014, 0.082),
			Vector3(side * 0.222, -0.65 - float(tv_i) * 0.054, -0.005), mat["steel"], Vector3(20, 0, 0))
	for hb_y: float in [-0.365, -0.495, -0.645, -0.785]:
		Parts.axle(thigh_cover, Vector3(side * 0.158, hb_y, -0.224), 0.012, 0.014, mat["steel"], Vector3(side * 0.3, 0, -0.95).normalized())

	var greave := PackedVector3Array([
		Vector3(0.034, -1.037, -0.118), Vector3(0.122, -0.961, -0.142),
		Vector3(0.176, -0.580, -0.196), Vector3(0.184, -0.376, -0.158),
		Vector3(0.124, -0.271, -0.184), Vector3(0.016, -0.323, -0.181),
		Vector3(0.009, -0.785, -0.163),
	])
	Casing.panel(shin_cover, _mirror(greave, side), Vector3(0.41 * side, 0, -0.91), 0.088,
		mat["coat"], mat["steel"], mat["frame"], 0.68)
	# Lower shin latch clamp & ceramic knee-below strike strip
	_plate(shin_cover, Vector3(0.110, 0.024, 0.028), Vector3(side * 0.095, -0.715, -0.188),
		mat["frame"], Vector3(0, side * -22.0, 0))
	_reactor(shin, Vector3(side * 0.131, -0.011, 0.006), Vector3.RIGHT * side, 0.088, mat, mat["steel"])
	_plate(heel_cover, Vector3(0.205, 0.072, 0.135), Vector3(0, -0.117, 0.082), mat["steel"])
	_plate(heel_cover, Vector3(0.024, 0.008, 0.008), Vector3(0, -0.100, 0.148), mat["status"])


static func _breakaway(parent: Node3D, name: String) -> Node3D:
	var cover := MeshKit.pivot(parent, Vector3.ZERO, name)
	cover.set_meta(&"joint_detail", true)
	return cover


static func _reactor(parent: Node3D, at: Vector3, axis: Vector3, radius: float, mat: Dictionary,
		lens: Material) -> void:
	Parts.axle(parent, at, radius * 1.17, radius * 0.48, mat["frame"], axis)
	Parts.axle(parent, at + axis * radius * 0.25, radius, radius * 0.33, mat["steel"], axis)
	Parts.axle(parent, at + axis * radius * 0.44, radius * 0.72, radius * 0.115, lens, axis)
	Parts.axle(parent, at + axis * radius * 0.52, radius * 0.37, radius * 0.14, mat["frame"], axis)


static func _insert(parent: Node3D, point: Vector3, size: Vector3, lens: Material, mat: Dictionary, euler: Vector3) -> void:
	_plate(parent, size + Vector3(0.014, 0.016, 0.010), point, mat["frame"], euler)
	var face := Basis.from_euler(euler * (PI / 180.0)) * Vector3.FORWARD
	_plate(parent, size, point + face * (size.z * 0.50 + 0.006), lens, euler)


static func _plate(parent: Node3D, size: Vector3, position: Vector3, material: Material,
		euler := Vector3.ZERO) -> void:
	MeshKit.add(parent, MeshKit.slab(size.x, size.z, size.y, 0.032), material, position, euler)


static func _mirror(points: PackedVector3Array, side: float) -> PackedVector3Array:
	var shaped := PackedVector3Array()
	for point in points:
		shaped.append(Vector3(point.x * side, point.y, point.z))
	return shaped
