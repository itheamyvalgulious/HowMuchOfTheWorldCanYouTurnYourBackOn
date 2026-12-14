extends Node3D
## LEVIATHAN body rig — Unified Aethel Orbital Heavy Satellite Overhaul (v1).

const MK := preload("res://scripts/kit/mesh_kit.gd")
const SK := preload("res://scripts/kit/shape_kit.gd")
const BM := preload("res://scripts/boss/boss_materials.gd")
const D2R := PI / 180.0
const TAU := PI * 2.0
const R := 3.0
const SOCKET_BETA := 52.0 * PI / 180.0
const SOCKET_Y := -cos(SOCKET_BETA)

var body: Node3D
var blade_nodes: Array[Node3D] = []
var blade_base: Array[Basis] = []
var eye_yaw: Node3D
var eye_pitch: Node3D
var eye_slide: Node3D
var eye_lens_mat: ShaderMaterial
var orb_mi: MeshInstance3D
var orb_outer_mi: MeshInstance3D
var core_mi: MeshInstance3D
var glass_mi: MeshInstance3D
var core_spin: Node3D
var core_light: OmniLight3D
var eye_light: OmniLight3D
var rim_light: OmniLight3D
var gate_light: OmniLight3D
var orb_mat: ShaderMaterial
var orb_outer_mat: ShaderMaterial
var core_mat: ShaderMaterial
var glass_mat: ShaderMaterial

var aperture := 0.30
var aperture_ring: MeshInstance3D
var aperture_glow: MeshInstance3D
var phase2_t := 0.0
var yaw := 0.0
var pitch := -0.12
var spin := 0.0


func build() -> void:
	for c in get_children():
		c.free()
	blade_nodes.clear()
	blade_base.clear()
	body = Node3D.new()
	body.name = "Body"
	add_child(body)
	_build_rear_shell()
	_build_sockets()
	_build_cage()
	_build_eye()
	_build_core()
	_build_blades()
	_build_aperture_ring()
	_build_lights()
	set_shell(0.30)
	set_phase2(0.0)


func _add_parts(host: Node3D, parts: Array) -> void:
	for e in SK.bake(parts):
		var mi := MeshInstance3D.new()
		mi.mesh = e["mesh"]
		mi.material_override = e["mat"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		host.add_child(mi)


func _p(parts: Array, mesh: Mesh, mat: Material, xf := Transform3D.IDENTITY) -> void:
	if mesh == null:
		return
	parts.append({"mesh": mesh, "mat": mat, "xf": xf})


func _p_pos(parts: Array, mesh: Mesh, mat: Material, pos: Vector3,
		basis := Basis.IDENTITY) -> void:
	_p(parts, mesh, mat, Transform3D(basis, pos))


func _ring_at(parts: Array, r_in: float, r_out: float, t: float, sides: int,
		pos: Vector3, axis: Vector3, mat: Material, bevel := 0.0) -> void:
	var b := SK.basis_y(axis)
	_p_pos(parts, MK.ring(r_in, r_out, t, sides, bevel), mat, pos, b)


func _disc_at(parts: Array, r: float, t: float, sides: int, pos: Vector3,
		axis: Vector3, mat: Material, bevel := 0.0) -> void:
	var b := SK.basis_y(axis)
	_p_pos(parts, MK.disc(r, t, sides, bevel), mat, pos, b)


func _front_basis() -> Basis:
	return Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0))


static func _body_normal(th: float, ph: float) -> Vector3:
	return Vector3(sin(th) * sin(ph), sin(th) * cos(ph), cos(th)).normalized()


static func socket_dir(k: int) -> Vector3:
	var phi := (22.5 + 45.0 * float(k)) * D2R
	var sb := sin(SOCKET_BETA)
	return Vector3(sb * cos(phi), SOCKET_Y, sb * sin(phi)).normalized()


func _socket_dir(k: int) -> Vector3:
	return socket_dir(k)


func _build_rear_shell() -> void:
	var parts: Array = []
	var fb := _front_basis()
	var h := BM.hull()
	var hs := BM.hull_soft()
	var ceramic := BM.ceramic_ash()
	var copper := BM.copper()
	var trim := BM.steel_dark()
	var steel := BM.steel()
	var teal := BM.teal_pin()

	_p(parts, MK.arc_shell(R + 0.005, 0.0, 100.0 * D2R, PI, 0.0, TAU, 72, 128, true, false),
		h, Transform3D(fb, Vector3.ZERO))
	_p(parts, MK.arc_shell(2.76, 0.06, 100.0 * D2R, PI, 0.0, TAU, 56, 112, true, true),
		hs, Transform3D(fb, Vector3.ZERO))
	_ring_at(parts, 2.66, 2.80, 0.06, 96, Vector3(0, 0, 2.76 * cos(100.0 * D2R)),
		Vector3(0, 0, 1), trim, 0.01)

	# High-density curved orbital pressure-hull armor plates + riveted flange ribs (eliminates "田字格" white square stickers!)
	for k in 8:
		var ph0 := (float(k) * 45.0 + 2.0) * D2R
		var ph1 := (float(k) * 45.0 + 43.0) * D2R
		var step_h := 0.016 if k % 2 == 0 else 0.010
		_p(parts, MK.arc_shell(R + step_h, 0.018, 101.5 * D2R, 135.0 * D2R,
			ph0, ph1, 28, 36, true, true),
			ceramic if k % 2 == 0 else h, Transform3D(fb, Vector3.ZERO))
		_p(parts, MK.arc_shell(R + 0.014, 0.016, 136.5 * D2R, 166.0 * D2R,
			ph0 + 1.2 * D2R, ph1 - 1.2 * D2R, 24, 32, true, true),
			h if k % 2 == 0 else hs, Transform3D(fb, Vector3.ZERO))

	# Capital-Ship Scale Low-Profile Armored Phased-Array Radar Turret + Swept Command Sensors (proper 15m orbital dreadnought scale!)
	var pole_n := Vector3(0.0, 0.985, -0.174).normalized()
	var pole_b := SK.basis_y(pole_n)
	var pole_base := pole_n * (R - 0.05)
	_p_pos(parts, MK.disc(1.42, 0.26, 64, 0.055), trim, pole_base + pole_n * 0.08, pole_b)
	_p_pos(parts, MK.ring(0.96, 1.36, 0.16, 64, 0.028), steel, pole_base + pole_n * 0.20, pole_b)
	_p_pos(parts, MK.prism(8, 1.06, 0.84, 0.42, PI / 8.0), h, pole_base + pole_n * 0.38, pole_b)
	_p_pos(parts, MK.dome(0.84, 0.24, 48, 14, true), ceramic, pole_base + pole_n * 0.56, pole_b)
	_p_pos(parts, MK.ring(0.54, 0.86, 0.075, 48, 0.015), trim, pole_base + pole_n * 0.60, pole_b)
	for fb_i in 24:
		var fba := TAU * float(fb_i) / 24.0
		var fb_off := (pole_b.x * cos(fba) + pole_b.z * sin(fba)) * 1.18
		_disc_at(parts, 0.038, 0.038, 6, pole_base + pole_n * 0.28 + fb_off, pole_n, trim, 0.005)
	# Sloped planar AESA phased-array radar panels + heavy swept armored comms blades
	for ar_i in 4:
		var ara := TAU * float(ar_i) / 4.0 + PI * 0.25
		var ar_dir := (pole_b.x * cos(ara) + pole_b.z * sin(ara)).normalized()
		var ar_pos := pole_base + pole_n * 0.40 + ar_dir * 0.90
		var ar_n := (ar_dir * 0.76 + pole_n * 0.65).normalized()
		_p_pos(parts, MK.plate(0.62, 0.34, 0.075, 0.014), ceramic if ar_i % 2 == 0 else steel, ar_pos, SK.basis_y(ar_n))
	for ant_s: float in [-1.0, 1.0]:
		var a_root := pole_base + pole_n * 0.52 + pole_b.x * (ant_s * 0.68) - pole_b.z * 0.22
		var a_tip := a_root + pole_n * 0.78 - pole_b.z * 0.46 + pole_b.x * (ant_s * 0.12)
		_p(parts, SK.beam(a_root, a_tip, 0.085, 0.18, 0.032, 0.068, 0.25), steel)

	# 4 Deployable Orbital Heat-Rejection Radiator Wing Arrays extending from flanks/rear!
	for w_i in 4:
		var w_ang := (42.0 + float(w_i) * 90.0) * D2R
		var w_n := _body_normal(124.0 * D2R, w_ang)
		var w_b := SK.basis_y(w_n)
		var w_root := w_n * (R + 0.12)
		var w_tip := w_n * (R + 1.18) + Vector3(0, 0, -0.48)
		_p(parts, SK.beam(w_root, w_tip, 0.22, 0.12, 0.14, 0.08, 0.28), trim)
		var wing_mid := w_root.lerp(w_tip, 0.56)
		var wing_dir := (w_tip - w_root).normalized()
		var wing_side := wing_dir.cross(Vector3.FORWARD).normalized()
		var wing_norm := wing_side.cross(wing_dir).normalized()
		var wing_basis := Basis(wing_side, wing_dir, wing_norm)
		_p_pos(parts, MK.plate(0.10, 1.12, 0.62, 0.020), h, wing_mid, wing_basis)
		for fin_j in 4:
			var f_t := -0.36 + float(fin_j) * 0.24
			_p_pos(parts, MK.plate(0.13, 0.045, 0.54, 0.008), copper if fin_j % 2 == 0 else steel,
				wing_mid + wing_dir * f_t, wing_basis)

	for idx_b in 5:
		var th: float = [105.0, 119.0, 131.0, 153.0, 169.0][idx_b]
		var t0: float = th * D2R
		_p(parts, MK.arc_shell(R + 0.024, 0.026, t0, t0 + 1.5 * D2R, 0.0, TAU, 4, 96, true, true),
			trim if idx_b % 2 == 0 else steel, Transform3D(fb, Vector3.ZERO))

	for k in 16:
		var ph := (float(k) * 22.5) * D2R
		_p(parts, MK.arc_shell(R + 0.022, 0.018, 102.0 * D2R, 177.0 * D2R,
			ph - 0.45 * D2R, ph + 0.45 * D2R, 24, 2, true, false),
			trim, Transform3D(fb, Vector3.ZERO))

	var zr := (R + 0.005) * cos(100.0 * D2R)
	_p(parts, MK.arc_shell(3.024, 0.036, 97.8 * D2R, 101.4 * D2R, 0.0, TAU, 5, 96, true, true),
		steel, Transform3D(fb, Vector3.ZERO))
	_p(parts, MK.arc_shell(3.034, 0.016, 99.0 * D2R, 100.2 * D2R, 0.0, TAU, 3, 96, true, true),
		copper, Transform3D(fb, Vector3.ZERO))

	for k in 32:
		var ph := TAU * float(k) / 32.0
		var n := _body_normal(98.6 * D2R, ph)
		_disc_at(parts, 0.042, 0.028, 6, n * (R + 0.036), n, trim, 0.006)

	for k in 8:
		var ph_g := (float(k) * 45.0 + 22.5) * D2R
		var n_g := _body_normal(112.0 * D2R, ph_g)
		var tang := n_g.cross(Vector3.UP).normalized()
		var p_center := n_g * (R + 0.025)
		var p_l := p_center - tang * 0.34
		var p_r := p_center + tang * 0.34
		var rail_l := p_l + n_g * 0.11
		var rail_r := p_r + n_g * 0.11
		_p(parts, SK.beam(p_l, rail_l, 0.036, 0.036, 0.032, 0.032, 0.3), steel)
		_p(parts, SK.beam(p_r, rail_r, 0.036, 0.036, 0.032, 0.032, 0.3), steel)
		_p(parts, SK.beam(rail_l, rail_r, 0.034, 0.034, 0.034, 0.034, 0.3), copper if k % 2 == 0 else steel)
		_disc_at(parts, 0.022, 0.018, 8, p_center + n_g * 0.02 + tang * 0.44, n_g, teal, 0.0)

	for k in 4:
		var ph_rcs := (float(k) * 90.0) * D2R
		var n_rcs := _body_normal(116.0 * D2R, ph_rcs)
		var b_rcs := SK.basis_y(n_rcs)
		var pod_pos := n_rcs * (R + 0.09)
		_p_pos(parts, MK.prism(8, 0.32, 0.25, 0.22, PI / 8.0), trim, pod_pos, b_rcs)
		_p_pos(parts, MK.ring(0.18, 0.27, 0.05, 16, 0.01), steel, pod_pos + n_rcs * 0.11, b_rcs)
		var tang_r := b_rcs.x
		var bit_r := b_rcs.z
		for nz_dir: Vector3 in [tang_r, -tang_r, bit_r, -bit_r]:
			var tilt := (nz_dir * 0.86 + n_rcs * 0.50).normalized()
			var b_nz := SK.basis_y(tilt)
			_p_pos(parts, MK.prism(14, 0.052, 0.092, 0.16), hs, pod_pos + n_rcs * 0.05 + tilt * 0.22, b_nz)
			_p_pos(parts, MK.ring(0.068, 0.096, 0.025, 14, 0.004), copper, pod_pos + n_rcs * 0.05 + tilt * 0.29, b_nz)

	for k in 8:
		var ph_v := (float(k) * 45.0 + 22.5) * D2R
		var n_v := _body_normal(140.0 * D2R, ph_v)
		var b_v := SK.basis_y(n_v)
		var bay_pos := n_v * (R + 0.032)
		_p_pos(parts, MK.plate(0.56, 0.38, 0.07, 0.016), trim, bay_pos,
			Basis(b_v.x, b_v.z, b_v.y))
		for sl in 5:
			var off_y := (-2.0 + float(sl)) * 0.064
			_p_pos(parts, MK.plate(0.46, 0.024, 0.055, 0.004), copper if sl % 2 == 1 else steel,
				bay_pos + b_v.z * off_y + n_v * 0.022, Basis(b_v.x, b_v.z, b_v.y))

	for k in 8:
		var ph2 := (22.5 + 45.0 * float(k)) * D2R
		var d := Vector3(cos(ph2), sin(ph2), 0.0)
		_p(parts, SK.beam(d * 1.15, d * 2.92, 0.15, 0.18, 0.09, 0.12, 0.3),
			steel, Transform3D(Basis.IDENTITY, Vector3(0, 0, zr - 1.15)))

	_ring_at(parts, 0.54, 0.90, 0.14, 64, Vector3(0, 0, -R + 0.01), Vector3(0, 0, 1), steel, 0.025)
	_ring_at(parts, 0.42, 0.56, 0.10, 48, Vector3(0, 0, -R - 0.04), Vector3(0, 0, 1), copper, 0.015)
	_p_pos(parts, MK.disc(0.44, 0.10, 36, 0.02), trim, Vector3(0, 0, -R + 0.04), fb)
	for v_k in 12:
		var va := TAU * float(v_k) / 12.0
		_disc_at(parts, 0.042, 0.04, 6, Vector3(cos(va) * 0.72, sin(va) * 0.72, -R - 0.05),
			Vector3(0, 0, 1), trim, 0.006)

	_add_parts(body, parts)


func _build_sockets() -> void:
	var parts: Array = []
	var boot := BM.rubber()
	var hull := BM.hull()
	var steel := BM.steel()
	var copper := BM.copper()
	var trim := BM.steel_dark()
	var teal := BM.teal_pin()
	for k in 8:
		var dir := _socket_dir(k)
		var b := SK.basis_y(dir)
		var base := dir * R
		_p_pos(parts, MK.prism(28, 0.49, 0.42, 0.36), hull, base + dir * 0.15, b)
		_ring_at(parts, 0.35, 0.48, 0.085, 44, base + dir * 0.33, dir, steel, 0.014)
		for boot_i in 3:
			var bd_off := 0.41 + float(boot_i) * 0.082
			_ring_at(parts, 0.28, 0.39 - float(boot_i) * 0.012, 0.058, 36, base + dir * bd_off, dir, boot, 0.014)
		_ring_at(parts, 0.31, 0.39, 0.042, 36, base + dir * 0.63, dir, copper, 0.008)
		var tangent := dir.cross(Vector3.UP)
		if tangent.length_squared() < 1e-4:
			tangent = dir.cross(Vector3.RIGHT)
		tangent = tangent.normalized()
		var bit := tangent.cross(dir).normalized()
		for e in 4:
			var a := TAU * float(e) / 4.0 + 0.4
			var off := tangent * cos(a) * 0.48 + bit * sin(a) * 0.48
			var bb := Basis(tangent, a)
			_p_pos(parts, MK.plate(0.22, 0.21, 0.075, 0.014), trim,
				base + dir * 0.34 + off, bb)
			_disc_at(parts, 0.036, 0.032, 6, base + dir * 0.39 + off * 1.02, dir, steel, 0.0)
		# Twin hydraulic gimbal actuators bracing each heavy manipulator socket turret!
		for cyl_s: float in [-1.0, 1.0]:
			var c_off := tangent * (cyl_s * 0.52) + bit * 0.14
			var c_p0 := base + dir * 0.06 + c_off * 1.18
			var c_p1 := base + dir * 0.56 + c_off * 0.82
			_p(parts, SK.beam(c_p0, c_p0.lerp(c_p1, 0.60), 0.095, 0.095, 0.090, 0.090, 0.32), trim)
			_p(parts, SK.beam(c_p0.lerp(c_p1, 0.55), c_p1, 0.056, 0.056, 0.056, 0.056, 0.32), steel)
		_disc_at(parts, 0.018, 0.022, 8, base + dir * 0.39 + tangent * 0.54, dir, teal, 0.0)
		_disc_at(parts, 0.39, 0.03, 28, base + dir * 0.63, dir, BM.joint(), 0.0)
	_add_parts(body, parts)


func _build_cage() -> void:
	var parts: Array = []
	var steel := BM.steel_dark()
	var trim := BM.trim()
	var copper := BM.copper()
	var fb := _front_basis()
	for k in 8:
		var ph := (22.5 + 45.0 * float(k) + 22.5) * D2R
		_p(parts, MK.arc_shell(2.74, 0.038, 12.0 * D2R, 165.0 * D2R,
			ph - 1.4 * D2R, ph + 1.4 * D2R, 28, 2, true, false),
			steel, Transform3D(fb, Vector3.ZERO))
	for th in [38.0, 72.0, 108.0, 143.0]:
		var t0: float = float(th) * D2R
		_p(parts, MK.arc_shell(2.73, 0.032, t0, t0 + 1.2 * D2R, 0.0, TAU, 3, 72, true, false),
			trim, Transform3D(fb, Vector3.ZERO))
	# 3 Concentric Heavy Industrial Magnetic-Confinement Torus Rings + 12 Wall-Hugging Copper/Steel Accelerator Heat-Sink Vanes (ZERO messy wire struts!)
	_ring_at(parts, 2.18, 2.46, 0.18, 96, Vector3(0, 0, 0.12), Vector3(0, 0, 1), trim, 0.026)
	_ring_at(parts, 2.24, 2.36, 0.05, 96, Vector3(0, 0, 0.22), Vector3(0, 0, 1), copper, 0.008)
	_ring_at(parts, 1.98, 2.26, 0.16, 96, Vector3(0, 0, 0.74), Vector3(0, 0, 1), steel, 0.022)
	_ring_at(parts, 1.82, 2.06, 0.14, 96, Vector3(0, 0, 1.32), Vector3(0, 0, 1), trim, 0.020)
	for vn_k in 12:
		var vna := TAU * float(vn_k) / 12.0 + PI / 12.0
		var vn_b := Basis(Vector3.FORWARD, vna)
		_p_pos(parts, MK.plate(0.11, 0.48, 1.45, 0.018), copper if vn_k % 3 == 0 else steel,
			Vector3(cos(vna) * 2.18, sin(vna) * 2.18, 0.72), vn_b)
	var zr := R * cos(100.0 * D2R)
	_ring_at(parts, 0.62, 1.02, 0.22, 48, Vector3(0, 0, zr - 0.95), Vector3(0, 0, 1), steel, 0.02)
	_p_pos(parts, MK.prism(28, 0.55, 0.42, 1.0), trim, Vector3(0, 0, zr - 1.55), fb)
	_ring_at(parts, 0.44, 0.56, 0.06, 40, Vector3(0, 0, zr - 2.05), Vector3(0, 0, 1), copper, 0.01)
	_add_parts(body, parts)


func _build_eye() -> void:
	eye_yaw = Node3D.new()
	eye_yaw.name = "EyeYaw"
	body.add_child(eye_yaw)

	var parts: Array = []
	var hull := BM.hull()
	var hulls := BM.hull_soft()
	var steel := BM.steel()
	var copper := BM.copper()
	var trim := BM.steel_dark()
	var fb := _front_basis()

	_ring_at(parts, 1.55, 1.76, 0.13, 72, Vector3.ZERO, Vector3.UP, steel, 0.022)
	_ring_at(parts, 1.60, 1.67, 0.036, 72, Vector3.ZERO, Vector3.UP, copper, 0.006)
	for s in [1.0, -1.0]:
		_disc_at(parts, 0.19, 0.18, 14, Vector3(1.63 * s, 0, 0), Vector3.RIGHT, trim, 0.014)
		_disc_at(parts, 0.11, 0.04, 12, Vector3(1.72 * s, 0, 0), Vector3.RIGHT, copper, 0.006)
	_add_parts(eye_yaw, parts)

	eye_pitch = Node3D.new()
	eye_pitch.name = "EyePitch"
	eye_yaw.add_child(eye_pitch)
	var pp: Array = []
	var bx := Basis(Vector3(0, 0, 1), -PI * 0.5)
	_p_pos(pp, MK.ring(1.43, 1.59, 0.11, 64, 0.02), steel, Vector3.ZERO, bx)
	_p_pos(pp, MK.ring(1.47, 1.53, 0.032, 64, 0.005), copper, Vector3.ZERO, bx)

	_p_pos(pp, MK.sphere(1.18, 28, 44, true), hulls, Vector3.ZERO)
	_p_pos(pp, MK.prism(20, 0.68, 0.44, 0.55), trim, Vector3(0, 0, -1.38), fb)
	_p_pos(pp, MK.ring(0.40, 0.64, 0.11, 32, 0.02), steel, Vector3(0, 0, -1.05), fb)

	_p_pos(pp, MK.prism(36, 1.18, 1.13, 0.30), hull, Vector3(0, 0, 0.94), fb)
	_p_pos(pp, MK.ring(1.10, 1.24, 0.09, 52, 0.018), trim, Vector3(0, 0, 1.10), fb)
	_p_pos(pp, MK.ring(1.08, 1.20, 0.055, 52, 0.010), copper, Vector3(0, 0, 1.18), fb)
	_p_pos(pp, MK.prism(44, 1.07, 1.05, 0.36), trim, Vector3(0, 0, 1.33), fb)
	_p_pos(pp, MK.ring(0.95, 1.16, 0.14, 64, 0.026), steel, Vector3(0, 0, 1.52), fb)
	_p_pos(pp, MK.ring(0.90, 1.02, 0.09, 64, 0.014), hulls, Vector3(0, 0, 1.59), fb)
	_p_pos(pp, MK.ring(0.86, 0.94, 0.05, 64, 0.008), copper, Vector3(0, 0, 1.62), fb)

	for act_i in 4:
		var aa := TAU * float(act_i) / 4.0 + PI * 0.25
		var r_dir := Vector3(cos(aa), sin(aa), 0.0)
		_p(pp, SK.beam(r_dir * 1.22 + Vector3(0, 0, 0.72), r_dir * 1.14 + Vector3(0, 0, 1.28),
			0.11, 0.11, 0.10, 0.10, 0.32), trim)
		_p(pp, SK.beam(r_dir * 1.14 + Vector3(0, 0, 1.24), r_dir * 1.09 + Vector3(0, 0, 1.52),
			0.058, 0.058, 0.058, 0.058, 0.35), BM.trim())

	for k in 24:
		var a := TAU * float(k) / 24.0
		var pos := Vector3(cos(a) * 1.06, sin(a) * 1.06, 1.60)
		_disc_at(pp, 0.042, 0.032, 6, pos, Vector3(0, 0, 1), trim, 0.006)

	# Deep Armored Orbital Telescope Shroud + 12 Interlocking Steel Iris Blades + Recessed Multi-Spectral Laser Pod (100% eliminates protruding glossy red egg!)
	_p_pos(pp, MK.ring(0.82, 1.12, 0.42, 72, 0.025), trim, Vector3(0, 0, 1.66), fb)
	_p_pos(pp, MK.ring(0.76, 0.94, 0.14, 72, 0.016), steel, Vector3(0, 0, 1.84), fb)
	_p_pos(pp, MK.ring(0.72, 0.80, 0.06, 72, 0.008), copper, Vector3(0, 0, 1.88), fb)
	for ir_i in 12:
		var ia := TAU * float(ir_i) / 12.0
		var ir_b := Basis(Vector3.FORWARD, ia + 0.36) * Basis(Vector3.UP, 0.24) * Basis(Vector3.RIGHT, 0.12)
		_p_pos(pp, MK.plate(0.42, 0.22, 0.038, 0.008), steel if ir_i % 3 == 0 else trim,
			Vector3(cos(ia) * 0.72, sin(ia) * 0.72, 1.68), ir_b)
	# Coaxial auxiliary FLIR & laser-designator sub-barrels flanking the main telescope
	for sub_s: float in [-1.0, 1.0]:
		var sub_p := Vector3(sub_s * 1.18, 0.26, 1.24)
		_p_pos(pp, MK.prism(24, 0.22, 0.20, 0.56), trim, sub_p, fb)
		_p_pos(pp, MK.ring(0.14, 0.23, 0.08, 32, 0.01), steel, sub_p + Vector3(0, 0, 0.28), fb)
		_p_pos(pp, MK.ring(0.11, 0.15, 0.04, 28, 0.005), copper, sub_p + Vector3(0, 0, 0.31), fb)

	var lens := MK.dome(0.74, 0.055, 64, 14, true)
	eye_lens_mat = BM.lens()
	var lens_mi := MeshInstance3D.new()
	lens_mi.mesh = lens
	lens_mi.material_override = eye_lens_mat
	lens_mi.transform = Transform3D(fb, Vector3(0, 0, 1.54))
	lens_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye_pitch.add_child(lens_mi)

	var lv_glass := StandardMaterial3D.new()
	lv_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lv_glass.albedo_color = Color(0.03, 0.05, 0.08, 0.15)
	lv_glass.metallic = 0.15
	lv_glass.roughness = 0.025
	lv_glass.clearcoat_enabled = true
	lv_glass.clearcoat = 0.98
	var glass_dome_mi := MeshInstance3D.new()
	glass_dome_mi.mesh = MK.dome(0.76, 0.095, 64, 14, true)
	glass_dome_mi.material_override = lv_glass
	glass_dome_mi.transform = Transform3D(fb, Vector3(0, 0, 1.72))
	glass_dome_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye_pitch.add_child(glass_dome_mi)

	_p_pos(pp, MK.disc(0.91, 0.05, 48), BM.joint(), Vector3(0, 0, 1.52), fb)
	_add_parts(eye_pitch, pp)

	eye_slide = eye_pitch

	var sp: Array = []
	for k in 4:
		var a3 := TAU * float(k) / 4.0 + PI * 0.25
		var tr_b := Basis(Vector3.FORWARD, a3)
		_p_pos(sp, MK.plate(0.28, 0.34, 0.42, 0.03), BM.steel_dark(),
			Vector3(cos(a3) * 1.92, sin(a3) * 1.92, 0.05), tr_b)
	_add_parts(body, sp)


func _build_core() -> void:
	orb_mat = BM.orb()
	orb_outer_mat = BM.orb().duplicate() as ShaderMaterial
	orb_outer_mat.set_shader_parameter("energy", 0.6)
	orb_outer_mat.set_shader_parameter("opacity", 0.55)
	core_mat = BM.core()

	orb_mi = MeshInstance3D.new()
	orb_mi.mesh = MK.sphere(1.0, 32, 48, true)
	orb_mi.material_override = orb_mat
	orb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(orb_mi)

	orb_outer_mi = MeshInstance3D.new()
	orb_outer_mi.mesh = MK.sphere(1.22, 24, 36, true)
	orb_outer_mi.material_override = orb_outer_mat
	orb_outer_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(orb_outer_mi)

	core_mi = MeshInstance3D.new()
	core_mi.mesh = MK.sphere(0.78, 24, 36, true)
	core_mi.material_override = core_mat
	core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(core_mi)

	core_spin = Node3D.new()
	body.add_child(core_spin)
	var sp: Array = []
	var bx := Basis(Vector3(0, 0, 1), 0.4)
	var bz := Basis(Vector3(1, 0, 0), 0.9)
	_p_pos(sp, MK.ring(1.86, 1.94, 0.055, 80, 0.01), BM.steel(), Vector3.ZERO, bx)
	_p_pos(sp, MK.ring(2.02, 2.08, 0.040, 80, 0.008), BM.copper(), Vector3.ZERO, bz)
	_add_parts(core_spin, sp)

	var cp: Array = []
	var fb := _front_basis()
	for k in 5:
		var ph := (float(k) * 72.0 + 18.0) * D2R
		_p(cp, MK.arc_shell(2.16, 0.03, 26.0 * D2R, 154.0 * D2R,
			ph - 1.2 * D2R, ph + 1.2 * D2R, 22, 2, true, false),
			BM.steel_dark(), Transform3D(fb, Vector3.ZERO))
	_add_parts(body, cp)

	glass_mat = BM.glass()
	glass_mi = MeshInstance3D.new()
	glass_mi.mesh = MK.sphere(3.58, 32, 64, true)
	glass_mi.material_override = glass_mat
	glass_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass_mi.visible = false
	body.add_child(glass_mi)

	set_phase2(0.0)


func _build_blades() -> void:
	# Clean concentric forward armored cowl sections (theta 34..100 deg — ZERO jagged intersecting triangle tips inside the front eye opening!)
	for k in 8:
		var phi := (float(k) * 45.0) * D2R
		var pivot := Node3D.new()
		pivot.name = "Blade%d" % k
		body.add_child(pivot)
		var bb := Basis(
			Vector3(-sin(phi), cos(phi), 0.0),
			Vector3(0.0, 0.0, 1.0),
			Vector3(cos(phi), sin(phi), 0.0))
		pivot.basis = bb
		blade_base.append(bb)
		blade_nodes.append(pivot)

		var rr := 2.945 + 0.004 * float(k)
		var parts: Array = []
		var hull := BM.hull()
		var hs := BM.hull_soft()
		var ceramic := BM.ceramic_ash()
		var trim := BM.steel_dark()
		var steel := BM.steel()

		_p(parts, MK.arc_shell(rr, 0.055, 34.0 * D2R, 100.0 * D2R,
			-22.2 * D2R, 22.2 * D2R, 36, 32, true, true),
			hull, Transform3D.IDENTITY)
		_p(parts, MK.arc_shell(rr + 0.038, 0.036, 46.0 * D2R, 88.0 * D2R,
			-16.5 * D2R, 16.5 * D2R, 18, 16, true, true),
			ceramic if k % 2 == 0 else hs, Transform3D.IDENTITY)
		for j in [-21.8, 21.8]:
			_p(parts, MK.arc_shell(rr + 0.030, 0.026, 35.0 * D2R, 99.0 * D2R,
				(j - 0.85) * D2R, (j + 0.85) * D2R, 24, 3, true, true),
				trim, Transform3D.IDENTITY)
		_p(parts, MK.arc_shell(rr + 0.044, 0.028, 36.0 * D2R, 96.0 * D2R,
			-1.6 * D2R, 1.6 * D2R, 22, 3, true, true),
			steel, Transform3D.IDENTITY)
		_p(parts, MK.arc_shell(rr + 0.032, 0.032, 34.0 * D2R, 37.5 * D2R,
			-22.0 * D2R, 22.0 * D2R, 4, 18, true, true),
			trim, Transform3D.IDENTITY)
		_add_parts(pivot, parts)

	# Fixed Precision Front Blast Collar + 10 Symmetrical Helical Armored Iris Shutter Petals (zero boolean tearing!)
	var iris_parts: Array = []
	var z_front := 2.34
	_ring_at(iris_parts, 1.68, 2.02, 0.24, 96, Vector3(0, 0, z_front), Vector3(0, 0, 1), BM.steel_dark(), 0.045)
	_ring_at(iris_parts, 1.60, 1.74, 0.16, 96, Vector3(0, 0, z_front + 0.08), Vector3(0, 0, 1), BM.steel(), 0.025)
	_ring_at(iris_parts, 1.56, 1.63, 0.08, 96, Vector3(0, 0, z_front + 0.12), Vector3(0, 0, 1), BM.copper(), 0.012)
	for b_k in 24:
		var ba := TAU * float(b_k) / 24.0
		_disc_at(iris_parts, 0.044, 0.042, 6, Vector3(cos(ba) * 1.86, sin(ba) * 1.86, z_front + 0.12), Vector3(0, 0, 1), BM.steel(), 0.008)
	for pet_i in 10:
		var pa := TAU * float(pet_i) / 10.0
		var pet_pos := Vector3(cos(pa) * 1.48, sin(pa) * 1.48, z_front - 0.10 + float(pet_i % 2) * 0.018)
		var pet_b := Basis(Vector3.FORWARD, pa + 0.42) * Basis(Vector3.UP, 0.18) * Basis(Vector3.RIGHT, 0.12)
		_p_pos(iris_parts, MK.plate(0.76, 0.34, 0.056, 0.014), BM.hull_soft() if pet_i % 2 == 0 else BM.steel_dark(), pet_pos, pet_b)
		_p_pos(iris_parts, MK.plate(0.66, 0.065, 0.068, 0.010), BM.steel(), pet_pos + Vector3(-cos(pa), -sin(pa), 0.0) * 0.12, pet_b)
	_add_parts(body, iris_parts)


func _build_aperture_ring() -> void:
	aperture_ring = MeshInstance3D.new()
	aperture_ring.mesh = MK.ring(0.955, 1.15, 0.11, 96, 0.024)
	aperture_ring.material_override = BM.steel_dark()
	aperture_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body.add_child(aperture_ring)
	aperture_glow = MeshInstance3D.new()
	aperture_glow.mesh = MK.ring(0.942, 0.985, 0.045, 96, 0.008)
	aperture_glow.material_override = BM.copper()
	aperture_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body.add_child(aperture_glow)


func _build_lights() -> void:
	core_light = OmniLight3D.new()
	core_light.position = Vector3(0, 0, 0)
	core_light.light_color = Color(1.0, 0.13, 0.03)
	core_light.light_energy = 0.0
	core_light.omni_range = 16.0
	core_light.omni_attenuation = 1.6
	core_light.shadow_enabled = false
	body.add_child(core_light)

	eye_light = OmniLight3D.new()
	eye_light.position = Vector3(0, 0, 1.85)
	eye_light.light_color = Color(1.0, 0.18, 0.04)
	eye_light.light_energy = 0.14
	eye_light.omni_range = 1.65
	eye_light.shadow_enabled = false
	eye_yaw.add_child(eye_light)

	rim_light = OmniLight3D.new()
	rim_light.position = Vector3(0, -0.6, -3.6)
	rim_light.light_color = Color(0.72, 0.82, 0.96)
	rim_light.light_energy = 1.1
	rim_light.omni_range = 9.0
	rim_light.shadow_enabled = false
	body.add_child(rim_light)

	gate_light = OmniLight3D.new()
	gate_light.position = Vector3(0, 0, 1.3)
	gate_light.light_color = Color(1.0, 0.20, 0.04)
	gate_light.light_energy = 0.0
	gate_light.omni_range = 4.5
	gate_light.shadow_enabled = false
	body.add_child(gate_light)


func set_shell(a: float) -> void:
	aperture = clampf(a, 0.0, 1.0)
	var alpha: float = deg_to_rad(lerpf(0.0, 42.0, maxf(aperture - 0.30, 0.0) / 0.70))
	for k in blade_nodes.size():
		var stag := 1.0 + 0.018 * sin(float(k) * 1.31 + 0.4)
		blade_nodes[k].basis = blade_base[k] * Basis(Vector3(1, 0, 0), alpha * stag)
	if aperture_ring:
		var th := deg_to_rad(34.0) + alpha
		var ra := 2.880 * sin(th)
		var za := 2.880 * cos(th) + 0.10
		var sb := Basis(Vector3(1, 0, 0), PI * 0.5)
		var xf := Transform3D(sb * Basis.from_scale(Vector3.ONE * ra), Vector3(0, 0, za))
		aperture_ring.transform = xf
		aperture_glow.transform = xf


func set_phase2(t: float) -> void:
	phase2_t = clampf(t, 0.0, 1.0)
	var s := phase2_t
	if eye_pitch:
		eye_pitch.position = Vector3(0, 0, -0.34 * s)
	if eye_lens_mat:
		eye_lens_mat.set_shader_parameter("intensity", lerpf(2.45, 0.55, s))
		eye_lens_mat.set_shader_parameter("alert", lerpf(0.45, 0.05, s))
	if eye_light:
		eye_light.light_energy = lerpf(0.14, 0.45, s)
		eye_light.position = Vector3(0, 0, lerpf(1.85, 0.8, s))
	if orb_mi:
		var sc := lerpf(0.30, 2.08, s)
		orb_mi.scale = Vector3.ONE * sc
		orb_mi.visible = s > 0.015
		orb_mat.set_shader_parameter("energy", lerpf(0.15, 1.15, s))
		orb_mat.set_shader_parameter("opacity", smoothstep(0.0, 0.25, s))
		orb_outer_mi.scale = Vector3.ONE * lerpf(0.40, 2.34, s)
		orb_outer_mi.visible = s > 0.015
		orb_outer_mat.set_shader_parameter("opacity", 0.20 + 0.45 * s)
		orb_outer_mat.set_shader_parameter("energy", lerpf(0.2, 0.75, s))
	if core_mi:
		core_mi.scale = Vector3.ONE * lerpf(0.42, 2.45, s)
		core_mi.visible = s > 0.01
		core_mat.set_shader_parameter("energy", lerpf(0.4, 1.45, s))
	if core_light:
		core_light.light_energy = 18.0 * smoothstep(0.05, 0.95, s)
	if glass_mi:
		glass_mi.visible = s > 0.02
		glass_mat.set_shader_parameter("opacity", 0.16 * smoothstep(0.05, 0.85, s))
		glass_mat.set_shader_parameter("energy", 0.35 + 0.65 * s)
	if gate_light:
		gate_light.light_energy = lerpf(0.0, 3.2, s)


func update_eye(local_dir: Vector3, dt: float) -> void:
	var d := local_dir.normalized()
	var ty := atan2(d.x, d.z)
	var tp := asin(clampf(d.y, -1.0, 1.0))
	ty = clampf(ty, deg_to_rad(-78.0), deg_to_rad(78.0))
	tp = clampf(tp, deg_to_rad(-62.0), deg_to_rad(58.0))
	var k := 1.0 - exp(-6.0 * dt)
	yaw = lerp_angle(yaw, ty, k)
	pitch = lerpf(pitch, tp, k)
	eye_yaw.rotation.y = yaw
	eye_pitch.rotation.x = -pitch


func tick_core(dt: float) -> void:
	spin += dt * 0.45
	core_spin.rotation.z = spin * 0.7
	core_spin.rotation.x = spin * 0.35


func lens_target(target_local: Vector3) -> Vector3:
	return target_local


func blade_radius(k: int) -> float:
	return 2.945 + 0.006 * float(k)


func aperture_half_angle() -> float:
	return lerpf(9.0, 100.0, aperture)
