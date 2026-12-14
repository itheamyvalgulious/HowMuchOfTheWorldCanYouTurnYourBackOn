extends RefCounted
## Carapace and frame for the helmet, chest and pelvis.
## Upgraded with smooth subdivided stamped-titanium cranium dome, machined sternum louvers,
## clavicle bridge armor, and dark recessed auxiliary rangefinder pinhole.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const Shell = preload("res://src/enemies/duelist/duelist_shell.gd")
const Parts = preload("res://src/enemies/duelist/duelist_parts.gd")
const Casing = preload("res://src/enemies/duelist/duelist_casing.gd")
const Armor = preload("res://src/enemies/duelist/duelist_armor.gd")


static func _subdivide_helmet_levels(levels: Array[PackedVector3Array]) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var n := levels.size()
	for i in range(n - 1):
		var l0 := levels[maxi(i - 1, 0)]
		var l1 := levels[i]
		var l2 := levels[i + 1]
		var l3 := levels[mini(i + 2, n - 1)]
		out.append(l1)
		if i >= 3:
			var mid := PackedVector3Array()
			for k in l1.size():
				var p := 0.5 * (l1[k] + l2[k]) + 0.0625 * ((l1[k] - l0[k]) + (l2[k] - l3[k]))
				mid.append(p)
			out.append(mid)
	out.append(levels[n - 1])
	return out


static func helmet(head: Node3D, mat: Dictionary) -> void:
	var raw_contours: Array[PackedVector3Array] = [
		PackedVector3Array([
			Vector3(0, 0.032, -0.195), Vector3(0.068, 0.042, -0.175), Vector3(0.098, 0.064, -0.061),
			Vector3(0.084, 0.092, 0.084), Vector3(0, 0.108, 0.141),
		]),
		PackedVector3Array([
			Vector3(0, 0.077, -0.236), Vector3(0.092, 0.099, -0.206), Vector3(0.134, 0.132, -0.054),
			Vector3(0.116, 0.135, 0.125), Vector3(0, 0.142, 0.181),
		]),
		PackedVector3Array([
			Vector3(0, 0.159, -0.264), Vector3(0.106, 0.176, -0.222), Vector3(0.178, 0.194, -0.079),
			Vector3(0.148, 0.205, 0.145), Vector3(0, 0.208, 0.221),
		]),
		PackedVector3Array([
			Vector3(0, 0.258, -0.272), Vector3(0.112, 0.263, -0.240), Vector3(0.194, 0.278, -0.097),
			Vector3(0.164, 0.273, 0.161), Vector3(0, 0.274, 0.235),
		]),
		PackedVector3Array([
			Vector3(0, 0.321, -0.278), Vector3(0.115, 0.329, -0.245), Vector3(0.210, 0.346, -0.100),
			Vector3(0.176, 0.346, 0.188), Vector3(0, 0.344, 0.254),
		]),
		PackedVector3Array([
			Vector3(0, 0.356, -0.296), Vector3(0.126, 0.364, -0.262), Vector3(0.228, 0.379, -0.098),
			Vector3(0.190, 0.374, 0.192), Vector3(0, 0.360, 0.251),
		]),
		PackedVector3Array([
			Vector3(0, 0.454, -0.224), Vector3(0.116, 0.459, -0.192), Vector3(0.212, 0.450, -0.016),
			Vector3(0.156, 0.456, 0.190), Vector3(0, 0.439, 0.254),
		]),
		PackedVector3Array([
			Vector3(0, 0.526, -0.078), Vector3(0.074, 0.525, -0.054), Vector3(0.118, 0.520, 0.056),
			Vector3(0.084, 0.510, 0.150), Vector3(0, 0.494, 0.184),
		]),
	]
	var stock: Array[PackedVector3Array] = raw_contours.duplicate()
	var contours := _subdivide_helmet_levels(raw_contours)
	for i in contours.size():
		contours[i] = _helmet_bevel(contours[i])
	# Reinforced hydraulic neck socket base
	MeshKit.add(head, Shell.loft([
		[-0.068, 0.086, 0.084, 0, 0.020], [-0.024, 0.104, 0.100, 0, 0.014],
		[0.028, 0.108, 0.104, 0, 0.014], [0.092, 0.092, 0.090, 0, 0.014],
	]), mat["frame"])
	var surfaces: Array[SurfaceTool] = []
	for i in 5:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces.append(surface)
	var dome_start := 5
	for side: float in [-1.0, 1.0]:
		var mirror := Vector3(side, 1, 1)
		for level in range(contours.size() - 1):
			var bottom := contours[level]
			var top := contours[level + 1]
			for edge in range(bottom.size() - 1):
				var material_slot := 0
				if level == 1 or level == 2:
					material_slot = 1 if edge < 5 else 2
				elif level == 3 or level == 4:
					material_slot = 3 if edge < 5 else 0
				elif level >= dome_start:
					material_slot = 4
				else:
					material_slot = 2
				var a := bottom[edge] * mirror
				var b := bottom[edge + 1] * mirror
				var c := top[edge + 1] * mirror
				var d := top[edge] * mirror
				var outward := (a + b + c + d) * Vector3(1, 0.18, 1)
				var normal := (c - a).cross(b - a).normalized()
				if normal.dot(outward) < 0.0:
					normal = -normal
				var na := normal
				var nb := normal
				var nc := normal
				var nd := normal
				if material_slot == 4:
					na = _hood_normal(a, normal)
					nb = _hood_normal(b, normal)
					nc = _hood_normal(c, normal)
					nd = _hood_normal(d, normal)
				Shell.soft_tri(surfaces[material_slot], a, b, c, na, nb, nc)
				Shell.soft_tri(surfaces[material_slot], a, c, d, na, nc, nd)
		for level in [0, contours.size() - 1]:
			var ring := contours[level]
			var upper: bool = level != 0
			var center := Vector3(0, 0.532, 0.058) if upper else Vector3(0, 0.056, -0.023)
			var c_nrm := Vector3.UP if upper else Vector3.DOWN
			for edge in range(ring.size() - 1):
				var va := ring[edge] * mirror
				var vb := ring[edge + 1] * mirror
				if upper:
					Shell.soft_tri(surfaces[4], center, va, vb, c_nrm,
						_hood_normal(va, Vector3.UP), _hood_normal(vb, Vector3.UP))
				else:
					Shell.tri(surfaces[0], center, va, vb, c_nrm)
	var mesh := ArrayMesh.new()
	var surfaces_material: Array = [mat["frame"], mat["coat"], mat["steel"], mat["sensor"], mat["hood"]]
	for i in surfaces.size():
		surfaces[i].commit(mesh)
		mesh.surface_set_material(i, surfaces_material[i])
	MeshKit.add(head, mesh, null)

	# Dark recessed auxiliary laser-rangefinder pinhole (no glaring white/mint bulb competing with Maxwell's Eye!)
	var port := PackedVector3Array()
	for uv: Vector2 in [Vector2(0.32, 0.54), Vector2(0.42, 0.64), Vector2(0.76, 0.64),
			Vector2(0.82, 0.52), Vector2(0.74, 0.47), Vector2(0.38, 0.47)]:
		var point: Vector3 = stock[2][0].lerp(stock[2][1], uv.x).lerp(stock[3][0].lerp(stock[3][1], uv.x), uv.y)
		port.append(point * Vector3(-1, 1, 1) + Vector3(0, -0.015, -0.005))
	Casing.panel(head, port, Vector3(-0.28, 0, -1), 0.006, mat["frame"], mat["steel"], mat["sensor"], 0.42)

	# Rear cranial diagnostic hatch with tiny dim cold-teal telemetry micro-LEDs
	Casing.panel(head, PackedVector3Array([
		Vector3(-0.053, 0.215, 0.205), Vector3(-0.064, 0.276, 0.225), Vector3(-0.035, 0.346, 0.243),
		Vector3(0.035, 0.346, 0.243), Vector3(0.064, 0.276, 0.225), Vector3(0.053, 0.215, 0.205),
	]), Vector3.BACK, 0.018, mat["steel"], mat["frame"], mat["frame"], 0.34)
	for i in 2:
		var y := 0.262 + i * 0.026
		MeshKit.add(head, MeshKit.slab(0.022, 0.005, 0.004, 0.001), mat["status"],
			Vector3(0, y, 0.233 + i * 0.011))


static func _helmet_bevel(contour: PackedVector3Array) -> PackedVector3Array:
	var rounded := PackedVector3Array([contour[0]])
	for i in range(1, contour.size() - 1):
		var before := contour[i].lerp(contour[i - 1], 0.22)
		var after := contour[i].lerp(contour[i + 1], 0.22)
		rounded.append(before)
		rounded.append(contour[i].lerp((before + after) * 0.5, 0.38))
		rounded.append(after)
	rounded.append(contour[contour.size() - 1])
	return rounded


static func _hood_normal(at: Vector3, face: Vector3) -> Vector3:
	var curve := Vector3(at.x * 1.15, maxf(at.y - 0.335, 0.02) * 1.55, (at.z - 0.022) * 1.05).normalized()
	return face.lerp(curve, 0.78).normalized()


static func thorax(torso: Node3D, mat: Dictionary) -> void:
	for side: float in [-1.0, 1.0]:
		# Primary shot-peened titanium-slate pectoral armor shells
		Armor.fit(torso, [
			[0.505, 0.315, 0.218, 0.017, -0.019, 18, 65, 0.132],
			[0.577, 0.394, 0.248, 0.012, -0.021, 11, 80, 0.164],
			[0.657, 0.454, 0.266, 0.009, -0.022, 7, 85, 0.182],
			[0.763, 0.478, 0.268, 0.009, -0.025, 8, 84, 0.178],
			[0.841, 0.464, 0.250, 0.010, -0.020, 13, 76, 0.139],
			[0.927, 0.338, 0.204, 0.011, -0.014, 33, 68, 0.078],
		], mat["coat"], mat["steel"], mat["frame"], 0.038, side)
		# Stepped gunmetal-slate clavicle yoke + sternocleidomastoid hydraulic anchor (eliminates blown-out white collarbone!)
		Casing.panel(torso, PackedVector3Array([
			Vector3(side * 0.036, 0.896, -0.194), Vector3(side * 0.098, 1.052, -0.106),
			Vector3(side * 0.196, 1.044, -0.108), Vector3(side * 0.356, 0.968, -0.068),
			Vector3(side * 0.432, 0.928, -0.028), Vector3(side * 0.356, 0.894, -0.110),
			Vector3(side * 0.202, 0.936, -0.172), Vector3(side * 0.074, 0.868, -0.212),
		]), Vector3(side * 0.18, 0.44, -0.88), 0.034, mat["coat"], mat["steel"], mat["frame"], 0.48)
		# Under-clavicle / armpit accordion dust-bellows & bridge gusset (closes shoulder gap!)
		for bel_i in 3:
			var bx := side * (0.285 + bel_i * 0.044)
			MeshKit.add(torso, MeshKit.prism(14, 0.068 - bel_i * 0.005, 0.064 - bel_i * 0.005, 0.028),
				mat["gaiter"], Vector3(bx, 0.845 - bel_i * 0.012, 0.018), Vector3(0, 0, -78 * side))
		Armor.fit(torso, [
			[0.250, 0.219, 0.170, 0.018, -0.009, 48, 96, 0.087],
			[0.323, 0.269, 0.197, 0.017, -0.008, 34, 119, 0.097],
			[0.414, 0.328, 0.225, 0.016, -0.002, 31, 127, 0.112],
			[0.511, 0.379, 0.242, 0.017, 0.005, 42, 122, 0.116],
			[0.603, 0.395, 0.240, 0.014, 0.013, 74, 119, 0.080],
		], mat["coat"], mat["steel"], mat["frame"], 0.029, side)
		Armor.fit(torso, [
			[0.241, 0.214, 0.156, 0.020, 0.037, 131, 170, -0.038],
			[0.330, 0.264, 0.186, 0.021, 0.043, 119, 177, -0.049],
			[0.432, 0.330, 0.210, 0.016, 0.048, 115, 174, -0.080],
			[0.521, 0.361, 0.232, 0.017, 0.051, 112, 166, -0.083],
			[0.597, 0.385, 0.213, 0.014, 0.051, 109, 153, -0.045],
		], mat["steel"], mat["coat"], mat["frame"], 0.024, side)
		Parts.tube(torso, PackedVector3Array([
			Vector3(side * 0.12, -0.052, 0.119), Vector3(side * 0.173, 0.108, 0.138),
			Vector3(side * 0.210, 0.245, 0.147), Vector3(side * 0.275, 0.346, 0.157),
			Vector3(side * 0.304, 0.509, 0.175),
		]), 0.017, mat["warm"])
		for i in 3:
			var y := 0.360 + 0.047 * i
			var x := side * (0.193 + 0.026 * i)
			MeshKit.add(torso, MeshKit.slab(0.090, 0.024, 0.010, 0.002), mat["steel"],
				Vector3(x, y, -0.175 - i * 0.022), Vector3(0, side * -33, side * 26))
	var spine := mat["steel"] as Material
	for i in 6:
		var y := 0.12 + 0.138 * i
		var z := 0.172 + (0.138 * smoothstep(0.12, 0.67, y))
		Casing.panel(torso, PackedVector3Array([
			Vector3(-0.059, y - 0.020, z), Vector3(0.0, y - 0.043, z + 0.019),
			Vector3(0.059, y - 0.020, z), Vector3(0.041, y + 0.058, z + 0.013),
			Vector3(-0.041, y + 0.058, z + 0.013),
		]), Vector3.BACK, 0.032, spine, mat["frame"])
		Parts.axle(torso, Vector3(0.0, y + 0.015, z + 0.024), 0.016, 0.018, mat["warm"], Vector3.BACK)
	# Machined sternum armor keel + overlapping ventral abdominal ballistic lamina plates (Titanfall-style articulated core)
	Casing.panel(torso, PackedVector3Array([
		Vector3(0.0, 0.501, -0.198), Vector3(-0.050, 0.568, -0.236),
		Vector3(-0.036, 0.818, -0.250), Vector3(0.0, 0.885, -0.232),
		Vector3(0.036, 0.818, -0.250), Vector3(0.050, 0.568, -0.236),
	]), Vector3.FORWARD, 0.026, mat["frame"], mat["steel"])
	for ab_i in 4:
		var ay := 0.005 + float(ab_i) * 0.095
		var aw := 0.068 + float(ab_i) * 0.010
		var az := -0.168 - float(ab_i) * 0.008
		Casing.panel(torso, PackedVector3Array([
			Vector3(-aw, ay - 0.036, az + 0.012), Vector3(aw, ay - 0.036, az + 0.012),
			Vector3(aw * 1.15, ay + 0.032, az), Vector3(0.0, ay + 0.046, az - 0.010),
			Vector3(-aw * 1.15, ay + 0.032, az),
		]), Vector3(0, -0.12, -0.99), 0.028, mat["coat"] if ab_i % 2 == 0 else mat["frame"], mat["steel"])


static func pelvis(body: Node3D, mat: Dictionary) -> void:
	# Central armored codpiece / groin guard in titanium-slate (no garish painted sticker!)
	Casing.panel(body, PackedVector3Array([
		Vector3(-0.072, 0.068, -0.214), Vector3(0.072, 0.068, -0.214),
		Vector3(0.084, -0.055, -0.232), Vector3(0.046, -0.168, -0.204),
		Vector3(-0.046, -0.168, -0.204), Vector3(-0.084, -0.055, -0.232),
	]), Vector3(0, -0.12, -0.99), 0.034, mat["coat"], mat["steel"], mat["frame"], 0.42)
	for side: float in [-1.0, 1.0]:
		var cover := MeshKit.pivot(body, Vector3.ZERO, "PelvisCover")
		cover.set_meta(&"joint_detail", true)
		body.set_meta(&"right_cover" if side > 0.0 else &"left_cover", cover)
		Armor.fit(cover, [
			[-0.161, 0.216, 0.215, 0.022, -0.015, 19, 66, 0.066],
			[-0.118, 0.338, 0.235, 0.017, -0.020, 12, 87, 0.108],
			[-0.040, 0.388, 0.257, 0.017, -0.020, 9, 94, 0.136],
			[0.042, 0.372, 0.245, 0.016, -0.013, 17, 89, 0.145],
			[0.100, 0.259, 0.202, 0.015, -0.010, 40, 71, 0.090],
		], mat["coat"], mat["steel"], mat["frame"], 0.028, side)
		Armor.fit(body, [
			[-0.134, 0.271, 0.178, 0.012, 0.046, 126, 172, -0.094],
			[-0.063, 0.359, 0.201, 0.013, 0.046, 103, 177, -0.103],
			[0.023, 0.355, 0.215, 0.013, 0.049, 106, 174, -0.087],
			[0.099, 0.261, 0.190, 0.012, 0.042, 128, 161, -0.049],
		], mat["steel"], mat["frame"], mat["frame"], 0.034, side)
