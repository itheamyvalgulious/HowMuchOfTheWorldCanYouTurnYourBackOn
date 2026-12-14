extends RefCounted
## Hard-surface 2-stage CNC chamfered ballistic armor plates for Mech Duelist.

const MeshKit = preload("res://src/vesper/mesh_kit.gd")
const Shell = preload("res://src/enemies/duelist/duelist_shell.gd")


static func panel(parent: Node3D, outline: PackedVector3Array, direction: Vector3,
		depth: float, face: Material, bevel: Material, insert: Material = null, insert_margin := 0.36) -> void:
	var normal := direction.normalized()
	var center := Vector3.ZERO
	for point in outline:
		center += point
	center /= outline.size()
	var rear := SurfaceTool.new()
	var rim := SurfaceTool.new()
	var front := SurfaceTool.new()
	rear.begin(Mesh.PRIMITIVE_TRIANGLES)
	rim.begin(Mesh.PRIMITIVE_TRIANGLES)
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner := SurfaceTool.new()
	inner.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in outline.size():
		var j := (i + 1) % outline.size()
		var a := outline[i]
		var b := outline[j]
		var back_a := a - normal * depth * 0.56
		var back_b := b - normal * depth * 0.56
		var step_a := a.lerp(center, 0.038) + normal * depth * 0.18
		var step_b := b.lerp(center, 0.038) + normal * depth * 0.18
		var lip_a := a.lerp(center, 0.130) + normal * depth * 0.49
		var lip_b := b.lerp(center, 0.130) + normal * depth * 0.49
		var face_a := _face_normal(lip_a, center, normal, 0.035)
		var face_b := _face_normal(lip_b, center, normal, 0.035)
		var outward := ((a + b) * 0.5 - center).slide(normal).normalized()
		_quad(rear, back_a, back_b, b, a, outward)
		Shell.tri(rear, center - normal * depth * 0.56, back_a, back_b, -normal)
		_quad(rear, a, b, step_b, step_a, (outward * 0.84 + normal * 0.54).normalized())
		_quad(rim, step_a, step_b, lip_b, lip_a, (normal * 0.74 + outward * 0.67).normalized())
		if insert == null:
			Shell.soft_tri(front, center + normal * depth * 0.52, lip_a, lip_b, normal, face_a, face_b)
		else:
			var opening_a := a.lerp(center, insert_margin) + normal * depth * 0.50
			var opening_b := b.lerp(center, insert_margin) + normal * depth * 0.50
			var seat_a := a.lerp(center, insert_margin + 0.062) + normal * depth * 0.25
			var seat_b := b.lerp(center, insert_margin + 0.062) + normal * depth * 0.25
			var inset_a := _face_normal(opening_a, center, normal, 0.025)
			var inset_b := _face_normal(opening_b, center, normal, 0.025)
			Shell.soft_tri(front, lip_a, lip_b, opening_b, face_a, face_b, inset_b)
			Shell.soft_tri(front, lip_a, opening_b, opening_a, face_a, inset_b, inset_a)
			_quad(rear, opening_a, opening_b, seat_b, seat_a, (normal * 0.44 - outward * 0.90).normalized())
			Shell.soft_tri(inner, center + normal * depth * 0.27, seat_a, seat_b, normal, inset_a, inset_b)
	MeshKit.add(parent, rear.commit(), bevel)
	MeshKit.add(parent, rim.commit(), bevel)
	MeshKit.add(parent, front.commit(), face)
	if insert != null:
		MeshKit.add(parent, inner.commit(), insert)


static func _face_normal(point: Vector3, center: Vector3, normal: Vector3, falloff: float) -> Vector3:
	return (normal + (point - center).slide(normal).normalized() * falloff).normalized()


static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	Shell.tri(tool, a, b, c, normal)
	Shell.tri(tool, a, c, d, normal)
