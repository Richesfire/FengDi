extends "res://tests/gameplay/combat_scene_test.gd"
## 用固定靶测真实活动范围和输入。出招过程中不移动靶标、不改碰撞、不断言某个美术帧必然命中。
const Profile := preload("res://action/scripts/carry_profile.gd")
const Training := preload("res://action/scenes/enemy.tscn")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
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
	_check(not _hero.melee.guarding() and _hero.block_dir == "right", "持续右键明确反划换向")
	await _frame(12)
	_check(_hero.melee.guarding(), "换防后恢复有效")
	_button(false,MOUSE_BUTTON_RIGHT)
	await _frame(18)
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
			_check(archer._order == "melee" and not archer._rig.parts.has(THROW), "掷矛用尽后切回近战")
		archer.queue_free()
		await _frame(3)
	var shooter := _spawn({"division":2},true,here + Vector3.FORWARD * 12)
	var ally := _spawn({"division":1},true,here + Vector3.FORWARD * 5)
	var victim := _spawn({"division":1},false,here + Vector3.FORWARD * 3)
	shooter.take_damage(500.0)
	_check(shooter.is_dead() and not shooter.is_in_group("enemy") and not Trace.foe(shooter,ally), "射手倒下仍不伤自己人")
	_check(Flight.resolve({"collider":victim, "position":victim.global_position},shooter,8,12) and victim.health < victim.maximum,
			"离弦后射手阵亡仍按原阵营命中")
