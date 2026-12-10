extends RefCounted
## 楼顶跑酷 —— 敌人波次模块（由 rooftop_level.gd 手动驱动，不挂 _process）。
##
## 接口（level-core 需要加的钩子见文件底部注释）：
##   setup(level)                 保存 level/player/arena/traffic，缓存敌人 preload
##   spawn_parking_wave()         B 坪 9：连廊 1 + landing 3 sentinel + 3 弯 sentinel + 前 2 弯各 1 phantom
##   spawn_river_wave()           1 警车：1 刀客 + 2 wheel
##   spawn_upper_waves()          2 警车：各 1 刀客 + 1 wheel + 1 sentinel
##   spawn_final_wave()           调试/自动验收捷径：一次性刷满 3 车（2 wheel / 1 duelist / 2 wheel）
##   begin_final_encounter()      最终遭遇战统一入口（首次登车 + 重生）：清空旧波，重开 10s 延迟 + 3 段
##   final_wave_state()           分段状态（调试/验收）
##   spawn_wave_for_phase(phase)  按 phase 分发（含 debug_parking）
##   wave_alive()                 当前波存活数
##   current_wave_clear()         当前波是否清空
##   current_wave_name()          当前波名
##   poll_cleared_wave()          清空只返回一次，供 level-core 推进阶段
##   kill_all()                   调试/自动验收
##   get_wave_enemies()           当前波节点
##   phase_visible / choose_phase_point  shard 相位（level-core 转发）
##   clamp_enemy(e) -> bool       车顶敌人夹紧；返回 false 表示交给基类
##   carry(dt)                    同步车平台 + 搬运玩家/未挂车的车顶敌人
##   after_respawn()              重开后压掉已清波次、复位车顶敌人
##
## 坐标：本文件设计坐标全部是**米**；落到 Godot 乘 U。车辆包装节点 scale=1，
## 敌人挂在 traffic_car 下，局部坐标 = 米 × U。不要挂到被 1/U 缩放的车辆场景根。

const U := 1.0 / 0.547
const BODY_RADIUS := 1.10          # world units（shard 相位 can_stand 半径）
const Lots := preload("res://rooftop_parkour/src/city/city_lots.gd")

const ArcMob := preload("res://src/game/arc_encounter.gd")
const ShardMob := preload("res://src/game/shard_encounter.gd")
const WheelMob := preload("res://src/game/wheel_encounter.gd")
const DuelistMob := preload("res://src/game/duelist_encounter.gd")
const DeathFracture = preload("res://core/death_fracture.gd")

const B_DECK_Y := 75.0
const LANDING := Vector3(0.0, B_DECK_Y, 1841.0)
const LANDING_SENTINELS := [
	Vector3(-4.4, B_DECK_Y, 1842.5),
	Vector3(3.6, B_DECK_Y, 1843.0),
	Vector3(0.6, B_DECK_Y, 1846.5),
]
const TURNS := [
	{"sentinel": Vector3(3.0, B_DECK_Y, 1851.0), "phantom": Vector3(4.6, B_DECK_Y, 1856.0)},
	{"sentinel": Vector3(-3.0, B_DECK_Y, 1867.0), "phantom": Vector3(-4.6, B_DECK_Y, 1872.0)},
	{"sentinel": Vector3(3.0, B_DECK_Y, 1883.0), "phantom": Vector3(4.6, B_DECK_Y, 1888.0)},
]
## C 楼前连廊上的额外哨兵：卡在连廊跳向 C 的起跳边缘旁边。
const CORRIDOR_SENTINEL := Vector3(2.8, 76.0, 1934.2)
const PARKING_ANCHORS_M := [
	Vector3(0.0, B_DECK_Y, 1842.0), Vector3(-2.8, B_DECK_Y, 1844.0),
	Vector3(2.8, B_DECK_Y, 1844.0), Vector3(4.4, B_DECK_Y, 1852.0),
	Vector3(4.6, B_DECK_Y, 1858.0), Vector3(3.2, B_DECK_Y, 1855.0),
	Vector3(0.0, B_DECK_Y, 1863.0), Vector3(-4.4, B_DECK_Y, 1868.0),
	Vector3(-4.6, B_DECK_Y, 1874.0), Vector3(-3.2, B_DECK_Y, 1871.0),
	Vector3(0.0, B_DECK_Y, 1879.0), Vector3(4.4, B_DECK_Y, 1884.0),
	Vector3(4.6, B_DECK_Y, 1890.0), Vector3(3.2, B_DECK_Y, 1887.0),
	Vector3(0.0, B_DECK_Y, 1908.0), Vector3(-3.0, B_DECK_Y, 1912.0),
	Vector3(3.0, B_DECK_Y, 1912.0),
]

var _level = null
var _player = null
var _arena: Dictionary = {}
var _traffic = null

var _groups: Dictionary = {}       # wave name -> Array[Node]
var _cleared: Dictionary = {}      # wave name -> bool
var _current := ""
var _just_cleared := ""
var _last_phase := ""
var _last_state := ""
var _last_final_wait := ""
var _killing_all := false

# ---- delayed river wave (initial + respawn parity) ----
const RIVER_WAVE_SPAWN_DELAY_S := 8.0
var _river_timer_active: bool = false
var _river_delay_t: float = 0.0

# ---- staged final wave (target-car encounter) ----
## 目标车开始爬升后先爬 10s 再刷第一段；首次登车与每次重生完全一致。
const FINAL_WAVE_SPAWN_DELAY_S := 10.0
## 三段：2 wheel → 1 duelist → 2 wheel（共 3 车 5 敌人，无 arc/sentinel）。
const FINAL_STAGE_PLANS := ["2wheel", "1duelist", "2wheel"]
var _final_active := false
var _final_stage := 0               # 0 = 10s 延迟, 1/2/3 = 已刷出第 N 段
var _final_delay_t := 0.0
var _final_stage_cars: Array = []   # 每段一辆波车
var _final_stage_enemies: Array = []  # 每段一个 Array[Node]
## A 顶预加载的 parking 波：已建好但隐藏，不进 enemies/HUD；进 B 坪再激活。
var _parking_prewarmed := false
var _parking_active := false
var _prewarmed_parking: Array = []
var _parking_specs: Array = []
var _parking_cursor := 0
var _prewarm_clock := 0.0
var _prewarm_units: Dictionary = {}
var _pool: Dictionary = {"arc": [], "wheel": [], "duelist": []}
var _pool_holder: Node3D = null
var _prewarm_auto_done := false
var _pool_cleanup_bound := false

const UPPER_CAR_PLANS := ["upper_a", "upper_b"]
const UPPER_CAR_INTERVAL_S := 40.0
var _upper_pending_plans: Array = []
var _upper_next_timer := 0.0
var _upper_batches: Dictionary = {}  # plan -> {"car": Node3D, "enemies": Array}
var _static_platforms: Array = []
var _building_boxes: Array = []
var _building_box_pos := Vector3(1e12, 0.0, 0.0)
var _ride_platforms: Array = []
var _merged_platforms: Array = []
var _carried_car = null
var _carried_local := Vector3.ZERO
var _platforms_captured := false


func sync_platforms() -> void:
	_ensure_refs()
	if _arena is Dictionary and not _arena.is_empty():
		_sync_ride_platforms()


# ================================================================== setup / refs
func setup(level, defer_prewarm := false) -> void:
	if level == null:
		return
	var new_level: bool = _level != level
	_level = level
	if new_level:
		_groups.clear()
		_cleared.clear()
		_current = ""
		_just_cleared = ""
		_last_phase = ""
		_last_state = ""
		_static_platforms.clear()
		_ride_platforms.clear()
		_platforms_captured = false
		_traffic = null
		_river_timer_active = false
		_river_delay_t = 0.0
		if not _pool_cleanup_bound and level is Node:
			_pool_cleanup_bound = true
			(level as Node).tree_exiting.connect(Callable(self, "_free_pool"))
	_ensure_refs()
	# level-fix 会在 start_level 里显式调用 prewarm_parking；这里在 setup 末尾也做一次，
	# 保证 loading 阶段就把 B 坪 9 个敌人建好（幂等）。
	if not defer_prewarm:
		prewarm_parking()


func _ensure_refs() -> void:
	if _level == null:
		return
	var p = _level.get("player")
	if p != null:
		_player = p
	var a = _level.get("arena")
	if a is Dictionary:
		if _arena != a:
			_arena = a
			_platforms_captured = false
			_static_platforms.clear()


func _get_traffic():
	if _traffic != null and is_instance_valid(_traffic):
		return _traffic
	if _level == null:
		return null
	var mods = _level.get("modules")
	if mods is Dictionary:
		var t = mods.get("traffic")
		if t != null and is_instance_valid(t):
			_traffic = t
			return t
	return null


func _enemies_array() -> Array:
	if _level == null:
		return []
	var arr = _level.get("enemies")
	return arr if arr is Array else []


func _archers_array() -> Array:
	if _level == null:
		return []
	var arr = _level.get("archers")
	return arr if arr is Array else []


const _BATCH_SKIP_TAGS := [
	"fx", "vfx", "trail", "shadow", "beam", "muzzle", "charge",
	"lamp", "jet", "thruster", "wake", "landing", "ring", "ghost",
	"afterimage", "sword", "weapon", "eye", "core", "visor", "optic",
]

const _PBR_BATCH_SHADER_CODE := """
shader_type spatial;
varying vec4 v_col;
varying vec2 v_re;
varying vec2 v_em;
void vertex() {
	v_col = COLOR;
	v_re = UV;
	v_em = UV2;
}
void fragment() {
	vec3 base = v_col.rgb;
	float rough = v_re.x;
	float wear = v_re.y;
	if (wear > 0.005) {
		float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		fres = fres * fres * fres;
		float edge = clamp(fres * wear * 1.6, 0.0, 1.0);
		float is_orange = clamp((base.r - base.b) * 4.5, 0.0, 1.0);
		vec3 ecol = mix(vec3(0.28, 0.29, 0.32), vec3(0.92, 0.24, 0.045), is_orange);
		base = mix(base, ecol, edge * 0.55);
		rough = mix(rough, 0.16, edge * 0.45);
	}
	vec3 em_out = vec3(0.0);
	if (v_em.x > 0.001) {
		int hc = int(v_em.y + 0.5);
		vec3 ec = vec3(1.0, 0.24, 0.04);
		if (hc == 1) ec = vec3(1.0, 0.46, 0.12);
		else if (hc == 2) ec = vec3(1.0, 0.16, 0.03);
		else if (hc == 3) ec = vec3(0.22, 0.68, 1.0);
		else if (hc == 4) ec = vec3(0.92, 0.95, 1.0);
		em_out = ec * v_em.x;
	}
	ALBEDO = base;
	METALLIC = v_col.a;
	ROUGHNESS = rough;
	EMISSION = em_out;
}
"""

static var _pbr_batch_mat: ShaderMaterial = null


static func _get_pbr_batch_mat() -> ShaderMaterial:
	if _pbr_batch_mat == null:
		var sh := Shader.new()
		sh.code = _PBR_BATCH_SHADER_CODE
		_pbr_batch_mat = ShaderMaterial.new()
		_pbr_batch_mat.shader = sh
	return _pbr_batch_mat


static func _extract_batch_pbr(mat: Material, out_params: Array) -> bool:
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		if sm.clearcoat_enabled or sm.rim_enabled or sm.backlight_enabled:
			return false
		if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
		if sm.cull_mode != BaseMaterial3D.CULL_BACK:
			return false
		if sm.albedo_texture != null or sm.normal_texture != null or sm.roughness_texture != null \
				or sm.metallic_texture != null or sm.ao_texture != null or sm.next_pass != null \
				or (sm.emission_enabled and sm.emission_texture != null):
			return false
		if sm.vertex_color_use_as_albedo:
			return false
		var lc := sm.albedo_color.srgb_to_linear()
		var em_e := 0.0
		var em_h := 0.0
		if sm.emission_enabled:
			var ec := sm.emission.srgb_to_linear()
			em_e = maxf(ec.r, maxf(ec.g, ec.b)) * sm.emission_energy_multiplier
			if ec.b > ec.r * 1.3:
				em_h = 3.0
			elif ec.g > 0.75 and ec.b > 0.75:
				em_h = 4.0
			elif ec.g > ec.r * 0.35:
				em_h = 1.0
			elif ec.g < ec.r * 0.20:
				em_h = 2.0
			else:
				em_h = 0.0
		out_params.clear()
		out_params.append(Color(lc.r, lc.g, lc.b, clampf(sm.metallic, 0.0, 1.0)))
		out_params.append(Vector2(clampf(sm.roughness, 0.04, 0.98), 0.0))
		out_params.append(Vector2(em_e, em_h))
		return true
	if mat is ShaderMaterial:
		var shm := mat as ShaderMaterial
		if shm.shader == null:
			return false
		var sp := String(shm.shader.resource_path)
		if not (sp.ends_with("arc_metal_v2.gdshader") or shm.shader.code.find("arc_metal_v2") >= 0):
			return false
		var ac_v: Variant = shm.get_shader_parameter("albedo_color")
		var ac: Color = ac_v if ac_v is Color else Color(0.042, 0.043, 0.050, 1.0)
		var lc2 := ac.srgb_to_linear()
		var met_v: Variant = shm.get_shader_parameter("metallic")
		var met := float(met_v) if met_v != null else 1.0
		var rgh_v: Variant = shm.get_shader_parameter("roughness_base")
		var rgh := float(rgh_v) if rgh_v != null else 0.38
		var wear_v: Variant = shm.get_shader_parameter("edge_wear")
		var wear := float(wear_v) if wear_v != null else 0.35
		out_params.clear()
		out_params.append(Color(lc2.r, lc2.g, lc2.b, clampf(met, 0.0, 1.0)))
		out_params.append(Vector2(clampf(rgh, 0.05, 0.95), clampf(wear, 0.0, 1.0)))
		out_params.append(Vector2(0.0, 0.0))
		return true
	return false


func _optimize_enemy_node(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_meta(&"enemy_flags_optimized"):
		_optimize_enemy_flags(node)
		node.set_meta(&"enemy_flags_optimized", true)
	# Never batch ShardMob (ModuleField/PhantomRig animates individual shard MeshInstance3D refs).
	if node is ShardMob:
		return
	if node.has_meta(&"death_template") and not node.has_meta(&"enemy_mesh_batched"):
		node.set_meta(&"enemy_mesh_batched", true)
		_batch_enemy_static_leaves(node)


static var _simple_shoe_mesh: BoxMesh = null

func _optimize_enemy_flags(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			if mmi.multimesh != null and mmi.multimesh.instance_count >= 3 and mmi.multimesh.mesh != null:
				var p_nm := String(mmi.get_parent().name) if mmi.get_parent() != null else ""
				if p_nm.begins_with("track"):
					if _simple_shoe_mesh == null:
						_simple_shoe_mesh = BoxMesh.new()
						_simple_shoe_mesh.size = Vector3(0.216, 0.026, 0.058)
					mmi.multimesh.mesh = _simple_shoe_mesh
	elif node is OmniLight3D or node is SpotLight3D:
		(node as Light3D).visible = false
	for ch in node.get_children():
		_optimize_enemy_flags(ch)


func _skip_enemy_batch_name(n: Node) -> bool:
	var nm := String(n.name).to_lower()
	for tag in _BATCH_SKIP_TAGS:
		if nm.find(tag) >= 0:
			return true
	return false


func _batch_enemy_static_leaves(root: Node) -> void:
	# Merge static leaf MeshInstance3D nodes under the same rigid anchor
	# (BoneAttachment3D subtree for bone-rigged enemies; direct parent otherwise).
	# Opaque untextured non-emissive StandardMaterial3Ds batch into a single
	# pixel-identical PBR vertex-color ShaderMaterial (ALBEDO=COLOR, METALLIC/ROUGHNESS=UV2);
	# all other materials batch by exact Material resource identity.
	var exact_groups := {}  # "aid|mid|layers|gi|fmt" -> {"anchor", "mat", "ref", "items"}
	var pbr_groups := {}    # "aid|layers|gi" -> {"anchor", "ref", "items"}
	# Stack entries: [node, bone_anchor_or_null, rel_xf_to_bone]
	var stack: Array = [[root, null, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var ent: Array = stack.pop_back()
		var cur: Node = ent[0]
		var bone_anc: Node3D = ent[1]
		var bone_rel: Transform3D = ent[2]
		if cur != root and _skip_enemy_batch_name(cur):
			continue
		if cur is Node3D and not (cur as Node3D).visible and cur != root:
			continue
		for ch in cur.get_children():
			if ch is MeshInstance3D:
				var mi := ch as MeshInstance3D
				if not mi.visible or mi.get_child_count() > 0 or mi.get_script() != null:
					continue
				if _skip_enemy_batch_name(mi):
					continue
				if mi.mesh == null or not mi.skeleton.is_empty() or mi.material_overlay != null or mi.transparency > 0.001:
					continue
				var mesh := mi.mesh
				var sc := mesh.get_surface_count()
				if sc <= 0:
					continue
				if mesh is ArrayMesh:
					var all_tri := true
					for si_chk in sc:
						if (mesh as ArrayMesh).surface_get_primitive_type(si_chk) != Mesh.PRIMITIVE_TRIANGLES:
							all_tri = false
							break
					if not all_tri:
						continue
				elif not (mesh is PrimitiveMesh) or sc != 1:
					continue
				var anc: Node3D = bone_anc if bone_anc != null else (cur as Node3D if cur is Node3D else null)
				if anc == null:
					continue
				var rel_xf: Transform3D = (bone_rel * mi.transform) if bone_anc != null else mi.transform
				for si in sc:
					var fmt: int = (mesh as ArrayMesh).surface_get_format(si) if mesh is ArrayMesh else 0
					var mat: Material = mi.material_override
					if mat == null:
						mat = mi.get_active_material(si)
					var pbr_p := []
					if _extract_batch_pbr(mat, pbr_p):
						var pkey := "%d|%d|%d" % [anc.get_instance_id(), mi.layers, mi.gi_mode]
						if not pbr_groups.has(pkey):
							pbr_groups[pkey] = {"anchor": anc, "ref": mi, "items": []}
						(pbr_groups[pkey]["items"] as Array).append({"mi": mi, "si": si, "sc": sc, "xf": rel_xf, "col": pbr_p[0], "re": pbr_p[1], "em": pbr_p[2]})
					else:
						var ekey := "%d|%d|%d|%d|%d" % [
							anc.get_instance_id(),
							mat.get_instance_id() if mat != null else 0,
							mi.layers,
							mi.gi_mode,
							fmt,
						]
						if not exact_groups.has(ekey):
							exact_groups[ekey] = {"anchor": anc, "mat": mat, "ref": mi, "items": []}
						(exact_groups[ekey]["items"] as Array).append({"mi": mi, "si": si, "sc": sc, "xf": rel_xf})
			else:
				var next_anc: Node3D = bone_anc
				var next_rel: Transform3D = bone_rel
				if ch is BoneAttachment3D:
					next_anc = ch as Node3D
					next_rel = Transform3D.IDENTITY
				elif String(ch.name) == "RollingWheel" and ch is Node3D:
					next_anc = ch as Node3D
					next_rel = Transform3D.IDENTITY
				elif bone_anc != null:
					var allow_desc := false
					if ch is Node3D and ch.get_script() == null and not _skip_enemy_batch_name(ch):
						if bone_anc is BoneAttachment3D or String(bone_anc.name) == "RollingWheel":
							allow_desc = true
					if allow_desc:
						next_rel = bone_rel * (ch as Node3D).transform
					else:
						next_anc = null
						next_rel = Transform3D.IDENTITY
				stack.append([ch, next_anc, next_rel])
	# Commit PBR vertex-color merged groups
	var consumed_surfs := {}
	var candidate_mis := {}
	var pbr_mat := _get_pbr_batch_mat()
	for pkey in pbr_groups:
		var pg: Dictionary = pbr_groups[pkey]
		var items: Array = pg["items"]
		var has_ms := false
		for it_c in items:
			if int(it_c["sc"]) > 1:
				has_ms = true
				break
		if items.size() < 2 and not has_ms:
			continue
		var anc: Node3D = pg["anchor"]
		var ref: MeshInstance3D = pg["ref"]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var wrote_any := false
		for it in items:
			var smi: MeshInstance3D = it["mi"]
			var si_use: int = int(it["si"])
			var xf: Transform3D = it["xf"]
			var vcol_p: Color = it["col"]
			var vre_p: Vector2 = it["re"]
			var vem_p: Vector2 = it["em"]
			var mesh: Mesh = smi.mesh
			var arrs: Array = mesh.surface_get_arrays(si_use) if mesh is ArrayMesh else (mesh as PrimitiveMesh).get_mesh_arrays()
			if arrs.is_empty() or arrs[Mesh.ARRAY_VERTEX] == null:
				continue
			var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			var vcount := verts.size()
			if vcount < 3:
				continue
			var norms = arrs[Mesh.ARRAY_NORMAL]
			var has_norms: bool = (norms is PackedVector3Array) and (norms as PackedVector3Array).size() == vcount
			var idx = arrs[Mesh.ARRAY_INDEX]
			var has_idx: bool = (idx is PackedInt32Array) and (idx as PackedInt32Array).size() >= 3
			var nb := xf.basis.inverse().transposed()
			var flip_wind := xf.basis.determinant() < 0.0
			var tri_cnt: int = ((idx as PackedInt32Array).size() if has_idx else vcount) / 3
			for t in tri_cnt:
				var i0: int = (idx as PackedInt32Array)[t * 3 + 0] if has_idx else (t * 3 + 0)
				var i1: int = (idx as PackedInt32Array)[t * 3 + (2 if flip_wind else 1)] if has_idx else (t * 3 + (2 if flip_wind else 1))
				var i2: int = (idx as PackedInt32Array)[t * 3 + (1 if flip_wind else 2)] if has_idx else (t * 3 + (1 if flip_wind else 2))
				var v0: Vector3 = xf * verts[i0]
				var v1: Vector3 = xf * verts[i1]
				var v2: Vector3 = xf * verts[i2]
				var n0: Vector3
				var n1: Vector3
				var n2: Vector3
				if has_norms:
					var na := norms as PackedVector3Array
					n0 = (nb * na[i0]).normalized()
					n1 = (nb * na[i1]).normalized()
					n2 = (nb * na[i2]).normalized()
				else:
					var fn := (v1 - v0).cross(v2 - v0).normalized()
					n0 = fn; n1 = fn; n2 = fn
				st.set_color(vcol_p); st.set_uv(vre_p); st.set_uv2(vem_p); st.set_normal(n0); st.add_vertex(v0)
				st.set_color(vcol_p); st.set_uv(vre_p); st.set_uv2(vem_p); st.set_normal(n1); st.add_vertex(v1)
				st.set_color(vcol_p); st.set_uv(vre_p); st.set_uv2(vem_p); st.set_normal(n2); st.add_vertex(v2)
				wrote_any = true
		if not wrote_any:
			continue
		var am: ArrayMesh = st.commit()
		if am == null or am.get_surface_count() == 0:
			continue
		var out := MeshInstance3D.new()
		out.name = "BatchPBR"
		out.mesh = am
		out.material_override = pbr_mat
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.layers = ref.layers
		out.gi_mode = ref.gi_mode
		anc.add_child(out)
		for it in items:
			var smi: MeshInstance3D = it["mi"]
			var mid_i := smi.get_instance_id()
			consumed_surfs[mid_i] = int(consumed_surfs.get(mid_i, 0)) + 1
			candidate_mis[mid_i] = smi
	# Commit exact-material merged groups (emissives, shaders, clearcoat, textured)
	for ekey in exact_groups:
		var eg: Dictionary = exact_groups[ekey]
		var items: Array = eg["items"]
		var has_ms2 := false
		for it_c2 in items:
			if int(it_c2["sc"]) > 1:
				has_ms2 = true
				break
		if items.size() < 2 and not has_ms2:
			continue
		var anc: Node3D = eg["anchor"]
		var ref: MeshInstance3D = eg["ref"]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for it in items:
			var smi: MeshInstance3D = it["mi"]
			var si_use2: int = int(it["si"])
			var xf: Transform3D = it["xf"]
			st.append_from(smi.mesh, si_use2, xf)
		var am: ArrayMesh = st.commit()
		if am == null or am.get_surface_count() == 0:
			continue
		var out := MeshInstance3D.new()
		out.name = "BatchLeaf"
		out.mesh = am
		out.material_override = eg["mat"]
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.layers = ref.layers
		out.gi_mode = ref.gi_mode
		anc.add_child(out)
		for it in items:
			var smi: MeshInstance3D = it["mi"]
			var mid_i2 := smi.get_instance_id()
			consumed_surfs[mid_i2] = int(consumed_surfs.get(mid_i2, 0)) + 1
			candidate_mis[mid_i2] = smi
	for mid_k in candidate_mis.keys():
		var smi_del: MeshInstance3D = candidate_mis[mid_k]
		if is_instance_valid(smi_del) and smi_del.mesh != null and int(consumed_surfs.get(mid_k, 0)) >= smi_del.mesh.get_surface_count():
			smi_del.visible = false
			var sp_d := smi_del.get_parent()
			if sp_d != null:
				sp_d.remove_child(smi_del)
			smi_del.queue_free()


func _append_enemy(e, archer := false) -> void:
	if e == null:
		return
	_optimize_enemy_node(e)
	var arr := _enemies_array()
	if not arr.has(e):
		arr.append(e)
	if archer:
		var archers := _archers_array()
		if not archers.has(e):
			archers.append(e)


func _register(name: String, group: Array) -> void:
	if group.is_empty():
		print("[waves][debug] _register(%s) SKIP empty" % name)
		return
	# 只保留当前波在 level.enemies 里：level-core 每帧用 enemies.size() 同步
	# total_enemies，旧波不清掉会把 HUD 变成累计数（3/12 而不是 3/3）。
	# 节点本身不 queue_free（DeathField 还要管碎块/尸体），只是不再 step。
	if _level != null:
		var enemies_arr = _level.get("enemies")
		if enemies_arr is Array:
			for old_name in _groups.keys():
				if old_name == name:
					continue
				var old_group = _groups[old_name]
				if old_group is Array:
					for old_e in old_group:
						enemies_arr.erase(old_e)
						if is_instance_valid(old_e) and not group.has(old_e):
							_set_unit_hidden(old_e, true)
	if name != "parking":
		for pu in _prewarmed_parking:
			if is_instance_valid(pu) and not group.has(pu):
				_set_unit_hidden(pu, true)
	_groups[name] = group
	_cleared[name] = false
	_current = name
	if _level != null:
		_level.set("total_enemies", group.size())
	print("[waves][debug] _register(%s) size=%d total_enemies=%d current=%s all_groups=%s" % [
		name, group.size(), group.size(), _current, str(_groups.keys())])


func _add(group: Array, e) -> void:
	if e != null:
		group.append(e)


# ================================================================== phase dispatch
func spawn_wave_for_phase(phase: String) -> Array:
	match phase:
		"parking":
			return spawn_parking_wave()
		"river_wave":
			return spawn_river_wave()
		"upper_waves":
			return spawn_upper_waves()
		"target_appears", "final":
			return spawn_final_wave()
		"debug_parking":
			return spawn_parking_wave()
	return []


func _upfront_prewarm_count() -> int:
	return _parking_specs.size()


func prewarm_parking() -> bool:
	if not _prepare_parking_prewarm():
		return _groups.has("parking") or _parking_prewarmed
	var t0 := Time.get_ticks_usec()
	# Only build parking enemies + wheel/duelist fracture templates upfront;
	# defer the 17 later-phase pool_* rigs to _pump_prewarm(dt) during Roof A traversal.
	var upfront := _upfront_prewarm_count()
	while _parking_cursor < upfront:
		_build_parking_slice(_parking_specs[_parking_cursor])
		_parking_cursor += 1
	print("[waves] prewarm_parking: %d/%d upfront slices (%d pool deferred) in %.1f ms" % [
		_parking_cursor, _parking_specs.size(), _parking_specs.size() - _parking_cursor,
		float(Time.get_ticks_usec() - t0) / 1000.0])
	return true


func prewarm_parking_async(loading: Node = null) -> bool:
	if not _prepare_parking_prewarm():
		return _groups.has("parking") or _parking_prewarmed
	var tree: SceneTree = (_level as Node).get_tree() if _level is Node else null
	var t0 := Time.get_ticks_usec()
	# Build only the upfront parking + template slices during loading;
	# defer the 17 later-phase pool_* rigs to _pump_prewarm(dt) during Roof A traversal.
	var upfront: int = _upfront_prewarm_count()
	var total: int = maxi(1, upfront)
	while _parking_cursor < upfront:
		_build_parking_slice(_parking_specs[_parking_cursor])
		_parking_cursor += 1
		if is_instance_valid(loading):
			loading.call("set_stage", "正在预建敌人与破坏模板 %d/%d" % [_parking_cursor, total],
				0.88 + 0.08 * (float(_parking_cursor) / float(total)))
		if tree != null:
			await tree.process_frame
	print("[waves] prewarm_parking_async: %d/%d upfront slices (%d pool deferred) in %.1f ms" % [
		_parking_cursor, _parking_specs.size(), _parking_specs.size() - _parking_cursor,
		float(Time.get_ticks_usec() - t0) / 1000.0])
	return true


func _prepare_parking_prewarm() -> bool:
	## 分片预建：A 顶出发后按玩家前进距离逐个建立 B 坪敌人（隐藏/停 process），
	## 玩家走近时已经全部就位；到达 B 坪只做 visible/process 激活，不再一次
	## 创建 9 个 rig 造成几秒卡顿。
	if _level == null:
		return false
	_ensure_refs()
	if _arena.is_empty():
		print("[waves] prewarm_parking skipped: arena not ready")
		return false
	if _groups.has("parking"):
		_parking_active = true
		return false
	if _parking_prewarmed:
		return false
	_parking_prewarmed = true
	DeathFracture.preload_cooked_geo()
	_parking_specs = _make_parking_specs()
	_parking_cursor = 0
	_prewarm_clock = 0.0
	return true


func _make_parking_specs() -> Array:
	var specs: Array = []
	_arena["anchors"] = _parking_anchors()
	# 连廊哨兵在玩家的必经跳跃点上，优先建好，绝不能等玩家跑到才出现。
	specs.append({"kind": "arc", "pos": CORRIDOR_SENTINEL, "yaw": 0.0})
	for p in LANDING_SENTINELS:
		specs.append({"kind": "arc", "pos": p, "yaw": _yaw_face(p, LANDING)})
	for i in TURNS.size():
		var t: Dictionary = TURNS[i]
		var sentinel: Vector3 = t["sentinel"]
		specs.append({"kind": "arc", "pos": sentinel, "yaw": PI})
		# 最后一弯不再放 Shard Phantom：B 坪以 1 名 Sentinel 收尾，玩家清完直接冲连廊。
		if i >= TURNS.size() - 1:
			continue
		var phantom: Vector3 = t["phantom"]
		specs.append({"kind": "phantom", "pos": phantom,
			"anchor": _nearest_anchor(phantom)})
	specs.append({"kind": "wheel"})
	specs.append({"kind": "duelist"})
	# Pre-pool all river/upper/final deck enemies during rooftop traversal so wave
	# spawns never hitch mid-combat.
	for _i in 5:
		specs.append({"kind": "pool_duelist"})
	for _i in 8:
		specs.append({"kind": "pool_wheel"})
	# upper 2 车各 1 arc + final 2 车各 1 arc = 4
	for _i in 4:
		specs.append({"kind": "pool_arc"})
	return specs


## Distance-sliced loading: one enemy every 0.14 s tapering to 0.05 s for
## deck pool slices.  Never more than one per frame.
func _pump_prewarm(dt: float) -> void:
	if not _parking_prewarmed or _parking_cursor >= _parking_specs.size():
		return
	var z_m := 1792.0
	if _player != null and _player.rig != null:
		z_m = _player.rig.global_position.z / U
	var progress := clampf((z_m - 1792.0) / 60.0, 0.0, 1.0)
	var interval := lerpf(0.14, 0.08, progress)
	if _parking_cursor >= _upfront_prewarm_count():
		interval = 0.12
	_prewarm_clock += dt
	var built := 0
	while _prewarm_clock >= interval and _parking_cursor < _parking_specs.size() and built < 1:
		_prewarm_clock -= interval
		var spec: Dictionary = _parking_specs[_parking_cursor]
		_parking_cursor += 1
		_build_parking_slice(spec)
		built += 1
	if _parking_cursor >= _parking_specs.size():
		print("[waves] prewarm + pool ready (units=%d, arc=%d, wheel=%d, duelist=%d)" % [
			_prewarm_units.size(), (_pool["arc"] as Array).size(),
			(_pool["wheel"] as Array).size(), (_pool["duelist"] as Array).size()])


func _build_parking_slice(spec: Dictionary) -> void:
	var kind := String(spec.get("kind", "arc"))
	if kind.begins_with("pool_"):
		_build_pool_mob(kind.substr(5))
		return
	var e = null
	match kind:
		"arc":
			e = _spawn_arc_static(spec["pos"], float(spec.get("yaw", 0.0)))
		"phantom":
			e = _spawn_phantom_static(spec["pos"], int(spec.get("anchor", 0)))
		"wheel":
			e = _build_prewarm_wheel()
		"duelist":
			e = _build_prewarm_duelist()
		_:
			return
	if e == null or not is_instance_valid(e):
		return
	if _parking_active and kind != "wheel" and kind != "duelist":
		# 玩家已经到 B 坪：这个切片直接进当前波。
		e.visible = true
		e.process_mode = Node.PROCESS_MODE_INHERIT
		_append_enemy(e)
		var arr = _groups.get("parking", [])
		if arr is Array and not arr.has(e):
			arr.append(e)
			_groups["parking"] = arr
		return
	# 预暖切片：B 坪守卫保持可见但停 process（与原版一致，零突然刷出）；车流动态波次怪隐藏进池。
	_remove_enemy(e)
	var is_parking_unit := (kind != "wheel" and kind != "duelist")
	var cur_ph := String(_level.get("phase")) if _level != null else "roof_a"
	var show_parking_now := is_parking_unit and (cur_ph == "roof_a" or cur_ph == "parking")
	if e.is_inside_tree():
		if e.rig != null:
			var t := DeathFracture.prepare(e, e.rig)
			_prime_death_field(t, 2 if (kind == "wheel" or kind == "duelist") else 1)
			if "_death_warmed" in e:
				e.set("_death_warmed", true)
		_optimize_enemy_node(e)
		if e.has_method("hit_parts"):
			e.hit_parts()
		_warm_body_vision(e)
	_set_unit_hidden(e, not show_parking_now)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	if is_parking_unit:
		_prewarmed_parking.append(e)


func _warm_body_vision(e) -> void:
	if e == null or not is_instance_valid(e):
		return
	if e.has_method("mark_radius"):
		e.mark_radius()


func _prime_death_field(t: Dictionary, copies := 1) -> void:
	if _level == null or not is_instance_valid(_level):
		return
	var df: Variant = _level.get_meta(&"death_field") if _level.has_meta(&"death_field") else null
	if df != null and is_instance_valid(df) and df.has_method("prime_template"):
		df.prime_template(t, copies)


func _ensure_pool_holder() -> Node3D:
	if _pool_holder != null and is_instance_valid(_pool_holder):
		return _pool_holder
	if _level == null or not (_level is Node):
		return null
	_pool_holder = Node3D.new()
	_pool_holder.name = "PrewarmedEnemyPool"
	_pool_holder.position = Vector3(0.0, -400.0, 0.0)
	(_level as Node).add_child(_pool_holder)
	return _pool_holder


func get_all_prespawned_enemies() -> Array:
	var out: Array = []
	for pu in _prewarmed_parking:
		if pu != null and is_instance_valid(pu):
			out.append(pu)
	for arr in _pool.values():
		if arr is Array:
			for pe in arr:
				if pe != null and is_instance_valid(pe):
					out.append(pe)
	for u in _prewarm_units.values():
		if u != null and is_instance_valid(u):
			out.append(u)
	return out


func _build_pool_mob(kind: String) -> void:
	if _level == null:
		return
	var holder := _ensure_pool_holder()
	if holder == null:
		return
	var p = _player if _player != null else _level.get("player")
	var e = null
	match kind:
		"arc":
			e = ArcMob.new()
			holder.add_child(e)
			e.set("level", _level)
		"wheel":
			e = WheelMob.new()
			holder.add_child(e)
			e.set("level", _level)
			e.setup_sentry(0.0, 0.95)
		"duelist":
			if p == null:
				return
			e = DuelistMob.new()
			holder.add_child(e)
			e.set("level", _level)
			e.setup_duelist(p, [], AABB(), Vector3.INF, 1.0)
			if e.rig != null:
				e.rig.position = Vector3.ZERO
	if e == null or not is_instance_valid(e):
		return
	e.position = Vector3.ZERO
	if e.rig != null:
		var t_p := DeathFracture.prepare(e, e.rig)
		_prime_death_field(t_p, 2 if kind == "wheel" else 1)
	_optimize_enemy_node(e)
	if e.has_method("hit_parts"):
		e.hit_parts()
	_warm_body_vision(e)
	_set_unit_hidden(e, true)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	(_pool[kind] as Array).append(e)


func _recycle_to_pool(e) -> bool:
	if e == null or not is_instance_valid(e):
		return false
	var kind := ""
	if e is WheelMob:
		kind = "wheel"
	elif e is DuelistMob:
		kind = "duelist"
	elif e is ArcMob:
		kind = "arc"
	if kind.is_empty():
		return false
	var holder := _ensure_pool_holder()
	if holder == null:
		return false
	if e.get_parent() != holder:
		if e.get_parent() != null:
			e.reparent(holder, false)
		else:
			holder.add_child(e)
	e.position = Vector3.ZERO
	_set_unit_hidden(e, true)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	var arr: Array = _pool.get(kind, [])
	if not arr.has(e):
		arr.append(e)
	return true


func _free_pool() -> void:
	for arr in _pool.values():
		if arr is Array:
			for e in arr:
				if is_instance_valid(e) and e.get_parent() == null:
					e.queue_free()
			arr.clear()
	for k in _prewarm_units.keys():
		var u = _prewarm_units[k]
		if is_instance_valid(u) and u.get_parent() == null:
			u.queue_free()
	_prewarm_units.clear()
	_pool_holder = null


func _take_pool(kind: String):
	var arr: Array = _pool.get(kind, [])
	while not arr.is_empty():
		var e = arr.pop_back()
		if e != null and is_instance_valid(e):
			return e
	return null


func _build_prewarm_wheel():
	if _prewarm_units.has("wheel"):
		return null
	var base := Vector3(0.0, 80.0, 1792.0) * U
	if _player != null and _player.rig != null:
		base = _player.rig.global_position
	var wheel = WheelMob.new()
	_level.add_child(wheel)
	wheel.set("level", _level)
	wheel.setup_sentry(0.0, 0.95)
	wheel.global_position = base + Vector3(-3.0 * U, 0.0, 2.0 * U)
	wheel.visible = false
	wheel.process_mode = Node.PROCESS_MODE_DISABLED
	if wheel.rig != null:
		var t_w := DeathFracture.prepare(wheel, wheel.rig)
		_prime_death_field(t_w, 2)
	_optimize_enemy_node(wheel)
	if wheel.has_method("hit_parts"):
		wheel.hit_parts()
	_warm_body_vision(wheel)
	var holder_w := _ensure_pool_holder()
	if holder_w != null and wheel.get_parent() != holder_w:
		wheel.reparent(holder_w, false)
	wheel.position = Vector3.ZERO
	_set_unit_hidden(wheel, true)
	_prewarm_units["wheel"] = wheel
	return wheel


func _build_prewarm_duelist():
	if _prewarm_units.has("duelist"):
		return null
	var p = _player
	if p == null:
		p = _level.get("player")
	if p == null or p.rig == null:
		return null
	var base: Vector3 = p.rig.global_position
	var duelist = DuelistMob.new()
	_level.add_child(duelist)
	duelist.set("level", _level)
	duelist.setup_duelist(p, [], AABB(), Vector3.INF, 1.0)
	duelist.rig.position = Vector3.ZERO
	duelist.global_position = base + Vector3(3.0 * U, 0.0, 2.0 * U)
	duelist.visible = false
	duelist.process_mode = Node.PROCESS_MODE_DISABLED
	if duelist.rig != null:
		var t_d := DeathFracture.prepare(duelist, duelist.rig)
		_prime_death_field(t_d, 2)
	_optimize_enemy_node(duelist)
	if duelist.has_method("hit_parts"):
		duelist.hit_parts()
	_warm_body_vision(duelist)
	var holder_d := _ensure_pool_holder()
	if holder_d != null and duelist.get_parent() != holder_d:
		duelist.reparent(holder_d, false)
	duelist.position = Vector3.ZERO
	_set_unit_hidden(duelist, true)
	_prewarm_units["duelist"] = duelist
	return duelist


func spawn_parking_wave() -> Array:
	if _groups.has("parking"):
		return _groups["parking"].duplicate()
	_parking_active = true
	if not _parking_prewarmed:
		prewarm_parking()
	var group: Array = []
	var moved: Array = _prewarmed_parking
	_prewarmed_parking = []
	for e in moved:
		if e == null or not is_instance_valid(e):
			continue
		_restore_unit_render_visible(e)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		_append_enemy(e)
		group.append(e)
	# 如果玩家跑得太快，队列里可能还有没建好的切片：先注册已就位的，
	# 剩下的由 carry() 每帧补一两个，避免到 B 坪瞬间卡住。
	if group.is_empty() and _parking_cursor < _parking_specs.size():
		_build_parking_slice(_parking_specs[_parking_cursor])
		_parking_cursor += 1
		group = _groups.get("parking", [])
		if not (group is Array):
			group = []
	_register("parking", group)
	_pump_prewarm(0.0)
	print("[waves] activate parking n=%d (slices %d/%d)" % [
		group.size(), _parking_cursor, _parking_specs.size()])
	return group


func _remove_enemy(e) -> void:
	var arr := _enemies_array()
	arr.erase(e)
	var archers := _archers_array()
	archers.erase(e)




func _in_river_crossing() -> bool:
	# After rounding the east->north bend at x~560..660 onto the river span (z > 2080m)
	return _upper_z_m() > 2080.0


func spawn_river_wave() -> Array:
	_river_timer_active = false
	_river_delay_t = 0.0
	if _groups.has("river"):
		return _groups["river"].duplicate()
	var car = _claim_car("river")
	if car == null:
		return []
	var group := _layout_river(car)
	if group.is_empty():
		return []
	_register("river", group)
	return group


func begin_river_encounter() -> void:
	var seen := {}
	var old_group = _groups.get("river", [])
	if old_group is Array:
		for e in old_group:
			_cleanup_river_enemy(e, seen)
	_groups.erase("river")
	_cleared["river"] = false
	_current = "river"
	_river_timer_active = true
	_river_delay_t = 0.0
	var traffic = _get_traffic()
	var player_car = null
	if traffic != null and traffic.has_method("get_player_car"):
		player_car = traffic.get_player_car()
	if traffic != null and traffic.has_method("retire_river_escorts"):
		traffic.retire_river_escorts(player_car)
	if _level != null:
		_level.set("total_enemies", 0)
		if _level.has_method("_sync_enemy_counts"):
			_level.call("_sync_enemy_counts")
	print("[waves] river wave armed (%.1fs delay)" % RIVER_WAVE_SPAWN_DELAY_S)


func _cleanup_river_enemy(e, seen: Dictionary) -> void:
	if e == null or not is_instance_valid(e):
		return
	var eid: int = e.get_instance_id()
	if seen.has(eid):
		return
	seen[eid] = true
	_remove_enemy(e)
	e.set("alive", false)
	if e.get("rig") != null and is_instance_valid(e.get("rig")):
		var r = e.get("rig")
		if r.has_method("cancel_strike"):
			r.cancel_strike()
	if e.get("beam") != null and is_instance_valid(e.get("beam")):
		e.get("beam").visible = false
	if e.has_method("_clear_beam"):
		e.call("_clear_beam")
	if not _recycle_to_pool(e):
		if e is Node3D:
			(e as Node3D).visible = false
		if e is Node:
			(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(e as Node).queue_free()


func _tick_river_wave(dt: float) -> void:
	if not _river_timer_active or _level == null:
		return
	if String(_level.get("phase")) != "river_wave":
		return
	if _player == null or not is_instance_valid(_player) or not bool(_player.get("alive")):
		return
	_river_delay_t += dt
	if _river_delay_t >= RIVER_WAVE_SPAWN_DELAY_S:
		var elapsed := _river_delay_t
		_river_timer_active = false
		_river_delay_t = 0.0
		var group := spawn_river_wave()
		if not group.is_empty():
			print("[waves] river wave spawned at t=%.2fs" % elapsed)
		else:
			_river_timer_active = true
			_river_delay_t = RIVER_WAVE_SPAWN_DELAY_S


func _upper_z_m() -> float:
	var traffic = _get_traffic()
	if traffic != null:
		var car = null
		if traffic.has_method("get_player_car"):
			car = traffic.get_player_car()
		if car == null and traffic.has_method("get_main_car"):
			car = traffic.get_main_car()
		if car != null and is_instance_valid(car):
			var xf: Transform3D = car.curr_transform if car.get("curr_transform") is Transform3D \
				else car.global_transform
			return xf.origin.z / U
	if _player != null and _player.rig != null:
		return _player.rig.global_position.z / U
	return 0.0


func _in_upper_city() -> bool:
	return _upper_z_m() > 3000.0


## autotest / --rooftop-skip-to 显式调试时允许越过“上城 z>3000”门控。
func _debug_force() -> bool:
	for a in OS.call("get_cmdline_user_args"):
		if a == "--rooftop-autotest" or a.begins_with("--rooftop-skip-to="):
			return true
	return false


func _is_autotest() -> bool:
	for a in OS.call("get_cmdline_user_args"):
		if a == "--rooftop-autotest":
			return true
	return false


func spawn_upper_waves() -> Array:
	if _groups.has("upper"):
		return _groups["upper"].duplicate()
	if not _in_upper_city() and not _debug_force():
		print("[waves][debug] spawn_upper_waves gated z=%.1fm (<3000)" % _upper_z_m())
		return []
	var group: Array = []
	var plans_now: Array = UPPER_CAR_PLANS.duplicate() if _is_autotest() else [UPPER_CAR_PLANS[0]]
	_upper_pending_plans = [] if _is_autotest() else UPPER_CAR_PLANS.slice(1)
	_upper_next_timer = UPPER_CAR_INTERVAL_S if not _upper_pending_plans.is_empty() else 0.0
	_upper_batches.clear()
	for plan in plans_now:
		var car = _claim_car(plan)
		if car == null:
			continue
		var batch_enemies: Array = []
		for e in _layout_upper(car):
			_add(group, e)
			_add(batch_enemies, e)
		_upper_batches[plan] = {"car": car, "enemies": batch_enemies}
	if group.is_empty():
		return []
	_register("upper", group)
	if not _upper_pending_plans.is_empty():
		print("[waves] upper car 1/%d arrived; next in %.0fs" % [UPPER_CAR_PLANS.size(), _upper_next_timer])
	return group


func spawn_final_wave() -> Array:
	print("[waves][debug] spawn_final_wave enter phase=%s current=%s final_group=%s" % [
		String(_level.get("phase")) if _level != null else "?", _current,
		str(_groups.has("final"))])
	if _groups.has("final"):
		print("[waves][debug] spawn_final_wave already exists size=%d" % (_groups["final"] as Array).size())
		return _groups["final"].duplicate()
	_ensure_target_car()
	var traffic = _get_traffic()
	if not _debug_force() and traffic != null and traffic.has_method("get_target_car") \
			and traffic.has_method("get_player_car"):
		var player_car = traffic.get_player_car()
		var target_car = traffic.get_target_car()
		if player_car == null or target_car == null or player_car != target_car:
			print("[waves][debug] spawn_final_wave gated: player not on target (player_car=%s target=%s)" % [
				str(player_car), str(target_car)])
			return []
	if _debug_force() and not _is_autotest() and traffic != null and traffic.has_method("get_target_car"):
		var forced_target = traffic.get_target_car()
		if forced_target != null and is_instance_valid(forced_target):
			_debug_place_on_target(forced_target)
	if traffic != null and traffic.has_method("begin_target_high_loop"):
		print("[waves][debug] spawn_final_wave -> begin_target_high_loop (pre)")
		traffic.begin_target_high_loop()
	var cars := _final_cars()
	if traffic != null and traffic.has_method("begin_target_high_loop"):
		print("[waves][debug] spawn_final_wave -> begin_target_high_loop (post cars)")
		traffic.begin_target_high_loop()
	print("[waves][debug] spawn_final_wave cars=%d" % cars.size())
	if cars.is_empty():
		print("[waves][debug] spawn_final_wave ABORT empty cars")
		return []
	var group: Array = []
	_final_stage_cars.clear()
	_final_stage_enemies.clear()
	for i in cars.size():
		var car = cars[i]
		if car == null or not is_instance_valid(car):
			print("[waves][debug] final car[%d] invalid" % i)
			continue
		var plan := String(car.get("enemy_plan"))
		if plan == "":
			plan = String(FINAL_STAGE_PLANS[i]) if i < FINAL_STAGE_PLANS.size() else "2wheel"
		var stage_group: Array = []
		match plan:
			"1duelist":
				print("[waves][debug] final car[%d] -> _layout_duelist begin" % i)
				for e in _layout_duelist(car):
					_add(stage_group, e)
			_:
				print("[waves][debug] final car[%d] -> _layout_2wheels begin" % i)
				for e in _layout_2wheels(car):
					_add(stage_group, e)
		for e in stage_group:
			_add(group, e)
		_final_stage_cars.append(car)
		_final_stage_enemies.append(stage_group)
		print("[waves][debug] final car[%d] plan=%s enemies=%d" % [i, plan, stage_group.size()])
	print("[waves][debug] spawn_final_wave group=%d" % group.size())
	if group.is_empty():
		print("[waves][debug] spawn_final_wave ABORT empty group")
		return []
	_register("final", group)
	# 调试/自动验收捷径：一次性刷满 3 段，标记分段派发已完成，避免 _tick_final_wave
	# 再用 10s 延迟重开一遍。正常游玩不会走到这里（走 begin_final_encounter）。
	_final_active = true
	_final_stage = mini(FINAL_STAGE_PLANS.size(), _final_stage_enemies.size())
	_final_delay_t = FINAL_WAVE_SPAWN_DELAY_S
	print("[waves][debug] spawn_final_wave registered current=%s" % _current)
	return group


# ================================================================== final wave (staged)
## 最终遭遇战统一入口：首次登车与「目标车登车检查点」重生都走这里，保证两者 100%
## 一致 —— 先清空所有旧分段波车/敌人，再让目标车开始与首次登车相同的 8s 爬升 +
## 高线巡航，然后 10s 延迟 → 第 1 段(2 wheel) → 第 2 段(1 duelist) → 第 3 段(2 wheel)。
func begin_final_encounter() -> void:
	_wipe_final_wave()
	_ensure_target_car()
	var traffic = _get_traffic()
	if traffic != null and traffic.has_method("begin_target_high_loop"):
		traffic.begin_target_high_loop()
	_final_active = true
	_final_stage = 0
	_final_delay_t = 0.0
	_final_stage_cars.clear()
	_final_stage_enemies.clear()
	_groups.erase("final")
	_cleared["final"] = false
	_current = "final"
	if _level != null:
		_level.set("total_enemies", 0)
	print("[waves] final encounter begin: target climb + %.0fs crawl delay" % FINAL_WAVE_SPAWN_DELAY_S)


## 清空最终波：从 level.enemies/archers 摘除并 queue_free 所有分段敌人，再让 traffic
## 清掉所有分段波车（零残留、零泄漏）。
func _wipe_final_wave() -> void:
	var seen := {}
	var arr = _groups.get("final", [])
	if arr is Array:
		for e in arr:
			_cleanup_final_enemy(e, seen)
	for stage in _final_stage_enemies:
		var sarr = stage
		if sarr is Array:
			for e in sarr:
				_cleanup_final_enemy(e, seen)
	var traffic = _get_traffic()
	if traffic != null and traffic.has_method("clear_final_wave_cars"):
		traffic.clear_final_wave_cars()
	_groups.erase("final")
	_cleared.erase("final")
	if _current == "final":
		_current = ""
	_final_stage_cars.clear()
	_final_stage_enemies.clear()
	if _level != null and _level.has_method("_sync_enemy_counts"):
		_level.call("_sync_enemy_counts")
	print("[waves] final encounter wiped (%d stale enemies removed)" % seen.size())


func _cleanup_final_enemy(e, seen: Dictionary) -> void:
	if e == null or not is_instance_valid(e):
		return
	var eid: int = e.get_instance_id()
	if seen.has(eid):
		return
	seen[eid] = true
	var enemies_arr := _enemies_array()
	enemies_arr.erase(e)
	var archers_arr := _archers_array()
	archers_arr.erase(e)
	e.set("alive", false)
	if e.has_method("_clear_beam"):
		e.call("_clear_beam")
	if not _recycle_to_pool(e):
		if e is Node3D:
			(e as Node3D).visible = false
		if e is Node:
			(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(e as Node).queue_free()


## carry() 每帧驱动的分段状态机（只在 target_appears 阶段活动）。
func _tick_final_wave(dt: float) -> void:
	if _level == null:
		return
	if String(_level.get("state")) == "dead":
		return
	if _player != null and is_instance_valid(_player) and "alive" in _player and not bool(_player.get("alive")):
		return
	if String(_level.get("phase")) != "target_appears":
		return
	var traffic = _get_traffic()
	if traffic == null:
		return
	var target = traffic.get_target_car() if traffic.has_method("get_target_car") else null
	var player_car = traffic.get_player_car() if traffic.has_method("get_player_car") else null
	var on_target: bool = target != null and is_instance_valid(target) and player_car == target
	if on_target and not _debug_force():
		if _level.has_method("is_player_stably_on_car"):
			on_target = bool(_level.call("is_player_stably_on_car", target))
		elif traffic.has_method("is_player_stably_standing_on_car"):
			on_target = bool(traffic.call("is_player_stably_standing_on_car", target))
	if not _final_active:
		var key := "%s|%s|%s" % [str(target), str(player_car), str(on_target)]
		if key != _last_final_wait:
			_last_final_wait = key
			print("[waves][debug] final wait target=%s player_car=%s on_target=%s" % [
				str(target), str(player_car), str(on_target)])
		if not on_target:
			return
		# 玩家刚踩上目标车：先保存登车检查点，再开与重生完全一致的遭遇战。
		if _level.has_method("on_target_car_boarded"):
			_level.call("on_target_car_boarded")
		begin_final_encounter()
		return
	match _final_stage:
		0:
			_final_delay_t += dt
			if _final_delay_t >= FINAL_WAVE_SPAWN_DELAY_S:
				_spawn_final_stage(0)
		1:
			if _final_stage_ready(0):
				_spawn_final_stage(1)
		2:
			if _final_stage_ready(1):
				_spawn_final_stage(2)
		_:
			pass


## 本段推进条件：该段已刷出敌人且该段敌人全灭（必须清完当前段才刷下一段）。
func _final_stage_ready(idx: int) -> bool:
	if idx < 0 or idx >= _final_stage_enemies.size():
		return false
	var arr = _final_stage_enemies[idx]
	if not (arr is Array) or (arr as Array).is_empty():
		return false
	return _stage_enemies_alive(idx) == 0


func _stage_enemies_alive(idx: int) -> int:
	if idx < 0 or idx >= _final_stage_enemies.size():
		return 0
	var n := 0
	var arr = _final_stage_enemies[idx]
	if arr is Array:
		for e in arr:
			if e != null and is_instance_valid(e) and bool(e.get("alive")):
				n += 1
	return n


## 刷出第 idx 段（0-based）：对应波车 + 甲板敌人，并并入 _groups["final"]。
func _spawn_final_stage(idx: int) -> void:
	if idx < 0 or idx >= FINAL_STAGE_PLANS.size():
		return
	var traffic = _get_traffic()
	if traffic == null or not traffic.has_method("spawn_final_wave_car"):
		return
	var plan := String(FINAL_STAGE_PLANS[idx])
	var car = traffic.spawn_final_wave_car(idx, plan)
	if car == null or not is_instance_valid(car):
		print("[waves] final stage %d car spawn failed; retry next tick" % (idx + 1))
		return
	var enemies: Array = []
	match plan:
		"1duelist":
			enemies = _layout_duelist(car)
		_:
			enemies = _layout_2wheels(car)
	if enemies.is_empty():
		print("[waves] final stage %d enemies spawn empty (plan=%s); retry next tick" % [idx + 1, plan])
		return
	for e in enemies:
		if e != null and is_instance_valid(e):
			e.set("alive", true)
			if e is Node3D:
				(e as Node3D).visible = true
			if e is Node:
				(e as Node).process_mode = Node.PROCESS_MODE_INHERIT
	_final_stage_cars.append(car)
	_final_stage_enemies.append(enemies)
	_final_stage = idx + 1
	var group: Array = _groups.get("final", [])
	if not (group is Array):
		group = []
	for e in enemies:
		if e != null and is_instance_valid(e) and not group.has(e):
			group.append(e)
	_groups["final"] = group
	_cleared["final"] = false
	_current = "final"
	if _level != null:
		_level.set("total_enemies", group.size())
	print("[waves] final stage %d spawned: plan=%s enemies=%d group=%d" % [
		idx + 1, plan, enemies.size(), group.size()])


## 调试/验收只读快照。
func final_wave_state() -> Dictionary:
	return {
		"active": _final_active,
		"stage": _final_stage,
		"delay_t": _final_delay_t,
		"stage_cars": _final_stage_cars.size(),
		"stage_alive": [_stage_enemies_alive(0), _stage_enemies_alive(1), _stage_enemies_alive(2)],
	}


func get_final_stage_enemies(idx: int) -> Array:
	if idx < 0 or idx >= _final_stage_enemies.size():
		return []
	var arr = _final_stage_enemies[idx]
	return arr.duplicate() if arr is Array else []


# ================================================================== wave queries
func parking_active() -> bool:
	return _parking_active


func has_pending_parking_units() -> bool:
	for i in range(maxi(0, _parking_cursor), _parking_specs.size()):
		var spec = _parking_specs[i]
		if spec is Dictionary and String(spec.get("kind", "")) in ["arc", "phantom"]:
			return true
	return false


func wave_alive(wave_name := "") -> int:
	var name := String(wave_name) if String(wave_name) != "" else _current
	var n := 0
	var arr = _groups.get(name, [])
	if arr is Array:
		for e in arr:
			if e != null and is_instance_valid(e) and bool(e.get("alive")):
				n += 1
	return n


func _all_final_stages_cleared() -> bool:
	if not _final_active or _final_stage < FINAL_STAGE_PLANS.size():
		return false
	if _final_stage_enemies.size() < FINAL_STAGE_PLANS.size():
		return false
	for s in range(FINAL_STAGE_PLANS.size()):
		var arr = _final_stage_enemies[s]
		if not (arr is Array) or (arr as Array).is_empty():
			return false
		if _stage_enemies_alive(s) > 0:
			return false
	return wave_alive("final") == 0


func current_wave_clear() -> bool:
	if _current == "" or not _groups.has(_current):
		return false
	# 分片还没建完的 parking 波 / 仍有增援警车在途的 upper 波不算清场。
	if _current == "parking" and _parking_cursor < _upfront_prewarm_count():
		return false
	if _current == "upper" and not _upper_pending_plans.is_empty():
		return false
	# 分段最终波：全部 3 段都刷出且全部清空之前，绝不算清场。
	if _current == "final":
		return _all_final_stages_cleared()
	return wave_alive(_current) == 0


func current_wave_name() -> String:
	return _current


func poll_cleared_wave() -> String:
	if _current == "" or bool(_cleared.get(_current, false)):
		return ""
	if not _groups.has(_current):
		return ""
	if _current == "upper" and not _upper_pending_plans.is_empty():
		return ""
	# 分段最终波：全部 3 段刷出并全灭之前，绝不允许清场推进 ascent。
	if _current == "final" and not _all_final_stages_cleared():
		return ""
	if wave_alive(_current) > 0:
		return ""
	_cleared[_current] = true
	return _current


func get_wave_enemies() -> Array:
	var arr = _groups.get(_current, [])
	return arr.duplicate() if arr is Array else []


func get_all_wave_enemies() -> Array:
	var out: Array = []
	for name in _groups:
		var arr = _groups[name]
		if arr is Array:
			out.append_array(arr)
	return out


func kill_all() -> void:
	print("[waves][debug] kill_all begin current=%s groups=%s" % [_current, str(_groups.keys())])
	_upper_pending_plans.clear()
	_upper_next_timer = 0.0
	_killing_all = true
	for name in _groups.keys():
		var arr = _groups[name]
		if not (arr is Array):
			continue
		for e in arr:
			if e == null or not is_instance_valid(e):
				continue
			if not bool(e.get("alive")):
				continue
			if e.has_method("die"):
				e.die()
			if bool(e.get("alive")):
				e.set("alive", false)
				e.visible = false
	_killing_all = false
	_just_cleared = ""
	print("[waves][debug] kill_all done current=%s" % _current)


# ================================================================== shard phase
func phase_visible(enemy) -> bool:
	if enemy == null or not is_instance_valid(enemy):
		return false
	if enemy.has_meta(&"deck"):
		return false
	if _level == null:
		return false
	var cam = _level.get("cam")
	if cam == null or cam.get("camera") == null:
		return false
	var camera: Camera3D = cam.get("camera")
	for offset in [Vector3(0.0, 0.45, 0.0), Vector3(0.0, 1.6, 0.0),
			Vector3(-0.75, 0.35, 0.0), Vector3(0.75, 0.35, 0.0)]:
		var sample: Vector3 = enemy.center() + offset
		if camera.is_position_in_frustum(sample) \
				and _melee_clear(camera.global_position, sample):
			return true
	return false


func choose_phase_point(enemy) -> int:
	if enemy == null or not is_instance_valid(enemy):
		return -1
	if enemy.has_meta(&"deck"):
		return -1
	if _level == null or _player == null or _player.rig == null:
		return -1
	var nav = _level.get("nav")
	var geo = _level.get("geometry")
	if nav == null or geo == null or not nav.has_method("can_stand") \
			or not geo.has_method("segment_clear"):
		return -1
	var anchors = _arena.get("anchors", [])
	if not (anchors is Array) or anchors.is_empty():
		return -1
	var choices: Array[int] = []
	var close: Vector3 = _player.rig.global_position
	var start: Vector3 = enemy.ground_position() + Vector3.UP * 2.25
	var self_anchor = enemy.get("anchor_index")
	var self_index := int(self_anchor) if self_anchor != null else -1
	for i in anchors.size():
		var at: Vector3 = anchors[i]
		var distance: float = at.distance_to(close)
		if i == self_index or distance < 4.2 or distance > 48.0:
			continue
		if not bool(nav.can_stand(at, BODY_RADIUS)):
			continue
		if not bool(geo.segment_clear(start, at + Vector3.UP * 2.25, 0.85)):
			continue
		var occupied := false
		for other in _all_enemies():
			if other == enemy or other == null or not is_instance_valid(other):
				continue
			if not bool(other.get("alive")):
				continue
			var oa = other.get("anchor_index")
			var od = other.get("_destination")
			if (oa != null and int(oa) == i) or (od != null and int(od) == i):
				occupied = true
				break
		if not occupied:
			choices.append(i)
	if choices.is_empty():
		return -1
	return choices[randi() % choices.size()]


func _melee_clear(a: Vector3, b: Vector3) -> bool:
	if _level == null or not _level.has_method("melee_clear"):
		return true
	return bool(_level.melee_clear(a, b))


func _all_enemies() -> Array:
	var out: Array = []
	for name in _groups:
		var arr = _groups[name]
		if arr is Array:
			out.append_array(arr)
	return out


# ================================================================== deck clamp / carry
func _kill_fallen_enemy(e) -> void:
	if e == null or not is_instance_valid(e):
		return
	if not bool(e.get("alive")):
		return
	if e.has_meta(&"deck_blink_active"):
		e.set_meta(&"deck_blink_active", false)
	if e.has_method("die"):
		e.die()
	if bool(e.get("alive")) and e.has_method("hurt"):
		e.hurt(99999.0, Vector3.UP)
	if bool(e.get("alive")):
		e.set("alive", false)
		if e is Node3D:
			(e as Node3D).visible = false
		if _level != null and _level.has_method("on_enemy_died"):
			_level.on_enemy_died(e)


func _check_fallen_enemies() -> void:
	var seen := {}
	var lists: Array = [_enemies_array()]
	for gname in _groups:
		var garr = _groups[gname]
		if garr is Array:
			lists.append(garr)
	for arr in lists:
		for e in arr:
			if e == null or not is_instance_valid(e):
				continue
			var eid: int = e.get_instance_id()
			if seen.has(eid):
				continue
			seen[eid] = true
			if not bool(e.get("alive")):
				continue
			if e is Node and (e as Node).process_mode == Node.PROCESS_MODE_DISABLED:
				continue
			if e is Node3D and not (e as Node3D).visible:
				continue
			var rig = e.get("rig")
			var pos: Vector3
			if rig != null and is_instance_valid(rig) and rig is Node3D:
				pos = (rig as Node3D).global_position
			elif e is Node3D:
				pos = (e as Node3D).global_position
			else:
				continue
			var y_m: float = pos.y / U
			# Absolute abyss / river floor: all roofs (>=70m) and traffic (>=50m) are far above 35m.
			if y_m < 35.0:
				_kill_fallen_enemy(e)
				continue
			if e.has_meta(&"deck"):
				var car = e.get_meta(&"deck")
				var blinking: bool = e.has_meta(&"deck_blink_active") and bool(e.get_meta(&"deck_blink_active"))
				if car == null or not is_instance_valid(car) or (car is Node3D and not (car as Node3D).visible):
					if not blinking or y_m < 45.0:
						_kill_fallen_enemy(e)
					continue
				var car_xf: Transform3D = car.curr_transform if "curr_transform" in car else (car as Node3D).global_transform
				var car_y_m: float = car_xf.origin.y / U
				var drop_lim := 10.0 if blinking else 4.5
				if y_m < car_y_m - drop_lim:
					_kill_fallen_enemy(e)
					continue
				if not blinking and e.has_meta(&"deck_half"):
					var half = e.get_meta(&"deck_half")
					if half is Vector2 and half.x > 0.01 and half.y > 0.01:
						var l: Vector3 = car_xf.affine_inverse() * pos
						var pad := 2.5 * U
						if (absf(l.x) > half.x + pad or absf(l.z) > half.y + pad) and l.y < -1.5 * U:
							_kill_fallen_enemy(e)
							continue
			else:
				# Rooftop wave enemy (roof_a / parking / roof_c, all decks >= 70m): fell off building.
				if y_m < 48.0:
					_kill_fallen_enemy(e)


func clamp_enemy(e) -> bool:
	if e == null or not is_instance_valid(e):
		return false
	if not e.has_meta(&"deck"):
		return false
	if e.has_meta(&"deck_blink_active") and bool(e.get_meta(&"deck_blink_active")):
		return false
	var car = e.get_meta(&"deck")
	if car == null or not is_instance_valid(car):
		return false
	var rig = e.get("rig")
	if rig == null or not is_instance_valid(rig):
		return false
	if not e.has_meta(&"deck_half"):
		return false
	var half = e.get_meta(&"deck_half")
	if not (half is Vector2) or half.x <= 0.01 or half.y <= 0.01:
		return false
	var car_xf: Transform3D = car.curr_transform if "curr_transform" in car else car.global_transform
	var margin := float(e.get_meta(&"deck_margin")) if e.has_meta(&"deck_margin") else 0.35 * U
	var inv: Transform3D = car_xf.affine_inverse()
	var l: Vector3 = inv * rig.global_position
	# If the enemy has genuinely dropped below the deck (or been knocked off & falling), kill cleanly instead of teleporting back up.
	if l.y < -3.5 * U or ((absf(l.x) > half.x + 2.5 * U or absf(l.z) > half.y + 2.5 * U) and l.y < -1.2 * U):
		_kill_fallen_enemy(e)
		return true
	l.x = clampf(l.x, -half.x + margin, half.x - margin)
	l.z = clampf(l.z, -half.y + margin, half.y - margin)
	l.y = 0.0
	rig.global_position = car_xf * l
	return true


func carry(dt: float) -> void:
	if dt <= 0.0 or _level == null:
		return
	_ensure_refs()
	_maybe_auto_prewarm()
	_pump_prewarm(dt)
	_tick_level_state()
	if String(_level.get("state")) == "dead" or (_player != null and is_instance_valid(_player) and "alive" in _player and not bool(_player.get("alive"))):
		_carried_car = null
		_sync_ride_platforms()
		_carry_deck_enemies()
		return
	_tick_phase()
	_tick_river_wave(dt)
	_tick_river_gate()
	_tick_upper_reinforcements(dt)
	_tick_upper_gate()
	_sync_ride_platforms()
	_carry_player(dt)
	_carry_deck_enemies()
	_check_fallen_enemies()
	_tick_final_wave(dt)


func _tick_river_gate() -> void:
	if _level == null or String(_level.get("phase")) != "river_wave":
		return
	if not _groups.has("river") or wave_alive("river") > 0:
		return
	if not _in_upper_city():
		return
	print("[waves][debug] river gate open z=%.1fm -> upper_waves" % _upper_z_m())
	_level.call("set_phase", "upper_waves", true)


func _tick_upper_reinforcements(dt: float) -> void:
	if _upper_pending_plans.is_empty() or _level == null:
		return
	if String(_level.get("phase")) != "upper_waves":
		return
	_upper_next_timer -= dt
	if _upper_next_timer > 0.0:
		return
	var plan := String(_upper_pending_plans.pop_front())
	_upper_next_timer = UPPER_CAR_INTERVAL_S if not _upper_pending_plans.is_empty() else 0.0
	var group: Array = _groups.get("upper", [])
	# If this reinforcement batch was previously spawned and staged/hidden on respawn, re-activate it cleanly!
	if _upper_batches.has(plan):
		var rec: Dictionary = _upper_batches[plan]
		var car = rec.get("car")
		var traffic = _get_traffic()
		if car != null and is_instance_valid(car):
			car.visible = true
			car.process_mode = Node.PROCESS_MODE_INHERIT
			if traffic != null and traffic.has_method("redeploy_escort_behind_player"):
				traffic.redeploy_escort_behind_player(car)
		var batch_arr: Array = rec.get("enemies", [])
		for e in batch_arr:
			if e == null or not is_instance_valid(e):
				continue
			_restore_home_deck(e)
			e.visible = true
			e.process_mode = Node.PROCESS_MODE_INHERIT
			if e.has_method("respawn"):
				e.respawn()
			if e.has_meta(&"spawn_local"):
				e.position = e.get_meta(&"spawn_local")
			var rig = e.get("rig")
			if rig != null and is_instance_valid(rig):
				rig.position = Vector3.ZERO
				rig.visible = true
				e.spawn_rig_xf = rig.transform
			e.spawn_xf = e.global_transform
			_append_enemy(e, String(e.get("kind")) == "archer")
			if not group.has(e):
				group.append(e)
		_groups["upper"] = group
		print("[waves] upper reinforcement '%s' re-deployed after respawn (%d remaining)" % [plan, _upper_pending_plans.size()])
		return
	var car_new = _claim_car(plan)
	if car_new == null:
		return
	var batch_enemies: Array = []
	for e in _layout_upper(car_new):
		_add(group, e)
		_add(batch_enemies, e)
	_upper_batches[plan] = {"car": car_new, "enemies": batch_enemies}
	_groups["upper"] = group
	print("[waves] upper reinforcement '%s' arrived (%d remaining)" % [plan, _upper_pending_plans.size()])


func _maybe_auto_prewarm() -> void:
	## level-fix 也会显式调用 prewarm_parking()；这里兜底：只要还在 A 顶且
	## 尚未 prewarm，就在第一帧把 B 坪 9 个敌人建好（隐藏/停 process）。
	if _prewarm_auto_done or _level == null or _arena.is_empty():
		return
	if String(_level.get("phase")) != "roof_a":
		_prewarm_auto_done = true
		return
	_prewarm_auto_done = true
	prewarm_parking()


func _tick_level_state() -> void:
	var st := String(_level.get("state"))
	if st == "intro" and _last_state != "intro":
		after_respawn()
	_last_state = st


func _tick_phase() -> void:
	var phase := String(_level.get("phase"))
	if phase != _last_phase:
		_last_phase = phase
		_on_phase_changed(phase)
	# traffic 可能还没就绪/escort 还没生成：每帧重试，spawn_* 自身幂等。
	match phase:
		"parking":
			if not _groups.has("parking"):
				spawn_parking_wave()
		"river_wave":
			if not _groups.has("river") and not _river_timer_active and not bool(_cleared.get("river", false)):
				begin_river_encounter()
		"upper_waves":
			if not _groups.has("upper"):
				spawn_upper_waves()
		"target_appears":
			_ensure_target_car()
		"ascent":
			_begin_ascent()


func _tick_upper_gate() -> void:
	if String(_level.get("phase")) != "upper_waves":
		return
	if not _upper_pending_plans.is_empty():
		return
	if not _groups.has("upper") or wave_alive("upper") > 0:
		return
	if not _in_upper_city():
		return
	print("[waves][debug] upper gate open z=%.1fm -> target_appears" % _upper_z_m())
	_ensure_target_car()
	_level.call("set_phase", "target_appears", true)


func clear_previous_waves(keep_waves: Array = []) -> void:
	var enemies_arr := _enemies_array()
	var archers_arr := _archers_array()
	var cleared_any := false
	for name in _groups.keys():
		if keep_waves.has(name):
			continue
		var arr = _groups[name]
		if arr is Array:
			for e in arr:
				if e == null or not is_instance_valid(e):
					continue
				enemies_arr.erase(e)
				archers_arr.erase(e)
				e.set("alive", false)
				if e is Node3D:
					(e as Node3D).visible = false
				if e is Node:
					(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
				if e.get("rig") != null and is_instance_valid(e.get("rig")):
					var r = e.get("rig")
					if r.has_method("cancel_strike"):
						r.cancel_strike()
				if e.get("beam") != null and is_instance_valid(e.get("beam")):
					e.get("beam").visible = false
				cleared_any = true
		_cleared[name] = true
		if _current == name:
			_current = ""
	if not keep_waves.has("river"):
		_river_timer_active = false
		_river_delay_t = 0.0
	if cleared_any and _level != null and _level.has_method("_sync_enemy_counts"):
		_level.call("_sync_enemy_counts")


func _on_phase_changed(phase: String) -> void:
	match phase:
		"parking":
			spawn_parking_wave()
		"roof_c":
			clear_previous_waves([])
		"river_wave":
			clear_previous_waves(["river"])
			if not _groups.has("river") and not _river_timer_active and not bool(_cleared.get("river", false)):
				begin_river_encounter()
		"upper_waves":
			clear_previous_waves(["upper"])
			spawn_upper_waves()
		"target_appears":
			clear_previous_waves(["final"])
			if not _groups.has("final"):
				_final_active = false
				_final_stage = 0
				_final_delay_t = 0.0
				_final_stage_cars.clear()
				_final_stage_enemies.clear()
			_ensure_target_car()
		"ascent", "finish":
			clear_previous_waves([])
			if phase == "ascent":
				_begin_ascent()


func _maybe_spawn_final() -> void:
	# 兼容旧调用名：现在统一走分段状态机。
	_tick_final_wave(0.0)

func _ensure_target_car() -> void:
	var traffic = _get_traffic()
	if traffic == null or not traffic.has_method("spawn_target_car"):
		return
	if traffic.has_method("get_target_car"):
		var existing = traffic.get_target_car()
		if existing != null and is_instance_valid(existing):
			return
	if not _in_upper_city() and not _debug_force():
		print("[waves][debug] target car gated z=%.1fm (<3000)" % _upper_z_m())
		return
	var force := _debug_force()
	var car = traffic.spawn_target_car(force)
	if force and not _is_autotest() and car != null and is_instance_valid(car):
		_debug_place_on_target(car)


func _debug_place_on_target(target) -> void:
	if target == null or not is_instance_valid(target) or _player == null or _player.rig == null:
		return
	var xf: Transform3D = target.deck_transform() if target.has_method("deck_transform") else target.global_transform
	var pos: Vector3 = xf.origin + Vector3.UP * 0.08 * U
	_player.rig.global_position = pos
	_player.rig.ground_height = xf.origin.y
	_player.rig.vertical_velocity = 0.0
	_player.rig.jump_state = "GROUND"
	_player.invuln = maxf(_player.invuln, 0.35)
	print("[waves][debug] debug place player on target %s pos=%s" % [str(target.name), str(pos)])


func _begin_ascent() -> void:
	var traffic = _get_traffic()
	if traffic != null and traffic.has_method("begin_target_ascent"):
		traffic.begin_target_ascent()


# ================================================================== wave clear hooks
## level-core 的 on_enemy_died() 转发到这里；只记录“本波刚清”一次。
func on_enemy_died(_enemy) -> void:
	_just_cleared = poll_cleared_wave()


## level-core 在 on_enemy_died() 里紧接着调用；返回要切换到的下一个 phase，
## 空字符串表示不切阶段（parking 清完由玩家走到连廊触发 roof_c）。
func next_phase() -> String:
	var name := _just_cleared
	_just_cleared = ""
	if _killing_all:
		print("[waves][debug] next_phase suppressed during kill_all (cleared=%s)" % name)
		return ""
	match name:
		"river":
			if not _in_upper_city() and not _debug_force():
				print("[waves][debug] river cleared at z=%.1fm; stay river_wave until z>3000" % _upper_z_m())
				return ""
			return "upper_waves"
		"upper":
			if not _in_upper_city() and not _debug_force():
				print("[waves][debug] upper cleared at z=%.1fm; stay upper_waves until z>3000" % _upper_z_m())
				return ""
			_ensure_target_car()
			return "target_appears"
		"final":
			_begin_ascent()
			return "ascent"
	return ""


func on_target_car_ready() -> void:
	_ensure_target_car()


func _sync_ride_platforms() -> void:
	if _arena.is_empty():
		return
	if not _platforms_captured:
		_capture_static_platforms()
	var ride: Array = []
	var traffic = _get_traffic()
	if traffic != null and traffic.has_method("get_ride_platforms"):
		var plats = traffic.get_ride_platforms()
		if plats is Array:
			ride = plats
	_ride_platforms = ride
	_merged_platforms.clear()
	_merged_platforms.append_array(_static_platforms)
	_merged_platforms.append_array(ride)
	_arena["platforms"] = _merged_platforms
	_sync_building_boxes()


func _sync_building_boxes() -> void:
	if _arena.is_empty() or _player == null or _player.rig == null:
		return
	var ppos: Vector3 = _player.rig.position
	# Start buildings in A/B/C already have route/cover geometry; only query city towers once past A/B/C or outside route.
	if ppos.z < 1990.0 * U:
		if not _building_boxes.is_empty():
			_building_boxes.clear()
			_arena["building_boxes"] = _building_boxes
		return
	if not _building_boxes.is_empty() and ppos.distance_squared_to(_building_box_pos) < (10.0 * U) * (10.0 * U):
		return
	_building_box_pos = ppos
	var city = _level.modules.get("city") if (_level != null and _level.get("modules") is Dictionary) else null
	if city != null and is_instance_valid(city) and city.has_method("get_building_boxes_near"):
		_building_boxes = city.get_building_boxes_near(ppos, 100.0)
	else:
		var boxes_m := Lots.get_building_boxes_near_m(ppos / U, 100.0, 1)
		var scaled: Array = []
		for b in boxes_m:
			scaled.append({
				"cx": float(b["cx"]) * U, "cz": float(b["cz"]) * U,
				"hx": float(b["hx"]) * U, "hz": float(b["hz"]) * U,
				"y0": float(b["y0"]) * U, "y1": float(b["y1"]) * U,
			})
		_building_boxes = scaled
	_arena["building_boxes"] = _building_boxes


func _capture_static_platforms() -> void:
	_static_platforms.clear()
	var plats = _arena.get("platforms", [])
	if plats is Array:
		for p in plats:
			if p is Dictionary and not p.has("car"):
				_static_platforms.append(p)
	_platforms_captured = true


func _carry_player(_dt: float) -> void:
	var player = _player
	if player == null or not is_instance_valid(player):
		return
	if player.rig == null or not player.alive:
		_carried_car = null
		return
	var car = player.get("riding_car") if "riding_car" in player else null
	if car == null or not is_instance_valid(car):
		_carried_car = null
		return
	_carried_car = car
	_carried_local = car.curr_transform.affine_inverse() * player.rig.global_position

func _ride_car_at(pos: Vector3):
	var traffic = _get_traffic()
	if traffic != null and traffic.has_method("get_ride_car_for_position"):
		var car = traffic.get_ride_car_for_position(pos)
		if car != null and is_instance_valid(car):
			return car
	for pl in _ride_platforms:
		if not (pl is Dictionary):
			continue
		var car = pl.get("car")
		if car == null or not is_instance_valid(car):
			continue
		if car.has_method("contains_point") and bool(car.contains_point(pos, 0.5)):
			return car
	return null


func _carry_deck_enemies() -> void:
	for name in _groups:
		var arr = _groups[name]
		if not (arr is Array):
			continue
		for e in arr:
			if e == null or not is_instance_valid(e):
				continue
			if not e.has_meta(&"deck"):
				continue
			var car = e.get_meta(&"deck")
			if car == null or not is_instance_valid(car):
				continue
			# 正常路径：敌人是 traffic_car 的子节点，已被父节点带着走。
			if e.get_parent() == car:
				continue
			var prev: Transform3D = car.prev_transform
			var curr: Transform3D = car.curr_transform
			if prev.is_equal_approx(curr):
				continue
			var local: Vector3 = prev.affine_inverse() * e.global_position
			e.global_position = curr * local


# ================================================================== respawn
func after_respawn() -> void:
	# 下一次 carry 重新判定 phase（spawn_* 幂等）。
	_last_phase = ""
	_river_timer_active = false
	_river_delay_t = 0.0
	# super.start_level() 已经 respawn 了 enemies 里的所有节点；把已清波次重新压掉，
	# 并复苏当前未清波次，让重新靠拢的警车带完整波次进来。
	var level_cp := String(_level.get("checkpoint_phase")) if _level != null else ""
	var active_wave := _current
	match level_cp:
		"roof_a":
			if not bool(_cleared.get("parking", false)):
				_reset_parking_wave_for_respawn()
				if active_wave == "parking":
					active_wave = ""
		"river_wave":
			if not bool(_cleared.get("river", false)):
				active_wave = ""
				begin_river_encounter()
			else:
				active_wave = "river"
		"upper_waves":
			active_wave = "upper"
			# Reset reinforcement batches (upper_b, etc.) so they arrive staggered again instead of all at once!
			if not bool(_cleared.get("upper", false)) and not _is_autotest():
				_upper_pending_plans = UPPER_CAR_PLANS.slice(1)
				_upper_next_timer = UPPER_CAR_INTERVAL_S
				var upper_grp = _groups.get("upper", [])
				for p_idx in range(1, UPPER_CAR_PLANS.size()):
					var rplan := String(UPPER_CAR_PLANS[p_idx])
					if not _upper_batches.has(rplan):
						continue
					var rec: Dictionary = _upper_batches[rplan]
					var rcar = rec.get("car")
					if rcar != null and is_instance_valid(rcar):
						rcar.visible = false
						rcar.process_mode = Node.PROCESS_MODE_DISABLED
					for re in rec.get("enemies", []):
						if re == null or not is_instance_valid(re):
							continue
						re.set("alive", false)
						re.visible = false
						re.process_mode = Node.PROCESS_MODE_DISABLED
						_remove_enemy(re)
						if upper_grp is Array:
							upper_grp.erase(re)
				if upper_grp is Array:
					_groups["upper"] = upper_grp
		"target_appears":
			var boarded := false
			if _level != null and _level.has_method("is_target_boarded_checkpoint"):
				boarded = bool(_level.call("is_target_boarded_checkpoint"))
			if boarded:
				# Direct target-car respawn: wipe every previous final-wave car/enemy and restart
				# the EXACT same 10s-delay + 3-stage encounter as the first boarding. Never
				# revive the previous wave in place.
				active_wave = ""
				begin_final_encounter()
			else:
				# 玩家还没登上目标车：清掉残留最终波状态，等他跳上目标车再重开。
				_final_active = false
				_final_stage = 0
				_final_delay_t = 0.0
				_wipe_final_wave()
				active_wave = ""
	for name in _groups.keys():
		var is_cleared: bool = bool(_cleared.get(name, false))
		var arr = _groups.get(name, [])
		if not (arr is Array):
			continue
		if is_cleared:
			for e in arr:
				if e == null or not is_instance_valid(e):
					continue
				e.set("alive", false)
				e.visible = false
				if e.has_method("finish_death"):
					e.finish_death(1.0)
			continue
		if name == active_wave:
			var restored_cars := {}
			var traffic = _get_traffic()
			for e in arr:
				if e == null or not is_instance_valid(e):
					continue
				_restore_home_deck(e)
				var hcar = e.get_meta(&"deck") if e.has_meta(&"deck") else null
				if hcar != null and is_instance_valid(hcar):
					var hid: int = hcar.get_instance_id()
					if not restored_cars.has(hid):
						restored_cars[hid] = true
						var retired: bool = (hcar.has_meta("retired_escort") and bool(hcar.get_meta("retired_escort"))) \
							or (hcar.has_meta("retiring_escort") and bool(hcar.get_meta("retiring_escort")))
						if retired or not hcar.visible:
							hcar.visible = true
							hcar.process_mode = Node.PROCESS_MODE_INHERIT
							if traffic != null and traffic.has_method("redeploy_escort_behind_player"):
								traffic.redeploy_escort_behind_player(hcar)
				if e.has_method("respawn"):
					e.respawn()
				if e.has_meta(&"spawn_local"):
					e.position = e.get_meta(&"spawn_local")
				var rig = e.get("rig")
				if rig != null and is_instance_valid(rig):
					rig.position = Vector3.ZERO
					rig.visible = true
					e.spawn_rig_xf = rig.transform
				e.spawn_xf = e.global_transform
	# 其余未清车顶敌人回局部 spawn（车辆可能已移动）。
	for name in _groups:
		if bool(_cleared.get(name, false)) or name == active_wave:
			continue
		var arr = _groups[name]
		if not (arr is Array):
			continue
		for e in arr:
			if e == null or not is_instance_valid(e):
				continue
			if not e.has_meta(&"deck"):
				continue
			_restore_home_deck(e)
			var car = e.get_meta(&"deck")
			if car == null or not is_instance_valid(car):
				continue
			if e.has_meta(&"spawn_local"):
				e.position = e.get_meta(&"spawn_local")
			var rig = e.get("rig")
			if rig != null and is_instance_valid(rig):
				rig.position = Vector3.ZERO
				e.spawn_rig_xf = rig.transform
			e.spawn_xf = e.global_transform
	if _level != null:
		_last_state = String(_level.get("state"))


func _restore_home_deck(e) -> void:
	if e == null or not is_instance_valid(e):
		return
	e.set_meta(&"deck_blink_active", false)
	if not e.has_meta(&"home_deck"):
		return
	var home_car = e.get_meta(&"home_deck")
	if home_car == null or not is_instance_valid(home_car):
		return
	if e.get_parent() != home_car:
		if e.get_parent() != null:
			e.get_parent().remove_child(e)
		home_car.add_child(e)
	var half: Vector2 = e.get_meta(&"home_deck_half") if e.has_meta(&"home_deck_half") else Vector2(3.5, 8.0) * U
	var margin := float(e.get_meta(&"home_deck_margin")) if e.has_meta(&"home_deck_margin") else 1.1 * U
	e.set_meta(&"deck", home_car)
	e.set_meta(&"deck_half", half)
	e.set_meta(&"deck_margin", margin)
	if String(e.get("kind")) == "duelist" and e.get("rig") != null:
		var floor := _deck_floor(home_car)
		var move := _deck_move(home_car, half, margin)
		e.rig.ground_sampler = floor
		e.rig.attack_ground_move = move
		e.sequence.patrol.ground_move = move


# ================================================================== B parking spawns
func _parking_anchors() -> Array:
	var out: Array = []
	for p in PARKING_ANCHORS_M:
		out.append(p * U)
	return out


func _nearest_anchor(pos_m: Vector3) -> int:
	var best := 0
	var best_d := INF
	var anchors = _arena.get("anchors", [])
	if not (anchors is Array):
		return 0
	for i in anchors.size():
		var d: float = (anchors[i] - pos_m * U).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


func _yaw_face(from_m: Vector3, to_m: Vector3) -> float:
	var d := to_m - from_m
	return atan2(d.x, d.z)


func _spawn_arc_static(pos_m: Vector3, yaw: float):
	var e = ArcMob.new()
	_level.add_child(e)
	e.set("level", _level)
	e.global_position = pos_m * U
	if e.rig != null:
		e.rig.rotation.y = yaw
	e.use_ground_routes(Callable(_level, "sentinel_ground_move"),
		Callable(_level, "sentinel_support_floor"),
		Callable(_level, "sentinel_waypoint"))
	e.spawn_xf = e.global_transform
	if e.rig != null:
		e.spawn_rig_xf = e.rig.transform
	_append_enemy(e)
	return e


func _spawn_phantom_static(pos_m: Vector3, anchor_index: int):
	var e = ShardMob.new()
	e.set("level", _level)
	e.set("anchor_index", anchor_index)
	_level.add_child(e)
	e.global_position = pos_m * U
	e.spawn_xf = e.global_transform
	if e.rig != null:
		e.spawn_rig_xf = e.rig.transform
	_append_enemy(e)
	return e


# ================================================================== car spawns
func _layout_river(car) -> Array:
	var half := _car_half(car)
	var hm := _car_half_m(car)
	var group: Array = []
	var wheel_z := -hm.y * 0.38
	var duel_z := hm.y * 0.34
	_add(group, _spawn_wheel_deck(car, half, Vector3(-hm.x * 0.58, 0.0, wheel_z), 0.0))
	_add(group, _spawn_wheel_deck(car, half, Vector3(hm.x * 0.58, 0.0, wheel_z), 0.0))
	_add(group, _spawn_duelist_deck(car, half, Vector3(0.0, 0.0, duel_z), 0.0))
	return group


func _layout_upper(car) -> Array:
	var half := _car_half(car)
	var hm := _car_half_m(car)
	var group: Array = []
	# 1 sentinel 后、wheel 中、1 刀客前；按实际甲板（警车会被 traffic 放大 1.35×）铺。
	_add(group, _spawn_arc_deck(car, half, Vector3(0.0, 0.0, -hm.y * 0.35), PI))
	_add(group, _spawn_wheel_deck(car, half, Vector3(hm.x * 0.55, 0.0, hm.y * 0.10), 0.0))
	_add(group, _spawn_duelist_deck(car, half, Vector3(-hm.x * 0.40, 0.0, hm.y * 0.52), 0.0))
	return group


## 最终波第 1/3 段：严格 2 名 Wheel Sentry，不含 arc/sentinel。
func _layout_2wheels(car) -> Array:
	var half := _car_half(car)
	var hm := _car_half_m(car)
	var group: Array = []
	_add(group, _spawn_wheel_deck(car, half, Vector3(-hm.x * 0.58, 0.0, -hm.y * 0.24), 0.0))
	_add(group, _spawn_wheel_deck(car, half, Vector3(hm.x * 0.58, 0.0, -hm.y * 0.24), 0.0))
	print("[waves][debug] _layout_2wheels n=%d" % group.size())
	return group


## 最终波第 2 段：恰好 1 名 Duelist，居中站在车顶甲板。
func _layout_duelist(car) -> Array:
	var half := _car_half(car)
	var group: Array = []
	_add(group, _spawn_duelist_deck(car, half, Vector3.ZERO, 0.0))
	print("[waves][debug] _layout_duelist n=%d" % group.size())
	return group


func _layout_2wheel_1arc(car) -> Array:
	var half := _car_half(car)
	var hm := _car_half_m(car)
	var kind := String(car.get("vehicle_kind"))
	print("[waves][debug] _layout_2wheel_1arc begin car=%s kind=%s half=%s half_m=%s" % [
		str(car.name) if car is Node else str(car), kind, str(half), str(hm)])
	var group: Array = []
	_add(group, _spawn_wheel_deck(car, half, Vector3(-hm.x * 0.58, 0.0, -hm.y * 0.28), 0.0))
	_add(group, _spawn_wheel_deck(car, half, Vector3(hm.x * 0.58, 0.0, -hm.y * 0.28), 0.0))
	_add(group, _spawn_arc_deck(car, half, Vector3(0.0, 0.0, hm.y * 0.52), PI))
	print("[waves][debug] _layout_2wheel_1arc done n=%d" % group.size())
	return group


func _layout_2duelists(car) -> Array:
	var half := _car_half(car)
	var hm := _car_half_m(car)
	var kind := String(car.get("vehicle_kind"))
	print("[waves][debug] _layout_2duelists(1-duelist) begin car=%s kind=%s half=%s half_m=%s" % [
		str(car.name) if car is Node else str(car), kind, str(half), str(hm)])
	var group: Array = []
	# 目标车最终波次仅保留 1 名刀客，居中站在车顶甲板
	_add(group, _spawn_duelist_deck(car, half, Vector3.ZERO, 0.0))
	print("[waves][debug] _layout_2duelists(1-duelist) done n=%d" % group.size())
	return group


func _spawn_arc_deck(car, half: Vector2, local_m: Vector3, yaw: float):
	var e = _take_pool("arc")
	if e == null:
		e = ArcMob.new()
		car.add_child(e)
		e.set("level", _level)
	else:
		if e.get_parent() != null:
			e.reparent(car, false)
		else:
			car.add_child(e)
		_restore_unit_render_visible(e)
		e.process_mode = Node.PROCESS_MODE_INHERIT
	var deck_margin := 1.1 * U
	e.set_meta(&"deck", car)
	e.set_meta(&"deck_half", half)
	e.set_meta(&"deck_margin", deck_margin)
	e.set(&"alive", true)
	e.set("_wp_valid", false)
	e.set("_fall_speed", 0.0)
	var max_x := maxf(0.0, half.x / U - 1.1)
	var max_z := maxf(0.0, half.y / U - 1.1)
	var clamped_m := Vector3(clampf(local_m.x, -max_x, max_x), 0.0, clampf(local_m.z, -max_z, max_z))
	if e.rig != null:
		e.rig.position = Vector3.ZERO
		e.rig.rotation = Vector3(0.0, yaw, 0.0)
	e.position = clamped_m * U
	e.use_ground_routes(_deck_move(car, half, deck_margin), _deck_floor(car),
		Callable(self, "_waypoint"))
	e.spawn_xf = e.global_transform
	if e.rig != null:
		e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"spawn_local", e.position)
	if e.rig != null and not e.has_meta(&"death_template"):
		var t_a := DeathFracture.prepare(e, e.rig)
		_prime_death_field(t_a, 1)
	_optimize_enemy_node(e)
	_warm_body_vision(e)
	_append_enemy(e)
	return e


func _spawn_wheel_deck(car, half: Vector2, local_m: Vector3, yaw: float):
	var e = _take_pool("wheel")
	if e == null:
		e = WheelMob.new()
		car.add_child(e)
		e.set("level", _level)
		e.setup_sentry(yaw, 0.95)
	else:
		if e.get_parent() != null:
			e.reparent(car, false)
		else:
			car.add_child(e)
		e.set("alive", true)
		if "max_hp" in e and "hp" in e:
			e.hp = e.max_hp
		_restore_unit_render_visible(e)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		if e.rig != null:
			e.rig.rotation.y = yaw
	e.position = local_m * U
	e.set_meta(&"deck", car)
	e.set_meta(&"deck_half", half)
	e.set_meta(&"deck_margin", 1.3 * U)
	e._ground_roll = _deck_move(car, half, 1.3 * U)
	e.rig.support_ground = _deck_floor(car)
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"spawn_local", e.position)
	if e.rig != null and not e.has_meta(&"death_template"):
		var t_w2 := DeathFracture.prepare(e, e.rig)
		_prime_death_field(t_w2, 2)
	_optimize_enemy_node(e)
	_warm_body_vision(e)
	_append_enemy(e, true)
	return e


func _spawn_duelist_deck(car, half: Vector2, local_m: Vector3, yaw: float, health := 1.0):
	var p = _player
	if p == null:
		p = _level.get("player") if _level != null else null
	if p == null:
		return null
	var e = _take_pool("duelist")
	if e == null:
		e = DuelistMob.new()
		car.add_child(e)
		e.set("level", _level)
		e.setup_duelist(p, [], AABB(), Vector3.INF, health)
	else:
		if e.get_parent() != null:
			e.reparent(car, false)
		else:
			car.add_child(e)
		e.set("alive", true)
		_restore_unit_render_visible(e)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		if "hp" in e:
			e.hp = health
		if "max_hp" in e:
			e.max_hp = health
		if "player" in e:
			e.player = p
	e.rig.position = Vector3.ZERO
	e.position = local_m * U
	e.rig.rotation.y = yaw
	e.set_meta(&"deck", car)
	e.set_meta(&"deck_half", half)
	e.set_meta(&"deck_margin", 1.1 * U)
	e.set_meta(&"home_deck", car)
	e.set_meta(&"home_deck_half", half)
	e.set_meta(&"home_deck_margin", 1.1 * U)
	var floor := _deck_floor(car)
	var move := _deck_move(car, half, 1.1 * U)
	e.rig.ground_sampler = floor
	e.rig.attack_ground_move = move
	e.rig.stair_lane = Callable()
	e.rig.ground_support_normal = Callable()
	e.sequence.can_strike_from = Callable()
	e.sequence.patrol.route_point = Callable()
	e.sequence.patrol.on_stairs = Callable()
	e.sequence.patrol.ground_move = move
	var center_world: Vector3 = car.global_transform * (local_m * U)
	e.sequence.center = center_world
	e._pace_center = center_world
	e.phase = e.Phase.MELEE
	e.sequence.time = e.Sequence.END
	e.sequence.patrol.begin(e.rig, 0.10)
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"spawn_local", e.position)
	if e.rig != null and not e.has_meta(&"death_template"):
		var t_a := DeathFracture.prepare(e, e.rig)
		_prime_death_field(t_a, 1)
	_optimize_enemy_node(e)
	_warm_body_vision(e)
	_append_enemy(e)
	return e


func _spawn_phantom_deck(car, half: Vector2, local_m: Vector3):
	var e = ShardMob.new()
	e.set("level", _level)
	car.add_child(e)
	e.position = local_m * U
	e.set_meta(&"deck", car)
	e.set_meta(&"deck_half", half)
	e.set_meta(&"deck_margin", 0.4 * U)
	e._phase_cd = 1.0e9
	e.spawn_xf = e.global_transform
	if e.rig != null:
		e.spawn_rig_xf = e.rig.transform
	e.set_meta(&"spawn_local", e.position)
	if e.rig != null and not e.has_meta(&"death_template"):
		var t_a := DeathFracture.prepare(e, e.rig)
		_prime_death_field(t_a, 1)
	_append_enemy(e)
	return e


# ================================================================== car helpers
func _car_half_m(car) -> Vector2:
	var hm = car.get("deck_half_m")
	if hm is Vector2 and hm.x > 0.01 and hm.y > 0.01:
		return hm
	return _car_half(car) / U


func _car_half(car) -> Vector2:
	var h = car.get("deck_half")
	if h is Vector2 and h.x > 0.01 and h.y > 0.01:
		return h
	match String(car.get("vehicle_kind")):
		"truck":
			return Vector2(3.5, 8.0) * U
		"police":
			return Vector2(3.5, 2.0) * U
		"sedan":
			return Vector2(1.5, 1.1) * U
		"luxury":
			return Vector2(2.0, 1.2) * U
	return Vector2(3.5, 2.0) * U


func _deck_floor(car) -> Callable:
	return func(at: Vector3, _ceiling: float = INF) -> float:
		var inv: Transform3D = car.global_transform.affine_inverse()
		var l: Vector3 = inv * at
		return (car.global_transform * Vector3(l.x, 0.0, l.z)).y


func _deck_move(car, half: Vector2, margin: float) -> Callable:
	return func(_from: Vector3, to: Vector3) -> Vector3:
		var inv: Transform3D = car.global_transform.affine_inverse()
		var l: Vector3 = inv * to
		l.x = clampf(l.x, -half.x + margin, half.x - margin)
		l.z = clampf(l.z, -half.y + margin, half.y - margin)
		l.y = 0.0
		return car.global_transform * l


func _waypoint(_from: Vector3, to: Vector3) -> Vector3:
	return to


# ================================================================== traffic car lookup
func _final_cars() -> Array:
	var traffic = _get_traffic()
	var force := _debug_force()
	print("[waves][debug] _final_cars traffic=%s has_final=%s force=%s z=%.1f" % [
		str(traffic), str(traffic != null and traffic.has_method("spawn_final_wave_cars")),
		str(force), _upper_z_m()])
	if traffic != null and traffic.has_method("spawn_final_wave_cars"):
		var cars = traffic.spawn_final_wave_cars(force)
		print("[waves][debug] spawn_final_wave_cars(force=%s) -> type=%s size=%s" % [
			str(force), type_string(typeof(cars)), str(cars.size() if cars is Array else -1)])
		if cars is Array and not cars.is_empty():
			for car in cars:
				print("[waves][debug]   final_cars car=%s valid=%s kind=%s plan=%s" % [
					str(car.name) if car is Node else str(car), str(is_instance_valid(car)),
					String(car.get("vehicle_kind")) if car != null else "?",
					String(car.get("enemy_plan")) if car != null else "?"])
				_mark_car(car)
			return cars
		# 有接口但返回空：通常是 target 还没出现（z<3000 门控）。绝不能退化成
		# _claim_car 去抓 escort 充数，否则会出现“target=null 但刷了 8 敌人”。
		print("[waves][debug] _final_cars ABORT: spawn_final_wave_cars empty (target=%s)" % [
			str(traffic.get_target_car()) if traffic.has_method("get_target_car") else "?"])
		return []
	var out: Array = []
	for plan in ["final_a", "final_b", "final_c"]:
		var car = _claim_car(plan)
		print("[waves][debug] fallback _claim_car(%s) -> %s" % [plan, str(car)])
		if car != null:
			out.append(car)
	print("[waves][debug] _final_cars fallback size=%d" % out.size())
	return out


func _claim_car(plan: String):
	var traffic = _get_traffic()
	if traffic == null:
		return null
	if traffic.has_method("get_wave_car"):
		var c = traffic.get_wave_car(plan)
		if c != null and is_instance_valid(c):
			_mark_car(c)
			return c
	for car in _cars_of(traffic):
		if car == null or not is_instance_valid(car):
			continue
		if car.has_meta(&"waves_claimed"):
			continue
		if (car.has_meta("retired_escort") and bool(car.get_meta("retired_escort"))) \
				or (car.has_meta("retiring_escort") and bool(car.get_meta("retiring_escort"))):
			continue
		if car is Node3D and not (car as Node3D).visible:
			continue
		if String(car.get("enemy_plan")) == plan:
			_mark_car(car)
			return car
	if traffic.has_method("spawn_escort_police"):
		var c = traffic.spawn_escort_police("police")
		if c != null and is_instance_valid(c):
			_mark_car(c)
			return c
	if traffic.has_method("get_escorts"):
		var escorts = traffic.get_escorts()
		if escorts is Array:
			for car in escorts:
				if car == null or not is_instance_valid(car):
					continue
				if car.has_meta(&"waves_claimed"):
					continue
				if (car.has_meta("retired_escort") and bool(car.get_meta("retired_escort"))) \
						or (car.has_meta("retiring_escort") and bool(car.get_meta("retiring_escort"))):
					continue
				if car is Node3D and not (car as Node3D).visible:
					continue
				if String(car.get("vehicle_kind")) == "police":
					_mark_car(car)
					return car
	if traffic.has_method("get_main_car"):
		var c = traffic.get_main_car()
		if c != null and is_instance_valid(c):
			_mark_car(c)
			return c
	return null


func _cars_of(traffic) -> Array:
	var out: Array = []
	if traffic.has_method("get_all_cars"):
		var arr = traffic.get_all_cars()
		if arr is Array:
			out = arr
	if out.is_empty() and traffic.has_method("get_ride_platforms"):
		var plats = traffic.get_ride_platforms()
		if plats is Array:
			for pl in plats:
				if pl is Dictionary and pl.get("car") != null:
					out.append(pl["car"])
	return out


func _mark_car(car) -> void:
	if car != null and is_instance_valid(car):
		car.set_meta(&"waves_claimed", true)


# ================================================================== level-core hooks (copy)
## 当前 rooftop_level.gd 已经接好的钩子（无需再改）：
##   _setup_waves() 在 _load_modules() 之后加载本模块并 setup(self)
##   step_cinematic() -> carry(real_dt)
##   _clamp_enemy() -> clamp_enemy(enemy)（模块返回 false 时也不调基类，静态敌人依赖 nav，无需 bounds clamp）
##   on_enemy_died() -> on_enemy_died(enemy) + next_phase()
##   phase_visible(enemy) -> phase_visible(enemy)
##   spawn_*_wave() 包装器 -> _record_spawn（本模块自己也 append，_record_spawn 会去重）
##
## 唯一必须修的一处（否则 shard 一进入相位就崩）：
##   rooftop_level.gd 的 choose_phase_point() 现在返回 Vector3；shard_encounter
##   期望的是 int 锚点下标（`if next >= 0` / `arena["anchors"][next]`）。改成：
##
##   func choose_phase_point(enemy) -> int:
##       var r = _wave_call("choose_phase_point", [enemy])
##       return int(r) if r != null else -1
##
## 调试（--rooftop-debug-waves）：在 start_level 末尾加
##   if "--rooftop-debug-waves" in _cmd_flags():
##       _place_at(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 75, 1844) * U), false)
##       waves.spawn_wave_for_phase("debug_parking")


func _restore_unit_render_visible(u) -> void:
	if u == null or not is_instance_valid(u):
		return
	if u.has_method("set_dormant_hidden"):
		u.call("set_dormant_hidden", false)
	if u is Node3D:
		(u as Node3D).visible = true
	var r = u.get("rig")
	if r is Node3D and is_instance_valid(r):
		(r as Node3D).visible = true
		if r.has_method("set_dormant_hidden"):
			r.call("set_dormant_hidden", false)
		var mf = r.get("field") if "field" in r else (r.get("module_field") if "module_field" in r else r.get_node_or_null("Modules"))
		if mf is Node3D and is_instance_valid(mf):
			if mf.has_method("set_dormant_hidden"):
				mf.call("set_dormant_hidden", false)
			else:
				(mf as Node3D).visible = true
				for mc in (mf as Node3D).get_children():
					if mc is Node3D and String(mc.name) != "Streaks":
						(mc as Node3D).visible = true


func _reset_parking_wave_for_respawn() -> void:
	_parking_active = false
	if _groups.has("parking"):
		var pgroup = _groups["parking"]
		if pgroup is Array:
			for e in pgroup:
				if e == null or not is_instance_valid(e):
					continue
				_remove_enemy(e)
				if e.has_method("respawn"):
					e.respawn()
				_restore_unit_render_visible(e)
				if e is Node:
					(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
				if not _prewarmed_parking.has(e):
					_prewarmed_parking.append(e)
		_groups.erase("parking")
	_cleared.erase("parking")
	if _current == "parking":
		_current = ""
	for pu in _prewarmed_parking:
		if pu == null or not is_instance_valid(pu):
			continue
		_remove_enemy(pu)
		if pu.has_method("respawn"):
			pu.respawn()
		_restore_unit_render_visible(pu)
		if pu is Node:
			(pu as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if _level != null:
		_level.set("total_enemies", 0)
		if _level.has_method("_sync_enemy_counts"):
			_level.call("_sync_enemy_counts")


func _set_unit_hidden(u, hide_it: bool) -> void:
	if u == null or not is_instance_valid(u):
		return
	if hide_it:
		if u.has_method("set_dormant_hidden"):
			u.call("set_dormant_hidden", true)
		if u is Node3D:
			(u as Node3D).visible = false
			(u as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
		var r = u.get("rig")
		if r is Node3D and is_instance_valid(r):
			(r as Node3D).visible = false
			if r.has_method("set_dormant_hidden"):
				r.call("set_dormant_hidden", true)
			var mf = r.get("field") if "field" in r else (r.get("module_field") if "module_field" in r else r.get_node_or_null("Modules"))
			if mf is Node3D and is_instance_valid(mf):
				if mf.has_method("set_dormant_hidden"):
					mf.call("set_dormant_hidden", true)
				else:
					(mf as Node3D).visible = false
					for mc in (mf as Node3D).get_children():
						if mc is Node3D:
							(mc as Node3D).visible = false
	else:
		_restore_unit_render_visible(u)


func on_phase(p: String) -> void:
	var show_prewarm := (p == "roof_a" or p == "parking")
	for pu in _prewarmed_parking:
		if is_instance_valid(pu):
			_set_unit_hidden(pu, not show_prewarm)
	if not show_prewarm and _groups.has("parking") and _current == "parking":
		for pe in _groups["parking"]:
			if is_instance_valid(pe):
				_set_unit_hidden(pe, true)
