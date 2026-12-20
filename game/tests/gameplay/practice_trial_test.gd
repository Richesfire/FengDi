extends "res://tests/gameplay/menu_layout_test.gd"
## 从主菜单按真实按键进入演武。测试只装备临时行囊，不加载战役。
const Profile := preload("res://action/scripts/carry_profile.gd")
var trial


func _run() -> void:
	if "--fresh" not in OS.get_cmdline_user_args():
		quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-shots="):
			captures = arg.trim_prefix("--ui-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280,720)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	title = Title.new()
	root.add_child(title)
	title.start_requested.connect(func(): jumped += 1)
	await frames(4)
	title._preview()
	await frames(8)
	gallery = title._gallery
	check(not gallery._try.visible,"人物页没有虚构兵器")
	await _enter(4,"w_sword_t1")
	if not is_instance_valid(trial):
		quit(1)
		return
	await _spar()
	await _leave()
	await _enter(9,"w_crossbow_t1")
	await _crossbow()
	await _leave()
	await _enter(6,"w_bow_t1")
	await _shoot("bow")
	await _leave()
	await _enter(7,"w_javelin_t1")
	await _shoot("throw")
	await _leave()
	await _enter(3,"w_spear_t2")
	await _pole_switch()
	await _leave()
	await _enter(3,"w_lance_t1")
	await _brace()
	await _leave()
	await _enter(8,"")
	check(trial._kit.unarmed(), "空手页进场不自动拔剑")
	await _leave()
	await key(KEY_ESCAPE)
	await frames(3)
	check(not is_instance_valid(gallery) and title.nav.is_visible_in_tree() and jumped == 0, "从演武回主菜单，不开启战役")
	print("[校场] 核对 ",checks," 项，失败 ",errors)
	print("[校场] ", "PASS" if errors == 0 else "FAIL")
	quit(0 if errors == 0 else 1)


func _steps(n: int) -> void:
	for frame in n:
		await physics_frame


func _enter(page: int, id: String) -> void:
	gallery.select(page,id)
	gallery._pause(true)
	await frames(3)
	check(gallery._try.visible and not gallery._try.get_global_rect().intersects(gallery._variant.get_global_rect()),"试招入口独立可见")
	if page == 4:
		await snap("Trial-Preview")
	await click(gallery._try)
	await _steps(14)
	trial = gallery._trial
	check(is_instance_valid(trial),"从动作页点击进场")
	if not is_instance_valid(trial):
		return
	check(trial._kit.current_id == id and trial.hero.is_on_floor() and trial.opponent.in_battle, "样品与临时行囊一致 " + id)
	check(trial._viewport.world_3d != root.world_3d and trial._stage.get_node_or_null("AttackUp") == null, "物理空间和陪练隔离")


func _leave() -> void:
	var prior: String = gallery.figure.item
	var pose := gallery.elapsed
	await key(KEY_ESCAPE)
	await frames(3)
	check(not is_instance_valid(trial) and gallery._trial == null and is_instance_valid(gallery), "Esc 只退出校场")
	check(gallery.figure.item == prior and gallery.stopped and is_equal_approx(gallery.elapsed,pose), "保留样品、角度和暂停时间")
	check(get_nodes_in_group("player").is_empty() and get_nodes_in_group("horse").is_empty(),"临时角色和坐骑已释放")


func _spar() -> void:
	check(trial._kit.shield, "带入预览中的盾")
	await snap("Trial-Spar")
	var mid := Vector2(root.size) * 0.5
	await pointer(mid,MOUSE_BUTTON_RIGHT,true)
	await _steps(13)
	check(trial.hero.melee.guarding() and is_instance_valid(gallery), "右键进格挡，不会退出预览")
	await pointer(mid,MOUSE_BUTTON_RIGHT,false)
	await _steps(18)
	Input.action_press("move_forward")
	await _steps(5)
	Input.action_release("move_forward")
	await _steps(8)
	var before := float(trial.opponent.health)
	await move_to(mid,Vector2(5,24))
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await _steps(17)
	check(trial.hero.is_charging and trial.hero.current_attack == "thrust", "鼠标方向和左键蓄势进入正式战斗脚本")
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(55)
	check(trial.opponent.health < before and trial._notice_time > 0.0, "定靶实际接触扣血并显示命中")
	await pointer(mid,MOUSE_BUTTON_WHEEL_UP,true)
	await pointer(mid,MOUSE_BUTTON_WHEEL_UP,false)
	await _steps(105)
	check(trial._kit.held == "back" and not trial._kit.shield, "上滚轮切备用双手剑")
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,true)
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,false)
	await _steps(75)
	check(trial._kit.held == "empty" and trial._kit.shield,"下滚轮收双手并取盾")
	await key(KEY_T)
	await _steps(8)
	check(trial.mode == 1 and trial._kit.shield and trial.opponent.health == trial.opponent.maximum,"T 切换对练并重置两边")
	var hp := float(trial.hero.health)
	for i in 200:
		await physics_frame
		if trial.hero.health < hp:
			break
	check(trial.hero.health < hp, "野战陪练主动接近并命中")
	await key(KEY_HOME)
	await _steps(9)
	check(trial.mode == 1 and trial.hero.health == trial.hero.max_health and trial._kit.current_id == "w_sword_t1", "Home 保留模式并补满")


func _crossbow() -> void:
	var mid := Vector2(root.size) * 0.5
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(22)
	check(trial._kit.ranged.phase == "reload" and trial.gear.arrow_count(trial.gear.arrow_id()) == 30,"试弩首按只装填")
	await _steps(166)
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await _steps(34)
	check(trial._kit.ranged.phase == "hold", "持弩瞄准")
	await snap("Trial-Crossbow")
	await _sight_lines()
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(78)
	check(trial.gear.arrow_count(trial.gear.arrow_id()) == 29, "临时行囊发射扣一箭")
	check(trial.opponent.health < trial.opponent.maximum, "弩箭按初始准星实中十二米固定靶")
	await key(KEY_HOME)
	await _steps(5)
	check(trial.gear.arrow_count(trial.gear.arrow_id()) == 30 and trial._kit.ranged.loaded == "", "重练箭袋复原，弩未上弦")


func _sight_lines() -> void:
	var original: float = trial.hero.cam_pitch
	var id: String = trial._kit.current_id
	for pitch: float in [0.0, 0.35, -0.32, original]:
		trial.hero.cam_pitch = pitch
		trial.hero.camera_pivot.rotation.x = pitch
		await _steps(17)
		var rig = trial._kit.rig
		var weapon: Node3D = rig.parts[id]
		var axis: Vector3 = (rig.hand(true) - rig.hand()).normalized() if trial._kit.held == "bow" else weapon.global_basis.x.normalized()
		var camera: Vector3 = -trial.hero.camera_3d.global_basis.z
		var degrees := rad_to_deg(camera.angle_to(axis))
		check(degrees < 0.5, "%s 俯仰 %.2f 弩槽或搭箭线与视线相差 %.2f°" % [id,pitch,degrees])


func _shoot(kind: String) -> void:
	var mid := Vector2(root.size) * 0.5
	var id: String = trial._kit.current_id
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await _steps(119)
	check(trial._kit.ranged.phase == "hold" and trial.gear.worn(id), kind + " 按住瞄准不消耗")
	if kind == "bow":
		await _sight_lines()
	await snap("Trial-" + kind)
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(88)
	check(trial.opponent.health < trial.opponent.maximum, kind + " 初始准星实中十二米固定靶")
	if kind == "bow":
		check(trial.gear.arrow_count(trial.gear.arrow_id()) == 29, "射出一箭")
	else:
		check(not trial.gear.worn(id) and trial._kit.unarmed(), "掷矛离手消耗且回空手")


func _pole_switch() -> void:
	check(trial._kit.shield and trial.hero._style() == "pole" and trial._kit.thrust_only(), "同一柄矛配盾后走单手上下刺")
	var mid := Vector2(root.size) * 0.5
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,true)
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,false)
	await _steps(74)
	check(not trial._kit.shield and trial.hero._style() == "lance" and trial._kit.thrust_only(), "卸盾改为双手上下刺")
	# 滚轮按真实毫秒去抖。固定帧率快速回归时，74 个物理步可能还不到一轮手势的间隔。
	var rest := int(trial.hero._wheel_last + trial.hero.WHEEL_REST_MS - Time.get_ticks_msec())
	if rest > 0:
		OS.delay_msec(rest + 2)
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,true)
	await pointer(mid,MOUSE_BUTTON_WHEEL_DOWN,false)
	await _steps(74)
	check(trial._kit.shield and trial.hero._style() == "pole", "再取盾同一柄矛恢复单手")


func _brace() -> void:
	await key(KEY_T)
	await _steps(4)
	await key(KEY_T)
	await _steps(5)
	check(trial.mode == 2 and trial.opponent.mounted,"迎骑模式有真实骑手")
	await key(KEY_V)
	await _steps(31)
	check(trial.hero.technique.kind == "brace","步战按 V 架矛")
	await snap("Trial-Brace")
	for i in 205:
		await physics_frame
		if trial.opponent.health < trial.opponent.maximum:
			break
	check(trial.opponent.health < trial.opponent.maximum,"迎面冲阵的骑手触矛受伤")
