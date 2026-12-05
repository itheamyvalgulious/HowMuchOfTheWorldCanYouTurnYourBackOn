extends Node3D
## 主循环：装配一切，跑固定步长的战斗模拟。
##
## 手感参数全部来自 P（~ 面板实时改）；按键全部来自 B（Esc 面板重绑）。

const GameHudScene = preload("res://src/game/hud.gd")
const FpMaskScene = preload("res://src/game/fp_mask.gd")
const ReplayScene = preload("res://src/game/replay.gd")
const Tuning = preload("res://src/ui/tuning.gd")
const BindsPanel = preload("res://src/ui/binds_panel.gd")

@export var arena_builder: Script
@export var level_implementation: Script
@export var start_in_first_person := true
@export var advance_on_finish := false
@export var camera_distance := 20.0
@export var camera_height := -1.0

var player: PlayerUnit
var cam: GameCam
var level: LevelUnit
var proj: Projectiles
var hud
var tuning
var binds

var hitstop := 0.0
var fp_mask
var _fp_mask_on := false
var replay
var _cam_mode_before := ""
var _block_banner_cd := 0.0
var _parry_snd_cd := 0.0
var _open_frame := -1
var _last_state := ""
var _was_in_cinematic := false
var _owns_mouse_capture := false
var _mouse_capture_enabled := DisplayServer.get_name() != "headless" and "--no-mouse-capture" not in OS.get_cmdline_user_args()


func _ready() -> void:
	_init_phase_rig()
	_init_phase_systems()
	if has_meta(&"defer_start_level"):
		return
	level.start_level()
	_init_phase_finalize()


func run_async_init(loading: Node = null) -> void:
	if is_instance_valid(loading):
		await get_tree().process_frame
	if level != null and level.has_method("prepare_arena_async"):
		await level.call("prepare_arena_async", loading)
	if level != null:
		if is_instance_valid(loading):
			loading.call("set_stage", "正在挂载场景与敌方单位", 0.74)
			await get_tree().process_frame
		if level.has_method("start_level_async"):
			await level.call("start_level_async", loading)
		else:
			level.start_level()
	_init_phase_finalize()


func _init_phase_rig() -> void:
	proj = Projectiles.new()
	proj.name = "Projectiles"
	add_child(proj)

	cam = GameCam.new()
	cam.name = "Camera"
	add_child(cam)

	player = PlayerUnit.new()
	player.name = "Player"
	add_child(player)
	player.set_camera(cam)
	player.projectiles = proj
	cam.set_rig(player.rig)
	cam.pitch = -0.16
	P.set_value("cam.mode", "first" if start_in_first_person else "third")
	P.set_value("cam.distance", camera_distance)
	if camera_height >= 0.0:
		P.set_value("cam.height", camera_height)
	cam.set_first_person(start_in_first_person)


func _init_phase_systems() -> void:
	level = LevelUnit.new() if level_implementation == null else level_implementation.new()
	level.name = "Level"
	add_child(level)
	level.setup(player, proj, cam, arena_builder)

	hud = GameHudScene.new()
	hud.name = "Hud"
	add_child(hud)

	tuning = Tuning.new()
	tuning.name = "Tuning"
	add_child(tuning)

	binds = BindsPanel.new()
	binds.name = "Binds"
	add_child(binds)

	level.on_level_changed = func(i: int, name_cn: String, hint: String) -> void:
		hud.set_level(i, name_cn, hint)
		hud.show_banner("第 %d 关" % (i + 1), name_cn, P.getf("rules.banner_time"))
		hud.clear_death()
	hud.set_hint("左键攻击 · 配合 A/D/S 出方向斩 · 右键弹反 · V 视角 · Tab 第一人称视野 · ~ 参数 · Esc 暂停")

	# 第三人称「第一人称视野黑幕」（Tab）：挂在相机下，和第一人称手持模型同一位置
	fp_mask = FpMaskScene.new()
	fp_mask.name = "FpVisionMask"
	cam.camera.add_child(fp_mask)

	replay = ReplayScene.new()
	replay.name = "Replay"
	add_child(replay)
	replay.setup(player, level, proj)


func _init_phase_finalize() -> void:
	get_window().focus_exited.connect(_release_mouse)
	if _mouse_capture_enabled:
		hud.set_hint("")



func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_mouse()


func _exit_tree() -> void:
	_release_mouse()


func _release_mouse() -> void:
	if _owns_mouse_capture:
		_owns_mouse_capture = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.set_hint("")


func _menus_open() -> bool:
	return (tuning != null and tuning.is_open()) or (binds != null and binds.is_open())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if _mouse_capture_enabled and not _owns_mouse_capture and not _menus_open() and get_window().has_focus():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_owns_mouse_capture = true
			hud.set_hint("左键攻击 · 配合 A/D/S 出方向斩 · 右键弹反 · V 视角 · Tab 第一人称视野 · ~ 参数 · Esc 暂停")
			return
	if _menus_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_close_menus()
			return
		if binds.is_open():
			binds.handle_input(event)
		else:
			tuning.handle_input(event)
		return
	if event is InputEventMouseMotion and _owns_mouse_capture:
		cam.look(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_open_pause()


func _close_menus() -> void:
	tuning.close()
	binds.close()
	_release_mouse()
	# 关键：同一帧里 Esc 既关菜单又会被 B.just("pause") 轮询到，导致"关不掉"
	# 把本帧标记成"刚关闭"，跳过这一帧的热键轮询
	_open_frame = Engine.get_process_frames() + 1


func _open_pause() -> void:
	binds.open()
	_release_mouse()
	_open_frame = Engine.get_process_frames() + 1


func _process(delta: float) -> void:
	var frames := Engine.get_process_frames()
	var in_cinematic := level != null and level.has_method("is_in_cinematic") and bool(level.call("is_in_cinematic"))
	if not _menus_open() and frames != _open_frame:
		if B.just("tuning"):
			tuning.open()
			_release_mouse()
			_open_frame = frames + 1
		if B.just("pause"):
			_open_pause()
		if not in_cinematic:
			if B.just("cam_mode"):
				cam.toggle_mode()
			if B.just("fp_mask") and not TurnSession.was_cg_just_skipped():
				_fp_mask_on = not _fp_mask_on
				if cam.first_person and _fp_mask_on:
					hud.show_banner("第一人称视野黑幕", "你已经就在第一人称画面里 —— 按 V 切第三人称再看", 1.8)
			if B.just("restart"):
				if level != null and level.state == "dead":
					restart_level()
				elif player != null and player.alive and level != null and level.state not in ["dead", "clear", "finished"]:
					if not P.getb("rules.god_mode"):
						player.invuln = 0.0
						player.hp = 0.0
					player.hurt(99999.0, Vector3.ZERO, "死于高维力量介入失控混乱死")
					if not player.alive and level.state != "dead" and level.state != "finished":
						level.on_player_died()
						hud.flash_death(player.last_cause if player.last_cause != "" else "你死了")
						hud.show_banner("", "", 0.01)
						_last_state = level.state
		if B.just("hud_toggle"):
			hud.set_hud_visible(not hud.visible)

	_block_banner_cd = maxf(0.0, _block_banner_cd - delta)
	_parry_snd_cd = maxf(0.0, _parry_snd_cd - delta)
	if _menus_open():
		return
	if level.step_cinematic(minf(delta, 0.05)):
		_was_in_cinematic = true
		if level.state == "finished" and advance_on_finish:
			next_level()
		return
	if _was_in_cinematic:
		_was_in_cinematic = false
		P.set_value("cam.mode", "first")
		cam.set_first_person(true)
		if cam.camera != null:
			cam.camera.make_current()
		cam.snap(level.arena)
	if _mouse_capture_enabled and not _owns_mouse_capture:
		return

	Snd.sync_params()
	if B.just("audio_test"):
		Snd.test_surround()
	if B.just("replay_toggle"):
		if replay.active:
			replay.stop()
			P.set_value("cam.mode", _cam_mode_before)
		else:
			_cam_mode_before = P.gets("cam.mode")
			P.set_value("cam.mode", "third")
			replay.start()
			hud.set_state("回放中")

	var dt := minf(delta, 0.05) * P.getf("rules.time_scale")
	if Fx != null:
		Fx.time_scale = 1.0
	if hitstop > 0.0:
		hitstop = maxf(0.0, hitstop - delta)
		if P.getb("rules.hitstop"):
			dt *= 0.06
			if Fx != null:
				Fx.time_scale = 0.06

	# ---------------- 回放模式：不模拟，只写回录下来的变换
	if replay.active:
		replay.step(dt)
		cam.step(dt, level.arena)
		_update_fp_mask()
		if not replay.cinematic:
			var evs := ""
			for ev in replay.cur_events:
				evs += "  [%s]" % String(ev["k"])
			hud.set_state("回放 %.0f%% · Del 退出 · 橙十字=刀身判定圆盘  青圈=敌人判定件  绿/红叉=命中/被格挡%s"
				% [replay.progress() * 100.0, evs])
			hud.set_first_person(false)
		return

	# ---------------- 模拟
	var ctx := level.context()
	if player.alive:
		var previous: Vector3 = player.rig.global_position
		player.step(dt, level.arena, level.enemies)
		level.constrain_player(previous)
		player.blade_terrain.advance_player(player.rig, dt, player.swing_serial, Snd, Fx, level.get("geometry"))
	level.step(dt, ctx)
	cam.step(dt, level.arena)
	var p_events := Combat.player_swing(player, level.enemies, cam, level.arena.get("walls", []), replay, dt)
	for ev in p_events:
		_on_combat_event(ev)
	for e in level.enemies:
		if is_instance_valid(e) and e.alive:
			var r := Combat.enemy_swing(e, player)
			if bool(r.get("hit", false)):
				Snd.play_at("hit", r.get("pos", Vector3.ZERO), {"gain": 1.1})
				if Fx != null:
					Fx.screen_flash(0.3, Color(0.9, 0.1, 0.1))
				hitstop = maxf(hitstop, 0.04)
			elif bool(r.get("parried", false)):
				_on_melee_parry(r)
	replay.record()
	var proj_events := proj.step(dt, ctx)
	for ev in proj_events:
		_on_projectile_event(ev)

	# 死亡
	if not player.alive and level.state != "dead" and level.state != "finished":
		level.on_player_died()
		hud.flash_death(player.last_cause if player.last_cause != "" else "你死了")
		hud.show_banner("", "", 0.01)
	elif level.state == "clear" and _last_state != "clear":
		Snd.play_2d("victory", {"gain": 1.0, "prio": 5})
		hud.show_banner("本关通过", "下一关即将开始…", 1.4)
	elif level.state == "finished" and _last_state != "finished":
		if advance_on_finish:
			next_level()
		else:
			hud.show_banner("全部通关", "按 R 重开本关", 6.0)
	_last_state = level.state

	# ---------------- 相机 / HUD
	_update_fp_mask()
	hud.set_enemy_count(level.alive_count(), level.total_enemies)
	hud.set_first_person(cam.first_person)
	hud.set_markers(level.build_markers())
	var blocking := 0
	for e in level.enemies:
		if is_instance_valid(e) and e.alive and e.blocks_when_seen() \
				and (e.is_in_view(cam.camera) if e.has_method("is_in_view") else Vision.is_visible(cam.camera, e.center(), e.mark_radius())):
			blocking += 1
	if player.is_parrying():
		var tag := player.parry_plan_label()
		hud.set_state("弹反窗口 %.0f%%%s" % [player.parry_progress() * 100.0,
			(" · 架刀：" + tag) if tag != "" else ""])
	elif player.is_guard_up():
		hud.set_state("刀还架着（收势中）· 架刀：%s" % player.parry_plan_label())
	elif blocking > 0:
		hud.set_state("⚠ 画面里 %d 个敌人在格挡 —— 转开视线 / 按 V" % blocking)
	elif player.rig.is_attacking:
		hud.set_state("出刀中 · %s" % player.rig.attack_name)
	else:
		hud.set_state("")


## 第三人称「第一人称视野黑幕」：Tab 开关，第一人称下自动关掉
## （那里的画面本身就是答案，黑幕没有意义）。Replay 里也生效：回放查视野正好用得上。
func _update_fp_mask() -> void:
	var on: bool = _fp_mask_on and not cam.first_person
	fp_mask.set_active(on)
	if on:
		fp_mask.step(cam.fp_proj_view(), P.getf("cam.mask_soft"))
	hud.set_fp_mask(on)


func _on_combat_event(ev: Dictionary) -> void:
	var pos: Vector3 = ev.get("pos", Vector3.ZERO)
	replay.note_event(String(ev["kind"]), pos)
	match String(ev["kind"]):
		"block":
			# 被格挡 = 它在你画面里。反馈要醒目到不可能忽略：
			Snd.play_at("clang", pos, {"gain": 1.6, "prio": 4})
			if Fx != null:
				Fx.clang(pos, ev.get("normal", Vector3.UP))
				Fx.impact_ring(pos, 3.4, 1.6)
				Fx.screen_flash(0.22, Color(0.45, 0.9, 1.0))
				Fx.shake(0.7)
			hud.flash_block()
			if _block_banner_cd <= 0.0:
				_block_banner_cd = 1.2
				var side: String = "左"
				var ve = ev.get("enemy")
				if ve != null and is_instance_valid(ve) and cam != null:
					var to: Vector3 = ve.center() - player.rig.global_position
					var right: Vector3 = cam.flat_right()
					side = "右" if to.dot(right) > 0.0 else "左"
				hud.show_banner("被格挡", "它在你画面里 —— 朝边缘箭头的方向转身，再用%s斩（%s键）" % [side, "D" if side == "右" else "A"], 1.0)
		"hit", "kill":
			Snd.play_at("hit", pos, {"gain": 0.9})
			if Fx != null:
				Fx.spark(pos, ev.get("normal", Vector3.UP), 1.2)
			hitstop = maxf(hitstop, P.getf("attack.%s.hitstop" % player.last_attack))
			if String(ev["kind"]) == "kill":
				if Fx != null:
					Fx.shake(0.9)


## 架住敌人一刀：免伤 + 被击退，给足反馈（击退本身在 Combat 里就生效了）
func _on_melee_parry(r: Dictionary) -> void:
	var pos: Vector3 = r.get("pos", Vector3.ZERO)
	replay.note_event("parry", pos)
	hitstop = maxf(hitstop, P.getf("parry.block_hitstop"))
	if _parry_snd_cd <= 0.0:
		_parry_snd_cd = 0.045
		Snd.play_at("parry", pos, {"gain": 1.25, "prio": 4})
	if Fx != null:
		Fx.clang(pos, r.get("normal", Vector3.UP))
		Fx.impact_ring(pos, 2.8, 1.3)
		Fx.screen_flash(0.16, Color(0.55, 0.95, 1.0))
		Fx.shake(0.8)
	hud.flash_parry()


func _on_projectile_event(ev: Dictionary) -> void:
	match String(ev["kind"]):
		"parry":
			# 高频格挡时同一帧会有多颗弹同时弹反：短冷却只保留一记刀鸣，避免叠成爆音。
			if _parry_snd_cd <= 0.0:
				_parry_snd_cd = 0.045
				Snd.play_at("parry", ev.get("pos", Vector3.ZERO), {"gain": 1.1})
			hud.set_state("弹反成功！")
		"counter":
			hud.set_state("它补射了一箭拦截！")
		"clash":
			Snd.play_at("clang", ev.get("pos", Vector3.ZERO), {"gain": 0.7})
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 1.4)
		"wall":
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 0.5)
		"player_hit":
			if not player.alive:
				hud.flash_death(player.last_cause if player.last_cause != "" else "你被击中")
		"enemy_hit":
			if Fx != null:
				Fx.spark(ev.get("pos", Vector3.ZERO), Vector3.UP, 1.0)


func restart_level() -> void:
	level.start_level()
	hitstop = 0.0


func next_level() -> void:
	if level.can_advance():
		TurnSession.advance_level()
