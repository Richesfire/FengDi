extends "res://tests/gameplay/loadout_test.gd"
## 使用真实角色与独立的内存物品栏，绝不读写玩家存档。
const Gear := preload("res://scripts/world/world_gear.gd")
const BOW := "w_bow_t1"
const ARROWS := "w_arrow_t1"
const THROW := "w_javelin_t1"
var _gear := Gear.new()
var _commits := 0


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	Outfit.apply(_hero.get_node("CharacterRig/character"), {})
	_check(_gear.setup(null), "正式装备表")
	_kit.ranged.consume = _pay
	_hero.loadout_input.connect(_shortcut)
	_check(_kit.Ranged.LIB.get_animation_list().size() == 43, "动作库完整")
	_check(_gear.add(SWORD) and _gear.put_on(SWORD) and _gear.draw("empty"), "收起剑")
	_sync()
	await _hands()
	await _shoot()
	await _throw()
	await _mounted()
	print("[弓投空手] 核对 ", _checks, " 项，失败 ", _errors)
	print("[弓投空手] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _sync() -> void:
	_kit.equip(_gear.rack(), _gear.primary() if _gear.drawn != "empty" else "", "", _gear.arrow_id(), _gear.quiver, false, _gear.throw_bags())


func _pay(id: String, ammo: String) -> Dictionary:
	if not _gear.consume_ranged(id, ammo):
		return {}
	_commits += 1
	return _gear.shot_receipt()


func _shortcut(kind: String) -> void:
	_check(kind == "ranged", "空手不能自动拔剑")
	if kind == "ranged":
		_kit.start_ranged()


func _button(down: bool, key := MOUSE_BUTTON_LEFT) -> void:
	var input := InputEventMouseButton.new()
	input.button_index = key
	input.pressed = down
	_hero._input(input)


func _hands() -> void:
	_check(_kit.unarmed() and _kit.permits_melee() and _kit.permits_guard(), "空手能攻能守")
	var moves := {"left":Vector2.LEFT, "right":Vector2.RIGHT, "up":Vector2.UP, "thrust":Vector2.DOWN}
	for dir in moves:
		_hero.mouse_move_delta = moves[dir] * 38
		_button(true)
		await create_timer(0.26).timeout
		_check(_hero.is_charging and _hero.current_attack == dir and _kit.unarmed(), "空手起势 " + dir)
		_check(_kit._attacks.get_node("attack_" + dir + "_swing").animation == "fd_fist_attack_" + dir + "_swing", "拳片 " + dir)
		_button(false)
		var hit := false
		var stale := false
		var before := float(_dummy.health)
		for frame in 40:
			await physics_frame
			stale = stale or not _hero.weapon_hitbox.disabled
			if not hit and _hero._strike_live():
				hit = true
				var body := _dummy.get_node("BodyCollision") as CollisionShape3D
				_dummy.global_position += _kit.rig.hand(dir == "left") - body.global_position
				if dir == "right":
					await _shot("Fist", Vector3(2.4, 1.64, -3.1))
		_check(hit and not stale and is_equal_approx(before - float(_dummy.health), 8.0), "手部只中一次，不启用剑判定 " + dir)
		_dummy.global_position = Vector3(40, 0, 40)
		await create_timer(0.42).timeout
	_hero.last_mouse_relative = Vector2(-42, 0)
	_button(true, MOUSE_BUTTON_RIGHT)
	await create_timer(0.27).timeout
	_check(_hero.is_blocking and _hero.weapon_hitbox.disabled and _kit._attacks.get_node("block_up").animation == "fd_fist_block", "统一格挡")
	await _shot("Guard", Vector3(1.5, 1.56, -3.1))
	_dummy.global_position = _hero.global_position - _hero.combat_facing() * 2.0
	_check(_hero.try_block_incoming("up", 62, _dummy).is_empty(), "统一拳防不能挡背后")
	_dummy.global_position = _hero.global_position + _hero.combat_facing() * 2.0
	var serial := 63
	for dir in moves:
		serial += 1
		_check(_hero.try_block_incoming(dir, serial, _dummy) == "up" and _hero.try_block_incoming(dir,serial,_dummy) == "", "统一格挡且同次去重 " + dir)
	_dummy.global_position = Vector3(40, 0, 40)
	_button(false, MOUSE_BUTTON_RIGHT)
	await create_timer(0.6).timeout
	_check(_hero.melee.guarding(), "松开后空手也停在防御末姿")
	await create_timer(0.74).timeout
	_check(_hero.kit_ready() and _gear.drawn == "empty" and _kit.rig.socket_for(SWORD) == "Hips", "依旧空手")


func _check_nocked(label: String) -> void:
	var rig := _kit.rig
	var bow := rig.parts[BOW] as Node3D
	var arrow := rig.fetched
	var axis := rig.hand().direction_to(rig.hand(true))
	_check(arrow.visible and arrow.global_basis.x.angle_to(axis) < deg_to_rad(.25)
			and arrow.global_position.distance_to(rig.hand()) < .002, "实景箭杆对齐两手 " + label)
	var close := bow.get_child_count() == 2
	for line: Node3D in bow.get_children():
		close = close and line.visible and line.to_global(Vector3.RIGHT).distance_to(arrow.global_position) < .003
	_check(close, "弓弦两端都扣在箭尾 " + label)


func _shoot() -> void:
	_check(_gear.add(BOW) and _gear.put_on(BOW), "弓入格")
	_sync()
	_button(true)
	_button(false)
	_check(not _kit.busy() and not _kit.permits_melee(), "缺箭不启动")
	_check(_gear.add(ARROWS, 2) and _gear.put_on(ARROWS), "装两支余箭")
	_sync()
	_button(true)
	_button(false)
	await create_timer(0.11).timeout
	_button(true, MOUSE_BUTTON_RIGHT)
	_button(false, MOUSE_BUTTON_RIGHT)
	_check(not _kit.busy() and _commits == 0 and not _kit.rig.fetched.visible, "取箭时取消")
	_button(true)
	await create_timer(1.82).timeout
	_check(_kit.ranged.phase == "hold" and _kit.rig.fetched.visible and _commits == 0, "按住不扣")
	_check(not _kit.start_ranged() and _hero.weapon_hitbox.disabled, "保持时不能叠加")
	_check_nocked("步弓")
	await _shot("Bow", Vector3(3.2, 1.78, -2.18), 1.19)
	Input.action_press("move_forward")
	await _frame(14)
	_check(_hero.is_moving and _kit.ranged.phase == "hold", "搭箭时仍可移动")
	_check_nocked("行进")
	Input.action_release("move_forward")
	await _frame(8)
	_button(true, MOUSE_BUTTON_RIGHT)
	_button(false, MOUSE_BUTTON_RIGHT)
	_button(false)
	await create_timer(0.69).timeout
	_check(not _kit.busy() and not _kit.rig.fetched.visible and _commits == 0, "收回不扣")
	_button(true)
	await create_timer(0.91).timeout
	_hero.world_ui_blocked = true
	_button(false)
	_hero.world_ui_blocked = false
	_check(not _kit.busy() and not _kit.rig.fetched.visible and _commits == 0, "界面夺焦")
	_button(true)
	await create_timer(0.92).timeout
	_hero.take_damage(1.0)
	_button(false)
	await create_timer(0.50).timeout
	_check(not _kit.busy() and not _kit.rig.fetched.visible and _commits == 0, "受击取消")
	var camera: Camera3D = _hero.camera_3d
	var mid := camera.get_viewport().get_visible_rect().size * 0.5
	var target := camera.project_ray_origin(mid) + camera.project_ray_normal(mid) * 10
	var body := _dummy.get_node("BodyCollision") as CollisionShape3D
	_dummy.global_position += target - body.global_position
	var before := float(_dummy.health)
	_button(true)
	_button(false)
	await create_timer(2.85).timeout
	_check(_commits == 1 and _gear.arrow_count(ARROWS) == 1 and not _kit.busy(), "点按只扣一支")
	_check(_dummy.health < before and _practice.count("强弓") == 1, "屏幕中心实际命中")
	before = _dummy.health
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(5, 5, 0.14)
	wall.add_child(shape)
	_scene.add_child(wall)
	wall.global_position = (_hero.global_position + target) * 0.5
	_button(true)
	await create_timer(1.85).timeout
	_button(false)
	await create_timer(1.35).timeout
	_check(_commits == 2 and not _gear.has_arrows() and not _kit.rig.parts.has(ARROWS), "末支移除空袋")
	_check(_dummy.health == before and _practice.count("强弓") == 1, "墙体遮挡")
	_button(true)
	_button(false)
	_check(not _kit.busy() and _commits == 2, "末支后不能继续")
	wall.queue_free()


func _throw() -> void:
	var original: Transform3D = _hero.camera_3d.transform
	var before_fov: float = _hero.camera_3d.fov
	_check(_gear.add(THROW) and _gear.put_on(THROW) and _gear.add(THROW) and _gear.put_on(THROW) and _gear.add(THROW), "双袋在身，一袋备用")
	_sync()
	_check(_gear.ready_count()==10 and _kit.rig.cases.size()==2 and _kit.rig.parts[THROW].visible,"两袋共十支")
	_check(_reserve_count()==9,"手持一支，背上九支")
	_button(true)
	var fixed_view := true
	for frame in 43:
		await physics_frame
		fixed_view = fixed_view and _hero.camera_3d.transform.is_equal_approx(original) and is_equal_approx(_hero.camera_3d.fov,before_fov)
	_check(fixed_view and original.origin.is_equal_approx(_hero.cam_default_marker.position), "由弓切换双袋标枪，准备和瞄准逐帧保持原机位")
	_check(_kit.ranged.phase == "hold" and _gear.worn(THROW) and _commits == 2, "保持投掷")
	await _shot("Throw", Vector3(3.39, 1.65, -2.43), 1.17)
	_button(true, MOUSE_BUTTON_RIGHT)
	_button(false, MOUSE_BUTTON_RIGHT)
	_button(false)
	await create_timer(0.67).timeout
	_check(not _kit.busy() and _gear.worn(THROW) and _commits == 2, "取消投掷")
	_button(true)
	_button(false)
	await create_timer(0.64).timeout
	_check(_kit.ranged.phase == "release" and _commits == 2, "松手未交接，实物仍在")
	await create_timer(0.28).timeout
	_check(_commits == 3 and _gear.ready_count()==9 and not _kit.rig.parts[THROW].visible and _reserve_count()==9, "离手扣一支，收势时不复制")
	_hero.take_damage(1.0)
	_check(_kit.busy() and _kit.held == "empty" and _reserve_count()==8
			and _kit.rig.parts[THROW].visible and _kit.rig.socket_for(THROW)=="UpperChest",
			"离手后受击仍然空手，背上八支备用和一支待取")
	var resumed := false
	for step in 170:
		await physics_frame
		if _kit._main and _kit._main.taking and not _kit._main.attached:
			resumed = not _hero.is_hit_stunned() and _kit.rig.socket_for(THROW)=="UpperChest"
		if not _kit.busy():
			break
	_check(resumed and _commits == 3 and _gear.ready_count()==9, "硬直后伸手续取，不跳过取矛动作")
	_check(_practice.count("强掷") == 1 and _hero.weapon_hitbox.disabled, "投掷命中无剑判定")
	for n in range(9,0,-1):
		_check(not _kit.busy() and _kit.held=="throw" and _gear.ready_count()==n and _reserve_count()==n-1,"手与背余量一致 "+str(n))
		_check(_kit.rig.cases.size()==(2 if n>5 else 1), "耗尽去除空袋 "+str(n))
		_button(true)
		_button(false)
		var reached := false
		for step in 230:
			await physics_frame
			if _kit._main and _kit._main.kind=="throw" and not _kit._main.attached:
				reached = _kit.rig.socket_for(THROW)=="UpperChest"
			if not _kit.busy() and _gear.ready_count()<n:
				break
		_check(reached==(n>1) and _commits==13-n,"重新探背，无重复扣款 "+str(n))
	_check(_kit.unarmed() and _gear.bag.count(THROW)==1 and _gear.drawn=="empty" and _kit.rig.cases.is_empty(),"两袋耗尽停手，不自动拆行囊备用")


func _reserve_count() -> int:
	var n := 0
	for bag in _kit.rig.cases:
		var bundle := bag.get_node_or_null("Reserve") as MultiMeshInstance3D
		if bundle and bundle.visible:
			n += bundle.multimesh.visible_instance_count
	return n


func _mounted() -> void:
	var horse := _scene.get_node("Horse") as Node3D
	_hero.global_position = horse.global_position + Vector3(0, 0, 1.2)
	await _frame(16)
	_hero.interact_mount()
	await create_timer(2.4).timeout
	_check(_hero.riding and not _hero.is_mounting, "练习场上马")
	if not _hero.riding:
		return
	_check(_gear.add(ARROWS) and _gear.put_on(ARROWS) and _gear.draw(BOW), "换弓和整袋")
	_gear.quiver = "rear"
	_sync()
	_button(true)
	await create_timer(1.89).timeout
	_check(_kit.ranged.phase == "hold" and _hero.riding and _hero.blend_node.filter_enabled, "骑射保持下半身姿势")
	_check_nocked("骑射")
	var mounted_cam: Vector3 = _hero._cam_base_marker_pos()
	_check(_hero.camera_3d.position.is_equal_approx(mounted_cam), "骑射不改骑乘机位")
	await _shot("Mounted", Vector3(4.9, 2.91, -4.38), 1.54)
	_button(false)
	await create_timer(1.22).timeout
	_check(_commits == 13 and _gear.arrow_count(ARROWS) == 29 and _hero.riding and _hero.kit_ready(), "骑乘松开只扣一支")
