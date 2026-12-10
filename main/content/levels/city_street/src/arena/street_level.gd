extends "res://src/game/level.gd"

const Street := preload("res://city_street/src/arena/street_arena.gd")
const StreetAccess := preload("res://city_street/src/arena/street_access.gd")
const Lift := preload("res://city_street/src/arena/street_lift.gd")
const Pursuit := preload("res://city_street/src/arena/street_pursuit.gd")
const LiftFight := preload("res://city_street/src/arena/street_lift_fight.gd")
const Sentinel := preload("res://src/game/arc_encounter.gd")
const Sentry := preload("res://src/game/wheel_encounter.gd")
const Phantom := preload("res://src/game/shard_encounter.gd")
const KeycapPrompt = preload("res://ui/interaction/keycap_prompt.gd")
const U := Street.U
const WAVE_STARTS := [11.5, 30.0, 43.0, 59.0, 84.5, 95.0, 106.0]
const ACTIVATION_GRACE := 0.70
const PRESSURE_RANGE := 11.5 * U
const ENTER_LOBBY := 1.82
const BOARD_LIFT := 4.23
const LIFT_CLOSING := 4.99
const LIFT_SEALED := 6.03
const LIFT_START := 9.68
const CHASE_END := 12.94

var _waiting_waves: Array[Array] = []
var _activation_wait := 0.0
var _pursuit := Pursuit.new()
var _lift_fight := LiftFight.new()
var _chase_start := Vector3.ZERO
var _chase_time := 0.0
var _interaction := false
var _hud: CanvasLayer


func start_level() -> void:
	if ("--rooftop-capture" in OS.get_cmdline_user_args() or MonsterAudit.is_enabled()) and get_parent() != null:
		get_parent().set_meta(&"skip_shader_warmup", true)
	_reset_waiting_waves()
	super.start_level()
	_setup_street_state()
	if not MonsterAudit.is_enabled():
		_stage_waves()
		_pursuit.reset(self)
	_finish_street_setup()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	var tree := get_tree()
	_reset_waiting_waves()
	await super.start_level_async(loading)
	_setup_street_state()
	if not MonsterAudit.is_enabled():
		await _stage_waves_async(loading)
		if is_instance_valid(loading):
			loading.call("set_stage", "正在预置追逐单位", 0.78)
		await _pursuit.reset_async(self)
	_finish_street_setup()
	if tree != null:
		await tree.process_frame


func _reset_waiting_waves() -> void:
	_clear_enemies()
	for wave in _waiting_waves:
		for unit: Node in wave:
			unit.queue_free()
	_waiting_waves.clear()


func _setup_street_state() -> void:
	player.rig.follow_platform_height = false
	arena["camera_geometry"] = geometry
	P.set_value("cam.mode", "first")
	cam.set_first_person(true)
	cam.camera.far = 1020.0 * U
	cam.pitch = -0.060
	cam.camera.make_current()
	cam.snap(arena)
	_hud = get_parent().get("hud")
	_hud.show()
	state = "fight"
	state_t = 0.0


func _finish_street_setup() -> void:
	_activation_wait = 0.0
	_interaction = false
	_move_gate(0.0)
	_move_lift(0.0)
	_slide_shutter(arena.response_gate, 0.0)
	_lift_fight.reset(self)
	arena.lift.indicator.text = "01"
	for fixture: Dictionary in arena.fixtures:
		fixture.open = false
		fixture.hatch.position.y = fixture.closed_y
		fixture.marker.hide()
		if is_instance_valid(fixture.lamp):
			fixture.lamp.hide()
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()



func _stage_enemy(enemy, at: Vector3, setup_yaw := 0.0) -> Node3D:
	enemy.level = self
	enemy.position = at
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(enemy)
	if enemy is Sentry:
		enemy.setup_sentry(setup_yaw, 0.85)
	elif enemy is Sentinel:
		enemy.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		enemy.rig.rotation.y = setup_yaw
	enemy.spawn_xf = enemy.global_transform
	enemy.spawn_rig_xf = enemy.rig.transform
	total_enemies += 1
	return enemy


func arrive_from_market(at: Vector3) -> void:
	player.reset(Transform3D(Basis(Vector3.UP, -PI * 0.5), at))
	player.rig.follow_platform_height = false


func _stage_waves() -> void:
	var early: Array[Node3D] = []
	for at: Vector3 in StreetAccess.FIRST_WAVE:
		early.append(_stage_enemy(Sentinel.new(), at * U, StreetAccess.opening_sentinel_yaw(at)))
	_waiting_waves.append(early)
	_waiting_waves.append([_stage_enemy(Sentry.new(), Vector3(48.6, 0, 5.6) * U, -PI * 0.5)])
	_waiting_waves.append([_stage_enemy(Sentinel.new(), Vector3(60.5, 0, -2.15) * U, -PI * 0.5)])
	_waiting_waves.append([_stage_enemy(Sentry.new(), Vector3(78.7, 0, 4.55) * U, -PI * 0.5)])
	_waiting_waves.append([_stage_enemy(Sentinel.new(), Vector3(104, 0, -4.64) * U, -PI * 0.5)])
	_waiting_waves.append([_stage_enemy(Phantom.new(), arena.anchors[0])])
	_waiting_waves.append([_stage_enemy(Sentinel.new(), Vector3(123, 0, 3.45) * U, -PI * 0.5)])


func _stage_waves_async(loading: Node = null) -> void:
	var tree := get_tree()
	var early: Array[Node3D] = []
	for at: Vector3 in StreetAccess.FIRST_WAVE:
		early.append(_stage_enemy(Sentinel.new(), at * U, StreetAccess.opening_sentinel_yaw(at)))
		if tree != null:
			await tree.process_frame
	_waiting_waves.append(early)
	var specs := [
		func() -> Node3D: return _stage_enemy(Sentry.new(), Vector3(48.6, 0, 5.6) * U, -PI * 0.5),
		func() -> Node3D: return _stage_enemy(Sentinel.new(), Vector3(60.5, 0, -2.15) * U, -PI * 0.5),
		func() -> Node3D: return _stage_enemy(Sentry.new(), Vector3(78.7, 0, 4.55) * U, -PI * 0.5),
		func() -> Node3D: return _stage_enemy(Sentinel.new(), Vector3(104, 0, -4.64) * U, -PI * 0.5),
		func() -> Node3D: return _stage_enemy(Phantom.new(), arena.anchors[0]),
		func() -> Node3D: return _stage_enemy(Sentinel.new(), Vector3(123, 0, 3.45) * U, -PI * 0.5),
	]
	for i in specs.size():
		if is_instance_valid(loading):
			loading.call("set_stage", "正在装配街道敌方单位 %d/%d" % [i + 1, specs.size()], 0.74 + 0.03 * float(i + 1) / float(specs.size()))
		_waiting_waves.append([specs[i].call()])
		if tree != null:
			await tree.process_frame


func _activate_waves(dt: float, at: Vector3) -> void:
	_activation_wait = maxf(0.0, _activation_wait - dt)
	if _waiting_waves.is_empty() or _activation_wait > 0.0:
		return
	var trigger: float = WAVE_STARTS[WAVE_STARTS.size() - _waiting_waves.size()]
	if at.x < trigger:
		return
	# Let the closest pursuers finish closing in; passing the junction still wakes its defenders.
	if at.x < trigger + 5.0 and _nearby_pressure(at * U) >= 2:
		return
	for unit: Node3D in _waiting_waves.pop_front():
		unit.process_mode = Node.PROCESS_MODE_INHERIT
		enemies.append(unit)
		if unit is Sentry:
			archers.append(unit)
	_activation_wait = ACTIVATION_GRACE


func _nearby_pressure(at: Vector3) -> int:
	var count := 0
	for unit in enemies:
		if unit.alive and (unit.ground_position() as Vector3).distance_squared_to(at) <= PRESSURE_RANGE * PRESSURE_RANGE:
			count += 1
	return count


func alive_count() -> int:
	var count := super.alive_count()
	for wave in _waiting_waves:
		count += wave.size()
	return count


func current_wave_alive_count() -> int:
	return super.alive_count()


func has_pending_wave_reinforcements() -> bool:
	return not _waiting_waves.is_empty()


func player_can_act() -> bool:
	return state in ["fight", "street_exit"]


func can_advance() -> bool:
	return state == "finished"


func on_enemy_died(_enemy) -> void:
	if state == "fight" and alive_count() == 0:
		state = "street_exit"


func step(dt: float, ctx: Dictionary) -> void:
	var at: Vector3 = player.rig.global_position / U
	if player_can_act():
		_step_fixtures(dt)
		_activate_waves(dt, at)
	super.step(dt, ctx)
	if state == "street_exit" and at.x >= Street.EXIT_TRIGGER_X and absf(at.z) < 2.1 and absf(at.y) < 0.3 \
		and player.rig.jump_state in ["GROUND", "LANDING"] and not player.rig.is_attacking:
		_start_chase()


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func _clamp_enemy(_enemy) -> void:
	# These three encounter adapters own their path and support via the field.
	pass


func phase_visible(enemy) -> bool:
	for offset in [Vector3.ZERO, Vector3.UP, Vector3.LEFT * 0.66, Vector3.RIGHT * 0.66]:
		var p: Vector3 = enemy.center() + offset
		if cam.camera.is_position_in_frustum(p) and melee_clear(cam.camera.global_position, p):
			return true
	return false


func choose_phase_point(enemy) -> int:
	var choices: Array[int] = []
	for i in arena.anchors.size():
		var at: Vector3 = arena.anchors[i]
		if i != enemy.anchor_index and at.distance_to(player.rig.global_position) >= 5.0 and nav.can_stand(at, 1.40):
			choices.append(i)
	return enemy.pick_behind_anchor(choices)


func constrain_player(previous: Vector3) -> void:
	Street.Set.resolve_feet(player.rig, previous, arena.solids)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and player_can_act() and not get_parent()._menus_open():
		_interaction = true


func _step_fixtures(dt: float) -> void:
	var used := _interaction
	_interaction = false
	for f: Dictionary in arena.fixtures:
		var hit: Vector3 = f.marker.global_position
		var nearby: bool = player.rig.global_position.distance_to(hit) < 3.4 * U and cam.camera.is_position_in_frustum(hit)
		if nearby and melee_clear(cam.camera.global_position, hit):
			KeycapPrompt.present(f.marker, B.event_text("interact"))
			if used:
				f.open = not f.open
				used = false
				if is_instance_valid(f.lamp):
					f.lamp.visible = f.open
				Snd.play_at("ping", hit, {"pos": hit, "gain": 0.38})
		else:
			f.marker.hide()
		var goal: float = f.closed_y + (1.48 * U if f.open else 0.0)
		f.hatch.position.y = move_toward(f.hatch.position.y, goal, dt * 2.75 * U)


func _move_gate(amount: float) -> void:
	_slide_shutter({"body": arena.gate, "closed": arena.gate_closed, "index": arena.gate_index}, amount)


func _slide_shutter(gate: Dictionary, amount: float) -> void:
	var previous: AABB = arena.solids[gate.index]
	var box: AABB = gate.closed
	var offset := Vector3.UP * amount * (box.size.y + 0.17 * U)
	gate.body.position = box.get_center() + offset
	box.position += offset
	arena.solids[gate.index] = box
	if not box.position.is_equal_approx(previous.position):
		geometry.translate_box(previous, box.position - previous.position, gate.body.global_transform)
		if is_zero_approx(amount) or is_equal_approx(amount, 1.0):
			nav = NavField.build(arena, Street.nav_spec(arena))


func _move_lift(amount: float) -> void:
	if Lift.open(arena.lift, arena.solids, geometry, amount):
		nav = NavField.build(arena, Street.nav_spec(arena))


func _start_chase() -> void:
	state = "street_chase"
	state_t = 0.0
	_chase_time = 0.0
	_chase_start = player.rig.global_position
	player.rig.cancel_attack()
	player._end_intercept()
	projectiles.clear_all()
	_hud.hide()
	for f: Dictionary in arena.fixtures:
		f.marker.hide()
	P.set_value("cam.mode", "first")
	cam.camera.make_current()
	Snd.play_at("slam", arena.response_gate.body.global_position, {"gain": 0.76, "rate": 1.22})
	_pose_chase(0.0, 0.0)


func is_in_cinematic() -> bool:
	return state == "street_chase"


func skip_cinematic() -> void:
	if state == "street_chase":
		if player != null and player.rig != null:
			player.rig.facing_override = false
			player.rig.move_command = Vector3.ZERO
		if is_instance_valid(_hud):
			_hud.show()
		state = "finished"
		state_t = 0.0


func step_cinematic(dt: float) -> bool:
	if state != "street_chase":
		return false
	var before := _chase_time
	_chase_time += dt
	_slide_shutter(arena.response_gate, smoothstep(0.03, 0.69, _chase_time))
	_move_gate(smoothstep(0.25, 1.28, _chase_time))
	var door := smoothstep(1.08, 2.27, _chase_time) * (1.0 - smoothstep(LIFT_CLOSING, LIFT_SEALED, _chase_time))
	_move_lift(door)
	_pursuit.step(_chase_time, dt, arena.solids)
	if _chase_time < LiftFight.PHASE_START:
		_pursuit.step_phantom(_chase_time, dt, arena.solids)
	_pose_chase(dt, before)
	_lift_fight.step(_chase_time, before, dt, self, _pursuit)
	_cue_at(before, BOARD_LIFT, "ping", Lift.STREET, 0.31, 0.84)
	var sill := Vector3(Pursuit.THRESHOLD_X, 1.23, 0)
	_cue_at(before, LIFT_SEALED, "slam", sill, 0.85, 0.91)
	_cue_at(before, LIFT_SEALED + 0.08, "clang", sill + Vector3(-0.2, 0.0, -0.52), 0.38, 0.68)
	_cue_at(before, LIFT_START, "slam", Lift.STREET + Vector3.DOWN, 0.66, 0.61)
	if _chase_time >= LIFT_START:
		var height := smoothstep(LIFT_START, CHASE_END - 0.32, _chase_time)
		arena.lift.indicator.text = "RF" if height > 0.98 else "%02d  ↑" % (1 + floori(21.0 * height))
	if _chase_time >= CHASE_END:
		state = "finished"
	return true


func lift_sealed() -> bool:
	return _chase_time >= LIFT_SEALED


func _cue_at(before: float, cue_time: float, sample: String, metres: Vector3, gain: float, rate: float) -> void:
	if before < cue_time and _chase_time >= cue_time:
		Snd.play_at(sample, metres * U, {"gain": gain, "rate": rate})


func _chase_feet(t: float) -> Vector3:
	var shutter := maxf(_chase_start.x, (Street.DOOR_X - 0.83) * U)
	var approach := clampf(t / ENTER_LOBBY, 0.0, 1.0)
	var entry := clampf(inverse_lerp(ENTER_LOBBY, BOARD_LIFT, t), 0.0, 1.0)
	var x := lerpf(_chase_start.x, shutter, approach)
	x += ((Lift.STREET.x + Lift.CABIN_STOP.x) * U - shutter) * (1.0 - pow(1.0 - entry, 1.38))
	var settle := smoothstep(8.22, 9.28, t)
	var side_step := smoothstep(BOARD_LIFT - 0.36, BOARD_LIFT + 0.14, t) * (1.0 - settle)
	var z := lerpf(_chase_start.z, 0.0, smoothstep(0.0, ENTER_LOBBY, t)) + 0.77 * U * side_step
	var turn_step := _lift_fight.turn_progress(t) * (1.0 - settle)
	x += 0.66 * U * turn_step
	z -= 0.72 * U * turn_step
	return Vector3(x, lerpf(_chase_start.y, 0.0, approach), z)


func _pose_chase(dt: float, previous: float) -> void:
	var rig = player.rig
	var at := _chase_feet(_chase_time)
	var backward := smoothstep(BOARD_LIFT - 0.29, BOARD_LIFT + 0.10, _chase_time) \
		* (1.0 - _lift_fight.turn_progress(_chase_time))
	if dt > 0.0:
		rig.move_command = (at - _chase_feet(_chase_time - dt)) / dt
	else:
		rig.move_command = Vector3.ZERO
	rig.facing_override = true
	rig.facing_heading = -PI * 0.5 - PI * backward
	_lift_fight.prepare_pose(_chase_time, previous, player)
	rig.advance(dt)
	rig.global_position = at
	rig.weapon_xf = rig.weapon_spin.global_transform
	if _chase_time >= BOARD_LIFT:
		_lift_fight.fit_blade(rig, geometry, _chase_time)
	rig.update_terrain_trail(dt, false)
	var look_back := smoothstep(0.15, 0.55, _chase_time) * (1.0 - smoothstep(0.96, 1.69, _chase_time))
	rig.head.rotation.y += 1.04 * look_back
	_frame_chase(at)


func _frame_chase(at: Vector3) -> void:
	var camera := cam.camera
	var t := _chase_time
	if cam.first_person:
		cam.set_first_person(false)
	var feet := at / U
	var boarding := smoothstep(2.32, BOARD_LIFT, t)
	var follow_phase := smoothstep(4.83, 5.72, t)
	var reverse_view := smoothstep(5.54, 6.43, t)
	var glance_down := smoothstep(7.44, 8.32, t)
	var find_panel := smoothstep(8.47, 9.60, t)
	var approach_x := feet.x + lerpf(2.94, 1.91, boarding)
	var cabin_x := Lift.STREET.x + 1.30
	var eye_x := lerpf(approach_x, cabin_x, smoothstep(3.23, BOARD_LIFT, t))
	var doorway := smoothstep(142.55, 144.48, eye_x) * (1.0 - smoothstep(145.19, 146.88, eye_x))
	var eye_z := lerpf(clampf(feet.z - 1.85, -2.20, -1.26), -1.31, boarding)
	eye_z = lerpf(eye_z, -0.66, doorway)
	var eye_y := lerpf(2.42, 2.00, boarding)
	var run_view := Vector3(eye_x, eye_y, eye_z)
	var lift_view := Lift.STREET + Vector3(0.38, 2.12, -1.79)
	var panel_view := Lift.STREET + Vector3(0.74, 1.98, 0.18)
	var eye := run_view.lerp(lift_view, follow_phase).lerp(panel_view, find_panel)
	camera.global_position = eye * U
	var target_x := lerpf(feet.x - 4.8, Pursuit.THRESHOLD_X - 2.50, boarding)
	var show_parry := smoothstep(3.4, 4.65, t)
	var run_target := Vector3(target_x, 1.28, -0.10 + 0.36 * show_parry)
	var door_target := Vector3(Pursuit.THRESHOLD_X + 0.40, 1.35, 0.0)
	var fight_target := LiftFight.PHANTOM_AT + Vector3(0.30, lerpf(1.42, 0.67, glance_down), 0.36)
	var panel_target: Vector3 = arena.lift.indicator.global_position
	var chase_focus := run_target.lerp(door_target, follow_phase).lerp(fight_target, reverse_view)
	var focus := (chase_focus * U).lerp(panel_target, find_panel)
	camera.look_at(focus)
	camera.fov = lerpf(lerpf(62.0, 60.0, boarding) + reverse_view * 7.0, 34.0, find_panel)
	var impact_at := maxf(_lift_fight.parry_time, _lift_fight.slash_at)
	var impact_time := t - impact_at
	if impact_at >= 0.0 and impact_time >= 0.0 and impact_time < 0.24:
		camera.rotate_object_local(Vector3.BACK, sin(impact_time * 36.0) * 0.010 * exp(-16.0 * impact_time))
	var shake_time := t - LIFT_START
	if shake_time >= 0.0 and shake_time < 0.62:
		var decay := exp(-8.5 * shake_time)
		camera.global_position.y += sin(shake_time * 46.0) * 0.043 * U * decay
		camera.rotate_object_local(Vector3.BACK, sin(shake_time * 37.0) * 0.009 * decay)


func setup_random_monster_collision_test(seed_override := -1) -> void:
	_reset_waiting_waves()
	var p_pos := MonsterAudit.snap_to_walkable(nav, Vector3(38.0 * U, 0.0, 0.5 * U), Vector3(48.6 * U, 0.0, 3.0 * U), 0, 1.35)
	player.reset(Transform3D(Basis(Vector3.UP, -PI * 0.5), p_pos))
	player.rig.ground_height = 0.0
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(4)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("city_street", 4, s_val, false)
	var center_p := MonsterAudit.snap_to_walkable(nav, Vector3(50.0 * U, 0.0, 1.5 * U), Vector3(48.6 * U, 0.0, 5.0 * U), 1, 1.6)
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var dx := arng.randf_range(-0.4, 0.4) if i < 3 else arng.randf_range(-4.5, 4.5)
		var dz := arng.randf_range(-0.4, 0.4) if i < 3 else arng.randf_range(-3.6, 3.6)
		var sp := MonsterAudit.snap_to_walkable(nav, center_p + Vector3(dx, 0.0, dz), center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		_spawn_audit_ground_mob(roster[i], sp, i, -PI * 0.5)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies)
