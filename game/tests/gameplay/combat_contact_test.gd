extends "res://tests/gameplay/combat_scene_test.gd"
## 用固定靶测真实活动范围和输入。出招过程中不移动靶标、不改碰撞、不断言某个美术帧必然命中。
const Profile := preload("res://action/scripts/carry_profile.gd")
const Training := preload("res://action/scenes/enemy.tscn")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Line := preload("res://scripts/army/battle_line.gd")
const TEST_ID := "w_test_custom_haft"
var _shots_fired := 0


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	await _frame(48)
	_dummy.max_health = 5000.0
	_dummy.health = _dummy.max_health
	await _fixed()
	await _manual()
	await _variant()
	await _wall_at_hand()
	await _guard_tempo()
	await _line_of_fire()
	await _barding()
	await _hold_the_line()
	await _field()
	print("[实物交锋] 核对 ", _checks, " 项，失败 ", _errors)
	print("[实物交锋] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _fixed() -> void:
	var cuts := 0
	for id: String in [BACK, SWORD, "w_spear_t1", "w_spear_t2", PIKE, "w_polearm_t1", ""]:
		var group := [id,OFF] if id != "" else []
		_kit.equip(group, id, OFF if id in [SWORD,"w_spear_t1"] else "", "", "waist", false)
		await _frame(20)
		for dir: String in (["up","thrust"] if _kit.thrust_only() else ["left","right","up","thrust"]):
			_front(0.77 if id == "" else (1.29 if _kit.held == "pole" else 1.09))
			await _frame(4)
			var hp := float(_dummy.health)
			var changes := 0
			var mismatch := 0.0
			var started := false
			var open := false
			_hero._begin_charge(dir)
			_hero._release_attack()
			for i in 150:
				await physics_frame
				if _hero._strike_live():
					started = true
					open = true
					if id != "":
						var part := _kit.rig.parts[id] as MeshInstance3D
						var tip := part.to_global(Vector3.RIGHT * part.mesh.get_aabb().end.x)
						var physical: Vector3 = _hero.weapon_area.to_global(Vector3.BACK * _hero.weapon_area.visual_reach)
						mismatch = maxf(mismatch, tip.distance_to(physical))
				if _dummy.health != hp:
					_check(open, id + dir + " 仅在有效帧接触")
					hp = _dummy.health
					changes += 1
				open = _hero._strike_live()
				if started and _hero.kit_ready():
					break
			_check(started and changes == 1 and mismatch < 0.006 and _hero.kit_ready(), "%s %s 正面固定靶单次命中，刃尖差 %.4f" % [id,dir,mismatch])
			cuts += changes
			_front(12)
			await _frame(9)
	print("[实物交锋] 固定靶实中 ", cuts, " 次")


func _mouse(x: float, y: float) -> void:
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(x,y)
	_hero._input(motion)


func _manual() -> void:
	_kit.equip(KIT,SWORD,OFF,"","waist",false)
	_mouse(-28,0)
	_button(true,MOUSE_BUTTON_RIGHT)
	await _frame(11)
	_check(_hero.melee.guarding() and _hero.block_dir == "left", "按下方向举盾")
	_mouse(4,0)
	_check(_hero.block_dir == "left", "校准镜头不误换防")
	_mouse(29,0)
	_check(_hero.melee.guarding() and _hero.block_dir == "left", "按住右键大幅反划不换防")
	await _frame(12)
	_button(false,MOUSE_BUTTON_RIGHT)
	await _frame(56)
	_check(_hero.melee.guarding() and _hero.block_dir == "left" and _hero.attack_sm.get_current_node() == &"block_left", "松键后末帧保留一秒")
	await _frame(7)
	_check(_hero.is_block_recovering, "一秒后开始收防")
	await _frame(16)
	_check(_hero.kit_ready(), "收防完成")
	_mouse(38,0)
	_button(true,MOUSE_BUTTON_RIGHT)
	await _frame(2)
	_button(false,MOUSE_BUTTON_RIGHT)
	await _frame(61)
	_check(_hero.block_dir == "right" and _hero.melee.guarding(), "提前松开也先举到末帧")
	await _frame(30)
	_check(_hero.kit_ready(), "早松键正常退出")
	_mouse(-28,0)
	_button(true)
	await _frame(6)
	_mouse(0,-30)
	_button(true,MOUSE_BUTTON_RIGHT)
	_check(_hero.is_blocking and not _hero.is_attacking and not _hero.is_charging, "举剑中撤招")
	_mouse(32,0)
	_button(false,MOUSE_BUTTON_RIGHT)
	_check(_hero.is_charging and _hero.current_attack=="right", "按住左键松防接反向出招")
	_button(false)
	var first := int(_hero.attack_gen)
	for i in 75:
		await physics_frame
		if _hero.melee.phase == "swing" and _hero.melee.progress() >= 0.55:
			_mouse(-35,0)
			_button(true)
			_button(false)
			break
	await _frame(95)
	_check(_hero.attack_gen == first + 2 and _hero.kit_ready(), "真实输入短按接第二刀")
	# 真实鼠标早按。第一刀尚未挥至连击窗口时按住，随后转镜头，下一刀仍应是按下时的方向。
	_mouse(-29,0)
	_button(true)
	_button(false)
	await _frame(15)
	_check(_hero.melee.phase == "swing" and _hero.melee.progress() < _hero.melee.BUFFER_OPEN, "第一刀尚未开放短按连招")
	var count := int(_hero.attack_gen)
	_mouse(0,-27)
	_button(true)
	_mouse(36,0)
	await _frame(56)
	_check(_hero.is_charging and _hero.current_attack == "up" and _hero.attack_gen == count
			and _hero.melee.clip == "attack_combo_raise_left_to_up", "提前长按而后转镜头仍接上劈，不自动打出")
	_button(false)
	await _frame(62)
	_check(_hero.kit_ready() and _hero.attack_gen == count + 1, "提前长按只在松开后多出一刀")
	_hero.cam_yaw = 0
	_hero.cam_pitch = 0
	_hero.camera_pivot.rotation = Vector3.ZERO


func _spawn(spec: Dictionary, hostile: bool, pos: Vector3) -> Fighter:
	var a := Fighter.new()
	_scene.add_child(a)
	a.setup("foe" if hostile else "player", "sample", 0, spec, hostile)
	a.in_battle = true
	a.global_position = pos
	return a


func _variant() -> void:
	# 只在本测试进程中新增一行，编号不含任何兵器类别前缀，复用旧模型。
	var row := Profile.spec("w_spear_t2").duplicate(true)
	row.merge({"rate":1.25,"power":1.4,"style":"polearm","thrust":false,"tags":["前军","试制"]},true)
	Profile._rows[TEST_ID] = row
	Profile._names[TEST_ID] = "试制长兵"
	_kit.equip([TEST_ID,OFF],TEST_ID,"","","waist",false)
	_hero._begin_charge("left")
	_check(_hero._style() == "polearm" and _hero.melee.direction == "left" and is_equal_approx(_hero.melee.duration,0.315 / 1.25),
			"按表选四向动作与提速")
	_hero.release_world_controls()
	_kit.equip([TEST_ID,OFF],TEST_ID,OFF,"","waist",false)
	_check(_kit.clip_for("attack_up_swing") == "fd_pole_attack_up_swing" and _kit.thrust_only(), "取盾后改用单手姿势")
	_check(Profile.matches(TEST_ID,"前军 试制") and Profile.model(TEST_ID) == "w_spear_t2", "自定义名称、标签与模型")
	var trainer := Training.instantiate() as CharacterBody3D
	trainer.weapon_id = TEST_ID
	trainer.shield_id = OFF
	trainer.test_stationary = true
	trainer.test_force_attack_dir = "thrust"
	trainer.test_no_block = true
	trainer.position = _hero.global_position + Vector3.FORWARD * 1.61
	_scene.add_child(trainer)
	trainer._think_timer = 30.0
	trainer._aggro = true
	trainer.target = _hero
	await _frame(12)
	var before := float(_hero.health)
	trainer._start_attack()
	_check(trainer._style == "pole" and trainer._off == OFF and is_equal_approx(trainer.melee.rate,1.25)
			and trainer._anim_tree.tree_root.get_node("attack").get_node("s_attack_thrust_swing").animation == "fd_pole_attack_thrust_swing",
			"陪练同样读取配盾动作、进攻方向与节拍")
	await _frame(68)
	_check(_hero.health < before and is_equal_approx(trainer._amount,35.0), "陪练实枪命中并应用倍率")
	trainer.queue_free()
	await _frame(30)
	var fighter := _spawn({"weapon":TEST_ID,"shield":OFF,"tier":3},true,_hero.global_position + Vector3.FORWARD * 1.65)
	fighter._attack(_hero,false)
	_check(fighter._style == "pole" and fighter._attack_dir in ["thrust","up"] and fighter._animation.current_animation.begins_with("pole/fd_pole_")
			and is_equal_approx(fighter.melee.rate,1.25), "野战与角色使用相同武器配置")
	fighter.queue_free()
	_kit.equip(KIT,SWORD,OFF,"","waist",false)
	await _frame(4)
	Profile._rows.erase(TEST_ID)
	Profile._names.erase(TEST_ID)


func _released(_source, _target) -> void:
	_shots_fired += 1


func _wall_at_hand() -> void:
	# 手伸进薄墙时，即使飞行物的初始坐标已在墙外，也要先与墙碰撞。
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(2.5, 3.0, 0.045)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = _hero.global_position + Vector3.UP * 1.2 + Vector3.FORWARD * 0.27
	var start := _hero.global_position + Vector3.UP * 1.3 + Vector3.FORWARD * 0.73
	await _frame(3)
	var stuck := Flight.new()
	stuck.launch(_hero, _kit.rig.ARROW, start, "crossbow", 30.0)
	await _frame(3)
	_check(not is_instance_valid(stuck), "发射点已经越过贴身薄墙，飞行物仍被截住")
	wall.queue_free()
	await _frame(3)
	var clear := Flight.new()
	clear.launch(_hero, _kit.rig.ARROW, start, "crossbow", 30.0)
	await _frame(3)
	_check(is_instance_valid(clear) and clear.global_position.distance_to(start) > 0.1, "移开同一面墙后飞行恢复")
	if is_instance_valid(clear):
		clear.queue_free()


func _field() -> void:
	var here := _hero.global_position
	for id in [BOW, XB, THROW]:
		var archer := _spawn({"division":2,"ranged":id,"tier":3},true,here + Vector3.FORWARD * 13)
		archer.released.connect(_released)
		_dummy.global_position = here + Vector3.FORWARD * 6.0
		await _frame(3)
		_check(not archer._sight(_hero), id + " 前排战友遮住射线")
		_dummy.global_position = here + Vector3(24,0,20)
		await _frame(3)
		_check(archer._sight(_hero), id + " 战友走开可瞄准")
		var start := archer.arrows
		var was := _shots_fired
		archer._attack(_hero,true)
		if id == XB:
			archer._shoot_step(0.3, true)
			_check(archer._shot.phase == "reload" and archer.arrows == start, "弩手装填期间不扣箭")
			archer.take_damage(1.0)
			_check(not archer._attacking_bow and archer.arrows == start and archer._shot.loaded == "", "弩手受击取消装填")
			archer._stun = 0.0
			archer._attack(_hero,true)
		# 横穿发生在搭箭后。木弩刻意等到出手片段才挡住，让最后一次离弦检查也生效。
		for i in 300:
			await physics_frame
			archer._shoot_step(1.0 / 60, true)
			if archer._shot.phase == ("release" if id == XB else "hold"):
				break
		_dummy.global_position = here + Vector3.FORWARD * 6.0
		var withdrew := false
		for i in 90:
			await physics_frame
			archer._shoot_step(1.0 / 60, true)
			withdrew = withdrew or archer._shot.phase == "cancel"
			if not archer._attacking_bow:
				break
		_check(withdrew and not archer._attacking_bow and not archer._rig.fetched.visible
				and _shots_fired == was and archer.arrows == start, id + " 友军临阵横穿，撤招不扣弹药")
		if id == XB:
			_check(archer._shot.loaded == XB, "撤招保留已上弦木弩")
		_dummy.global_position = here + Vector3(24,0,20)
		await _frame(3)
		archer._attack(_hero,true)
		for i in 350:
			await physics_frame
			archer._shoot_step(1.0 / 60, true)
			if not archer._attacking_bow:
				break
		_check(_shots_fired == was + 1 and archer.arrows == start - 1 and not archer._attacking_bow, id + " 野战只在出手时扣一次")
		if id == THROW:
			_check(start==5 and archer._order=="ranged" and archer._rig.parts[THROW].visible
					and archer._rig.socket_for(THROW)=="RightHand","野战投手取回第二支")
			for n in range(1,start):
				archer._attack(_hero,true)
				var reached := false
				for step in 350:
					await physics_frame
					archer._shoot_step(1.0/60,true)
					reached = reached or archer._shot.phase=="supply" and archer._rig.socket_for(THROW)=="UpperChest"
					if not archer._attacking_bow:
						break
				_check(archer.arrows==start-1-n and _shots_fired==was+1+n and reached==(archer.arrows>0),"野战逐支抽取 "+str(n+1))
			_check(archer._order == "melee" and not archer._rig.parts.has(THROW) and archer._rig.cases.is_empty(), "掷矛用尽后切回近战")
		archer.queue_free()
		await _frame(3)
	var shooter := _spawn({"division":2},true,here + Vector3.FORWARD * 12)
	var ally := _spawn({"division":1},true,here + Vector3.FORWARD * 5)
	var victim := _spawn({"division":1},false,here + Vector3.FORWARD * 3)
	shooter.take_damage(500.0)
	_check(shooter.is_dead() and not shooter.is_in_group("enemy") and not Trace.foe(shooter,ally), "射手倒下仍不伤自己人")
	_check(Flight.resolve({"collider":victim, "position":victim.global_position},shooter,8) and victim.health < victim.maximum,
			"离弦后射手阵亡仍按原阵营命中")


func _guard_tempo() -> void:
	# 两刀同向，中间没有回到待机。固定决策种子，只检验守招何时生效与何时收回。
	var here := _hero.global_position + Vector3.RIGHT * 6.0
	var guard := _spawn({"weapon":SWORD,"shield":OFF,"tier":6}, true, here + Vector3.FORWARD * 1.39)
	var rival := _spawn({"weapon":BACK,"shield":"","tier":3}, false, here)
	guard.face(Vector2.DOWN,1.0)
	rival.face(Vector2.UP,1.0)
	var ground := func(_x,_z): return here.y
	await _frame(4)
	for speed: float in [0.5, 1.0, 2.0]:
		guard._interrupt(0.0)
		guard._rng.seed = 1
		guard._cool = 10.0
		var m := Fighter.Melee.new()
		rival.melee = m
		m.rate = speed
		m.begin("left","back")
		m.release()
		var live := [0,0]
		var defended := [0,0]
		for tick in 350:
			m.advance(1.0 / 60.0)
			if m.phase == "swing" and m.serial == 1 and m.progress() >= 0.43 and not m.has_followup():
				m.queue("left")
				m.release()
			guard.step(1.0 / 60.0, guard.point(), rival, false, true, ground)
			if m.live():
				live[m.serial-1] += 1
				if guard._covered(m.direction,rival):
					defended[m.serial-1] += 1
			if m.phase == "idle":
				break
		_check(m.attempt == 2 and m.serial == 2 and live.min() > 0 and defended == live,
				"%d%% 速度下同向续招各判断一次，防守不在刃口到达前结束" % roundi(speed*100))
	guard.queue_free()
	rival.queue_free()
	await _frame(3)


func _line_of_fire() -> void:
	var here := _hero.global_position + Vector3.LEFT * 5.0
	var archer := _spawn({"ranged":BOW,"division":2},true,here + Vector3.FORWARD * 16.0)
	var victim := _spawn({"weapon":SWORD,"division":1},false,here)
	archer.face(Vector2.DOWN,1.0)
	victim.velocity = Vector3.RIGHT * 6.0
	archer._victim = victim
	await _frame(3)
	var start := archer.projectile_start()
	var goal := Flight.field_goal(victim,start,"bow")
	var v := Flight.velocity_for(start,goal,"bow",true)
	var middle := Flight.step(start,v,start.distance_to(goal) / (2.0 * v.length()))
	var barrier := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.15,0.37,0.15)
	barrier.add_child(shape)
	_scene.add_child(barrier)
	barrier.global_position = middle
	await _frame(3)
	_check(archer._sight(victim) and not archer._free_shot(), "直看目标无遮挡，但预判横移后的真实弹道已被挡住")
	barrier.queue_free()
	await _frame(3)
	_check(archer._free_shot(), "移开弹道上的障碍物允许出箭")
	archer.queue_free()
	victim.queue_free()
	await _frame(3)


func _barding() -> void:
	var here := _hero.global_position + Vector3(6.0,0.0,2.0)
	var shooter := _spawn({"division":2},false,here + Vector3.LEFT * 3.0)
	var friend := _spawn({"division":1},true,here + Vector3.BACK * 3.0)
	var defs := Fighter.HorseBarding.Equipment.new()
	_check(defs.load_tables(Profile.Paths.d("generated/equipment.json")), "马甲读取同一张表")
	for id: String in ["","ma_bard_t2","ma_bard_t4"]:
		var troop := _spawn({"division":3,"tier":4,"barding":id},true,here)
		var row := defs.get_item(id)
		await _frame(2)
		var skin := troop._horse.get_node_or_null("ma/Skeleton3D/HorseBarding")
		_check((skin == null if id == "" else skin != null and skin.get_meta("horse_barding_id") == id), "骑兵马甲可明确留空或指定 " + id)
		for h: float in [0.45, 1.05, 1.90]:
			var mid := here + Vector3.UP*h
			var ray := PhysicsRayQueryParameters3D.create(mid + Vector3.LEFT*1.5,mid+Vector3.RIGHT*1.5,Trace.BODY_MASK)
			var hit := troop.get_world_3d().direct_space_state.intersect_ray(ray)
			var hp := troop.health
			var mult := 100.0 / (100.0 + float(row.get("leg" if h<0.66 else "body",0)))
			if h > 1.46:
				mult = 1.0-(troop.rank-1)*0.05
			_check(hit.get("collider")==troop and not Flight.resolve(hit,friend,10.0) and hp == troop.health
					and Flight.resolve(hit,shooter,10.0) and is_equal_approx(hp-troop.health,10.0*mult),
					"命中 %.2f 米，友军无伤，马腿、马身和骑手防护独立 %s" % [h,id])
		var helm := 100.0 / (100.0 + float(row.get("head",0)))
		_check(is_equal_approx(troop.mount_guard(troop.to_global(Vector3(0,1.52,0.7))),helm),"前上方马首防护 " + id)
		troop.set_mounted(false)
		_check(troop.mount_guard(here+Vector3.UP)<0.0 and not troop._horse.visible, "离鞍后不借用马甲属性 " + id)
		troop.queue_free()
		await _frame(2)
	var idle := _scene.get_node("Horse") as CharacterBody3D
	_check(not Trace.recipient(idle) and not Flight.resolve({"collider":idle,"position":idle.global_position},friend,10.0),
			"无人骑乘时不向玩家转交伤害")
	shooter.queue_free()
	friend.queue_free()
	await _frame(2)


func _hold_the_line() -> void:
	var here := _hero.global_position + Vector3(5.0,0.0,-3.0)
	var pike := _spawn({"weapon":PIKE,"shield":"","tier":3,"division":1}, false, here)
	var rider := _spawn({"weapon":COUCH,"shield":"","tier":3,"division":3}, true, here + Vector3.FORWARD * 21.0)
	var ground := func(_x,_z): return here.y
	var line := Line.new(_scene,null,_hero,ground)
	pike.company = Line.PLAYER
	pike.line = 1
	pike.face(Vector2.UP,1.0)
	rider.face(Vector2.DOWN,1.0)
	line.actors.assign([pike,rider])
	line._deployed[1] = 1
	var anchor := pike.point()
	line.issue([1],"hold",anchor,Vector2.UP)
	var raised := false
	var drift := 0.0
	await _frame(3)
	for tick in 240:
		await physics_frame
		line._step_actor(pike,1.0/60)
		line._step_actor(rider,1.0/60)
		drift = maxf(drift,anchor.distance_to(pike.point()))
		raised = raised or (pike.technique != null and pike.technique.kind == "brace")
		if rider.health < rider.maximum or rider.global_position.z > here.z:
			break
	_check(raised and drift < 0.12, "守阵的长枪兵保持阵位迎骑，最大离位 %.3f 米" % drift)
	_check(rider.health < rider.maximum and not pike.technique.busy(), "真实编组迎击冲骑后收枪")
	line.clear()
	await _frame(3)
