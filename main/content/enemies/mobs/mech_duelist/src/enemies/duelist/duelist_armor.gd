extends RefCounted
## Pressed super-ellipse military ballistic armor shells with 2x Catmull-Rom
## longitudinal subdivision and 2-stage CNC chamfered outer lips.
## Eliminates both balloon-round tubes and low-poly zebra faceting.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const Shell = preload("res://src/enemies/duelist/duelist_shell.gd")
const SPANS := 28


static func fit_split(bone: Node3D, rows: Array, face: Material, flank: Material,
		rim: Material, lining: Material, thickness: float, side: float) -> void:
	var main := []
	var wing := []
	for row: Array in rows:
		main.append(_arc_slice(row, 0.0, 0.675))
		wing.append(_arc_slice(row, 0.725, 1.0))
	fit(bone, main, face, rim, lining, thickness, side)
	fit(bone, wing, flank, rim, lining, thickness * 0.78, side)


static func _arc_slice(row: Array, from: float, to: float) -> Array:
	return [row[0] + ((from + to) * 0.5 - 0.5) * row[7], row[1], row[2], row[3], row[4],
		lerpf(row[5], row[6], from), lerpf(row[5], row[6], to), row[7] * (to - from)]


static func _subdivide_rows(rows: Array) -> Array:
	if rows.size() < 3:
		return rows
	var out := []
	var n := rows.size()
	for i in range(n - 1):
		var r0: Array = rows[maxi(i - 1, 0)]
		var r1: Array = rows[i]
		var r2: Array = rows[i + 1]
		var r3: Array = rows[mini(i + 2, n - 1)]
		out.append(r1)
		var mid := []
		for k in 8:
			var v := 0.5 * (float(r1[k]) + float(r2[k])) + 0.0625 * ((float(r1[k]) - float(r0[k])) + (float(r2[k]) - float(r3[k])))
			if k == 1 or k == 2:
				v = maxf(v, minf(float(r1[k]), float(r2[k])) * 0.96)
			mid.append(v)
		out.append(mid)
	out.append(rows[n - 1])
	return out


static func fit(bone: Node3D, raw_rows: Array, face: Material, rim: Material, lining: Material,
		thickness: float, side := 1.0) -> void:
	var rows := _subdivide_rows(raw_rows)
	var skin := SurfaceTool.new()
	var edge := SurfaceTool.new()
	var back := SurfaceTool.new()
	skin.begin(Mesh.PRIMITIVE_TRIANGLES)
	edge.begin(Mesh.PRIMITIVE_TRIANGLES)
	back.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner: Array[PackedVector3Array] = []
	var step_ring: Array[PackedVector3Array] = []
	var outer: Array[PackedVector3Array] = []
	var inset: Array[PackedVector3Array] = []
	for i in rows.size():
		var skin_row := PackedVector3Array()
		var step_row := PackedVector3Array()
		var edge_row := PackedVector3Array()
		var back_row := PackedVector3Array()
		for j in range(SPANS + 1):
			var u := float(j) / SPANS
			var point := _point(rows[i], u, side)
			var u_step := lerpf(0.012, 0.988, u)
			var u_lip := lerpf(0.036, 0.964, u)
			var p_step := _point(rows[i], u_step, side)
			var lip := _point(rows[i], u_lip, side)
			if i == 0:
				p_step = p_step.lerp(_point(rows[1], u_step, side), 0.035)
				lip = lip.lerp(_point(rows[1], u_lip, side), 0.085)
			elif i == rows.size() - 1:
				p_step = p_step.lerp(_point(rows[i - 1], u_step, side), 0.035)
				lip = lip.lerp(_point(rows[i - 1], u_lip, side), 0.085)
			var angle := deg_to_rad(lerpf(rows[i][5], rows[i][6], u))
			var radial := _super_radial(angle, side)
			skin_row.append(lip + radial * thickness * 0.34)
			step_row.append(p_step + radial * thickness * 0.14)
			edge_row.append(point)
			back_row.append(point - radial * thickness * 0.95)
		inner.append(skin_row)
		step_ring.append(step_row)
		outer.append(edge_row)
		inset.append(back_row)
	for i in range(rows.size() - 1):
		for j in SPANS:
			var a := inner[i][j]
			var b := inner[i][j + 1]
			var c := inner[i + 1][j + 1]
			var d := inner[i + 1][j]
			var na := _normal(inner, i, j, side)
			var nb := _normal(inner, i, j + 1, side)
			var nc := _normal(inner, i + 1, j + 1, side)
			var nd := _normal(inner, i + 1, j, side)
			Shell.soft_tri(skin, a, b, c, na, nb, nc)
			Shell.soft_tri(skin, a, c, d, na, nc, nd)
			_quad(back, inset[i][j], inset[i][j + 1], inset[i + 1][j + 1], inset[i + 1][j], -na)
		for j: int in [0, SPANS]:
			var across := outer[i][j] - outer[i][1 if j == 0 else SPANS - 1]
			_lip(edge, back, inner, step_ring, outer, inset, Vector2i(i, j), Vector2i(i + 1, j), across)
	for i: int in [0, rows.size() - 1]:
		for j in SPANS:
			_lip(edge, back, inner, step_ring, outer, inset, Vector2i(i, j), Vector2i(i, j + 1),
				Vector3.DOWN if i == 0 else Vector3.UP)
	var mesh := skin.commit()
	edge.commit(mesh)
	back.commit(mesh)
	var plate := MeshKit.add(bone, mesh, null)
	plate.set_surface_override_material(0, face)
	plate.set_surface_override_material(1, rim)
	plate.set_surface_override_material(2, lining)


static func _super_sc(angle: float) -> Vector2:
	# Pressed ballistic armor profile (super-ellipse exponent p=0.84 gives taut pressed-plate planes with smooth radii)
	var s := sin(angle)
	var c := cos(angle)
	var ps := signf(s) * pow(absf(s), 0.85)
	var pc := signf(c) * pow(absf(c), 0.85)
	return Vector2(ps, pc)


static func _super_radial(angle: float, side: float) -> Vector3:
	var sc := _super_sc(angle)
	return Vector3(side * sc.x, 0.0, -sc.y).normalized()


static func _point(row: Array, u: float, side: float) -> Vector3:
	var angle := deg_to_rad(lerpf(row[5], row[6], u))
	var sc := _super_sc(angle)
	return Vector3(side * (row[3] + sc.x * row[1]), row[0] + (u - 0.5) * row[7],
		row[4] - sc.y * row[2])


static func _normal(rows: Array[PackedVector3Array], i: int, j: int, side: float) -> Vector3:
	var across := rows[i][mini(j + 1, SPANS)] - rows[i][maxi(j - 1, 0)]
	var along := rows[mini(i + 1, rows.size() - 1)][j] - rows[maxi(i - 1, 0)][j]
	return (along.cross(across) * side).normalized()


static func _lip(edge: SurfaceTool, back: SurfaceTool, inner: Array[PackedVector3Array],
		step_ring: Array[PackedVector3Array], outer: Array[PackedVector3Array],
		inset: Array[PackedVector3Array], a: Vector2i, b: Vector2i, facing: Vector3) -> void:
	_quad(edge, inner[a.x][a.y], inner[b.x][b.y], step_ring[b.x][b.y], step_ring[a.x][a.y], facing)
	_quad(edge, step_ring[a.x][a.y], step_ring[b.x][b.y], outer[b.x][b.y], outer[a.x][a.y], facing)
	_quad(back, outer[a.x][a.y], outer[b.x][b.y], inset[b.x][b.y], inset[a.x][a.y], facing)


static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, facing: Vector3) -> void:
	Shell.tri(tool, a, b, c, facing)
	Shell.tri(tool, a, c, d, facing)
