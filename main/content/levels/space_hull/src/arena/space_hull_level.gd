extends "res://src/game/level.gd"
const DeathFracture = preload("res://core/death_fracture.gd")
## 自由号星舰外侧零重力关卡控制器：
##   - 玩家从船头实验室被炸飞出舱，沿 3km 歼星舰外侧向船尾船坞推进
##   - 无限外层空间（无边界空气墙）、无重力无阻力、Z 左滚 / X 右滚 教学提示
##   - 3 波编队怪物（第 1 波 2 Arc；第 2 波 3 Arc + 2 Wheel；第 3 波 2 刀客 + 4 Wheel；
##     均装配双自由度外挂推进器，刀客大一号）+ 3 座桁架外伸式能量枢纽（约 10s 连续打击摧毁）
##   - 3 段防空激光覆盖区间（枢纽未摧毁前闯入即遭不可格挡致命激光击杀）
##   - 抵达船尾推进器旁的船坞入口即通关衔接船坞关

const ArcMob = preload("res://src/game/arc_encounter.gd")
const WheelMob = preload("res://src/game/wheel_encounter.gd")
const DuelistMob = preload("res://src/game/duelist_encounter.gd")
const PhantomMob = preload("res://src/game/shard_encounter.gd")
const EnergyHub = preload("res://space_hull/src/arena/space_energy_hub.gd")
const SpaceThruster = preload("res://space_hull/src/arena/space_thruster.gd")
const SpaceArena = preload("res://space_hull/src/arena/space_hull_arena.gd")
const Airlock = preload("res://panopticon/src/arena/panopticon_airlock.gd")
const Style = preload("res://ui/turn_style.gd")
const U := 1.0 / 0.547
const AA_LAG_SECONDS := 0.30

var _hubs: Array = []
var _destroyed_hubs: Array[bool] = [false, false, false]
var _checkpoint_hub_idx := -1
var _wave_units: Array = [[], [], []]
var _wave_activated: Array[bool] = [false, false, false]
var _space_anchors: Array[Vector3] = []
var _kill_beam: Node3D = null
var _kill_beam_t := 0.0
var _tutorial_timer := 0.0
var _time := 0.0
var _aa_pos_history: Array = []
var _dock_reached := false
var _eject_active := false
var _eject_t := 0.0
var _eject_sfx_played := false
var _eject_started := false
var _eject_curtain: CanvasLayer
var _eject_veil: ColorRect
var _hide_eject_hud := false
const EJECT_DURATION := 2.85
const HUB1_GUIDE_TEXT := "那是前面激光防空武器的能量中枢 摧毁它你才能过去"
const DOCK_GUIDE_TEXT := "继续往前,去后面的机库,那里有逃生飞船,可以赶在飞船爆炸前离开"
var _hub1_dialogue_shown := false
var _dock_dialogue_shown := false
var _objective_main := ""
var _objective_detail := ""
var _aa_lock_zone := -1
var _aa_lock_barrel := -1
var _aa_lock_t := 0.0
const AA_LOCK_DURATION := 0.32
var _rng := RandomNumberGenerator.new()

# ---- environmental SFX loop handles（显式停机，避免重生/退关后残留） ----
var _airlock_wind_voice := 0
var _aa_lock_voice := 0
var _stern_rumble_voice := 0
var _dock_beacon_voice := 0


func start_level() -> void:
	super.start_level()
	_post_start_level()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	await super.start_level_async(loading)
	_post_start_level()


func _nav_spec_for(built: Dictionary) -> Dictionary:
	SpaceArena.ensure_hull_raycast_data(built)
	return super._nav_spec_for(built)


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func _checkpoint_specs() -> Array:
	return [
		{"z": 385.0 * U, "pos": Vector3(0.0, 96.0, 385.0) * U, "label": "第二交战区"},
		{"z": -215.0 * U, "pos": Vector3(0.0, 122.0, -215.0) * U, "label": "第三交战区"},
		{"z": -800.0 * U, "pos": Vector3(0.0, 136.0, -800.0) * U, "label": "船尾船坞航道"},
	]


func _post_start_level() -> void:
	SpaceArena.ensure_hull_raycast_data(arena)
	if geometry == null or not bool(geometry.get("_has_hull")):
		geometry = LevelGeometry.build(arena)
	_dock_reached = false
	_eject_active = true
	var handoff := not _eject_started and "--continue-airlock-ejection" in TurnSession.level_arguments()
	_eject_started = true
	_eject_t = Airlock.EJECT_HANDOFF if handoff else 0.0
	_eject_sfx_played = handoff
	_clear_eject_curtain()
	_stop_transient_sfx()
	_hub1_dialogue_shown = false
	_dock_dialogue_shown = false
	_objective_main = ""
	_objective_detail = ""
	_aa_lock_zone = -1
	_aa_lock_barrel = -1
	_aa_lock_t = 0.0
	_time = 0.0
	_tutorial_timer = 9.0
	_kill_beam_t = 0.0
	_aa_pos_history.clear()
	if projectiles != null:
		projectiles.clear_all()
	var airlock = arena.get("airlock")
	if airlock != null and is_instance_valid(airlock) and airlock.has_method("pressure_stream"):
		airlock.pressure_stream(0.0)
	if _kill_beam != null and is_instance_valid(_kill_beam):
		_kill_beam.visible = false
	# 同步已触发存档点对应的枢纽进度：仅摧毁枢纽但尚未进入下一交战区时，重生会回到上一个存档点
	for i in _destroyed_hubs.size():
		_destroyed_hubs[i] = i <= _checkpoint_hub_idx
	# 当前重生点之前的波次保持已清空/已激活状态；之后的波次重新武装。
	_restore_waves_after_respawn()
	# 恢复能量枢纽与防空激光状态：已摧毁的能量枢纽与熄灭的防空激光炮重生时不再恢复
	var zones: Array = arena.get("aa_zones", [])
	for i in _hubs.size():
		var was_destroyed: bool = i < _destroyed_hubs.size() and _destroyed_hubs[i]
		if was_destroyed:
			if is_instance_valid(_hubs[i]) and _hubs[i].has_method("force_destroyed_state"):
				_hubs[i].force_destroyed_state()
			if i < zones.size():
				_set_aa_zone_active(zones[i], false)
		else:
			if is_instance_valid(_hubs[i]) and _hubs[i].has_method("respawn"):
				_hubs[i].respawn()
			if i < zones.size():
				_set_aa_zone_active(zones[i], true)
	# 强制第一人称并清零震屏，避免开场 CG 期间视角错位或手持剑抖动
	P.set_value("cam.mode", "first")
	if cam != null:
		cam.set_first_person(true)
	if Fx != null:
		Fx.shake_amount = 0.0
	var hud = get_parent().get("hud")
	if _hide_eject_hud and hud != null:
		hud.show()
	_hide_eject_hud = false
	var cps := _checkpoint_specs()
	if _checkpoint_hub_idx >= 0 and _checkpoint_hub_idx < cps.size():
		# 从最近已进入的下一交战区存档点重生：跳过开场气闸弹出 CG，直接进入战斗
		_eject_active = false
		_hub1_dialogue_shown = true
		var cp: Dictionary = cps[_checkpoint_hub_idx]
		var cp_pos: Vector3 = cp["pos"]
		var res_cp: Dictionary = SpaceArena.resolve_hull_collision(cp_pos, 3.5 * U, arena.get("hull_boxes", []))
		if bool(res_cp["hit"]):
			cp_pos = res_cp["pos"]
		player.set_zero_g(true, Vector3.ZERO, Basis.IDENTITY)
		player.rig.global_transform = Transform3D(Basis.from_scale(player.rig.scale), cp_pos)
		player.rig.weapon_xf = player.rig.weapon_spin.global_transform
		player.rig.weapon_prev_xf = player.rig.weapon_xf
		if cam != null:
			cam.zero_g_basis = Basis.IDENTITY
			cam.snap(arena)
		state = "fight"
		state_t = 0.0
		_tutorial_timer = 0.0
		if hud != null:
			hud.set_hint("")
			hud.show_checkpoint("存档点 · %s" % String(cp["label"]),
				"已越过的防空阵列保持离线，继续向船尾推进", 3.0)
	else:
		# 启动玩家零重力 6-DOF 模式：起点严格位于实验室气闸前长廊道内部，沿 -Z 穿过气闸飞入外太空
		var initial_vel := Vector3(0.0, 2.5, -24.0)
		player.set_zero_g(true, initial_vel, Basis.IDENTITY)
		var start_pos: Vector3 = arena.get("airlock_start", player.rig.global_position)
		player.rig.global_transform = Transform3D(Basis.from_scale(player.rig.scale), start_pos)
		player.rig.weapon_xf = player.rig.weapon_spin.global_transform
		player.rig.weapon_prev_xf = player.rig.weapon_xf
		if handoff:
			var exit_pos: Vector3 = arena["airlock_exit"]
			_apply_eject_pose(Airlock.ejection_corridor_pose(_eject_t, start_pos, exit_pos))
			airlock.pressure_stream(Airlock.ejection_pressure(_eject_t))
			_open_eject_curtain()
			_hide_eject_hud = hud != null and hud.visible
			if _hide_eject_hud:
				hud.hide()
		else:
			cam.snap(arena)
			_show_space_controls()
	if hud != null and player != null and player.rig != null:
		_update_hud_status(player.rig.global_position, 0.0)
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


## 重生后恢复波次门控：当前存档点（枢纽）之前的波次视为已清空并强制压回死亡态，
## 避免 super.start_level() 的全体 respawn 把这批怪重新拉起来；之后的波次重新武装。
## 不调用 die()，因此不会重复播放碎裂特效/死亡音效。
func _restore_waves_after_respawn() -> void:
	for wi in 3:
		if wi <= _checkpoint_hub_idx:
			_wave_activated[wi] = true
			for e in _wave_units[wi]:
				if is_instance_valid(e):
					e.alive = false
					e.visible = false
					e.finish_death(1.0)
		else:
			_wave_activated[wi] = false
			if wi > 0:
				for e in _wave_units[wi]:
					if is_instance_valid(e):
						enemies.erase(e)
						archers.erase(e)
						e.alive = false
						e.visible = false
						e.process_mode = Node.PROCESS_MODE_DISABLED
	total_enemies = _count_countable_enemies()


func get_prespawned_enemies() -> Array:
	var out: Array = []
	for wi in _wave_units.size():
		for e in _wave_units[wi]:
			if e != null and is_instance_valid(e):
				out.append(e)
	return out


func _clear_enemies() -> void:
	for hub in _hubs:
		if is_instance_valid(hub):
			hub.queue_free()
	_hubs.clear()
	for wi in _wave_units.size():
		for e in _wave_units[wi]:
			if is_instance_valid(e) and not enemies.has(e):
				e.queue_free()
		_wave_units[wi].clear()
	super._clear_enemies()


func combat_targets() -> Array:
	return enemies + _hubs


func current_wave_alive_count() -> int:
	return alive_count()


func is_in_cinematic() -> bool:
	return _eject_active


func skip_cinematic() -> void:
	if not _eject_active:
		return
	_eject_sfx_played = true
	_stop_airlock_wind()
	_eject_t = EJECT_DURATION
	step_cinematic(0.0)


## 开场衔接演出：从第三关同款实验室长廊道起点被失压气流抛射穿过舷外气闸，平稳飞入自由号外层空间
func step_cinematic(real_dt: float) -> bool:
	if not _eject_active or player == null or player.rig == null or cam == null:
		return false
	_eject_t += real_dt
	# 锁定第一人称且禁用位置抖屏，彻底消除近距手持剑剧烈抖动
	P.set_value("cam.mode", "first")
	if not cam.first_person:
		cam.set_first_person(true)
	if Fx != null:
		Fx.shake_amount = 0.0

	var start_pos: Vector3 = arena.get("airlock_start", player.rig.global_position)
	var exit_pos: Vector3 = arena.get("airlock_exit", start_pos + Vector3(0.0, 0.0, -40.0))
	var airlock = arena.get("airlock")
	if airlock != null and is_instance_valid(airlock) and airlock.has_method("pressure_stream"):
		airlock.pressure_stream(Airlock.ejection_pressure(_eject_t))

	if is_instance_valid(_eject_veil):
		var fade := smoothstep(Airlock.EJECT_HANDOFF, Airlock.EJECT_HANDOFF + 0.14, _eject_t)
		_eject_veil.color.a = 1.0 - fade
		if fade >= 1.0:
			_clear_eject_curtain()

	if not _eject_sfx_played and _eject_t >= 0.04:
		_eject_sfx_played = true
		Snd.play_at("airlock_burst", exit_pos, {"gain": 1.0, "prio": 3})
	# 失压气流：长廊道内持续轰鸣，冲出外门（Airlock.EJECT_CORRIDOR_DURATION）后迅速淡出收尾。
	if _eject_t <= Airlock.EJECT_CORRIDOR_DURATION:
		_update_airlock_wind(clampf(_eject_t / Airlock.EJECT_CORRIDOR_DURATION, 0.0, 1.0))
	else:
		_stop_airlock_wind()

	if _eject_t <= Airlock.EJECT_CORRIDOR_DURATION:
		_apply_eject_pose(Airlock.ejection_corridor_pose(_eject_t, start_pos, exit_pos))
	else:
		# Continue the original zero-gravity ascent after crossing the outer door.
		var u2 := clampf((_eject_t - Airlock.EJECT_CORRIDOR_DURATION) / (EJECT_DURATION - Airlock.EJECT_CORRIDOR_DURATION), 0.0, 1.0)
		var ease_out := 1.0 - pow(1.0 - u2, 2.6)
		var at := exit_pos + Vector3(0.0, lerpf(0.0, 26.0, ease_out) * U, lerpf(0.0, -46.0, u2) * U)
		var pitch := lerpf(0.04, -0.08, smoothstep(0.0, 0.92, u2))
		var roll := sin(u2 * PI) * 0.13
		var basis := (Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, roll)).orthonormalized()
		_apply_eject_pose(Transform3D(basis, at))

	if _eject_t >= EJECT_DURATION:
		_eject_active = false
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		if cam.camera != null:
			cam.camera.make_current()
		player.zero_g_velocity = Vector3(0.0, 2.5, -24.0)
		cam.snap(arena)
		state = "fight"
		state_t = 0.0
		if _hide_eject_hud:
			get_parent().get("hud").show()
			_hide_eject_hud = false
			_show_space_controls()
	return true


func _stop_airlock_wind() -> void:
	if _airlock_wind_voice != 0:
		Snd.stop(_airlock_wind_voice)
		_airlock_wind_voice = 0


func _update_airlock_wind(pressure: float) -> void:
	if player == null or player.rig == null:
		return
	if _airlock_wind_voice == 0 or not Snd.is_playing(_airlock_wind_voice):
		_airlock_wind_voice = Snd.loop_on("airlock_wind", player.rig, {"gain": 0.0, "prio": 1})
	if _airlock_wind_voice != 0:
		Snd.set_gain(_airlock_wind_voice, lerpf(0.95, 0.35, pressure))
		Snd.set_rate(_airlock_wind_voice, lerpf(1.12, 0.92, pressure))


func _apply_eject_pose(pose: Transform3D) -> void:
	cam.zero_g_basis = pose.basis
	player.rig.global_transform = Transform3D(pose.basis * Basis.from_scale(player.rig.scale), pose.origin)
	player.rig.weapon_xf = player.rig.weapon_spin.global_transform
	player.rig.weapon_prev_xf = player.rig.weapon_xf
	if cam.camera != null:
		cam.camera.global_transform = cam.fp_transform()
		cam.camera.fov = P.getf("cam.first_fov")


func _show_space_controls() -> void:
	var hud = get_parent().get("hud")
	if hud != null:
		hud.show_banner("零重力外层空间",
			"鼠标转向 · Z/X 滚转(Roll) · WASD+Shift 推进 · 空格 向上推进 · 摧毁桁架能量枢纽关闭防空激光", 5.5)
		hud.set_hint("Z / X 控制滚转(Roll) · WASD+Shift 推进器冲刺 · 空格 向上推进 · 左键攻击枢纽与敌机")


func _open_eject_curtain() -> void:
	_eject_curtain = CanvasLayer.new()
	_eject_curtain.layer = 58
	add_child(_eject_curtain)
	_eject_veil = ColorRect.new()
	_eject_veil.color = Style.RECALL_DARK
	_eject_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_eject_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_eject_curtain.add_child(_eject_veil)


func _clear_eject_curtain() -> void:
	if is_instance_valid(_eject_curtain):
		_eject_curtain.hide()
		_eject_curtain.queue_free()
	_eject_curtain = null
	_eject_veil = null


func _prespawn_dormant_wave_unit(e: Node, copies := 1) -> Node:
	if e == null or not is_instance_valid(e):
		return e
	var rig_v: Variant = e.get("rig")
	if rig_v != null and is_instance_valid(rig_v):
		var t_df: Dictionary = DeathFracture.prepare(e, rig_v)
		var df: Variant = get_meta(&"death_field") if has_meta(&"death_field") else null
		if df != null and is_instance_valid(df) and df.has_method("prime_template"):
			df.prime_template(t_df, copies)
	if e.has_method("hit_parts"):
		e.hit_parts()
	if e.has_method("mark_radius"):
		e.mark_radius()
	enemies.erase(e)
	archers.erase(e)
	e.set("alive", false)
	if e is Node3D:
		(e as Node3D).visible = false
	e.process_mode = Node.PROCESS_MODE_DISABLED
	return e


func _wave2_specs() -> Dictionary:
	var w2_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE2_Z_M) + 60.0, SpaceArena.WAVE2_Z_M) * U
	return {
		"arc": [
			w2_c + Vector3(0.0, 0.0, 26.0) * U,
			w2_c + Vector3(-16.0, 4.0, 6.0) * U,
			w2_c + Vector3(16.0, 4.0, 6.0) * U,
		],
		"wheel": [
			w2_c + Vector3(-13.0, -3.0, -24.0) * U,
			w2_c + Vector3(13.0, -3.0, -24.0) * U,
		],
	}


func _wave3_specs() -> Dictionary:
	var w3_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE3_Z_M) + 64.0, SpaceArena.WAVE3_Z_M) * U
	return {
		"duelist": [
			w3_c + Vector3(-9.0, 0.0, 0.0) * U,
			w3_c + Vector3(9.0, 0.0, 0.0) * U,
		],
		"wheel": [
			w3_c + Vector3(-34.0, 14.0, 22.0) * U,
			w3_c + Vector3(34.0, 14.0, 22.0) * U,
			w3_c + Vector3(-34.0, -12.0, -22.0) * U,
			w3_c + Vector3(34.0, -12.0, -22.0) * U,
		],
	}


func _spawn_enemies() -> void:
	_init_space_anchors()
	var hub_specs: Array = arena.get("hub_specs", [])
	for i in hub_specs.size():
		_spawn_hub(i, hub_specs[i])
	for p in _wave1_arc_positions():
		var e0 := _spawn_arc(p)
		if e0.has_method("hit_parts"):
			e0.hit_parts()
		if e0.has_method("mark_radius"):
			e0.mark_radius()
		_wave_units[0].append(e0)
	var w2 := _wave2_specs()
	for p in w2["arc"]:
		_wave_units[1].append(_prespawn_dormant_wave_unit(_spawn_arc(p), 1))
	for p in w2["wheel"]:
		_wave_units[1].append(_prespawn_dormant_wave_unit(_spawn_wheel(p), 2))
	var w3 := _wave3_specs()
	for p in w3["duelist"]:
		_wave_units[2].append(_prespawn_dormant_wave_unit(_spawn_duelist(p), 1))
	for p in w3["wheel"]:
		_wave_units[2].append(_prespawn_dormant_wave_unit(_spawn_wheel(p), 2))


func _spawn_enemies_async(_loading: Node = null) -> void:
	var tree := get_tree()
	_init_space_anchors()
	var hub_specs: Array = arena.get("hub_specs", [])
	for i in hub_specs.size():
		_spawn_hub(i, hub_specs[i])
		if tree != null:
			await tree.process_frame
	for p in _wave1_arc_positions():
		var e0 := _spawn_arc(p)
		if e0.has_method("hit_parts"):
			e0.hit_parts()
		if e0.has_method("mark_radius"):
			e0.mark_radius()
		_wave_units[0].append(e0)
		if tree != null:
			await tree.process_frame
	var w2 := _wave2_specs()
	for p in w2["arc"]:
		_wave_units[1].append(_prespawn_dormant_wave_unit(_spawn_arc(p), 1))
		if tree != null:
			await tree.process_frame
	for p in w2["wheel"]:
		_wave_units[1].append(_prespawn_dormant_wave_unit(_spawn_wheel(p), 2))
		if tree != null:
			await tree.process_frame
	var w3 := _wave3_specs()
	for p in w3["duelist"]:
		_wave_units[2].append(_prespawn_dormant_wave_unit(_spawn_duelist(p), 1))
		if tree != null:
			await tree.process_frame
	for p in w3["wheel"]:
		_wave_units[2].append(_prespawn_dormant_wave_unit(_spawn_wheel(p), 2))
		if tree != null:
			await tree.process_frame


func _init_space_anchors() -> void:
	_hubs.clear()
	_wave_units = [[], [], []]
	_space_anchors.clear()
	_rng.seed = 20571130
	for wave_z_m: float in [SpaceArena.WAVE2_Z_M, SpaceArena.WAVE3_Z_M]:
		var base_y := SpaceArena.dorsal_y_at_z_m(wave_z_m) + 58.0
		for ix in [-36.0, -14.0, 14.0, 36.0]:
			for iy in [-18.0, 6.0, 28.0]:
				for iz in [-28.0, 0.0, 28.0]:
					_space_anchors.append(Vector3(ix, base_y + iy, wave_z_m + iz) * U)
	arena["anchors"] = _space_anchors


func _spawn_hub(i: int, sp: Dictionary) -> void:
	var hub := EnergyHub.new()
	hub.name = "EnergyHub_%d" % i
	add_child(hub)
	hub.setup(i, sp["hub_pos"], sp["hull_anchor"], self, Callable(self, "_on_hub_destroyed"))
	_hubs.append(hub)


func _wave1_arc_positions() -> Array:
	var w1_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE1_Z_M) + 56.0, SpaceArena.WAVE1_Z_M) * U
	return [
		w1_c + Vector3(-16.0, 4.0, 6.0) * U,
		w1_c + Vector3(16.0, 4.0, 6.0) * U,
	]


func _ensure_wave_spawned(wi: int) -> void:
	if not _wave_units[wi].is_empty():
		var any_valid := false
		for e in _wave_units[wi]:
			if is_instance_valid(e):
				any_valid = true
				if not enemies.has(e):
					if float(e.get("_dead_t")) > 0.0:
						e.respawn()
					else:
						e.alive = true
						e.hp = e.max_hp
					e.visible = true
					e.process_mode = Node.PROCESS_MODE_INHERIT
					enemies.append(e)
					if String(e.get("kind")) == "archer" and not archers.has(e):
						archers.append(e)
		if any_valid:
			total_enemies = _count_countable_enemies()
			return
		_wave_units[wi].clear()
	if wi == 1:
		# 第二波：原第一波阵型 —— 3 Arc Sentinel（顶点 + 左右前翼）+ 2 Wheel Sentry（后并排）
		var w2_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE2_Z_M) + 60.0, SpaceArena.WAVE2_Z_M) * U
		for p in [w2_c + Vector3(0.0, 0.0, 26.0) * U,
				w2_c + Vector3(-16.0, 4.0, 6.0) * U,
				w2_c + Vector3(16.0, 4.0, 6.0) * U]:
			_wave_units[1].append(_spawn_arc(p))
		for p in [w2_c + Vector3(-13.0, -3.0, -24.0) * U,
				w2_c + Vector3(13.0, -3.0, -24.0) * U]:
			_wave_units[1].append(_spawn_wheel(p))
	elif wi == 2:
		# 第三波：2 刀客在中间 + 4 Wheel Sentry 围在四周
		var w3_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE3_Z_M) + 64.0, SpaceArena.WAVE3_Z_M) * U
		for p in [w3_c + Vector3(-9.0, 0.0, 0.0) * U, w3_c + Vector3(9.0, 0.0, 0.0) * U]:
			_wave_units[2].append(_spawn_duelist(p))
		for p in [w3_c + Vector3(-34.0, 14.0, 22.0) * U, w3_c + Vector3(34.0, 14.0, 22.0) * U,
				w3_c + Vector3(-34.0, -12.0, -22.0) * U, w3_c + Vector3(34.0, -12.0, -22.0) * U]:
			_wave_units[2].append(_spawn_wheel(p))
	total_enemies = _count_countable_enemies()


func _spawn_arc(pos: Vector3) -> Node:
	var e := ArcMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.global_position = pos
	e.rig.position = Vector3.ZERO
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在 Arc Sentinel 两侧
	e.space_thruster = SpaceThruster.attach_to(e.rig, [
		Vector3(-0.62, 0.74, 0.0),
		Vector3(0.62, 0.74, 0.0),
	], 0.72)
	enemies.append(e)
	return e


func _spawn_wheel(pos: Vector3) -> Node:
	var e := WheelMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.global_position = pos
	e.setup_sentry(0.0, 0.85)
	e.rig.position = Vector3.ZERO
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在 Wheel Sentry 轮子两侧
	e.space_thruster = SpaceThruster.attach_to(e.rig.wheel_frame, [
		Vector3(-1.18, 1.32, 0.0),
		Vector3(1.18, 1.32, 0.0),
	], 1.32)
	enemies.append(e)
	archers.append(e)
	return e


func _spawn_duelist(pos: Vector3) -> Node:
	var e := DuelistMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.setup_duelist(player, [], AABB(), pos, 1.0)
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	# 外挂推进器固定在刀客背上，且比其他怪大一号
	e.space_thruster = SpaceThruster.attach_to(e.rig.torso, [
		Vector3(0.0, 0.55, 0.58),
	], 1.45)
	enemies.append(e)
	return e


func _spawn_phantom(pos: Vector3) -> Node:
	var e := PhantomMob.new()
	e.level = self
	e.zero_g_mode = true
	add_child(e)
	e.global_position = pos
	e.rig.global_position = pos
	e.spawn_xf = e.global_transform
	e.spawn_rig_xf = e.rig.transform
	enemies.append(e)
	return e


## 无限外层空间无空气墙，但严格阻止玩家与敌人穿透 3km 实心星舰外壳与舰桥
func constrain_player(_previous: Vector3) -> void:
	if player == null or player.rig == null or arena.is_empty():
		return
	var res: Dictionary = SpaceArena.resolve_hull_collision(
		player.rig.global_position, 2.60 * U, arena.get("hull_boxes", []))
	if bool(res["hit"]):
		var old_p: Vector3 = player.rig.global_position
		var new_p: Vector3 = res["pos"]
		var nrm: Vector3 = res["normal"]
		player.rig.global_position = new_p
		var delta := new_p - old_p
		player.rig.weapon_xf.origin += delta
		player._swing_cur_xf.origin += delta
		var vn: float = player.zero_g_velocity.dot(nrm)
		if vn < 0.0:
			player.zero_g_velocity -= nrm * vn * 1.15


func _clamp_enemy(enemy) -> void:
	if enemy == null or enemy.rig == null or String(enemy.get("kind")) == "hub" or arena.is_empty():
		return
	var res: Dictionary = SpaceArena.resolve_hull_collision(
		enemy.rig.global_position, 1.55 * U, arena.get("hull_boxes", []))
	if bool(res["hit"]):
		enemy.rig.global_position = res["pos"]
		if enemy.get("zero_g_vel") is Vector3:
			var nrm: Vector3 = res["normal"]
			var v: Vector3 = enemy.zero_g_vel
			var vn := v.dot(nrm)
			if vn < 0.0:
				enemy.zero_g_vel = v - nrm * vn * 1.15


## 太空视野畅通
func melee_clear(_a: Vector3, _b: Vector3) -> bool:
	return true


func phase_visible(enemy) -> bool:
	if cam == null or cam.camera == null:
		return false
	return cam.camera.is_position_in_frustum(enemy.center())


## Shard Phantom 3D 空间瞬移选点（从玩家附近 3D 锚点云中选取）
func choose_phase_point(enemy) -> int:
	if _space_anchors.is_empty() or player == null:
		return -1
	var ppos: Vector3 = player.rig.global_position
	var choices: Array[int] = []
	for i in _space_anchors.size():
		if i == enemy.anchor_index:
			continue
		var d := _space_anchors[i].distance_to(ppos)
		if d >= 10.0 * U and d <= 95.0 * U:
			choices.append(i)
	if choices.is_empty():
		for i in _space_anchors.size():
			if i != enemy.anchor_index:
				choices.append(i)
	if choices.is_empty():
		return -1
	if enemy.has_method("pick_behind_anchor"):
		return enemy.pick_behind_anchor(choices)
	return choices[_rng.randi_range(0, choices.size() - 1)]


func _on_hub_destroyed(hub_idx: int) -> void:
	if hub_idx >= 0 and hub_idx < _destroyed_hubs.size():
		_destroyed_hubs[hub_idx] = true
	var zones: Array = arena.get("aa_zones", [])
	if hub_idx >= 0 and hub_idx < zones.size():
		_set_aa_zone_active(zones[hub_idx], false)
	var hub_pos: Vector3 = player.rig.global_position if player != null and player.rig != null else Vector3.ZERO
	if hub_idx >= 0 and hub_idx < _hubs.size() and is_instance_valid(_hubs[hub_idx]):
		hub_pos = _hubs[hub_idx].global_position
	Snd.play_at("aa_offline", hub_pos, {"gain": 1.0, "prio": 3})
	_set_aa_lock(false)
	var hud = get_parent().get("hud")
	if hud != null:
		hud.show_checkpoint("防空阵列 #%d 已离线" % (hub_idx + 1),
			"继续向船尾推进，越过防空激光区进入下一交战区以触发存档点", 3.0)
	if hub_idx == 2:
		_trigger_dock_dialogue()


func _update_checkpoints(ppos: Vector3) -> void:
	if player == null or not player.alive or state != "fight":
		return
	var cps := _checkpoint_specs()
	for ci in cps.size():
		var cp: Dictionary = cps[ci]
		if ci > _checkpoint_hub_idx and ci < _destroyed_hubs.size() and _destroyed_hubs[ci] and ppos.z <= float(cp["z"]):
			_checkpoint_hub_idx = ci
			var hud = get_parent().get("hud")
			if hud != null:
				hud.show_checkpoint("存档点 · %s" % String(cp["label"]),
					"已越过防空激光区进入下一交战区，重生时将从此处继续推进", 3.0)


func _set_aa_zone_active(zone: Dictionary, active: bool) -> void:
	zone["active"] = active
	var beams: Array = zone.get("beams", [])
	for b in beams:
		if is_instance_valid(b):
			b.visible = active
	for l in zone.get("lights", []):
		if is_instance_valid(l):
			l.visible = active


func on_enemy_died(_e) -> void:
	# 本关通关条件为抵达船尾船坞（不因击杀完单个目标提前结束）
	pass


func step(dt: float, ctx: Dictionary) -> void:
	_time += dt
	state_t += dt

	# 玩家进入对应波次空域时，该波所有近战与远程怪同时激活一拥而上
	var ppos: Vector3 = player.rig.global_position if player != null and player.rig != null else Vector3.ZERO
	var wave_z_m: Array = arena.get("wave_z_m", [])
	for wi in 3:
		if not _wave_activated[wi] and wi < wave_z_m.size():
			var wz := float(wave_z_m[wi]) * U
			if ppos.z <= wz + 145.0 * U:
				_ensure_wave_spawned(wi)
				_wave_activated[wi] = true

	# 更新枢纽与已激活波次敌人
	for hub in _hubs:
		if is_instance_valid(hub):
			hub.step(dt, ctx)
	var stepped_ids := {}
	for wi in 3:
		if not _wave_activated[wi]:
			continue
		for e in _wave_units[wi]:
			if is_instance_valid(e) and (not (e is Node) or (e as Node).process_mode != Node.PROCESS_MODE_DISABLED):
				stepped_ids[e.get_instance_id()] = true
				e.step(dt, ctx)
				_clamp_enemy(e)
	for e_extra in enemies:
		if is_instance_valid(e_extra) and not stepped_ids.has(e_extra.get_instance_id()) and (not (e_extra is Node) or (e_extra as Node).process_mode != Node.PROCESS_MODE_DISABLED):
			e_extra.step(dt, ctx)
			_clamp_enemy(e_extra)
	ActorSep.resolve_live_enemies_3d(enemies, Callable(self, "_clamp_enemy"))
	if not _monster_audit.is_empty():
		MonsterAudit.record_step(_monster_audit, enemies, Callable(self, "_audit_space_bounds"))

	# 流程状态切换
	match state:
		"intro":
			if state_t > 1.2:
				state = "fight"
				state_t = 0.0
		"clear":
			if state_t > 2.2:
				state = "finished"
				state_t = 0.0

	# 动态更新探照灯摆动、船尾推进器尾焰脉动、防空激光扫射与致死检测、船坞抵达检测
	_update_searchlights(ppos)
	_update_stern_thrusters()
	_update_dock_beacons()
	_update_aa_zones(ppos, dt)
	_update_checkpoints(ppos)
	_update_dock_goal(ppos)
	_update_dialogue(ppos)
	_update_hud_status(ppos, dt)


func _update_searchlights(ppos: Vector3) -> void:
	for sl: Dictionary in arena.get("searchlights", []):
		var pivot: Node3D = sl["pivot"]
		if not is_instance_valid(pivot):
			continue
		var phase: float = sl["phase"]
		var spd: float = sl["speed"]
		var dist := pivot.global_position.distance_to(ppos)
		var target := pivot.global_position + Vector3(sin(_time * spd + phase) * 90.0 * U, 120.0 * U, cos(_time * spd * 0.7 + phase) * 90.0 * U)
		if dist < 420.0 * U:
			# 在玩家附近一定范围内来回扫动
			var sweep := Vector3(sin(_time * spd * 1.4 + phase) * 42.0 * U,
				cos(_time * spd * 1.1 + phase) * 28.0 * U,
				sin(_time * spd * 0.9 - phase) * 35.0 * U)
			target = ppos + sweep
		pivot.look_at(target, Vector3.UP)


func _update_stern_thrusters() -> void:
	var flick := 0.94 + 0.08 * sin(_time * 21.0) + 0.04 * cos(_time * 37.0)
	var anchor: Node3D = null
	for pl: Dictionary in arena.get("stern_thrusters", []):
		var outer: Node3D = pl["outer"]
		var inner: Node3D = pl["inner"]
		if is_instance_valid(outer):
			outer.scale = Vector3(1.0, flick, 1.0)
			if anchor == null:
				anchor = outer
		if is_instance_valid(inner):
			inner.scale = Vector3(1.0, flick * 1.03, 1.0)
	if anchor == null:
		return
	# 船尾主推进器低频轰鸣：挂在推进器上，靠混音器距离衰减随接近自然增强。
	if _stern_rumble_voice == 0 or not Snd.is_playing(_stern_rumble_voice):
		_stern_rumble_voice = Snd.loop_on("stern_rumble", anchor, {"gain": 0.85, "prio": 1})
	if _stern_rumble_voice != 0:
		Snd.set_gain(_stern_rumble_voice, clampf(0.78 + 0.22 * flick, 0.65, 1.05))


func _sample_aa_delayed_pos(target_t: float, fallback: Vector3) -> Vector3:
	if _aa_pos_history.is_empty():
		return fallback
	if target_t <= float(_aa_pos_history[0]["t"]):
		return _aa_pos_history[0]["pos"] as Vector3
	var last_i := _aa_pos_history.size() - 1
	if target_t >= float(_aa_pos_history[last_i]["t"]):
		return _aa_pos_history[last_i]["pos"] as Vector3
	for i in range(last_i, 0, -1):
		var t0: float = float(_aa_pos_history[i - 1]["t"])
		var t1: float = float(_aa_pos_history[i]["t"])
		if target_t >= t0 and target_t <= t1:
			var f := clampf((target_t - t0) / maxf(t1 - t0, 1e-5), 0.0, 1.0)
			return (_aa_pos_history[i - 1]["pos"] as Vector3).lerp(_aa_pos_history[i]["pos"] as Vector3, f)
	return fallback


func _update_aa_zones(ppos: Vector3, dt: float) -> void:
	var player_center := ppos
	if player != null and player.rig != null and cam != null:
		player_center = ppos + cam.zero_g_basis.y * (1.25 * U)
	_aa_pos_history.append({"t": _time, "pos": player_center})
	while _aa_pos_history.size() > 2 and float(_aa_pos_history[1]["t"]) < _time - 1.5:
		_aa_pos_history.pop_front()
	var delayed_target := _sample_aa_delayed_pos(_time - AA_LAG_SECONDS, player_center)
	var hit_radius := (1.35 + 1.15) * U # 激光束半径 + 机甲受击半径
	var any_tracking := false

	for z: Dictionary in arena.get("aa_zones", []):
		if not bool(z["active"]):
			continue
		var z_min: float = float(z["z_min"])
		var z_max: float = float(z["z_max"])
		var barrels: Array = z.get("barrels", [])
		var rests: Array = z.get("barrel_rests", [])
		var muzzles: Array = z.get("muzzles", [])
		var in_zone := player != null and player.alive and state == "fight" and ppos.z <= z_max and ppos.z >= z_min
		if in_zone:
			any_tracking = true

		for bi in barrels.size():
			var br: Node3D = barrels[bi]
			if not is_instance_valid(br):
				continue
			var cur_q := br.transform.basis.orthonormalized().get_rotation_quaternion()
			if in_zone:
				# 不按固定角速度扫射，而是始终追踪玩家 0.30s 前的历史位置（远近一致、移动可规避、停顿即命中）
				var span := delayed_target - br.global_position
				if span.length_squared() > 1.0:
					var dir := span.normalized()
					var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
					var want_world_b := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, -PI * 0.5)
					var parent_b := (br.get_parent() as Node3D).global_transform.basis.orthonormalized()
					var want_local_q := (parent_b.inverse() * want_world_b).orthonormalized().get_rotation_quaternion()
					br.transform.basis = Basis(cur_q.slerp(want_local_q, 1.0 - exp(-14.0 * dt)))
			elif bi < rests.size():
				# 未进入覆盖区间：保持/平滑回到默认警戒指向，不提前照射玩家
				var rest_q := (rests[bi] as Basis).get_rotation_quaternion()
				br.transform.basis = Basis(cur_q.slerp(rest_q, 1.0 - exp(-3.5 * dt)))

			# 真实激光束几何命中判定：只有当可见光束实际扫到玩家身体时才致死（不可格挡）
			if player != null and player.alive and not bool(player.get("cg_invuln")) and state == "fight" and bi < muzzles.size():
				var m: Node3D = muzzles[bi]
				if not is_instance_valid(m):
					continue
				var beam_origin := m.global_position
				var beam_dir := m.global_transform.basis.y.normalized()
				var to_p := player_center - beam_origin
				var along := to_p.dot(beam_dir)
				if along > 0.0:
					var closest := beam_origin + beam_dir * along
					if closest.distance_to(player_center) <= hit_radius:
						Snd.play_at("laser", player_center, {"gain": 1.6, "rate": 0.72})
						_set_aa_lock(false)
						player.invuln = 0.0
						player.hurt(9999.0, -beam_dir, "死于舰体防空激光阵列（未先摧毁对应能量枢纽）")
						return
	_set_aa_lock(any_tracking)


func _update_dock_beacons() -> void:
	var anchor: Node3D = null
	var max_pulse := 0.0
	for b: Dictionary in arena.get("dock_red_beacons", []):
		var phase: float = float(b.get("phase", 0.0))
		var pulse := pow(0.5 + 0.5 * sin(_time * 6.5 - phase), 3.0)
		max_pulse = maxf(max_pulse, pulse)
		var light: OmniLight3D = b.get("light")
		if is_instance_valid(light):
			light.light_energy = lerpf(2.0, 34.0, pulse)
			if anchor == null:
				anchor = light
		var mat: StandardMaterial3D = b.get("mat")
		if mat != null:
			mat.emission_energy_multiplier = lerpf(1.2, 9.5, pulse)
	if anchor == null:
		return
	# 船坞红色信标的同步脉冲：音高/音量跟随灯光脉冲，距离衰减交给混音器。
	if _dock_beacon_voice == 0 or not Snd.is_playing(_dock_beacon_voice):
		_dock_beacon_voice = Snd.loop_on("dock_beacon", anchor, {"gain": 0.6, "prio": 2})
	if _dock_beacon_voice != 0:
		Snd.set_gain(_dock_beacon_voice, 0.35 + 0.65 * max_pulse)


func _update_dock_goal(ppos: Vector3) -> void:
	if _dock_reached or player == null or not player.alive or state != "fight":
		return
	var interior_box: AABB = arena.get("dock_interior_box", AABB())
	var entered := false
	if interior_box.size.length_squared() > 0.01:
		entered = interior_box.has_point(ppos)
	else:
		var dock_center: Vector3 = arena.get("dock_center", Vector3.ZERO)
		var dock_rad: float = float(arena.get("dock_radius", 32.0 * U))
		entered = ppos.distance_to(dock_center) <= dock_rad
	if entered:
		_dock_reached = true
		state = "clear"
		state_t = 0.0
		var hud = get_parent().get("hud")
		if hud != null:
			hud.show_banner("已进入船尾三号船坞", "正在切入船坞内部……", 2.2)


func _show_dialogue(text: String, duration := 8.0) -> void:
	var hud = get_parent().get("hud")
	if hud != null and hud.has_method("show_message"):
		# 通讯弹窗音（ui_ping）已由 comm_visor.show_message() 全局统一播放，
		# 这里不再额外补 ping，避免双重提示音。
		hud.show_message("NOVA", text, false, duration)


func _trigger_dock_dialogue() -> void:
	if _dock_dialogue_shown:
		return
	_dock_dialogue_shown = true
	_show_dialogue(DOCK_GUIDE_TEXT, 8.0)


func _update_dialogue(ppos: Vector3) -> void:
	if player != null and player.alive and state == "fight":
		if not _hub1_dialogue_shown and _hubs.size() > 0 and is_instance_valid(_hubs[0]) and _hubs[0].alive:
			if ppos.distance_to(_hubs[0].global_position) <= 185.0 * U or ppos.z <= (SpaceArena.WAVE1_Z_M + 145.0) * U:
				_hub1_dialogue_shown = true
				_show_dialogue(HUB1_GUIDE_TEXT, 7.0)
		if not _dock_dialogue_shown and ppos.z <= -800.0 * U:
			_trigger_dock_dialogue()


func _update_hud_status(ppos: Vector3, dt: float) -> void:
	var hud = get_parent().get("hud")
	if hud == null:
		return
	if _tutorial_timer > 0.0:
		var tutorial_before := _tutorial_timer
		_tutorial_timer = maxf(0.0, _tutorial_timer - dt)
		if tutorial_before > 0.0 and _tutorial_timer <= 0.0:
			hud.set_hint("")
	var dock_center: Vector3 = arena.get("dock_center", Vector3.ZERO)
	var dist_dock_m := int(roundf(ppos.distance_to(dock_center) * 0.547))
	var active_hub_idx := -1
	for i in _hubs.size():
		if is_instance_valid(_hubs[i]) and _hubs[i].alive:
			active_hub_idx = i
			break
	var main_text := ""
	var detail_text := ""
	if active_hub_idx >= 0:
		var hub = _hubs[active_hub_idx]
		var pct := int(roundf(hub.hp / maxf(hub.max_hp, 0.001) * 100.0))
		var dist_hub_m := int(roundf(ppos.distance_to(hub.global_position) * 0.547))
		main_text = "摧毁防空能量枢纽 #%d" % (active_hub_idx + 1)
		detail_text = "剩余 %d%% · 距离 %d m · 距船尾船坞 %d m · Z 左滚 / X 右滚" % [pct, dist_hub_m, dist_dock_m]
	else:
		main_text = "沿船背飞向船尾推进器旁的船坞入口"
		detail_text = "全部防空阵列已离线 · 距离 %d m · Z 左滚 / X 右滚" % dist_dock_m
	# 仅在文本变化时提交，避免每帧重绘抖动
	if main_text != _objective_main or detail_text != _objective_detail:
		_objective_main = main_text
		_objective_detail = detail_text
		hud.set_objective(main_text, detail_text)


# ================================================================== SFX 生命周期
## 防空激光锁定告警：玩家进入任一激活覆盖区间时循环，离开/枢纽摧毁即停。
func _set_aa_lock(active: bool) -> void:
	if not active:
		if _aa_lock_voice != 0:
			Snd.stop(_aa_lock_voice)
			_aa_lock_voice = 0
		return
	if player == null or player.rig == null:
		return
	if _aa_lock_voice == 0 or not Snd.is_playing(_aa_lock_voice):
		_aa_lock_voice = Snd.loop_on("aa_lock", player.rig, {"gain": 0.6, "prio": 3, "global": true})
	else:
		Snd.set_gain(_aa_lock_voice, 0.6)


## 重生/开场时清理只应存在于特定阶段的循环音。
func _stop_transient_sfx() -> void:
	if Snd == null:
		_airlock_wind_voice = 0
		_aa_lock_voice = 0
		return
	_stop_airlock_wind()
	_set_aa_lock(false)


func _stop_all_sfx() -> void:
	if Snd == null:
		return
	_stop_transient_sfx()
	if _stern_rumble_voice != 0:
		Snd.stop(_stern_rumble_voice)
		_stern_rumble_voice = 0
	if _dock_beacon_voice != 0:
		Snd.stop(_dock_beacon_voice)
		_dock_beacon_voice = 0


func _exit_tree() -> void:
	_stop_all_sfx()


func _audit_space_bounds(_e, pos: Vector3) -> bool:
	if not pos.is_finite():
		return false
	var res: Dictionary = SpaceArena.resolve_hull_collision(pos, 0.85 * U, arena.get("hull_boxes", []))
	return not bool(res.get("hit", false))


func setup_random_monster_collision_test(seed_override := -1) -> void:
	if is_in_cinematic():
		skip_cinematic()
	for e_old in enemies.duplicate():
		if is_instance_valid(e_old):
			e_old.queue_free()
	enemies.clear()
	archers.clear()
	_wave_units = [[], [], []]
	_wave_activated = [true, false, false]
	var w1_c := Vector3(0.0, SpaceArena.dorsal_y_at_z_m(SpaceArena.WAVE1_Z_M) + 58.0, SpaceArena.WAVE1_Z_M) * U
	var p_pos := w1_c + Vector3(0.0, 0.0, 26.0 * U)
	player.set_zero_g(true, Vector3.ZERO, Basis.IDENTITY)
	player.rig.global_transform = Transform3D(Basis.from_scale(player.rig.scale), p_pos)
	player.rig.weapon_xf = player.rig.weapon_spin.global_transform
	player.rig.weapon_prev_xf = player.rig.weapon_xf
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(8)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("space_hull", 8, s_val, true)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var rad := arng.randf_range(0.25, 0.90) if i < 3 else arng.randf_range(2.2, 11.0)
		var dir3 := Vector3(arng.randf_range(-1.0, 1.0), arng.randf_range(-0.6, 0.6), arng.randf_range(-1.0, 1.0)).normalized()
		if dir3.length_squared() < 0.1:
			dir3 = Vector3.RIGHT
		var sp := w1_c + dir3 * rad
		var u_sp: Node = null
		match roster[i]:
			"wheel":
				u_sp = _spawn_wheel(sp)
			"duelist":
				u_sp = _spawn_duelist(sp)
			"shard":
				u_sp = _spawn_phantom(sp)
			_:
				u_sp = _spawn_arc(sp)
		u_sp.set("slot_idx", i)
		_wave_units[0].append(u_sp)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_3d(enemies, Callable(self, "_clamp_enemy"))
