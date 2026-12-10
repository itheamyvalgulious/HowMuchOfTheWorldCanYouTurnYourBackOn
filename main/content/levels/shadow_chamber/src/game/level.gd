extends Node3D
class_name LevelUnit
## 关卡流程 + 敌人编排 + 第三关的四面墙影子。
##
## 灯墙之厅。由折相控制器驱动开场、战斗和虚化。
## 尺度：本文件里的硬编码距离 / 速度都是**世界单位**（1 u = 0.547 m，见 src/core/units.gd）；
## 玩家可见的数值一律走 P.getm()（真实米）。

const LevelGeometry = preload("res://core/level_geometry.gd")
const ArenaKit = preload("res://src/arena/arena.gd")
const Fold = preload("res://src/game/enemy_phase_boss.gd")
const AntennaStory := preload("res://src/arena/antenna_story.gd")
const RooftopWeather := preload("res://rooftop_parkour/src/fx/fx.gd")
const WallShadow = preload("res://src/fx/wall_shadow.gd")
const StaticBatch = preload("res://core/static_batch.gd")
const Cooked = preload("res://core/cooked_assets.gd")
const NavField = preload("res://core/nav_field.gd")
const LevelDeath = preload("res://core/death_field.gd")
const ActorSep = preload("res://core/actor_separation.gd")
const MonsterAudit = preload("res://core/monster_collision_audit.gd")
const FOLD_EYE_RISE := 0.33 # Matches the duelist arena's eye-height offset in world units.

const PAL_MOB := {"tag": "mob", "accent": Color(0.30, 1.0, 0.72), "tint": Color(0.80, 0.92, 1.02),
	"metal_mix": 0.26}
const PAL_ARCHER := {"tag": "archer", "accent": Color(0.82, 0.42, 1.0), "tint": Color(1.04, 0.95, 1.10),
	"metal_mix": 0.30}
const PAL_BOSS := {"tag": "boss", "accent": Color(0.42, 0.86, 1.0), "tint": Color(0.74, 0.82, 0.96),
	"metal_mix": 0.22}

const LEVELS := [{"kind": "chamber"}]

var index := 0
var arena: Dictionary = {}
var arena_node: Node3D
## 导航元信息（core/nav_field.gd）：区域+线+障碍棱柱，纯数据/解析。
var nav: RefCounted
## 刀的解析地形（core/level_geometry.gd）：arena 元信息生成的凸体。
var geometry: RefCounted
var enemies: Array = []
var archers: Array = []
var player: PlayerUnit
var projectiles: Projectiles
var cam: GameCam
var state := "intro"           # intro / fight / clear / dead / finished
var state_t := 0.0
var shadow = null
var markers: Array = []
var total_enemies := 0
var on_level_changed: Callable = Callable()
var phase_demo := false
var antenna_variant := false
var _antenna_story: Node
var _preloaded_ready := false
var _preloaded_kind := ""
var _preloaded_arena: Dictionary = {}
var _preloaded_nav: RefCounted
var _preloaded_geometry: RefCounted
var _rooftop_weather: RooftopWeather
var _monster_audit: Dictionary = {}


static func is_countable_enemy(e) -> bool:
	if e == null or not (e is Object) or not is_instance_valid(e):
		return false
	var k: Variant = e.get("kind")
	if k != null and String(k) == "hub":
		return false
	var eid: Variant = e.get("enemy_id")
	if eid != null and String(eid) == "energy_hub":
		return false
	return true


func _count_countable_enemies() -> int:
	var n := 0
	for e in enemies:
		if is_countable_enemy(e):
			n += 1
	return n


func _take_antenna_landing() -> Dictionary:
	var parent := get_parent()
	if parent == null:
		return {}
	var landing: Dictionary = parent.get_meta(&"antenna_landing", {})
	if not landing.is_empty():
		parent.remove_meta(&"antenna_landing")
	return landing


func prepare_arena_async(loading: Node = null) -> void:
	if _can_reuse():
		return
	var target_kind := "antenna" if antenna_variant else String(LEVELS[index]["kind"])
	if is_instance_valid(loading):
		loading.call("set_stage", "正在后台构建场景、导航与碰撞", 0.69)
		await get_tree().process_frame
	var bg_out := [{}, null, null]
	var task_id := WorkerThreadPool.add_task(func() -> void:
		var built: Dictionary = ArenaKit.build(target_kind, Vector3.ZERO)
		bg_out[0] = built
		bg_out[1] = NavField.build(built, ArenaKit.nav_spec(built))
		bg_out[2] = LevelGeometry.build(built)
		var bnode: Variant = built.get("node")
		if bnode is Node3D and not (bnode as Node3D).has_meta(&"turn_already_batched"):
			var protected := {}
			if target_kind == "antenna":
				Cooked.collect_referenced_nodes(built, bnode as Node, protected)
			StaticBatch.apply(bnode as Node3D, false, protected, true)
	)
	while not WorkerThreadPool.is_task_completed(task_id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	_preloaded_kind = target_kind
	_preloaded_arena = bg_out[0]
	_preloaded_nav = bg_out[1]
	_preloaded_geometry = bg_out[2]
	_preloaded_ready = true


func start_level_async(loading: Node = null) -> void:
	if _can_reuse():
		start_level(index)
		return
	var tree := get_tree()
	index = clampi(index, 0, LEVELS.size() - 1)
	var landing := _take_antenna_landing()
	var docked_car: Node3D
	var target_kind := "antenna" if antenna_variant else String(LEVELS[index]["kind"])
	_clear_arena()
	_clear_enemies()
	if _preloaded_ready and _preloaded_kind == target_kind:
		arena = _preloaded_arena
		nav = _preloaded_nav
		geometry = _preloaded_geometry
		_preloaded_ready = false
		_preloaded_arena = {}
		_preloaded_nav = null
		_preloaded_geometry = null
	else:
		arena = ArenaKit.build(target_kind, Vector3.ZERO)
		nav = NavField.build(arena, ArenaKit.nav_spec(arena))
		geometry = LevelGeometry.build(arena)
	arena_node = arena["node"]
	add_child(arena_node)
	if antenna_variant and not bool(landing.get("car_departed", false)):
		docked_car = ArenaKit.Antenna.mount_docked_car(arena, landing)
	if tree != null:
		await tree.process_frame
	if not arena_node.has_meta(&"turn_already_batched"):
		var protected := {}
		if antenna_variant:
			Cooked.collect_referenced_nodes(arena, arena_node, protected)
		StaticBatch.apply(arena_node, false, protected)
		if tree != null:
			await tree.process_frame
	_finalize_arena_setup(false, landing)
	_spawn_enemies()
	if tree != null:
		await tree.process_frame
	await LevelDeath.install_async(self, loading)
	_finalize_level_state(false, landing, docked_car)


func setup(p_player: PlayerUnit, p_proj: Projectiles, p_cam: GameCam) -> void:
	player = p_player
	projectiles = p_proj
	cam = p_cam


func start_level(idx: int) -> void:
	index = clampi(idx, 0, LEVELS.size() - 1)
	var reuse := _can_reuse()
	var docked_car: Node3D
	var landing := _take_antenna_landing()
	if not reuse:
		_clear_arena()
		_clear_enemies()
		var target_kind := "antenna" if antenna_variant else String(LEVELS[index]["kind"])
		if _preloaded_ready and _preloaded_kind == target_kind:
			arena = _preloaded_arena
			nav = _preloaded_nav
			geometry = _preloaded_geometry
			_preloaded_ready = false
			_preloaded_arena = {}
			_preloaded_nav = null
			_preloaded_geometry = null
		else:
			arena = ArenaKit.build(target_kind, Vector3.ZERO)
			nav = NavField.build(arena, ArenaKit.nav_spec(arena))
			geometry = LevelGeometry.build(arena)
		arena_node = arena["node"]
		add_child(arena_node)
		if antenna_variant and not bool(landing.get("car_departed", false)):
			docked_car = ArenaKit.Antenna.mount_docked_car(arena, landing)
		if not arena_node.has_meta(&"turn_already_batched"):
			var protected := {}
			if antenna_variant:
				Cooked.collect_referenced_nodes(arena, arena_node, protected)
			StaticBatch.apply(arena_node, false, protected)
	_finalize_arena_setup(reuse, landing)
	if not reuse:
		_spawn_enemies()
	LevelDeath.install(self)
	_finalize_level_state(reuse, landing, docked_car)


func _finalize_arena_setup(reuse: bool, landing: Dictionary = {}) -> void:
	if not reuse:
		if shadow != null and is_instance_valid(shadow):
			shadow.queue_free()
		shadow = null
		if phase_demo and not antenna_variant:
			arena["hint"] = "注视会让 Nova-04 充能 · 在它实体化时进攻"
			var spawn: Transform3D = arena["player_spawn"]
			var boss_spawn: Transform3D = arena["spawns"][0]
			var target := boss_spawn.origin
			target.y = spawn.origin.y
			arena["player_spawn"] = spawn.looking_at(target)
	player.reset(landing.get("feet", arena["player_spawn"]))
	player.rig.arena_bounds = Vector2.ZERO
	if cam != null:
		cam.first_height_offset = FOLD_EYE_RISE if phase_demo and not antenna_variant else 0.0
		cam.snap(arena)
	if reuse:
		for e in enemies:
			e.respawn()
		if projectiles != null:
			projectiles.clear_all()


func _finalize_level_state(reuse: bool, landing: Dictionary = {}, docked_car: Node3D = null) -> void:
	total_enemies = _count_countable_enemies()
	state = "antenna_arrival" if antenna_variant else "intro"
	state_t = 0.0
	if antenna_variant:
		player.rig.follow_platform_height = false
		arena["camera_geometry"] = geometry
		if _antenna_story == null:
			_antenna_story = AntennaStory.new()
			add_child(_antenna_story)
			_antenna_story.setup(self)
		_antenna_story.reset()
		enemies[0].controller.begin_intro(true)
		for key in landing.get("look_settings", {}):
			P.set_value(key, landing.look_settings[key])
		var first := bool(landing.get("first", true))
		P.set_value("cam.mode", "first" if first else "third")
		cam.set_first_person(first)
		cam.camera.far = 20000.0
		cam.camera.near = landing.get("near", 0.06)
		cam.yaw = landing.get("yaw", player.rig.heading)
		cam.pitch = landing.get("pitch", cam.pitch)
		cam.snap(arena)
		if not landing.is_empty():
			cam.match_landing_view(landing.camera, landing.fov)
		if not reuse:
			_rooftop_weather = RooftopWeather.new()
			_rooftop_weather.name = "RooftopWeather"
			arena_node.add_child(_rooftop_weather)
			_rooftop_weather.setup({"player": player, "cam": cam})
		_antenna_story.begin_greeting(docked_car)
	elif phase_demo:
		enemies[0].controller.begin_intro()
	Snd.set_arena(arena)
	if on_level_changed.is_valid():
		on_level_changed.call(index, String(arena.get("name_cn", "")), String(arena.get("hint", "")))
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func apply_landing_weather(weather: Dictionary) -> void:
	if is_instance_valid(_rooftop_weather):
		_rooftop_weather.apply_landing_weather(weather)


## 竞技场与 boss 阵容固定：重生时原地复活 boss（controller.reset_at 全量
## 复位），竞技场/影墙/网格一概不重建（原实现重生要几秒）。
func _can_reuse() -> bool:
	if arena_node == null or not is_instance_valid(arena_node):
		return false
	if String(arena.get("kind", "")) != ("antenna" if antenna_variant else String(LEVELS[index]["kind"])):
		return false
	if enemies.size() != 1 or not is_instance_valid(enemies[0]):
		return false
	return true


func _clear_arena() -> void:
	if arena_node != null and is_instance_valid(arena_node):
		arena_node.queue_free()
	arena_node = null
	arena = {}


func _clear_enemies() -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	archers.clear()
	if projectiles != null:
		projectiles.clear_all()


func _spawn_enemies() -> void:
	var enemy := Fold.new()
	add_child(enemy)
	enemy.level = self
	enemy.spawn_fold(arena["spawns"][0], arena)
	enemy.spawn_xf = arena["spawns"][0]
	enemies.append(enemy)
	_setup_shadows()


func _setup_shadows() -> void:
	var slots: Array = arena.get("wall_slots", [])
	var lamps: Array = arena.get("lamps", [])
	if slots.size() < 1:
		return
	shadow = WallShadow.new()
	shadow.name = "BossShadow"
	add_child(shadow)
	# 灯墙之厅是本关玩法的核心视觉：保留高保真遮罩（2048），其余关卡默认 512。
	shadow.setup(slots, {"intensity": clampf(P.getf("boss.shadow_intensity"), 0.0, 1.0),
		"softness": P.getf("boss.shadow_softness"), "mask_width": 2048})
	shadow.set_caster_scale(P.getf("boss.shadow_size"))
	shadow.set_lamps(lamps)
	# 影子层：玩家 + 这一关的所有敌人（真几何，谁在场上谁就有影子）
	if player != null and player.rig != null:
		shadow.add_caster(player.rig)
	for e in enemies:
		if is_instance_valid(e) and e.rig != null:
			shadow.add_caster(e.rig)


func on_enemy_died(_e) -> void:
	if alive_count() == 0 and state == "fight":
		state = "clear"
		state_t = 0.0


func alive_count() -> int:
	var n := 0
	for e in enemies:
		if is_countable_enemy(e) and bool(e.get("alive")):
			n += 1
	return n


func combat_targets() -> Array:
	return enemies


func current_wave_alive_count() -> int:
	return alive_count()


func has_pending_wave_reinforcements() -> bool:
	return false


func supports_wave_death_cg() -> bool:
	return true


func context() -> Dictionary:
	return {"player": player, "ray": player, "cam": cam, "arena": arena,
		"enemies": enemies, "combat_targets": combat_targets(),
		"archers": archers, "projectiles": projectiles}


# ------------------------------------------------------------------ 导航
## 怪物移动/视线全部走 nav_field 的元信息（不再碰物理空间）。
const NAV_SENTINEL_RADIUS := 1.20
const NAV_SENTINEL_STEP := 0.38
const NAV_SENTRY_RADIUS := 1.58
const NAV_SENTRY_STEP := 0.37


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return nav == null or nav.segment_clear(a, b)


func sentinel_ground_move(from: Vector3, goal: Vector3) -> Vector3:
	return nav.move_slide(from, goal, NAV_SENTINEL_RADIUS,
		NAV_SENTINEL_STEP, NAV_SENTINEL_STEP)


func sentinel_support_floor(at: Vector3) -> float:
	var support: float = nav.rest_at(at, at.y + 0.04)
	return support if support > -INF * 0.5 else 0.0


func sentinel_waypoint(from: Vector3, goal: Vector3) -> Vector3:
	return nav.next_waypoint(from, goal, NAV_SENTINEL_RADIUS, NAV_SENTINEL_STEP)


func sentry_ground_move(from: Vector3, goal: Vector3) -> Vector3:
	return nav.move_supported(from, goal, NAV_SENTRY_RADIUS,
		NAV_SENTRY_STEP, NAV_SENTRY_STEP)


func duelist_floor(at: Vector3, ceiling: float) -> float:
	var support: float = nav.support_at(at, ceiling)
	return support if support > -INF * 0.5 else 0.0


func step(dt: float, ctx: Dictionary) -> void:
	if _antenna_story != null:
		_antenna_story.step(dt)
	state_t += dt
	# 敌人
	for e in enemies:
		if is_instance_valid(e) and (not (e is Node) or (e as Node).process_mode != Node.PROCESS_MODE_DISABLED):
			e.step(dt, ctx)
			_clamp_enemy(e)
	ActorSep.resolve_live_enemies_xz(enemies, Callable(self, "_clamp_enemy"))
	if not _monster_audit.is_empty():
		MonsterAudit.record_step(_monster_audit, enemies, Callable(self, "_audit_antenna_bounds"))
	# 影子（相机 / 遮罩是静态的：这里只同步每个角色影子网格的位姿 + 跟手感参数）
	if shadow != null and is_instance_valid(shadow):
		shadow.refresh()
		var v_inten: float = clampf(P.getf("boss.shadow_intensity"), 0.0, 1.0)
		if absf(v_inten - shadow.intensity) > 1e-4:
			shadow.set_intensity(v_inten)
		var v_soft: float = P.getf("boss.shadow_softness")
		if absf(v_soft - shadow.softness) > 1e-4:
			shadow.set_softness(v_soft)
		var v_size: float = P.getf("boss.shadow_size")
		if absf(v_size - shadow.caster_scale) > 1e-4:
			shadow.set_caster_scale(v_size)
	# 流程
	match state:
		"intro":
			var ready: bool
			if phase_demo:
				ready = enemies[0].controller.finish_intro()
			else:
				ready = state_t > minf(1.4, P.getf("rules.banner_time") * 0.6)
			if ready:
				state = "fight"
				state_t = 0.0
		"fight":
			pass
		"clear":
			if state_t > P.getf("rules.banner_time"):
				if antenna_variant:
					state = "antenna_upload"
				elif index + 1 < LEVELS.size():
					start_level(index + 1)
				else:
					state = "finished"
					state_t = 0.0
		"dead":
			if state_t > P.getf("rules.death_delay"):
				start_level(index)
		"finished":
			pass


func _clamp_enemy(e) -> void:
	if e.has_method("spawn_fold"):
		return
	var b: AABB = arena.get("bounds", AABB())
	if b.size.length() < 0.1:
		return
	if antenna_variant and nav != null:
		return
	# 用世界坐标夹（rig 在敌人节点下会自己漂移，不能夹 local position）
	var wp: Vector3 = e.rig.global_position
	var want := Vector3(clampf(wp.x, b.position.x + 3.0, b.position.x + b.size.x - 3.0),
		wp.y, clampf(wp.z, b.position.z + 3.0, b.position.z + b.size.z - 3.0))
	want = Hit.resolve_circles(want, 1.1 * e.scale_factor, arena.get("cover", []), wp.y)
	if not want.is_equal_approx(wp):
		e.global_position += Vector3(want.x - wp.x, 0.0, want.z - wp.z)


func on_player_died() -> void:
	if state == "dead":
		return
	state = "dead"
	state_t = 0.0


func player_can_act() -> bool:
	return state in ["fight", "intro"]


func can_advance() -> bool:
	return not antenna_variant or state == "finished"


func is_in_cinematic() -> bool:
	return antenna_variant and state in ["antenna_greeting", "antenna_dock_departure", "antenna_upload"]


func skip_cinematic() -> void:
	if _antenna_story == null:
		return
	if state in ["antenna_greeting", "antenna_dock_departure"] and _antenna_story.has_method("skip_greeting"):
		_antenna_story.call("skip_greeting")
	elif state == "antenna_upload" and _antenna_story.has_method("skip_upload"):
		_antenna_story.call("skip_upload")


func step_antenna_cinematic(dt: float) -> bool:
	return _antenna_story != null and _antenna_story.cinematic(dt)


func constrain_antenna_player(previous: Vector3) -> void:
	ArenaKit.Antenna.Set.resolve_feet(player.rig, previous, arena.solids)
	if ArenaKit.Antenna.Set.has_left_deck(player.rig.global_position, arena.bounds):
		player.invuln = 0.0
		player.hurt(9999.0, Vector3.UP, "坠出塔顶平台")


## 屏幕外/屏幕内的敌人标记（HUD 用）
func build_markers() -> Array:
	var out: Array = []
	if not P.getb("rules.edge_markers") or cam == null or cam.camera == null:
		return out
	var vp_size: Vector2 = cam.camera.get_viewport().get_visible_rect().size
	for e in enemies:
		if not is_countable_enemy(e) or not bool(e.get("alive")):
			continue
		var c: Vector3 = e.center()
		var d: float = cam.camera.global_position.distance_to(c)
		if d > P.getf("rules.marker_range"):
			continue
		var off: bool = not e.is_fold_visible(cam.camera) if e.has_method("is_fold_visible") else (not e.is_in_view(cam.camera) if e.has_method("is_in_view") else Vision.fully_offscreen(cam.camera, c, e.mark_radius()))
		var screen: Vector2 = cam.camera.unproject_position(c)
		# 屏幕外、或者投影点跑到画外很远时，把标记推到边缘。
		# 相机几乎贴在敌人身上（在 mark_radius 内，只差几毫米就在视线上）时，
		# unproject_position 会给出 1e5~1e8 级的天文数字坐标；HUD 的菱形是以这个点为
		# 中心画的 4 边形，坐标一旦到十几万，Godot 的三角化（core/math/triangulate.cpp
		# 里用 float 算有符号面积）会判错环绕方向而返回空，刷 "Invalid polygon data"。
		if off or not Rect2(Vector2.ZERO, vp_size).has_point(screen):
			var center := vp_size * 0.5
			var dir := screen - center
			if dir.length() < 1.0:
				dir = Vector2(0, -1)
			dir = dir.normalized()
			var margin := 42.0
			var half := vp_size * 0.5 - Vector2(margin, margin)
			var t := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
			screen = center + dir * t
		out.append({"screen": screen, "off": off, "kind": e.kind, "dist": d,
			"seen": not off, "world": c})
	return out


func get_monster_collision_audit() -> Dictionary:
	return _monster_audit


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	return cam.camera.is_position_in_frustum(enemy.center()) and melee_clear(cam.camera.global_position, enemy.center())


func _audit_antenna_bounds(_e, pos: Vector3) -> bool:
	if not pos.is_finite() or pos.y < -30.0:
		return false
	var b: AABB = arena.get("bounds", AABB())
	if b.size.length_squared() > 1.0:
		return pos.x >= b.position.x - 4.0 and pos.x <= b.end.x + 4.0 and pos.z >= b.position.z - 4.0 and pos.z <= b.end.z + 4.0
	return true


func setup_random_monster_collision_test(seed_override := -1) -> void:
	if is_in_cinematic():
		skip_cinematic()
	var boss_unit: Node3D = enemies[0] if (not enemies.is_empty() and is_instance_valid(enemies[0])) else null
	for idx_e in range(enemies.size() - 1, 0, -1):
		if is_instance_valid(enemies[idx_e]):
			enemies[idx_e].queue_free()
		enemies.remove_at(idx_e)
	archers.clear()
	var p_xf: Transform3D = arena.get("player_spawn", Transform3D.IDENTITY)
	player.reset(p_xf)
	player.rig.ground_height = p_xf.origin.y
	P.set_value("rules.god_mode", true)
	if boss_unit != null and boss_unit.get("controller") != null:
		boss_unit.controller.finish_intro()
	var boss_gp: Vector3 = boss_unit.ground_position() if boss_unit != null else (p_xf.origin + Vector3(0.0, 0.0, -14.0))
	var center_p := p_xf.origin.lerp(boss_gp, 0.62)
	center_p.y = sentinel_support_floor(center_p)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(7)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("antenna_plaza", 7, s_val, false)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var rad := arng.randf_range(0.20, 0.75) if i < 2 else arng.randf_range(1.6, 5.5)
		var ang := arng.randf_range(0.0, TAU)
		var sp := MonsterAudit.snap_to_walkable(nav, center_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		var mkind := roster[i]
		var unit: Node3D = null
		match mkind:
			"wheel":
				var W: Script = load("res://src/game/wheel_encounter.gd")
				unit = W.new()
				unit.level = self
				unit.slot_idx = i + 1
				add_child(unit)
				unit.global_position = sp
				unit.setup_sentry(0.0, 0.5 + float(i % 3) * 0.2)
				unit.set("_strafe", 1.0 if (i % 2 == 0) else -1.0)
				archers.append(unit)
			"duelist":
				var D: Script = load("res://src/game/duelist_encounter.gd")
				unit = D.new()
				unit.level = self
				unit.slot_idx = i + 1
				add_child(unit)
				unit.setup_duelist(player, arena.get("cover", []), arena.get("bounds", AABB()), sp, 3.0, 0.0)
				unit.rig.ground_sampler = Callable(self, "duelist_floor")
				unit.rig.attack_ground_move = Callable(self, "sentinel_ground_move")
				unit.sequence.patrol.ground_move = Callable(self, "sentinel_ground_move")
				unit.phase = unit.Phase.MELEE
				unit.sequence.time = unit.Sequence.END
				unit.sequence.patrol.begin(unit.rig, 0.05)
			"shard":
				var S: Script = load("res://src/game/shard_encounter.gd")
				unit = S.new()
				unit.level = self
				unit.slot_idx = i + 1
				add_child(unit)
				unit.global_position = sp
			_:
				var A: Script = load("res://src/game/arc_encounter.gd")
				unit = A.new()
				unit.level = self
				unit.slot_idx = i + 1
				add_child(unit)
				unit.global_position = sp
				unit.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		unit.spawn_xf = unit.global_transform
		if unit.rig != null:
			unit.spawn_rig_xf = unit.rig.transform
		enemies.append(unit)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies, Callable(self, "_clamp_enemy"))
