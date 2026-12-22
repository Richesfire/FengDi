extends "res://tests/gameplay/extra_motion_test.gd"
## 在真实角色、碰撞体、装备栏和动画树上检查，不靠直接改血量模拟命中。
const XB := "w_crossbow_t1"
const PIKE := "w_lance_t1"
const COUCH := "w_spear_t3"
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Tech := preload("res://action/scripts/combat_technique.gd")


func _key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	_hero._input(event)


func _front(distance: float) -> void:
	_dummy.global_position = _hero.global_position + _hero.combat_facing() * distance
	_dummy.velocity = Vector3.ZERO


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	for tick in 120:
		if _hero.is_on_floor():
			break
		await physics_frame
	_check(_hero.is_on_floor(), "落地后测试步战")
	_check(_gear.setup(null), "读取装备")
	_kit.ranged.consume = _pay
	_hero.loadout_input.connect(_shortcut)
	await _close_combat()
	await _long_haft()
	await _crossbow()
	await _cavalry()
	print("[战斗实测] 核对 ", _checks, " 项，失败 ", _errors)
	print("[战斗实测] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _close_combat() -> void:
	var before := float(_dummy.health)
	_front(1.05)
	await _frame(3)
	_key(KEY_E)
	_check(_hero.technique.kind == "kick" and not _hero.kit_ready(), "踢击占用动作")
	await _frame(12)
	_check(_dummy.health == before, "提膝尚未接触")
	await _frame(12)
	await _shot("Kick", Vector3(3.35,1.35,-1.68))
	await _frame(44)
	_check(is_equal_approx(before - float(_dummy.health),5.0) and not _hero.technique.busy(), "脚尖扫过只踢中一次")
	before = _dummy.health
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(3,2.5,0.08)
	wall.add_child(collider)
	_scene.add_child(wall)
	wall.global_position = _hero.global_position + _hero.combat_facing() * 0.56 + Vector3.UP
	await _frame(3)
	_key(KEY_E)
	await _frame(68)
	_check(_dummy.health == before, "踢击不穿墙")
	wall.queue_free()
	_kit.equip(KIT,SWORD,OFF,"","waist",false)
	_front(0.91)
	await _frame(6)
	_button(true,MOUSE_BUTTON_RIGHT)
	await _frame(14)
	_key(KEY_E)
	_check(_hero.technique.kind == "bash" and not _hero.is_blocking, "举盾按 E 切入盾击")
	await _frame(17)
	await _shot("Bash",Vector3(2.6,1.41,-2.1))
	await _frame(30)
	_check(is_equal_approx(before - float(_dummy.health),6.5), "盾沿一次实际接触")
	_check(_hero.is_blocking, "按住右键回到格挡")
	_button(false,MOUSE_BUTTON_RIGHT)
	_front(8.0)
	await _frame(21)
	var full := float(_hero.get_node("BodyCollision").shape.height)
	_key(KEY_CTRL)
	await _frame(20)
	_check(_hero.technique.crouch > 0.98 and _hero.get_node("BodyCollision").shape.height < full - 0.32, "低姿与碰撞同步")
	await _shot("Crouch")
	var ceiling := StaticBody3D.new()
	var roof := CollisionShape3D.new()
	roof.shape = BoxShape3D.new()
	roof.shape.size = Vector3(2.3, 0.1, 2.3)
	ceiling.add_child(roof)
	_scene.add_child(ceiling)
	ceiling.global_position = _hero.global_position + Vector3.UP * (full - 0.105)
	await _frame(4)
	_key(KEY_CTRL,false)
	await _frame(21)
	_check(_hero.technique.crouch > 0.98 and _hero.get_node("BodyCollision").shape.height < full - 0.32, "低顶下松开不能挤进屋顶")
	ceiling.queue_free()
	await _frame(21)
	_check(is_equal_approx(_hero.get_node("BodyCollision").shape.height,full), "松开恢复站姿")
	_key(KEY_E)
	_hero.world_ui_blocked = true
	_check(not _hero.technique.busy(), "打开界面取消踢击")
	_hero.world_ui_blocked = false
	await _frame(25)


func _long_haft() -> void:
	_kit.equip([PIKE], PIKE, "", "", "waist", false)
	_key(KEY_V)
	await _frame(34)
	_check(_hero.technique.kind == "brace", "步战长枪可架矛")
	await _shot("Brace",Vector3(3.6,1.63,-3.1))
	var spear := _kit.rig.parts[PIKE] as Node3D
	var tip := spear.to_global(Vector3.RIGHT * (_kit.rig.reach(PIKE) - 0.05))
	var before := float(_dummy.health)
	_dummy.global_position += tip - _dummy.get_node("BodyCollision").global_position
	await _frame(5)
	_check(_dummy.health == before, "静止目标蹭枪尖不自动扣血")
	_dummy.velocity = -_hero.combat_facing() * 8.0
	await _frame(6)
	_check(_dummy.health == before and _hero.technique.kind == "brace", "奔跑的步兵不触发架矛")
	_front(25)
	var rider := Fighter.new()
	_scene.add_child(rider)
	rider.setup("red", "cavalry", 1, {"division":3,"tier":2,"weapon":SWORD}, true)
	rider.in_battle = true
	rider.global_position = _hero.global_position + _hero.combat_facing() * 7.8
	var target := Vector2(_hero.global_position.x, _hero.global_position.z)
	var floor_y: float = _hero.global_position.y
	var ground := func(_x, _z): return floor_y
	var most := 0.0
	for i in 90:
		await physics_frame
		rider.step(1.0 / 60, target, _hero, false, true, ground)
		most = maxf(most, rider.velocity.length())
		if rider.health < rider.maximum:
			break
	_check(most >= Tech.BRACE_SPEED and rider.health < rider.maximum and not _hero.technique.busy(), "真实骑兵疾进触枪，命中后解除")
	rider.queue_free()
	await _frame(49)
	_kit.equip([COUCH,OFF],COUCH,OFF,"","waist",false)
	_key(KEY_V)
	_check(not _hero.technique.busy(), "不能在步行时骑枪冲刺")
	_check(Tech.available(COUCH,true,true,12.0) == "couch" and Tech.available(COUCH,false,true,1.0) == "", "骑枪冲刺速度门槛")
	_check(Tech.available(PIKE,false,true,14.0).is_empty(), "限步战长枪不能冲刺")


func _crossbow() -> void:
	_check(_gear.add(XB) and _gear.put_on(XB), "弩入武器格")
	_sync()
	_button(true)
	_button(false)
	_check(not _kit.busy(), "空弩无箭禁止装填")
	_check(_gear.add(ARROWS, 2) and _gear.put_on(ARROWS), "配两支箭")
	_sync()
	_button(true)
	_button(false)
	await _frame(27)
	_check(_kit.ranged.phase == "reload" and _commits == 0, "首次点按只装填")
	_button(true,MOUSE_BUTTON_RIGHT)
	_button(false,MOUSE_BUTTON_RIGHT)
	_check(not _kit.busy() and _kit.ranged.loaded.is_empty() and _gear.arrow_count(ARROWS) == 2, "装填中断不扣箭")
	_button(true)
	_button(false)
	await _frame(57)
	await _shot("Reload",Vector3(-2.2,1.45,-2.98))
	await _frame(139)
	_check(_kit.ranged.loaded == XB and not _kit.busy() and _commits == 0, "弩装好但还没发射")
	_button(true)
	await _frame(34)
	_check(_kit.ranged.phase == "hold", "第二次按住瞄准")
	await _shot("Crossbow",Vector3(2.15,1.67,-2.5),1.28)
	_button(true,MOUSE_BUTTON_RIGHT)
	_button(false,MOUSE_BUTTON_RIGHT)
	_button(false)
	await _frame(36)
	_check(_kit.ranged.loaded == XB and not _kit.busy() and _commits == 0, "取消瞄准保留已装填")
	_button(true)
	_button(false)
	await _frame(15)
	_check(_commits == 0, "尚未离弦")
	await _frame(85)
	_check(_kit.ranged.loaded.is_empty() and _commits == 1 and _gear.arrow_count(ARROWS) == 1, "离弦只耗一支")
	_button(true)
	_button(false)
	await _frame(20)
	_hero.take_damage(1.0)
	await _frame(25)
	_check(not _kit.busy() and _kit.ranged.loaded.is_empty() and _commits == 1, "受击打断装填")


func _cavalry() -> void:
	var horse := _scene.get_node("Horse") as CharacterBody3D
	horse.global_position = Vector3(0, 0, 19)
	_hero.global_position = horse.global_position + Vector3(0, 0, 1.2)
	_kit.equip([COUCH,OFF], COUCH, OFF, "", "waist", false)
	await _frame(42)
	_hero.interact_mount()
	await _frame(150)
	_check(_hero.riding and not _hero.is_mounting and _kit.rig.socket_for(COUCH) == "RightHand", "带长铍上马")
	if not _hero.riding:
		return
	_key(KEY_V)
	_check(not _hero.technique.busy(), "慢速不压枪")
	Input.action_press("move_forward")
	for i in 210:
		await physics_frame
		if horse.velocity.dot(_hero.combat_facing()) >= Tech.COUCH_SPEED + 1.0:
			break
	_key(KEY_V)
	_check(_hero.technique.kind == "couch" and _kit.shield, "实骑提速后持盾压枪")
	var pole := _kit.rig.parts[COUCH] as Node3D
	var before := float(_dummy.health)
	_dummy.global_position = horse.global_position + Vector3(0.48, 0, -13.5)
	await _frame(33)
	var axis := pole.global_basis.x.normalized()
	_check(axis.dot(_hero.combat_facing()) > 0.92 and _dummy.health == before, "枪身朝前，接触前无伤害")
	await _shot("Couch", Vector3(5.5, 1.22, -3.12), 0.83)
	await _frame(39)
	Input.action_release("move_forward")
	var dealt := before - float(_dummy.health)
	_check(dealt > 25.0 and dealt <= 75.0 and not _hero.technique.busy(), "骑枪冲刺命中一次、收枪，含相对速度")
	_check(_hero.riding and _kit.shield and _kit.rig.socket_for(COUCH) == "RightHand", "冲刺结束保留坐骑、长铍和盾")
	horse.apply_barding("ma_bard_t4")
	var armor := _gear.table.get_item("ma_bard_t4")
	_check(Tech.Trace.recipient(horse) == _hero and is_equal_approx(horse.mount_guard(horse.to_global(Vector3(0,1.0,0))),
			100.0/(100.0 + float(armor.body))), "玩家坐骑按马身防护结算")
	_check(is_equal_approx(horse.mount_guard(horse.to_global(Vector3(0,1.57,-.85))),100.0/(100.0+float(armor.head))),
			"玩家马首在前方，使用护面防护")
	await _meet_pike(horse)


func _meet_pike(horse: CharacterBody3D) -> void:
	# 骑手由战马实际携带。敌方持枪兵正常推进与决策，不直接启动架矛或挪动枪尖。
	# 上一轮的受击陪练会定时复活到场地中央，此处彻底退场，避免它改变冲锋线路。
	_dummy.queue_free()
	horse.global_position = Vector3(0, horse.global_position.y, 24)
	horse.speed = 0.0
	horse.velocity = Vector3.ZERO
	await _frame(45)
	var guard := Fighter.new()
	_scene.add_child(guard)
	guard.setup("red", "pike", 0, {"weapon":PIKE,"shield":"","division":1,"tier":3}, true)
	guard.in_battle = true
	guard.global_position = horse.global_position + Vector3.FORWARD * 26
	guard.face(Vector2.DOWN,1.0)
	var y := horse.global_position.y
	var ground := func(_x, _z): return y
	var raised := false
	var hp := float(_hero.health)
	Input.action_press("move_forward")
	for i in 270:
		await physics_frame
		var at := _hero.global_position
		guard.step(1.0 / 60.0, Vector2(at.x,at.z), _hero, false, true, ground)
		raised = raised or (guard.technique != null and guard.technique.kind == "brace")
		if _hero.health < hp or horse.global_position.z <= guard.global_position.z - 1.0:
			break
	Input.action_release("move_forward")
	_check(raised, "推进中的长枪兵能够停下迎击真实玩家坐骑")
	_check(raised and _hero.health < hp and not guard.technique.busy(), "玩家战马触矛，骑手受创，架势结束")
	guard.queue_free()
	await _frame(6)
