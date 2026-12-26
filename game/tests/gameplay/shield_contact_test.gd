extends "res://tests/gameplay/combat_contact_test.gd"
## 使用正式盾牌、动画树、射线和受击流程。固定姿势的测试不靠手填一个“已格挡”的结果。
const Shield := preload("res://action/scripts/shield_trace.gd")


func _run() -> void:
	if "--fresh" not in OS.get_cmdline_user_args():
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	await _frame(34)
	_hero.cam_yaw = 0.0
	_hero.cam_pitch = 0.0
	_hero.camera_pivot.rotation = Vector3.ZERO
	await _directions()
	await _feedback()
	await _soldiers()
	await _shield_column()
	await _watch()
	await _flight_steps()
	await _live_cover()
	_check(Shield._raised == 0, "释放角色和收盾后，不遗留任何挡箭区域")
	print("[盾面] 核对 ", _checks, " 项，失败 ", _errors)
	print("[盾面] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _cast(actor: CharacterBody3D, height: float, side := Vector3.FORWARD, offset := 0.0) -> Dictionary:
	var center := actor.global_position + Vector3(offset, height, 0)
	var delta := side.normalized() * 1.45
	var q := PhysicsRayQueryParameters3D.create(center + delta, center - delta, Trace.BODY_MASK)
	q.hit_from_inside = true
	return Shield.cast(actor.get_world_3d().direct_space_state, q)


func _raise(which: String) -> void:
	_hero.block_dir_keep = which
	_hero.last_mouse_relative = Vector2.ZERO
	_button(true, MOUSE_BUTTON_RIGHT)
	_check(not _cast(_hero, 1.33).has("shield"), "起手尚未架稳 " + which)
	await _frame(23)


func _lower() -> void:
	_button(false, MOUSE_BUTTON_RIGHT)
	if _hero.melee.guarding():
		var covered := _cast(_hero, 1.33).has("shield")
		await _frame(54)
		_check(_hero.melee.guarding() and _cast(_hero, 1.33).has("shield") == covered, "末姿期间盾面仍按实际方向挡箭")
		await _frame(9)
	_check(not _cast(_hero, 1.33).has("shield"), "开始收势撤去挡箭判定")
	await _frame(19)


func _directions() -> void:
	for id in Profile.using_style("shield"):
		_kit.equip([SWORD, id], SWORD, id, "", "waist", false)
		await _frame(16)
		await _raise("down")
		var center := _cast(_hero, 1.33)
		_check(center.get("shield") == _kit.rig.parts[id] and center.normal.is_normalized(), id + " 正面击中盾面")
		for h: float in [0.25, 0.75, 1.76]:
			var exposed := _cast(_hero, h)
			_check(exposed.get("collider") == _hero and not exposed.has("shield"), "%s 露出部位 %.2f" % [id, h])
		for axis: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
			var flank := _cast(_hero, 1.33, axis)
			_check(flank.get("collider") == _hero and not flank.has("shield"), id + " 后方与正侧方不挡")
		await _lower()
		await _raise("up")
		_check(_cast(_hero, 1.76).has("shield") and not _cast(_hero, 1.25).has("shield"), id + " 上举护头，胸腹露出")
		await _lower()
		for dir: String in ["left", "right"]:
			var side := Vector3.LEFT if dir == "left" else Vector3.RIGHT
			await _raise(dir)
			var oblique := side * tan(deg_to_rad(55.0))
			# 右架时左臂横跨身体。短盾的外缘到不了宽盾的位置，不能把空处算作盾面。
			var small := dir == "right" and id in ["w_qin_shield_liu","w_qin_shield_mu","w_qin_shield_ye","w_qin_shield_qi"]
			_check(_cast(_hero, 1.33, Vector3.FORWARD + oblique).has("shield") == (not small)
					and not _cast(_hero, 1.33, Vector3.FORWARD - oblique).has("shield"), id + dir + " 斜射迎盾与绕盾")
			if dir == "right" and id in ["w_shield_t1","w_shield_t3"]:
				var grazes := _cast(_hero, 1.33, Vector3.FORWARD - side).has("shield")
				_check(grazes == (id == "w_shield_t3"), id + " 45 度擦边，宽盾才拦住")
			_check(_cast(_hero, 1.36, Vector3.FORWARD, side.x * 0.36).has("shield") == (not small), id + dir + " 对照距中线 36 厘米的盾沿")
			if small:
				_check(_cast(_hero,1.36,Vector3.FORWARD,0.22).has("shield"),id + " 小盾仍截住 22 厘米处来箭")
				_check(_cast(_hero,1.33,Vector3.FORWARD + side * tan(deg_to_rad(32.0))).has("shield"),
						id + " 小盾挡住 32 度正斜射")
			await _lower()
	_kit.equip([SWORD, OFF], SWORD, "", "", "waist", false)
	await _frame(16)
	await _raise("down")
	_check(not _cast(_hero, 1.33).has("shield"), "手持单剑，背盾不提供主动防护")
	await _lower()


func _feedback() -> void:
	_kit.equip([SWORD, OFF], SWORD, OFF, "", "waist", false)
	await _frame(16)
	await _raise("down")
	var h := float(_hero.health)
	var count := _practice.count("盾防")
	var shield: MeshInstance3D = _kit.rig.parts[OFF]
	var impact := _cast(_hero, 1.33)
	if not impact.has("shield"):
		_check(false, "缺少盾牌接触点")
		return
	# 斜着看过去，落点应该在真实盾面而非角色中心或包围盒前平面。
	var local := shield.to_local(impact.position)
	_check(shield.get_aabb().grow(0.001).has_point(local) and absf(local.z - shield.get_aabb().position.z) > 0.001, "命中点在弧形盾面")
	for kind: String in ["bow", "crossbow", "throw"]:
		_check(not Flight.resolve(impact, _dummy, 15.0, Vector3.BACK * Flight.SPEED[kind], _kit.rig.ARROW, kind)
				and _hero.health == h, kind + " 撞盾没有生命伤害")
	_check(_practice.count("盾防") == count + 3, "每次实际格挡仅结算一次")
	var rack := shield.get_node("LodgedArrows")
	_check(rack.get_child_count() == 2, "箭与弩矢插入，掷矛不伪装成箭")
	for arrow: MeshInstance3D in rack.get_children():
		var tip := arrow.to_global(Vector3.RIGHT * arrow.get_aabb().end.x)
		_check(tip.distance_to(impact.position + Vector3.BACK * 0.035) < 0.001, "箭尖按准确落点嵌入")
	for i in 5:
		Flight.lodge(impact, _kit.rig.ARROW, Vector3.BACK * 46.0, "bow")
	_check(rack.get_child_count() == Flight.MAX_ARROWS, "同一面盾限制留箭数量")
	var stuck := rack.get_child(0) as Node3D
	var old := stuck.global_position
	await _frame(4)
	_check(_hero._guard_recoil.pulse > 0.1 and old.distance_to(stuck.global_position) > 0.001, "盾随受力回弹，留箭跟随")
	await _shot("ShieldImpact", Vector3(1.33, 1.65, -2.55), 1.23)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1.5, 2.4, 0.05)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = _hero.global_position + Vector3.UP * 1.2 + Vector3.FORWARD * 0.77
	await _frame(3)
	_check(_cast(_hero, 1.33).get("collider") == wall, "先碰墙就不能再判到后方盾牌")
	wall.queue_free()
	await _frame(15)
	var leg := _cast(_hero, 0.49)
	_check(Flight.resolve(leg, _dummy, 10.0, Vector3.BACK * 46.0) and _hero.health < h
			and _practice.count("盾防") == count + 3, "同一持盾者腿部中箭会受伤，不能加盾防")
	await _lower()
	await _frame(17)


func _soldiers() -> void:
	var point := _hero.global_position + Vector3.FORWARD * 7.0
	for division in [1, 3]:
		var guard := _spawn({"weapon":SWORD, "shield":OFF, "division":division, "tier":4}, true, point)
		guard.face(Vector2.UP, 1.0)
		guard.melee.defend("down")
		guard._show_phase()
		guard._guard_left = 5.0
		guard.melee.advance(0.26)
		await _frame(26)
		var height := Flight.field_goal(guard, _hero.global_position, "bow").y - point.y
		var hit := _cast(guard, height)
		_check(hit.has("shield") and not Flight.resolve(hit, _hero, 8.0, Vector3.BACK * 46.0, _kit.rig.ARROW, "bow")
				and guard.health == guard.maximum, "野战步骑兵盾位随鞍位改变 %s" % division)
		await _frame(4)
		_check(guard._recoil != null and guard._recoil.pulse > 0.0, "野战受盾击反馈")
		var leg := _cast(guard, 0.57)
		_check(Flight.resolve(leg, _hero, 8.0) and guard.health < guard.maximum, "野战盾下受击")
		guard.queue_free()
		await _frame(3)
	var trainer := Training.instantiate() as CharacterBody3D
	trainer.weapon_id = SWORD
	trainer.shield_id = OFF
	trainer.test_stationary = true
	trainer.test_block_only = true
	trainer.test_block_dir = "down"
	_scene.add_child(trainer)
	trainer.global_position = _hero.global_position + Vector3.BACK * 5.0
	trainer.target = _hero
	await _frame(57)
	var front := _cast(trainer, 1.32)
	_check(front.has("shield") and not Flight.resolve(front, _hero, 8.0), "独立陪练同样按盾面格挡")
	_check(Flight.resolve(_cast(trainer, 0.5), _hero, 8.0), "独立陪练腿部没有被盾遮住")
	trainer.queue_free()
	await _frame(3)


func _shield_column() -> void:
	var base := _hero.global_position + Vector3.RIGHT * 7.5
	var first := _spawn({"weapon":SWORD, "shield":OFF, "tier":3}, true, base)
	var last := _spawn({"weapon":SWORD, "shield":OFF, "tier":3}, true, base + Vector3.BACK * 1.8)
	for actor in [first,last]:
		actor.face(Vector2.UP, 1.0)
		actor.melee.defend("down")
		actor._show_phase()
		actor.melee.advance(0.27)
	await _frame(25)
	var space := first.get_world_3d().direct_space_state
	var start := base + Vector3.UP * 1.30 + Vector3.FORWARD * 1.8
	var end := start + Vector3.BACK * 4.5
	var q := PhysicsRayQueryParameters3D.create(start, end, Trace.BODY_MASK)
	var hit := Shield.cast(space, q)
	_check(hit.has("shield") and hit.collider == first, "纵列两面盾只命中前盾")
	q.exclude = [first.get_rid()]
	hit = Shield.cast(space, q)
	_check(hit.has("shield") and hit.collider == last, "排除射手也排除自己的盾，仍可击中后盾")
	q.exclude = []
	hit = Shield.cast(space, q)
	_check(hit.has("shield") and hit.collider == first, "上一发的排除条件不影响下一发")
	first.melee.defend("up")
	hit = Shield.cast(space, q)
	_check(not hit.has("shield") and hit.collider == first, "换向空当先碰前排身体，不借后排的盾挡箭")
	first.melee.defend("down")
	first.melee.advance(0.2)
	first._rig.parts[OFF].hide()
	_check(not Shield.cast(space, q).has("shield"), "隐藏的盾牌不能截箭")
	first._rig.parts[OFF].show()
	first.take_damage(300.0, "projectile", _hero)
	await _frame(3)
	hit = Shield.cast(space, q)
	_check(first.is_dead() and hit.has("shield") and hit.collider == last, "前排倒地后，后排盾面可接下一箭")
	last.melee.defend("")
	await _frame(3)
	_check(not Shield.cast(space,q).has("shield") and Shield._raised == 0, "收盾与倒地都清掉检测面")
	first.queue_free()
	last.queue_free()
	await _frame(3)


func _watch() -> void:
	var here := _hero.global_position + Vector3.RIGHT * 6.0
	var guard := _spawn({"weapon":SWORD, "shield":OFF, "tier":6}, true, here)
	var bow := _spawn({"ranged":BOW, "division":2}, false, here + Vector3.FORWARD * 13)
	guard.face(Vector2.DOWN, 1.0)
	bow.face(Vector2.DOWN, 1.0)
	guard._rng.seed = 1
	bow._shot.begin("bow", BOW)
	bow._shot._enter("hold")
	await _frame(3)
	guard.watch_shot(bow, 13.0, 0.6)
	_check(not guard.cover.active, "背后来箭准备没有透视反应")
	guard.face(Vector2.UP, 1.0)
	bow.face(Vector2.UP, 1.0)
	guard.watch_shot(bow, 13.0, 0.6)
	_check(not guard.cover.active, "弓手朝别处瞄准不会触发举盾")
	bow.face(Vector2.DOWN, 1.0)
	guard.watch_shot(bow, 13.0, 0.02)
	_check(not guard.cover.active, "观察抬弓后保留反应时间")
	var ground := func(_x, _z): return here.y
	for tick in 41:
		guard.step(1.0 / 60.0, bow.point(), bow, false, true, ground)
		await physics_frame
	_check(guard.cover.active and guard.melee.guarding() and guard._animation.current_animation == Fighter.Cover.STEP
			and guard.velocity.length() > 0.1 and guard.velocity.length() < guard.speed, "野战步兵举盾减速推进")
	var contact := _cast(guard, 1.29)
	_check(contact.has("shield"), "推进中可见的盾面也能挡箭")
	if contact.has("shield"):
		_moving_contact(guard, contact.position)
	var rng_state := guard._rng.state
	for tick in 10:
		guard.step(1.0 / 60.0, guard.point(), bow, false, true, ground)
		await physics_frame
	_check(not guard._animation.is_playing() and guard.melee.guarding() and guard.velocity.is_zero_approx(),
			"举盾原地站定时不空踏步")
	for tick in 9:
		guard.step(1.0 / 60.0, bow.point(), bow, false, true, ground)
		await physics_frame
	_check(guard._animation.is_playing() and guard._animation.current_animation == Fighter.Cover.STEP
			and guard.velocity.length() > 0.1 and guard._rng.state == rng_state, "重新迈步仍保持同一次防御决定")
	var hold := guard._guard_left
	bow._shot.committed = true
	for tick in 7:
		guard.step(1.0 / 60.0, guard.point(), bow, false, true, ground)
		await physics_frame
	_check(guard.melee.guarding() and guard._guard_left < hold and guard.velocity.is_zero_approx(), "箭离弦后仍短暂留防，不读在途飞箭")
	for tick in 43:
		guard.step(1.0 / 60.0, guard.point(), bow, false, true, ground)
		await physics_frame
	_check(not guard.cover.active and not guard.melee.guarding(), "威胁结束正常收回盾牌")
	guard.queue_free()
	bow.queue_free()
	await _frame(3)


## 在真实持盾步态上重现人物胶囊追过上一物理步的箭尖，保留原命中位置和低射空隙。
func _moving_contact(guard: Fighter, face: Vector3) -> void:
	var space := guard.get_world_3d().direct_space_state
	var axis := Vector3.BACK
	var step := 1.0 / 60.0
	var distance := -guard.velocity.dot(axis) * step
	var start := face + axis * (distance * 0.90)
	var q := PhysicsRayQueryParameters3D.create(start,start + axis * 0.7,Trace.BODY_MASK)
	q.hit_from_inside = true
	var raw := space.intersect_ray(q)
	_check(distance > 0.01 and raw.get("collider") == guard and raw.position.is_equal_approx(start), "盾向前超过箭尖，箭尖已在移动胶囊内")
	var hit := Shield.cast(space,q,step)
	_check(hit.has("shield") and hit.collider==guard and face.distance_to(hit.position) < 0.001,
			"移动盾扫过箭尖，仍按实际盾面落点拦截")
	_check(not Shield.cast(space,q).has("shield") and not Shield.cast(space,q,step * 0.2).has("shield"),
			"首次离手及不足以跨过箭尖的位移不向后借盾")
	q.from.y = guard.global_position.y + 0.46
	q.to = q.from + axis * 0.7
	var low := Shield.cast(space,q,step)
	_check(low.get("collider") == guard and not low.has("shield"), "补查移动时不扩大盾下覆盖")


func _flight_steps() -> void:
	_kit.equip([SWORD, OFF], SWORD, OFF, "", "waist", false)
	await _frame(16)
	await _raise("down")
	var target := _hero.global_position + Vector3.UP * 1.33
	var start := target + Vector3.FORWARD * 9.0
	for kind: String in ["bow","crossbow","throw"]:
		var visual: Mesh = _kit.rig.mesh_for(THROW) if kind == "throw" else _kit.rig.ARROW
		var previous := Vector3.INF
		for hz: int in [30, 60, 120, 240]:
			var bolt := Flight.new()
			bolt.launch_at(_dummy, visual, start, kind, 10.0, target)
			var contact := {}
			var aligned := true
			var at := start
			for tick in hz:
				contact = bolt.sweep(1.0 / hz)
				if not contact.is_empty():
					break
				var tip := bolt.to_global(Vector3.RIGHT * bolt.get_aabb().end.x)
				var t := (tick + 1.0) / hz + bolt._reach / float(Flight.SPEED[kind])
				var expected := Flight.step(start, Flight.velocity_for(start,target,kind,true), t)
				aligned = aligned and tip.distance_to(expected) < 0.001
				at = tip
			var same := not previous.is_finite() or previous.distance_to(contact.get("position", Vector3.INF)) < 0.004
			_check(aligned and same and contact.has("shield") and at.z <= contact.position.z,
					"%s %d 物理步，模型尖端和轨迹一致，盾面落点差小于 4 毫米" % [kind, hz])
			previous = contact.get("position", Vector3.INF)
			bolt.queue_free()
	await _lower()
	# 刚离弦的一步也覆盖箭头已经伸出的那一截。
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.8, 1.0, 0.01)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = start + Vector3.BACK * 0.45
	await _frame(2)
	var quick := Flight.new()
	quick.launch_at(_dummy, _kit.rig.ARROW, start, "bow", 10.0, target)
	_check(quick.sweep(1.0 / 240.0).get("collider") == wall, "初始箭尖已伸出薄障碍，首步仍能截住")
	quick.queue_free()
	wall.queue_free()
	await _frame(3)


func _live_cover() -> void:
	var trainer := Training.instantiate() as CharacterBody3D
	trainer.weapon_id = SWORD
	trainer.shield_id = OFF
	trainer.test_stationary = true
	trainer.block_chance = 1.0
	trainer.reaction_time = 0.25
	trainer.position = _hero.global_position + Vector3.FORWARD * 10.0
	_scene.add_child(trainer)
	trainer.target = _hero
	_check(_gear.setup(null) and _gear.add(BOW) and _gear.put_on(BOW) and _gear.add(ARROWS)
			and _gear.put_on(ARROWS) and _gear.primary() == BOW and _gear.arrow_count(ARROWS) == 30, "临时行囊装备弓和满袋箭")
	_gear.quiver = "rear"
	_kit.ranged.consume = _pay
	_sync()
	_hero.cam_pitch = 0.0
	_hero.cam_yaw = 0.0
	_hero.camera_pivot.rotation = Vector3.ZERO
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1.5, 3.0, 0.05)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = _hero.global_position + Vector3.UP * 1.25 + Vector3.FORWARD * 4.5
	await _frame(16)
	_check(_kit.start_ranged(), "从行囊取出实弓搭箭")
	await _frame(122)
	_check(_kit.ranged.phase == "hold" and not trainer.melee.guarding(), "有墙遮挡时，长时间瞄准不会让陪练隔墙举盾")
	_hero.cam_pitch = 0.70
	_hero.camera_pivot.rotation.x = 0.70
	wall.queue_free()
	await _frame(36)
	_check(not trainer.melee.guarding(), "朝天拉弓不会使正前方陪练举盾")
	_hero.cam_pitch = 0.0
	_hero.camera_pivot.rotation.x = 0.0
	await _frame(6)
	_check(not trainer.melee.guarding(), "转回陪练方向仍然要留反应时间")
	await _frame(32)
	_check(trainer.melee.guarding() and trainer._cover.active and trainer.projectile_shield() != null,
			"看见正式抬弓动作后，独立陪练与野战兵同样能举盾")
	wall = StaticBody3D.new()
	shape = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1.5, 3.0, 0.05)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = _hero.global_position + Vector3.UP * 1.25 + Vector3.FORWARD * 4.5
	await _frame(51)
	_check(not trainer.is_blocking and trainer.melee.phase == "idle", "瞄准过程中视线被挡，不会一直举盾")
	wall.queue_free()
	await _frame(29)
	_check(trainer.melee.guarding(), "离开掩体仍在瞄准时继续防守")
	_kit.interrupt_ranged()
	await _frame(57)
	_check(not trainer.is_blocking and _kit.ranged.phase == "" and _commits == 0 and _gear.arrow_count(ARROWS) == 30, "撤弓后双方收势，不扣箭")
	trainer.queue_free()
	await _frame(4)
