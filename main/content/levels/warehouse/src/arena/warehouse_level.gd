extends "res://src/game/level.gd"

const Market := preload("res://warehouse/src/arena/warehouse_arena.gd")
const StreetAccess := preload("res://city_street/src/arena/street_access.gd")
const Freight := preload("res://warehouse/src/arena/warehouse_freight.gd")
const Sentinel := preload("res://src/game/arc_encounter.gd")
const Phantom := preload("res://src/game/shard_encounter.gd")
const MoveSolver := preload("res://core/move_solver.gd")
const KeycapPrompt = preload("res://ui/interaction/keycap_prompt.gd")
const Fixtures := preload("res://warehouse/src/arena/warehouse_fixtures.gd")
const Wall := preload("res://warehouse/src/arena/warehouse_wall.gd")
const Opening := preload("res://warehouse/src/arena/warehouse_intro.gd")
const BODY_RADIUS := 1.10
const BODY_HEIGHT := 3.80
const SENTINEL_BODY_HEIGHT := 2.8
const GATE_SENTINEL_RADIUS := 1.78
const GATE_LOUVER_CLEAR_Z := 0.14
const DOOR_OPEN := 8.86
const DOOR_FULLY_OPEN := 9.77
const ARRIVAL_START := 9.92
const DOOR_CLOSE := 12.90
const GATE_STAGING := [Vector3(-1.95, 0, -18.10), Vector3(2.18, 0, -18.25), Vector3(0, 0, -19.75)]

var _opening: Node
var _scene_clock := 0.0
var _ride_solid := -1
var _gate_open := 0.0
var _nav_gate_blocked := true
var _rng := RandomNumberGenerator.new()
var _spilled: Node3D
var _floor_chop: Variant = null
var _interaction_requested := false
var _exit_cast: Array[Node3D] = []
var _exit_start := Vector3.ZERO
var _exit_end := Vector3.ZERO
var _exit_walk_time := 0.0
var _exit_time := 0.0
var _exit_view_start := Vector2.ZERO
var _exit_camera_start := Transform3D.IDENTITY
var _exit_fov_start := 0.0
var _exit_was_first := true


func start_level() -> void:
	super.start_level()
	_post_start_level()


func start_level_async(loading: Node = null) -> void:
	if arena_node != null and is_instance_valid(arena_node):
		start_level()
		return
	await super.start_level_async(loading)
	_post_start_level()


func _post_start_level() -> void:
	for actor in _exit_cast:
		if is_instance_valid(actor):
			actor.queue_free()
	_exit_cast.clear()
	get_parent().get("hud").show()
	arena["camera_geometry"] = geometry
	player.rig.follow_platform_height = false
	projectiles.clear_all()
	_scene_clock = 0.0
	_ride_solid = -1
	_floor_chop = null
	_interaction_requested = false
	_reset_interactions()
	if not Freight.update_traffic(arena, 0.0, geometry):
		_refresh_geometry()
	for lamp: MeshInstance3D in arena["gate_lamps"]:
		lamp.hide()
	_move_gate(0.0)
	enemies[2].anchor_index = 0
	if _opening != null:
		_begin_combat()
		if MonsterAudit.is_enabled():
			setup_random_monster_collision_test.call_deferred()
		return
	_opening = Opening.new()
	add_child(_opening)
	_opening.setup(arena, player.rig, cam, get_parent().get("hud"))
	_opening.begin()
	for i in enemies.size():
		enemies[i].global_position = GATE_STAGING[i] * Market.U
		enemies[i].show()
		_stage_arrival(i, _opening.time, 0.0)
	if MonsterAudit.is_enabled():
		setup_random_monster_collision_test.call_deferred()


func is_in_cinematic() -> bool:
	return state in ["intro", "egress_reveal"]


func skip_cinematic() -> void:
	if state == "intro":
		if _opening != null:
			_opening.time = Opening.COMBAT_READY
		for i in enemies.size():
			var enemy = enemies[i]
			enemy.global_position = enemy.spawn_xf.origin
			enemy.rig.transform = enemy.spawn_rig_xf
			if i < 2:
				enemy.rig.rotation.y = 0.0
				enemy.rig.play_anim("idle")
				enemy.rig.set_track_speed(0.0, 0.0)
				enemy.rig._process(0.0)
			enemy.show()
		if enemies.size() > 2:
			enemies[2].anchor_index = 0
		_move_gate(0.0)
		for lamp: MeshInstance3D in arena["gate_lamps"]:
			lamp.hide()
		_begin_combat()
	elif state == "egress_reveal":
		player.rig.facing_override = false
		player.rig.move_command = Vector3.ZERO
		_move_rig(player.rig, _exit_end)
		var p := get_parent()
		if p != null:
			var h = p.get("hud")
			if h != null:
				h.show()
		state = "finished"
		state_t = 0.0


func step_cinematic(dt: float) -> bool:
	if state == "egress_reveal":
		_step_exit_reveal(dt)
		return true
	if state != "intro":
		return false
	_update_traffic(dt)
	var previous_time: float = _opening.time
	_opening.step(dt)
	var t: float = _opening.time
	if previous_time < Opening.ENTRY_IMPACT and t >= Opening.ENTRY_IMPACT:
		var gate: Node3D = arena["gate"]
		Snd.play_at("slam", gate.global_position, {"gain": 0.92, "rate": 0.72})
		for lamp: MeshInstance3D in arena["gate_lamps"]:
			lamp.show()
	_move_gate(_ease(DOOR_OPEN, DOOR_FULLY_OPEN, t)
		* (1.0 - _ease(DOOR_CLOSE, Opening.COMBAT_READY, t)))
	for index in enemies.size():
		_stage_arrival(index, t, dt)
	if t >= Opening.COMBAT_READY:
		_begin_combat()
	return true


func _begin_combat() -> void:
	_opening.finish()
	_move_gate(0.0)
	if not _nav_gate_blocked:
		nav = NavField.build(arena, Market.nav_spec(arena))
		_nav_gate_blocked = true
	for lamp: MeshInstance3D in arena["gate_lamps"]:
		lamp.hide()
	player.reset(arena["player_spawn"])
	player.rig.follow_platform_height = false
	cam.pitch = -0.065
	cam.snap(arena)
	for enemy in enemies:
		enemy.show()
	state = "fight"
	state_t = 0.0
	_keep_sentinels_clear()


func _ease(start: float, end: float, t: float) -> float:
	var x := clampf(inverse_lerp(start, end, t), 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _spawn_enemies() -> void:
	for finish in [Vector3(-2.8, 0, -4.7), Vector3(2.5, 0, -6.2)]:
		var enemy := Sentinel.new()
		add_child(enemy)
		enemy.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		_register_enemy(enemy, finish * Market.U)
	var phantom := Phantom.new()
	add_child(phantom)
	_register_enemy(phantom, arena["anchors"][0])


func _spawn_enemies_async(_loading: Node = null) -> void:
	var tree := get_tree()
	for finish in [Vector3(-2.8, 0, -4.7), Vector3(2.5, 0, -6.2)]:
		var enemy := Sentinel.new()
		add_child(enemy)
		enemy.use_ground_routes(sentinel_ground_move, sentinel_support_floor, sentinel_waypoint)
		_register_enemy(enemy, finish * Market.U)
		if tree != null:
			await tree.process_frame
	var phantom := Phantom.new()
	add_child(phantom)
	_register_enemy(phantom, arena["anchors"][0])
	if tree != null:
		await tree.process_frame


func _register_enemy(enemy, at: Vector3) -> void:
	enemy.level = self
	enemy.position = at
	enemy.spawn_xf = enemy.global_transform
	enemy.spawn_rig_xf = enemy.rig.transform
	enemies.append(enemy)


func _stage_arrival(index: int, t: float, dt: float) -> void:
	var start_t := ARRIVAL_START + index * 0.38
	var enemy = enemies[index]
	var duration := 2.08
	var finish: Vector3 = enemy.spawn_xf.origin
	var start: Vector3 = GATE_STAGING[index] * Market.U
	var progress := _ease(start_t, start_t + duration, t)
	var old: Vector3 = enemy.global_position
	enemy.global_position = start.lerp(finish, progress)
	if index < 2:
		var pace := old.distance_to(enemy.global_position) / maxf(dt, 0.001)
		var clip := "run" if pace > 0.28 and progress < 1.0 else "idle"
		if enemy.rig.current_anim != clip:
			enemy.rig.play_anim(clip)
		var heading := finish - start
		enemy.rig.rotation.y = atan2(heading.x, heading.z) * (1.0 - _ease(0.63, 1.0, progress))
		enemy.rig.set_track_speed(pace / Sentinel.SCALE, pace / Sentinel.SCALE)
	enemy.rig._process(dt)


func sentinel_ground_move(from: Vector3, goal: Vector3) -> Vector3:
	from.y = maxf(from.y, sentinel_support_floor(from))
	return _slide_sentinel_past_freight(from, super.sentinel_ground_move(from, goal))


func _slide_sentinel_past_freight(from: Vector3, goal: Vector3) -> Vector3:
	var resolved := goal
	if _gate_open < 0.65 and arena.has("gate_solid"):
		var gate_box: AABB = arena["solids"][arena["gate_solid"]]
		if gate_box.has_volume() and gate_box.position.y < resolved.y + SENTINEL_BODY_HEIGHT and gate_box.end.y > resolved.y:
			if MoveSolver.foot_overlaps(gate_box, resolved, GATE_SENTINEL_RADIUS, arena["solid_orientations"]):
				var safe_from := Vector3(from.x, resolved.y, maxf(from.z, gate_box.end.z + GATE_SENTINEL_RADIUS))
				resolved = MoveSolver.solve(safe_from, resolved, {"solids": [gate_box],
					"solid_orientations": arena["solid_orientations"],
					"radius": GATE_SENTINEL_RADIUS, "height": SENTINEL_BODY_HEIGHT,
					"step_up": 0.0, "clamp_y": Vector2(resolved.y, resolved.y)})
	for flow: Dictionary in arena["cargo_traffic"]:
		for flight: Dictionary in flow["lanes"]:
			var box: AABB = arena["solids"][flight["solid"]]
			if not box.has_volume() or box.position.y >= resolved.y + SENTINEL_BODY_HEIGHT or box.end.y <= resolved.y:
				continue
			if not MoveSolver.foot_overlaps(box, resolved, NAV_SENTINEL_RADIUS, arena["solid_orientations"]):
				continue
			# Moving freight can force a sidestep. The navigation surface still owns the foot height.
			from.y = resolved.y
			return MoveSolver.solve(from, resolved, {"solids": arena["solids"],
				"solid_orientations": arena["solid_orientations"],
				"radius": NAV_SENTINEL_RADIUS, "height": SENTINEL_BODY_HEIGHT,
				"step_up": 0.0, "clamp_y": Vector2(resolved.y, resolved.y)})
	return resolved


func _keep_sentinels_clear() -> void:
	var gate_closed := state == "fight" and _gate_open < 0.65 and arena.has("gate_solid")
	var gate_box: AABB = arena["solids"][arena["gate_solid"]] if gate_closed else AABB()
	var gate_visual_z := gate_box.end.z + GATE_LOUVER_CLEAR_Z
	for enemy in enemies:
		if not is_instance_valid(enemy) or not bool(enemy.get("alive")) or ActorSep.is_live_enemy_dormant(enemy):
			continue
		if String(enemy.get("kind")) == "phase":
			continue
		var orig_feet: Vector3 = enemy.ground_position()
		var feet: Vector3 = orig_feet
		feet.y = maxf(feet.y, sentinel_support_floor(feet))
		var cleared := _slide_sentinel_past_freight(feet, feet)
		var erig: Variant = enemy.get("rig")
		if gate_closed and gate_box.has_volume() and cleared.z >= gate_box.position.z \
				and absf(cleared.x - gate_box.get_center().x) <= gate_box.size.x * 0.5 + GATE_SENTINEL_RADIUS \
				and erig is Node3D:
			(erig as Node3D).global_position = cleared
			var inner_rig: Variant = erig.get("rig")
			var tip_node: Node3D = inner_rig.get("marker_tip") if inner_rig != null else null
			if tip_node != null:
				tip_node.force_update_transform()
				var tip_z := tip_node.global_position.z
				if tip_z < gate_visual_z:
					var pushed := Vector3(cleared.x, cleared.y, cleared.z + (gate_visual_z - tip_z) + 0.04)
					cleared = _slide_sentinel_past_freight(cleared, pushed)
		if not cleared.is_equal_approx(orig_feet):
			if enemy.has_method("apply_separation_pos"):
				enemy.apply_separation_pos(cleared)
			elif erig is Node3D:
				(erig as Node3D).global_position = cleared


func _clamp_enemy(_enemy) -> void:
	pass


func context() -> Dictionary:
	var ctx := super.context()
	ctx["projectile_geometry"] = geometry
	return ctx


func melee_clear(a: Vector3, b: Vector3) -> bool:
	return geometry.segment_clear(a, b)


func phase_visible(enemy) -> bool:
	for offset: Vector3 in [Vector3.ZERO, Vector3.UP, Vector3.LEFT * 0.62, Vector3.RIGHT * 0.62]:
		var sample: Vector3 = enemy.center() + offset
		if cam.camera.is_position_in_frustum(sample) and melee_clear(cam.camera.global_position, sample):
			return true
	return false


func choose_phase_point(enemy) -> int:
	var choices: Array[int] = []
	var target: Vector3 = player.rig.global_position
	for i in arena["anchors"].size():
		var at: Vector3 = arena["anchors"][i]
		if i == enemy.anchor_index or at.distance_to(target) < 4.2 or at.distance_to(target) > 48.0:
			continue
		var occupied := false
		for other in enemies:
			if other == enemy or not is_instance_valid(other) or not bool(other.get("alive")):
				continue
			if other.get("anchor_index") == i or other.get("_destination") == i or other.ground_position().distance_to(at) < 2.6:
				occupied = true
				break
		if not occupied and nav.can_stand(at, BODY_RADIUS) and melee_clear(enemy.center(), at + Vector3.UP * 2.4):
			choices.append(i)
	if choices.is_empty():
		return -1
	return enemy.pick_behind_anchor(choices) if enemy.has_method("pick_behind_anchor") else choices[_rng.randi_range(0, choices.size() - 1)]


func on_enemy_died(_enemy) -> void:
	if state == "fight" and alive_count() == 0:
		state = "egress"
		state_t = 0.0
		for lamp: MeshInstance3D in arena["gate_lamps"]:
			lamp.show()
		_stage_street_sentinels()


func can_advance() -> bool:
	return state == "finished"


func street_arrival_position() -> Vector3:
	return player.rig.global_position - arena.street_origin


func _stage_street_sentinels() -> void:
	for at: Vector3 in StreetAccess.FIRST_WAVE:
		var actor := Sentinel.new()
		actor.position = arena.street_origin + at * Market.U
		add_child(actor)
		actor.rig.rotation.y = StreetAccess.opening_sentinel_yaw(at)
		actor.rig.play_anim("idle")
		actor.rig._process(0.0)
		_exit_cast.append(actor)


func _begin_exit_reveal() -> void:
	state = "egress_reveal"
	state_t = 0.0
	_exit_time = 0.0
	_exit_start = player.rig.global_position
	_exit_end = arena.street_origin + StreetAccess.REVEAL_POSITION * Market.U
	_exit_walk_time = maxf((_exit_end.x - _exit_start.x) / (3.9 * Market.U), 0.4)
	_exit_view_start = Vector2(cam.yaw, cam.pitch)
	_exit_camera_start = cam.camera.global_transform
	_exit_fov_start = cam.camera.fov
	_exit_was_first = cam.first_person
	P.set_value("cam.mode", "first")
	cam.set_first_person(true)
	projectiles.clear_all()
	get_parent().get("hud").hide()


func _step_exit_reveal(dt: float) -> void:
	_exit_time += dt
	var progress := clampf(_exit_time / _exit_walk_time, 0.0, 1.0)
	var travel := 1.0 - pow(1.0 - progress, 1.34)
	var at := _exit_start.lerp(_exit_end, travel)
	at.z = lerpf(_exit_start.z, _exit_end.z, smoothstep(0.0, 0.46, progress))
	at.y = Market.support(at)
	var rig = player.rig
	var stride: Vector3 = (at - rig.global_position) / maxf(dt, 0.001)
	rig.move_command = Vector3(stride.x, 0, stride.z)
	rig.facing_override = true
	rig.facing_heading = -PI * 0.5
	rig.ground_height = at.y
	rig.advance(dt)
	_move_rig(rig, at)
	var steer := smoothstep(0.0, 0.6, _exit_time)
	cam.yaw = lerp_angle(_exit_view_start.x, -PI * 0.5, steer)
	cam.pitch = lerpf(_exit_view_start.y, lerpf(0.045, -0.034, smoothstep(0.4, 0.95, progress)), steer)
	var lens := cam.fp_transform()
	var blend := 1.0 if _exit_was_first else steer
	cam.camera.global_transform = _exit_camera_start.interpolate_with(lens, blend)
	cam.camera.fov = lerpf(_exit_fov_start, P.getf("cam.first_fov"), blend)
	if _exit_time >= _exit_walk_time + 0.60:
		state = "finished"
		state_t = 0.0


func player_can_act() -> bool:
	return state in ["fight", "egress"]


func step(dt: float, ctx: Dictionary) -> void:
	if player_can_act():
		_step_interactions(dt)
		var rig = player.rig
		var impact: Dictionary = player.blade_terrain.impact
		if rig.in_hit_window() and not impact.is_empty():
			var blade_probe := Vector3.UP * float(rig.blade_span().y)
			var direction: Vector3 = rig.weapon_xf * blade_probe - rig.weapon_prev_xf * blade_probe
			_apply_freight_hit(impact, direction)
	else:
		arena["cabinet_hint"].hide()
	_update_traffic(dt)
	_keep_sentinels_clear()
	ctx["projectile_geometry"] = geometry
	super.step(dt, ctx)
	_keep_sentinels_clear()
	if state != "egress":
		return
	_move_gate(_ease(0.26, 1.58, state_t))
	var rig = player.rig
	var at: Vector3 = rig.global_position / Market.U
	if at.x >= Market.RAMP_START.x and at.y >= Market.REVEAL_HEIGHT and absf(at.z - Market.RAMP_START.z) <= 3.3 \
		and not rig.is_attacking and rig.dash_time <= 0.0 and rig.jump_state in ["GROUND", "LANDING"]:
		_begin_exit_reveal()


func _move_gate(amount: float) -> void:
	if is_equal_approx(_gate_open, amount):
		return
	var gate: Node3D = arena["gate"]
	var delta := Vector3.UP * (amount - _gate_open) * Market.GATE_TRAVEL * Market.U
	var index: int = arena["gate_solid"]
	var prev: AABB = arena["solids"][index]
	gate.position.y = (Market.GATE_CENTER.y + amount * Market.GATE_TRAVEL) * Market.U
	arena["solids"][index] = AABB(prev.position + delta, prev.size)
	if not geometry.translate_box(prev, delta):
		_refresh_geometry()
	_gate_open = amount
	if state != "intro":
		if _gate_open >= 0.95 and _nav_gate_blocked:
			nav = NavField.build(arena, Market.nav_spec(arena))
			_nav_gate_blocked = false
		elif _gate_open <= 0.05 and not _nav_gate_blocked:
			nav = NavField.build(arena, Market.nav_spec(arena))
			_nav_gate_blocked = true


func _update_traffic(dt: float) -> void:
	var before := AABB()
	var before_yaw := Basis.IDENTITY
	if _ride_solid >= 0 and player_can_act() and player.alive:
		before = arena["solids"][_ride_solid]
		before_yaw = arena["solid_orientations"].get(before, Basis.IDENTITY)
	_scene_clock += dt
	if not Freight.update_traffic(arena, _scene_clock, geometry, dt):
		_refresh_geometry()
	if before.has_volume():
		_ride_traffic(before, before_yaw)


func _ride_traffic(before: AABB, before_yaw: Basis) -> void:
	var rig = player.rig
	var old: Vector3 = rig.global_position
	if rig.jump_state not in ["GROUND", "LANDING"] or not _on_deck(old, before, {before: before_yaw}):
		_ride_solid = -1
		return
	var deck: AABB = arena["solids"][_ride_solid]
	var carry := deck.get_center() - before.get_center()
	var other_solids: Array = arena["solids"].duplicate()
	other_solids[_ride_solid] = AABB()
	var target := old + carry
	var resolved := MoveSolver.solve(old, target, _player_motion_spec(other_solids))
	_move_rig(rig, resolved)
	if not _on_deck(resolved, deck, arena["solid_orientations"]):
		_ride_solid = -1
		rig.jump_state = "AIR"
		rig.jump_t = 0.0
		rig.vertical_velocity = minf(0.0, rig.vertical_velocity)
	else:
		rig.ground_height = deck.end.y


func _on_deck(feet: Vector3, deck: AABB, orientations: Dictionary) -> bool:
	return absf(feet.y - deck.end.y) < 0.085 and MoveSolver.foot_overlaps(deck, feet, BODY_RADIUS * 0.82, orientations)


func _capture_deck(rig) -> void:
	_ride_solid = -1
	if rig.jump_state not in ["GROUND", "LANDING"]:
		return
	for flow: Dictionary in arena["cargo_traffic"]:
		for flight: Dictionary in flow["lanes"]:
			var id: int = flight["solid"]
			var deck: AABB = arena["solids"][id]
			if _on_deck(rig.global_position, deck, arena["solid_orientations"]):
				_ride_solid = id
				return


func _player_motion_spec(solids: Array) -> Dictionary:
	return {"solids": solids, "solid_orientations": arena["solid_orientations"],
		"radius": BODY_RADIUS, "height": BODY_HEIGHT,
		"step_up": 0.45, "clamp_y": Vector2(0.0, INF)}


func _move_rig(rig, resolved: Vector3) -> void:
	var delta: Vector3 = resolved - rig.global_position
	rig.global_position = resolved
	rig.weapon_xf.origin += delta
	player._swing_cur_xf.origin += delta


func _refresh_geometry() -> void:
	geometry = LevelGeometry.build(arena)
	arena["camera_geometry"] = geometry


func _reset_interactions() -> void:
	var changed := false
	for entry: Dictionary in arena["breakable_freight"]:
		if not entry["broken"]:
			continue
		entry["broken"] = false
		arena["solids"][entry["solid"]] = entry["bounds"]
		var crate: Node3D = entry["crate"]
		var shape: CollisionShape3D = entry["shape"]
		crate.show()
		if entry["flying"]:
			arena["solid_orientations"][entry["bounds"]] = crate.basis
		else:
			entry["remnant"].hide()
			entry["remnant_body"].set_deferred("collision_layer", 0)
		shape.set_deferred("disabled", false)
		changed = true
	for cabinet: Dictionary in arena["wall_cabinets"]:
		cabinet["target"] = false
		if not is_zero_approx(cabinet["travel"]):
			Fixtures.move(cabinet, arena, geometry, 0.0)
			changed = true
	for device: Dictionary in arena["wall_devices"]:
		device["target"] = false
		device["travel"] = 0.0
		Wall.update(device, 0.0)
	arena["cabinet_hint"].hide()
	if is_instance_valid(_spilled):
		_spilled.free()
		_spilled = null
	if changed:
		_refresh_geometry()
		nav = NavField.build(arena, Market.nav_spec(arena))
		_nav_gate_blocked = _gate_open < 0.95


func _step_interactions(dt: float) -> void:
	var activate := _interaction_requested
	_interaction_requested = false
	var hint: Label3D = arena["cabinet_hint"]
	hint.hide()
	var indexed := true
	for cabinet: Dictionary in arena["wall_cabinets"]:
		var travel: float = cabinet["travel"]
		var step_to := move_toward(travel, 1.0 if cabinet["target"] else 0.0, dt * 1.65)
		if not is_equal_approx(travel, step_to) and not Fixtures.move(cabinet, arena, geometry, step_to):
			indexed = false
	for device: Dictionary in arena["wall_devices"]:
		Wall.update(device, dt)
	if not indexed:
		_refresh_geometry()
	if not player.alive:
		return
	var chosen := {}
	var best := INF
	var look: Vector3 = -cam.camera.global_basis.z
	var eye: Vector3 = cam.camera.global_position
	for fixture: Dictionary in arena["wall_cabinets"] + arena["wall_devices"]:
		var target := 1.0 if fixture["target"] else 0.0
		if not is_equal_approx(fixture["travel"], target):
			continue
		var button: Marker3D = fixture["control"]
		var point := button.global_position
		var toward := point - eye
		var distance: float = player.rig.global_position.distance_to(point)
		if distance > 2.58 * Market.U or look.dot(toward.normalized()) < 0.74:
			continue
		if distance < best and geometry.segment_clear(eye, point):
			best = distance
			chosen = fixture
	if chosen.is_empty():
		return
	var control: Marker3D = chosen["control"]
	if activate:
		chosen["target"] = not chosen["target"]
		Snd.play_at("ping", control.global_position, {"gain": 0.36, "rate": 0.79 if chosen["target"] else 0.64})
	else:
		hint.global_position = control.global_position + Vector3.UP * 0.23
		KeycapPrompt.present(hint, B.event_text("interact"))


func _apply_freight_hit(hit: Dictionary, direction: Vector3) -> bool:
	var bounds: Variant = hit.get("bounds")
	if bounds is not AABB:
		return false
	for entry: Dictionary in arena["breakable_freight"]:
		if entry["broken"] or not (entry["bounds"] as AABB).is_equal_approx(bounds):
			continue
		entry["broken"] = true
		var id: int = entry["solid"]
		var flying: bool = entry["flying"]
		arena["solids"][id] = AABB() if flying else entry["remains"]
		if flying:
			arena["solid_orientations"].erase(bounds)
			arena["cargo_exhaust"].multimesh.set_instance_transform(entry["exhaust_slot"], Freight.EXHAUST_OFF)
		var cargo: Node3D = entry["crate"]
		var shape: CollisionShape3D = entry["shape"]
		cargo.hide()
		shape.set_deferred("disabled", true)
		if not flying:
			entry["remnant"].show()
			entry["remnant_body"].set_deferred("collision_layer", LevelDeath.WORLD_LAYER)
			nav = NavField.build(arena, Market.nav_spec(arena))
			_nav_gate_blocked = _gate_open < 0.95
		if _ride_solid == id:
			_ride_solid = -1
			var rig = player.rig
			rig.jump_state = "AIR"
			rig.jump_t = 0.0
			rig.vertical_velocity = minf(0.0, rig.vertical_velocity)
		if _floor_chop != null and _floor_chop["solid"] == id:
			_floor_chop = null
		_refresh_geometry()
		if not is_instance_valid(_spilled):
			_spilled = Node3D.new()
			_spilled.name = "FreightSalvage"
			add_child(_spilled)
		var tangent := direction.slide(Vector3.UP).normalized()
		if tangent.is_zero_approx():
			var normal: Vector3 = hit["normal"]
			tangent = -normal.slide(Vector3.UP).normalized()
		var materials: Dictionary = arena["freight_drop_materials"]
		var velocity: Vector3 = entry.get("velocity", Vector3.ZERO)
		var cut := direction.normalized()
		if cut.is_zero_approx():
			cut = -(hit["normal"] as Vector3)
		Fixtures.spill(_spilled, arena["freight_piece_models"], entry["loadout"], cargo.global_transform,
			hit["point"], cut, velocity, shape.get_parent())
		if flying:
			Fixtures.drop_carrier(_spilled, materials, cargo.global_transform, velocity, tangent)
		Snd.play_at("clang", hit["point"], {"gain": 0.85, "rate": 0.62})
		Fx.spark(hit["point"], hit["normal"], 0.85)
		return true
	return false


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and player_can_act() and not get_parent()._menus_open():
		_interaction_requested = true
		return
	if event.is_action_pressed("attack_light") and player_can_act():
		_start_floor_chop()


func _start_floor_chop() -> void:
	var scene := get_parent()
	if not cam.first_person or cam.pitch > -0.70 or scene._menus_open():
		return
	if scene.get("_mouse_capture_enabled") and not scene.get("_owns_mouse_capture"):
		return
	var rig = player.rig
	if rig.jump_state not in ["GROUND", "LANDING"]:
		return
	var eye := cam.camera.global_position
	var hit: Dictionary = geometry.raycast(eye, eye - cam.camera.global_basis.z * (3.7 * Market.U))
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.95:
		return
	var bounds: AABB = hit["bounds"]
	var feet: Vector3 = rig.global_position
	if absf(feet.y - bounds.end.y) > 0.10:
		return
	for entry: Dictionary in arena["breakable_freight"]:
		if entry["broken"] or not (entry["bounds"] as AABB).is_equal_approx(bounds):
			continue
		var serial: int = player.swing_serial
		player._attack("heavy", 0.0)
		if player.swing_serial != serial:
			# The short downward action starts from a planted stance on the lid.
			rig.move_command = Vector3.ZERO
			rig._vel_h = Vector3.ZERO
			var yaw: Basis = arena["solid_orientations"].get(bounds, Basis.IDENTITY)
			_floor_chop = {"solid": entry["solid"],
				"offset": yaw.transposed() * ((hit["point"] as Vector3) - bounds.get_center())}
			get_viewport().set_input_as_handled()
		return


func _aim_floor_chop() -> void:
	if _floor_chop == null:
		return
	var rig = player.rig
	if not rig.is_attacking:
		_floor_chop = null
		return
	var elapsed: float = rig.attack_elapsed
	var strike: float = (rig.attack_hit_from + rig.attack_hit_to) * 0.5
	var weight := smoothstep(rig.attack_hit_from * 0.40, strike, elapsed)
	weight *= 1.0 - smoothstep(strike + 0.018, rig.attack_hit_to + 0.17, elapsed)
	if weight <= 0.001:
		return
	rig.body.position.y -= 0.13 * weight
	rig._update_legs(0.0, 0.0)
	var authored: Transform3D = rig.weapon_spin.global_transform
	var deck: AABB = arena["solids"][_floor_chop["solid"]]
	var yaw: Basis = arena["solid_orientations"].get(deck, Basis.IDENTITY)
	var target_point: Vector3 = deck.get_center() + yaw * (_floor_chop["offset"] as Vector3)
	var toward := target_point - Vector3.UP * 0.12 - authored.origin
	var axis := toward.normalized()
	var x := authored.basis.x.slide(axis).normalized()
	if x.is_zero_approx():
		x = rig.global_basis.x.slide(axis).normalized()
	var target := authored
	target.basis = Basis(x, axis, x.cross(axis).normalized()).scaled(authored.basis.get_scale())
	var blade_length: float = rig.blade_span().y * authored.basis.get_scale().y
	target.origin += axis * clampf(toward.length() - blade_length + 0.05, 0.0, 0.42 * Market.U)
	rig.apply_terrain_blade(authored.interpolate_with(target, weight), Vector3.ZERO)


func constrain_player(previous: Vector3) -> void:
	var rig = player.rig
	var target: Vector3 = rig.global_position
	var resolved := MoveSolver.solve(previous, target, _player_motion_spec(arena["solids"]))
	var ramp := Market.support(resolved)
	var support := maxf(ramp, MoveSolver.floor_at(resolved, arena["solids"], BODY_RADIUS, INF, arena["solid_orientations"]))
	if target.y > previous.y and resolved.y < target.y - 0.025:
		rig.vertical_velocity = 0.0
	if rig.jump_state in ["GROUND", "LANDING"] and absf(previous.y - Market.support(previous)) <= 0.14:
		resolved.y = support
	elif rig.jump_state == "AIR" and rig.vertical_velocity <= 0.0 and resolved.y <= support + 0.025:
		resolved.y = support
		rig.jump_state = "LANDING"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	elif rig.jump_state in ["GROUND", "LANDING"] and resolved.y > support + 0.025:
		rig.jump_state = "AIR"
		rig.jump_t = 0.0
		rig.vertical_velocity = 0.0
	rig.ground_height = support
	_move_rig(rig, resolved)
	_capture_deck(rig)
	_aim_floor_chop()


func setup_random_monster_collision_test(seed_override := -1) -> void:
	if state == "intro":
		skip_cinematic()
	_clear_enemies()
	var p_pos := Vector3(0.0, 0.0, 0.8) * Market.U
	player.reset(Transform3D(Basis.IDENTITY, p_pos))
	player.rig.ground_height = 0.0
	P.set_value("rules.god_mode", true)
	var s_val := seed_override if seed_override >= 0 else MonsterAudit.seed_for_level(3)
	var arng := RandomNumberGenerator.new()
	arng.seed = s_val
	_monster_audit = MonsterAudit.begin_audit("warehouse", 3, s_val, false)
	var center_p := Vector3(0.0, 0.0, -8.6) * Market.U
	var roster := MonsterAudit.build_mixed_roster(arng, 7)
	for i in roster.size():
		var rad := arng.randf_range(0.15, 0.65) if i < 3 else arng.randf_range(1.2, 4.6)
		var ang := arng.randf_range(0.0, TAU)
		var sp := MonsterAudit.snap_to_walkable(nav, center_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), center_p, i, 1.32)
		sp.y = sentinel_support_floor(sp)
		_spawn_audit_ground_mob(roster[i], sp, i, PI)
	total_enemies = _count_countable_enemies()
	state = "fight"
	state_t = 0.0
	ActorSep.resolve_live_enemies_xz(enemies)
