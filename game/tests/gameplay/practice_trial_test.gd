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
	await _catalog_flow()
	await _enter(4,"w_sword_t1")
	if not is_instance_valid(trial):
		quit(1)
		return
	await _test_focus()
	await _drop_and_recover()
	await _parry_exchange()
	await _spar()
	await _volley()
	await _leave()
	await _enter(9,"w_crossbow_t1")
	await _crossbow()
	await _leave()
	await _enter(6,"w_bow_t1")
	await _shoot("bow")
	await _return_fire()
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


func _type_query(value: String) -> void:
	for letter in value:
		var event := InputEventKey.new()
		event.unicode = letter.unicode_at(0)
		event.pressed = true
		Input.parse_input_event(event)
		await frames(1)
	await frames(2)


func _catalog_flow() -> void:
	var panel := gallery._catalog
	await click(gallery._browse)
	await frames(3)
	check(panel.visible and panel.query.has_focus() and panel._keys.size() == Profile.catalog().size(), "鼠标打开兵器谱，搜索已聚焦")
	check(gallery.get_child(-1) == panel and panel._panel.get_global_rect().end.y <= gallery.size.y, "目录遮住下面的动作按钮且未溢出")
	await snap("Trial-Catalog")
	await _type_query("长枪 不可配盾")
	check(panel.query.text == "长枪 不可配盾" and panel._keys.size() >= 17
			and panel._keys[0] == "w_lance_t1" and "w_qin_lance_yuqi" in panel._keys
			and panel._keys.all(func(id): return Profile.style(id) == "lance" and not Profile.accepts_shield(id)),
			"中文组合查询覆盖旧长枪和秦地长枪，剔除可配盾的矛，空格不会暂停演武")
	await snap("Trial-Query")
	await key(KEY_ENTER)
	check(not panel.visible and gallery.figure.item == "w_lance_t1" and gallery.figure.index == 3,"回车定位对应动作页")
	var search := InputEventKey.new()
	search.ctrl_pressed = true
	search.keycode = KEY_F
	search.pressed = true
	Input.parse_input_event(search)
	await frames(3)
	check(panel.visible and panel.query.has_focus(), "Ctrl+F 快速查找")
	await _type_query("w_sword")
	await key(KEY_DOWN)
	check(panel._keys.size()==3 and panel._at==1 and gallery.figure.index==3,"输入字母和上下选择不串到动作页")
	await key(KEY_ENTER)
	check(gallery.figure.item=="w_sword_t2" and gallery.figure.index==4, "试持铁剑")
	await click(gallery._browse)
	await _type_query("铁盾")
	check(panel._keys.size()==1 and panel._keys[0]=="w_shield_t3","副手可搜索")
	await click(panel.results,Vector2(0.32, 0.045))
	check(not panel.visible and gallery.figure.shield_id=="w_shield_t3" and gallery.figure.shield
			and gallery.figure.item=="w_sword_t2" and gallery.figure.carry.parts.has("w_shield_t3"), "选盾沿用兼容的主手")
	await _enter(4,"w_sword_t2")
	check(trial._kit.current_off=="w_shield_t3" and trial.gear.shield_id()=="w_shield_t3","带选中的盾入场")
	await _leave()
	await click(gallery._browse)
	await _type_query("铁镞箭")
	await key(KEY_ENTER)
	check(gallery.figure.item=="w_bow_t1" and gallery.figure.arrows_id=="w_arrow_t3" and gallery.figure.carry.parts.has("w_arrow_t3"),
			"选箭袋自动配弓，使用指定箭袋模型")
	gallery.run("demo")
	gallery._pause(true)
	gallery.elapsed = gallery.figure._fetch.contact
	gallery._display()
	var before := gallery.elapsed
	var angle := gallery._turn
	await snap("Trial-FetchRear")
	await key(KEY_R)
	check(gallery.figure.quiver == "waist" and gallery.figure.carry.socket_for("w_arrow_t3") == "Hips"
			and gallery.stopped and gallery.elapsed == before and gallery._turn == angle and gallery.current == "demo",
			"暂停按 R 切到腰侧取箭，保留同一时刻和视角")
	await snap("Trial-FetchWaist")
	await click(gallery._accessory)
	check(gallery.figure.quiver == "rear" and gallery.figure.carry.socket_for("w_arrow_t3") == "Hips"
			and gallery.figure.carry.fetched.visible and gallery.elapsed == before, "按钮切回后腰取箭，手中仍有箭")
	await key(KEY_R)
	await _enter(6,"w_bow_t1")
	check(trial.gear.arrow_id()=="w_arrow_t3" and trial.gear.arrow_count("w_arrow_t3")==30
			and trial.gear.quiver == "waist" and trial._kit.rig.socket_for("w_arrow_t3") == "Hips", "试招沿用选中的箭袋和佩挂位置")
	await key(KEY_R)
	await _steps(5)
	check(trial.gear.quiver == "rear", "校场按 R 改到后腰")
	await key(KEY_HOME)
	await _steps(5)
	check(trial.gear.quiver == "rear" and trial._kit.rig.socket_for("w_arrow_t3") == "Hips", "重练保留校场取箭位置")
	await _leave()
	check(gallery.figure.quiver == "waist", "试招不改预览中的取箭设置")
	await key(KEY_R)
	await click(gallery._browse)
	await _type_query("查无此物")
	await key(KEY_ENTER)
	check(panel.visible and panel._keys.is_empty() and gallery.figure.item=="w_bow_t1","空结果不偷换装备")
	await key(KEY_ESCAPE)
	check(is_instance_valid(gallery) and not panel.visible,"Esc 只关目录")
	gallery.figure.shield_id = ""
	gallery.figure.arrows_id = ""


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
	check(is_zero_approx(trial.hero.cam_pitch) and is_zero_approx(trial.hero.cam_yaw)
			and trial.hero.camera_3d.position.is_equal_approx(trial.hero.cam_default_marker.position)
			and trial.hero.camera_pivot.scene_file_path == "res://action/scenes/player_camera.tscn", "沿用主世界机位，未替玩家瞄准 " + id)


func _leave() -> void:
	var prior: String = gallery.figure.item
	var pose := gallery.elapsed
	await key(KEY_ESCAPE)
	await frames(3)
	check(not is_instance_valid(trial) and gallery._trial == null and is_instance_valid(gallery), "Esc 只退出校场")
	check(gallery.figure.item == prior and gallery.stopped and is_equal_approx(gallery.elapsed,pose), "保留样品、角度和暂停时间")
	check(get_nodes_in_group("player").is_empty() and get_nodes_in_group("horse").is_empty(),"临时角色和坐骑已释放")


func _test_focus() -> void:
	var hero := trial.hero as CharacterBody3D
	var target := trial.opponent as CharacterBody3D
	var hud := hero.focus_hud as Control
	var camera := hero.camera_3d as Camera3D
	hero._look(Vector2(0,115))
	await _steps(5)
	var mid := camera.get_viewport().get_visible_rect().size*.5
	var ray := camera.project_ray_normal(mid)
	var eye := camera.project_ray_origin(mid)
	var chest := eye+ray*((1.15-eye.y)/ray.y)
	target.global_position = chest-Vector3.UP*1.15
	await _steps(18)
	check(hud.target_name=="校场陪练" and not hero.mount_prompt.visible,"瞄准对手只在下方显示名称")
	hero.set_process(false)
	await _steps(4)
	check(hud.target_name=="","观察镜头不残留准星名称")
	hero.set_process(true)
	target.set_hostility(false)
	await _steps(18)
	check(hud.target_name=="","友军不冒敌方名称")
	target.set_hostility(true)
	var wall := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3,4,.18)
	var collider := CollisionShape3D.new()
	collider.shape = box
	wall.add_child(collider)
	trial._stage.add_child(wall)
	wall.global_position = chest.lerp(eye,.22)
	await _steps(18)
	check(hud.target_name=="","墙遮住准星后看不到墙后目标")
	wall.queue_free()
	await _steps(14)
	check(hud.target_name=="校场陪练","视线恢复后重新识别")
	target.take_damage(5.0,"projectile",null)
	check(hud.hits.is_empty(),"非本人伤害不计入个人战果")
	target.take_damage(12.0,"projectile",hero)
	await _steps(8)
	var hp := float(target.health)
	target.take_damage(999.0,"projectile",hero)
	await _steps(20)
	check(hud.hits.size()==2 and hud.hits[0].down and hud.hits[0].amount==roundi(hp) and not hud.hits[1].down and hud.target_name=="","多次命中分行，仅显示实扣伤害，倒地清名")
	await snap("Trial-Finish")
	await _steps(200)
	check(hud.hits.is_empty(),"战果逐条消退")
	await key(KEY_HOME)
	await _steps(14)


func _drop_and_recover() -> void:
	var slot: String = trial.gear.equipped_slot("w_sword_t1")
	var shield: String = trial._kit.current_off
	await key(KEY_G)
	await _steps(5)
	check(trial._kit.current_id.is_empty() and trial._kit.current_off == shield and not trial.gear.worn("w_sword_t1")
			and trial.gear.worn("w_greatsword_t1") and trial._pieces.size() == 1, "G 放下剑，只留手中盾，不自动拔备用兵器")
	var first: int = trial._nearby
	check(trial.hero.mount_prompt.text=="捡回" and trial.hero.focus_hud.subject==Profile.title("w_sword_t1"),"捡回动作与物品名分两行")
	var bindings := preload("res://scripts/input/bindings.gd")
	var saved: Dictionary = bindings.assigned.duplicate()
	bindings.assigned["interact"] = KEY_H
	await _steps(4)
	check(trial.hero.focus_hud._key=="H" and trial.hero.mount_prompt.text=="捡回","自定义交互键只替换键帽")
	bindings.assigned = saved
	check(first > 0 and trial._drops.models.has(first), "脚边出现剑和拾取目标")
	var where: Vector3 = trial.hero.global_position
	trial.hero.global_position += Vector3.RIGHT * 5
	await _steps(4)
	await key(KEY_F)
	check(trial._pieces.size() == 1 and trial._nearby == 0, "远处不能捡回试招兵器")
	trial.hero.global_position = where
	await _steps(4)
	await key(KEY_F)
	await _steps(62)
	check(trial._kit.current_id == "w_sword_t1" and trial._kit.current_off == shield and trial._pieces.is_empty()
			and trial.gear.equipped_slot("w_sword_t1") == slot and not trial.hero.is_mounting, "F 归还原携行格，拾取不触发上马")
	await key(KEY_G)
	await _steps(3)
	await key(KEY_G)
	await _steps(3)
	await key(KEY_G)
	await _steps(3)
	check(trial._kit.unarmed() and trial._pieces.size() == 2 and trial.gear.worn("w_greatsword_t1"), "第二次放盾，空手不丢背上物品")
	var old: Node3D = trial._drops
	await key(KEY_HOME)
	await _steps(14)
	check(not is_instance_valid(old) and trial._drops.models.is_empty() and trial._pieces.is_empty()
			and trial._kit.current_id == "w_sword_t1" and trial._kit.shield, "重练清掉所有落地模型和临时记录")


func _parry_exchange() -> void:
	# 近身交锋两边各出一刀。用正式动作在固定间距交手，不直接调用伤害或弹刀回调。
	var mid := Vector2(root.size) * 0.5
	var guard := trial.opponent as CharacterBody3D
	guard.global_position = trial.hero.global_position + Vector3.FORWARD * 1.09
	guard.melee.defend("down")
	guard._guard_left = 3.0
	guard._show_phase()
	await _steps(18)
	await move_to(mid, Vector2(0, 27))
	await pointer(mid, MOUSE_BUTTON_LEFT, true)
	await pointer(mid, MOUSE_BUTTON_LEFT, false)
	for tick in 80:
		await physics_frame
		if trial.hero._rebound != null:
			break
	await _steps(4)
	check(trial.hero._rebound != null and guard._recoil != null and guard._recoil.pulse > 0.05
			and guard.health == guard.maximum and trial._notice == "对手挡下了这一击",
			"近战挡住玩家刺击，陪练受力、玩家弹刀、提示与血量一致")
	await _steps(39)
	check(trial.hero.kit_ready() and guard.melee.phase == "idle" and guard._recoil != null and is_zero_approx(guard._recoil.pulse),
			"弹刀后两边正常回到待机")
	await key(KEY_HOME)
	await _steps(12)
	guard = trial.opponent
	guard.global_position = trial.hero.global_position + Vector3.FORWARD * 1.09
	await _steps(5)
	guard._attack(trial.hero, false)
	trial.hero.block_dir_keep = guard.Rules.counter(guard._attack_dir)
	trial.hero.last_mouse_relative = Vector2.ZERO
	await pointer(mid, MOUSE_BUTTON_RIGHT, true)
	for tick in 80:
		await physics_frame
		if guard._blocked_from >= 0.0:
			break
	var stopped: float = guard._blocked_from
	check(stopped > 0.0 and not guard.melee.live() and trial.hero.health == trial.hero.max_health
			and trial._notice == "格挡成功", "玩家招架，野战兵停在接触帧且立即关闭伤害")
	await _steps(5)
	check(stopped > 0.0 and guard._blocked_from >= 0.0 and guard._animation.current_animation_position < stopped,
			"被弹开的刀沿原动作回撤")
	await _steps(24)
	check(guard._blocked_from < 0 and guard.melee.phase == "idle" and guard._animation.is_playing()
			and guard._animation.current_animation.ends_with("idle_weapon"), "回弹结束淡回原兵器待机")
	await pointer(mid, MOUSE_BUTTON_RIGHT, false)
	await key(KEY_HOME)
	await _steps(12)


func _spar() -> void:
	check(trial._kit.shield, "带入预览中的盾")
	await snap("Trial-Spar")
	var mid := Vector2(root.size) * 0.5
	await pointer(mid,MOUSE_BUTTON_RIGHT,true)
	await _steps(13)
	check(trial.hero.melee.guarding() and is_instance_valid(gallery), "右键进格挡，不会退出预览")
	await pointer(mid,MOUSE_BUTTON_RIGHT,false)
	await _steps(54)
	check(trial.hero.melee.guarding(), "校场松键后保持防御")
	await _steps(23)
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
	check(trial.opponent.health < before and not trial.hero.focus_hud.hits.is_empty() and trial.hero.focus_hud.hits[0].amount == roundi(before-trial.opponent.health), "定靶实际接触扣血并显示命中")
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


func _incoming() -> bool:
	for i in 365:
		await physics_frame
		if not trial._volley.bolts.is_empty():
			return true
	return false


func _volley() -> void:
	await key(KEY_T)
	await _steps(4)
	await key(KEY_T)
	await _steps(5)
	var mid := Vector2(root.size) * 0.5
	check(trial.mode == 3 and trial.opponent.archer and trial.opponent.ranged_kind == "bow", "对射模式的剑盾对手换成野战弓手")
	await pointer(mid, MOUSE_BUTTON_RIGHT, true)
	for tick in 265:
		await physics_frame
		if trial.opponent._shot.phase == "hold":
			await _steps(3)
			break
	var bow: Figure.Carry = trial.opponent._rig
	check(bow.fetched.visible and bow.fetched.global_basis.x.angle_to(bow.hand().direction_to(bow.hand(true))) < deg_to_rad(.25),
			"野战弓手满弓时箭杆对准左手弓把")
	var fired := await _incoming()
	check(fired and trial.opponent.arrows == 29 and trial.hero.melee.guarding(), "正面举盾，真实射手离弦扣箭")
	if fired:
		# 让离弦后的射手站到持盾者背后。已发出的箭仍从正面飞来。
		trial.opponent.global_position = trial.hero.global_position + Vector3.BACK * 12
		await _steps(27)
		check(trial.hero.health == trial.hero.max_health and trial._notice == "格挡成功"
				and trial._volley.bolts.is_empty(), "正面挡住飞箭，不根据射手之后的位置改判")
		var shield: Node3D = trial._kit.rig.parts[trial._kit.current_off]
		var rack := shield.get_node_or_null("LodgedArrows")
		check(rack != null and rack.get_child_count() == 1, "一次实射只在玩家盾上留一支箭")
		trial.opponent.global_position = trial.hero.global_position + Vector3.FORWARD * 12
		await snap("Trial-Guard")
	await pointer(mid, MOUSE_BUTTON_RIGHT, false)
	await key(KEY_HOME)
	await _steps(5)
	trial.hero.cam_yaw = PI
	trial.hero.camera_pivot.rotation.y = PI
	await pointer(mid, MOUSE_BUTTON_RIGHT, true)
	fired = await _incoming()
	check(fired, "背向射手时仍会遭到射击")
	if fired:
		trial.opponent.global_position = trial.hero.global_position + Vector3.BACK * 12
		await _steps(27)
		check(trial.hero.health < trial.hero.max_health, "背后飞来的箭不能被正面盾挡住")
	await pointer(mid, MOUSE_BUTTON_RIGHT, false)
	await key(KEY_HOME)
	await _steps(5)
	fired = await _incoming()
	check(fired, "重练后射手可再射")
	if fired:
		var arrow: Node3D = trial._volley.bolts[0]
		await key(KEY_T)
		await _steps(5)
		check(trial.mode == 0 and not is_instance_valid(arrow) and trial._volley.bolts.is_empty()
				and trial.hero.health == trial.hero.max_health, "换场回到定靶，清掉在途箭和旧场景")


func _aim_at_chest() -> void:
	# 和实战一样，用鼠标将准星移向目标。校场不再按武器自动改变起始角度。
	var actor := trial.hero as CharacterBody3D
	var distance: float = actor.global_position.distance_to(trial.opponent.global_position)
	var pitch := -atan2(actor.camera_pivot.global_position.y + actor.camera_3d.position.y - trial.opponent.global_position.y - 1.22, distance)
	await move_to(Vector2(root.size) * 0.5, Vector2(actor.cam_yaw, actor.cam_pitch - pitch) / 0.002)


func _crossbow() -> void:
	var mid := Vector2(root.size) * 0.5
	await _aim_at_chest()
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
	var look := InputEventKey.new()
	look.keycode = KEY_QUOTELEFT
	look.pressed = true
	trial.hero._input(look)
	await move_to(mid, Vector2(76, 19))
	await pointer(mid, MOUSE_BUTTON_LEFT, false)
	await _steps(42)
	check(trial.hero.is_holding_cam and trial._kit.ranged.loaded == "w_crossbow_t1" and not trial._reticle.visible
			and trial.gear.arrow_count(trial.gear.arrow_id()) == 30, "自由观察时收回未发射的弩，不能转身偷射或丢箭")
	look.pressed = false
	trial.hero._input(look)
	await _steps(64)
	check(trial.hero.camera_3d.position.is_equal_approx(trial.hero.cam_default_marker.position) and trial._reticle.visible, "退出自由观察平滑归回校场默认机位")
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await _steps(34)
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(78)
	check(trial.gear.arrow_count(trial.gear.arrow_id()) == 29, "临时行囊发射扣一箭")
	check(trial.opponent.health < trial.opponent.maximum, "弩箭按准星实中十二米固定靶")
	await key(KEY_HOME)
	await _steps(5)
	check(trial.gear.arrow_count(trial.gear.arrow_id()) == 30 and trial._kit.ranged.loaded == "", "重练箭袋复原，弩未上弦")
	for i in 3:
		await key(KEY_T)
		await _steps(4)
	check(trial.opponent.ranged_id == "w_crossbow_t1" and trial.opponent.ranged_kind == "crossbow", "选择弩时对手试同款弩")
	await _steps(60)
	check(trial.opponent._shot.phase == "reload" and trial.opponent.arrows == 30, "弩手先装填")
	var fired := await _incoming()
	await _steps(25)
	check(fired and trial.hero.health < trial.hero.max_health and trial.opponent.arrows == 29, "弩手首发命中后仅扣一箭")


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
	await _aim_at_chest()
	await pointer(mid,MOUSE_BUTTON_LEFT,true)
	await _steps(119)
	check(trial._kit.ranged.phase == "hold" and trial.gear.worn(id), kind + " 按住瞄准不消耗")
	if kind == "bow":
		await _sight_lines()
	await snap("Trial-" + kind)
	await pointer(mid,MOUSE_BUTTON_LEFT,false)
	await _steps(88)
	check(trial.opponent.health < trial.opponent.maximum, kind + " 按准星实中十二米固定靶")
	if kind == "bow":
		check(trial.gear.arrow_count(trial.gear.arrow_id()) == 29, "射出一箭")
	else:
		check(trial.gear.worn(id) and trial.gear.ready_count()==9 and trial._kit.rig.cases.size()==2,"双袋试招投一支仍余九支")
		await _steps(68)
		check(trial._kit.held=="throw" and not trial._kit.busy() and trial._kit.rig.parts[id].visible,"收势后从背上重新取矛")
		await snap("Trial-throw-rest")


func _return_fire() -> void:
	# 同一个开局、同一个持盾对手。只移动鼠标改变准星高度，完整走取箭、搭弓、离弦流程。
	var mid := Vector2(root.size) * 0.5
	for high in [true, false]:
		await key(KEY_T if high else KEY_HOME)
		await _steps(7)
		var target := trial.opponent as CharacterBody3D
		var archer := trial.hero as CharacterBody3D
		await pointer(mid, MOUSE_BUTTON_LEFT, true)
		await _steps(109)
		check(trial.mode == 1 and trial._kit.ranged.phase == "hold" and target.melee.guarding()
				and target.cover.active and target.velocity.length() > 0, "对练持盾者看见搭弓后举盾走近")
		var distance := archer.global_position.distance_to(target.global_position) - 0.65
		var yaw := asin(archer.camera_3d.position.x / distance)
		var pitch := -atan2(archer.camera_pivot.global_position.y + archer.camera_3d.position.y - target.global_position.y - (1.29 if high else 0.52), distance)
		await move_to(mid, Vector2(archer.cam_yaw - yaw, archer.cam_pitch - pitch) / 0.002, true)
		await pointer(mid, MOUSE_BUTTON_LEFT, false)
		await _steps(21)
		var shield: Node3D = target._rig.parts[target._shield]
		var rack := shield.get_node_or_null("LodgedArrows")
		check(trial.gear.arrow_count(trial.gear.arrow_id()) == 29, "真正离弦一次只扣一支箭")
		if high:
			check(target.health == target.maximum and trial.hero.focus_hud.hits.is_empty() and trial._notice == "对手挡下了这一击" and trial._notice_time > 0
					and rack != null and rack.get_child_count() == 1, "正中推进中的盾，显示挡箭并留下箭杆")
			await snap("Trial-Advance")
		else:
			check(target.health < target.maximum and not trial.hero.focus_hud.hits.is_empty() and trial.hero.focus_hud.hits[0].title=="对练剑士" and rack == null,
					"瞄准盾下小腿，命中扣血且盾上不留箭")
			await snap("Trial-LowShot")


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
	await key(KEY_X)
	await _steps(31)
	check(trial.hero.technique.kind == "brace","步战按 X 架矛")
	await snap("Trial-Brace")
	for i in 205:
		await physics_frame
		if trial.opponent.health < trial.opponent.maximum:
			break
	check(trial.opponent.health < trial.opponent.maximum,"迎面冲阵的骑手触矛受伤")
