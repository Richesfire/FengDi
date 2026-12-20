extends SceneTree
## 真实 IAS 角色。所有样本都只存在于动作演练场，无需读取主存档。
const Motion := preload("res://action/scripts/loadout_motion.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
var _checks := 0
var _errors := 0
var _hero: CharacterBody3D
var _scene: Node3D
var _kit: Motion
var _camera: Camera3D
var _shots := ""
var _events: Array = []
var _practice: Array = []
var _dummy: CharacterBody3D
const SWORD := "w_sword_t1"
const OFF := "w_shield_t1"
const BACK := "w_greatsword_t1"
const KIT := [SWORD,OFF,BACK]


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	_checks += 1
	if not ok:
		print("[剑盾] FAIL ", note)
		_errors += 1


func _frame(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(id: String, where := Vector3(-1.7, 1.45, -3.7), height := 1.06) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	_camera.global_position = _hero.global_position + where
	_camera.look_at(_hero.global_position + Vector3.UP * height)
	_camera.current = true
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(_shots.path_join("FengDi-" + id + ".png")) == OK, "截图")


func _prepare_scene() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--kit-shots="):
			_shots = a.trim_prefix("--kit-shots=")
	_scene = preload("res://action/scenes/main.tscn").instantiate()
	for child in _scene.get_children():
		if child.name == "AttackThrust":
			_dummy = child
			continue
		if child.name.begins_with("Attack") or child.name.begins_with("Block") or child.name == "Vegetation":
			child.free()
	root.add_child(_scene)
	current_scene = _scene
	_dummy.set_physics_process(false)
	_dummy.global_position = Vector3(40, 0, 40)
	_dummy.visible = false
	for sun in _scene.find_children("*", "DirectionalLight3D", true, false):
		sun.light_energy = 0.86
		sun.shadow_enabled = true
	root.msaa_3d = Viewport.MSAA_4X
	# 只更改演练场的灯光与马位。上马区域使用正式主场景的尺寸。
	_scene.get_node("Horse").global_position = Vector3(9.0, 0.0, -9.0)
	var mount := _scene.get_node("Horse/MountArea/CollisionShape3D") as CollisionShape3D
	mount.shape = BoxShape3D.new()
	mount.shape.size = Vector3(4.0, 2.5, 4.0)
	mount.transform = Transform3D.IDENTITY
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("69776c")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("f1ecdd")
	env.ambient_light_energy = 0.66
	_scene.get_node("WorldEnvironment").environment = env
	var fill := DirectionalLight3D.new()
	_scene.add_child(fill)
	fill.rotation_degrees = Vector3(-37, 153, 0)
	fill.light_color = Color("ffe9cd")
	fill.light_energy = 0.96
	_hero = _scene.get_node("Player")
	_hero.enable_world_defeat = true
	_hero.enable_loadout()
	_hero.get_node("PlayerHUD").visible = false
	_kit = _hero.loadout
	_kit.equip(KIT, BACK, "", "", "waist", false)
	_kit.transferred.connect(func(which): _events.append(which))
	_hero.world_practice.connect(func(skill): _practice.append(skill))
	_camera = Camera3D.new()
	_scene.add_child(_camera)
	_camera.fov = 35
	Outfit.apply(_hero.get_node("CharacterRig/character"), {"头":"qin_helm_t4", "身":"qin_body_t4", "肩":"qin_shoulder_t4", "腿":"qin_boot_t3", "手":"qin_arm_t3"})
	await _frame(12)


func _await_kit() -> void:
	for i in 260:
		if not _kit.busy():
			return
		await physics_frame
	_check(false, "换装未在限定时间结束")


func _run() -> void:
	await _prepare_scene()
	_check(_kit.SET.get_animation_list().size() == 48, "48 段源动作")
	_check(_kit.held == "back" and _kit.rig.socket_for(BACK) == "RightHand" and _hero.has_weapon, "原动作套装")
	_kit.equip(KIT, SWORD, OFF, "", "waist", true)
	_check(_kit.active_clip == "switch_up" and _kit.action == "put", "向上收回")
	var seen := {}
	var switched := false
	var start := _hero.global_position
	Input.action_press("move_forward")
	for i in 260:
		await physics_frame
		if _kit.busy():
			seen[_kit.active_clip] = true
			if _kit._off:
				seen[_kit._off.clip] = true
			if _kit.action == "take" and _kit._transferred and not switched:
				switched = true
				await _shot("Draw", Vector3(1.4, 1.5, -3.2))
			_check(_hero.weapon_hitbox.disabled and not _hero.is_attacking, "切换期间没有残留判定")
		else:
			break
	Input.action_release("move_forward")
	await _frame(18)
	_check(_hero.global_position.distance_to(start) > 1.5, "切换期间仍可行走")
	_check(not _kit.busy() and seen.has("switch_left") and seen.has("switch_shield") and _events == ["empty","side"], "先收后取，只交接一次")
	_check(_kit.rig.parts.size() == 3 and _kit.rig.socket_for(BACK) == "UpperChest" and not _kit._long.visible, "挂件唯一")
	_check(_kit.rig.socket_for(OFF) == "LeftUpperArm" and _kit.rig.socket_for(SWORD) == "RightHand", "原文件约束")
	_check(is_equal_approx(_hero._get_anim_length("attack_left_swing", 0.0), 14.0 / 24.0), "时长取单手剑片")
	var total := 0
	for state: String in _kit._nodes:
		for node: AnimationNodeAnimation in _kit._nodes[state]:
			total += 1
			_check(node.animation == _kit.clip_for(state), "应用 " + state)
	_check(total >= 57, "步行、待机、攻击、剑挡、连招和中段衔接")
	_check_mount_copy()
	_check_midpoints()
	await _shot("SwordShield")
	await _shot("Carried", Vector3(1.9, 1.5, 3.7))
	for dir in ["up", "left", "right", "down"]:
		_hero.last_mouse_relative = Vector2.ZERO
		_hero.block_dir_keep = dir
		_hero._set_blocking(true)
		await create_timer(0.27).timeout
		_check(_hero.is_blocking and _hero.attack_sm.get_current_node() == "block_" + dir and
				_kit._attacks.get_node("block_" + dir).animation == "dun_block_" + dir, "持盾 " + dir)
		if dir == "up":
			await _shot("ShieldGuard", Vector3(1.89, 1.42, -3.4))
		_hero._set_blocking(false)
		await create_timer(0.31).timeout
		_check(not _hero.is_blocking and not _hero.is_recovering, "收盾 " + dir)
	_kit.equip(KIT, SWORD, "", "", "waist", true)
	_check(_kit.active_clip == "switch_shield" and _kit.action == "put" and _kit.rig.socket_for(OFF) == "LeftUpperArm"
			and not _kit.permits_melee() and not _kit.permits_guard(), "收盾从左臂开始，动作中不能出招")
	await _await_kit()
	_check(_kit.rig.socket_for(OFF) == "UpperChest" and not _kit.shield and _kit._attacks.get_node("block_up").animation == "dsj_block_up", "切到单手剑格挡")
	_hero._set_blocking(true)
	await create_timer(0.36).timeout
	_check(_hero.is_blocking, "单手剑格挡")
	await _shot("SideGuard", Vector3(-1.95, 1.5, -3.1))
	_hero._set_blocking(false)
	await create_timer(0.92).timeout
	_kit.equip(KIT, SWORD, OFF, "", "waist", true)
	_check(_kit.active_clip == "switch_shield" and _kit.action == "take" and _kit.rig.socket_for(OFF) == "UpperChest", "同一片取盾从背上开始")
	await _await_kit()
	_check(_kit.shield and _kit.rig.socket_for(OFF) == "LeftUpperArm", "完成取盾")
	for dir in ["left","right","up","thrust"]:
		_hero._begin_charge(dir)
		await create_timer(0.25).timeout
		_check(_hero.is_charging and _hero.attack_sm.get_current_node() == "attack_" + dir + "_raise", "举起 " + dir)
		_hero._release_attack()
		await create_timer(0.32).timeout
		_check(_hero.is_attacking and _hero.attack_sm.get_current_node() == "attack_" + dir + "_swing", "挥动 " + dir)
		if dir == "left":
			await _shot("SwordStep")
		await create_timer(0.77).timeout
		_check(not _hero.is_attacking and not _hero.is_recovering and _hero.weapon_hitbox.disabled, "收势 " + dir)
	await _exercise_guard("down", true)
	await _exercise_guard("up", false)
	await _exercise_hit("地面")
	_check(_practice.count("武器掌握") == 1, "命中获得一次历练")
	_hero._begin_charge("up")
	await create_timer(0.26).timeout
	_hero._release_attack()
	await create_timer(0.29).timeout
	_hero.lmb_held = true
	_hero.attack_buffered = true
	_hero.mouse_move_delta = Vector2(10, 0)
	await create_timer(0.43).timeout
	_check(_hero.is_charging and _hero._charging_combo and _hero.current_attack == "right"
			and _hero.attack_sm.get_current_node() == "attack_combo_raise_up_to_right", "上接右")
	_hero.lmb_held = false
	_hero._release_attack()
	await create_timer(1.42).timeout
	await _repeat_direction()
	_kit.equip(KIT, "", "", "", "waist", true)
	await create_timer(0.1).timeout
	_hero.take_damage(1.0)
	await create_timer(0.7).timeout
	_check(not _kit.busy() and not _hero.has_weapon and _kit.rig.socket_for(SWORD) == "Hips" and not _hero.is_blocking and _hero.weapon_hitbox.disabled, "受击中断收纳")
	_kit.equip(["w_bow_t1"], "w_bow_t1", "", "", "waist", false)
	_check(not _kit.retrieve_arrow("waist"), "没有箭袋不可取箭")
	for place in ["waist", "rear"]:
		_kit.equip(["w_bow_t1","w_arrow_t1",SWORD,OFF], "w_bow_t1", "", "w_arrow_t1", place, false)
		_check(_kit.rig.socket_for("w_bow_t1") == "LeftHand" and _kit.rig.socket_for("w_arrow_t1") == "Hips", "实际弓和箭袋 " + place)
		_check(_kit.retrieve_arrow(place) and not _kit.retrieve_arrow(place), "同帧仅一次 " + place)
		_check(_kit.active_clip == "switch_down", "取箭 " + place)
		var contact: float = _kit._main.contact
		await create_timer(contact * 0.4).timeout
		_check(not _kit.rig.fetched.visible, "尚未摸到箭，不提前出现 " + place)
		await create_timer(contact * 0.6 + 0.055).timeout
		_check(_kit.rig.fetched.visible and _hero.weapon_hitbox.disabled, "取箭可见，无近战误判")
		await _shot("Fetch" + place.capitalize(), Vector3(-2.9,1.64,2.9), 1.06)
		await create_timer(0.66).timeout
	_check(_events.count("arrow") == 2, "取箭交接恰好两次")
	_hero.take_damage(1.0)
	await create_timer(0.48).timeout
	_check(not _kit.rig.fetched.visible and _hero.kit_ready() and not _hero.has_weapon, "持箭受击后清掉箭和判定")
	_kit.equip(KIT, BACK, "", "", "waist", false)
	_check(_kit._moves.get_node("idle_weapon").animation == "s_idle_weapon" and _kit._attacks.get_node("attack_left_swing").animation == "s_attack_left_swing", "恢复原套装")
	var poles := [BACK, OFF, "w_spear_t1"]
	_kit.equip(poles, "", OFF, "", "waist", true)
	await _await_kit()
	_check(_kit.shield and not _hero.has_weapon and _kit.rig.socket_for(BACK) == "UpperChest" and _kit.rig.socket_for(OFF) == "LeftUpperArm"
			and not _kit.permits_melee() and _kit.permits_guard(), "空右手、单持盾")
	await _shot("ShieldOnly", Vector3(1.55, 1.52, -3.7))
	_hero._set_blocking(true)
	await create_timer(0.32).timeout
	_check(_hero.is_blocking and _kit.clip_for("block_up") == "dun_block_up", "单持盾可防御")
	_hero._set_blocking(false)
	await create_timer(0.72).timeout
	_kit.equip(poles, "w_spear_t1", OFF, "", "waist", true)
	await create_timer(1.1).timeout
	_check(_kit.shield and _kit.single() and _kit.held == "pole" and _kit.rig.socket_for("w_spear_t1") == "RightHand"
			and _kit.rig.socket_for(OFF) == "LeftUpperArm", "单手长杆和盾同时在手")
	await _shot("PoleShield", Vector3(2.5, 1.9, -4.5), 1.52)
	await _pole_directions()
	_kit.equip(KIT, BACK, "", "", "waist", false)
	var horse := _scene.get_node("Horse") as Node3D
	_hero.global_position = horse.global_position + Vector3(0,0,1.2)
	await _frame(16)
	_check(not _hero._find_mount_target().is_empty(), "站在主世界可上马区域")
	_hero.interact_mount()
	await create_timer(2.4).timeout
	_check(_hero.riding and not _hero.is_mounting, "上马")
	if _hero.riding:
		_kit.equip(KIT, SWORD, OFF, "", "waist", true)
		await _await_kit()
		_hero._begin_charge("right")
		await create_timer(0.45).timeout
		_check(_hero.riding and _hero.is_charging and _hero.blend_node.filter_enabled and _kit.shield, "骑乘上身分层")
		await _shot("MountedGuard", Vector3(-3.8, 2.6, -6.4), 1.24)
		_hero._release_attack()
		await create_timer(1.25).timeout
		_check(_hero.riding and _hero.kit_ready(), "骑乘收势")
		_kit.equip(poles, "w_spear_t1", OFF, "", "waist", false)
		_hero.mouse_move_delta = Vector2(-25, -6)
		_hero._begin_charge()
		await create_timer(0.38).timeout
		_check(_hero.riding and _hero.current_attack == "up" and _hero.blend_node.filter_enabled and _kit.shield, "骑乘矛盾采用上戳刺")
		_hero._release_attack()
		await create_timer(1.32).timeout
		_kit.equip(KIT, SWORD, OFF, "", "waist", false)
		_check(_kit.clip_for("attack_up_swing") == "dsj_attack_up_swing", "切回单手恢复上劈")
		await _exercise_hit("骑乘")
		_check(_practice.count("武器掌握") == 2, "骑乘额外一次真实命中历练")
		_events.clear()
		_kit.equip([SWORD, "w_sword_t2", OFF], "w_sword_t2", OFF, "", "waist", true)
		_check(_kit.busy() and _kit.action == "put" and _kit.active_clip == "switch_left", "同类换装先归原位")
		await create_timer(1.62).timeout
		_check(_events == ["empty","side"] and _kit.current_id == "w_sword_t2" and _kit.rig.socket_for(SWORD) == "Hips"
				and _kit.rig.socket_for("w_sword_t2") == "RightHand", "同动作组两件实物各归其位")
	print("[剑盾] 状态节点 ", total, "，检查 ", _checks, " 项，失败 ", _errors)
	print("[剑盾] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)

func _pole_directions() -> void:
	_check(_kit.POLE_SET.get_animation_list().size() == 23, "单手长杆独立库")
	for key in _kit.POLE_SET.get_animation_list():
		if key.begins_with("fd_pole_attack_"):
			_check("left" not in key and "right" not in key, "不含横向进攻 " + key)
	for id in ["w_spear_t1", "w_spear_t2", "w_spear_t3"]:
		_check(Motion.Profile.thrust_only(id) and Motion.Profile.accepts_shield(id), "可配盾两向 " + id)
	_check(not Motion.Profile.thrust_only("w_polearm_t1") and not Motion.Profile.accepts_shield("w_polearm_t1"), "普通双手长杆四向")
	_check(Motion.Profile.thrust_only("w_lance_t1") and not Motion.Profile.accepts_shield("w_lance_t1"), "双手长枪特例只上下戳刺")
	_check(_kit._moves.get_node("idle_weapon").animation == "fd_pole_idle_weapon", "长杆待机")
	for d in ["up","thrust"]:
		for phase in ["raise", "swing", "recover"]:
			var state := "attack_%s_%s" % [d, phase]
			_check(_kit._attacks.get_node(state).animation == "fd_pole_" + state, "长杆 " + state)
		for e in ["up","thrust"]:
			for suffix in ["", "_mid"]:
				var combo := "attack_combo_raise_%s_to_%s%s" % [d, e, suffix]
				_check(_kit._attacks.get_node(combo).animation == "fd_pole_" + combo, "长杆 " + combo)
	for d in ["up", "down", "left", "right"]:
		_check(_kit.clip_for("block_" + d) == "dun_block_" + d, "盾保留四向 " + d)
	_hero.attack_dir = _hero.AttackDir.RIGHT
	_hero.mouse_move_delta = Vector2(30, 0)
	_hero._begin_charge()
	await create_timer(0.38).timeout
	_check(_hero.current_attack == "thrust" and _hero.attack_sm.get_current_node() == "attack_thrust_raise", "横向旧值回退下戳刺")
	_hero._release_attack()
	await create_timer(0.25).timeout
	_check(_hero.is_attacking and _hero.attack_sm.get_current_node() == "attack_thrust_swing", "下戳刺主段")
	await _shot("PoleLow", Vector3(4.8, 1.7, -3.1), 1.32)
	_hero.lmb_held = true
	_hero.attack_buffered = true
	_hero.mouse_move_delta = Vector2(32, -7)
	await create_timer(0.52).timeout
	_check(_hero.is_charging and _hero.current_attack == "up" and _hero.attack_sm.get_current_node() == "attack_combo_raise_thrust_to_up", "下接上，不进入右劈")
	_hero.lmb_held = false
	await create_timer(0.24).timeout
	_hero._release_attack()
	await create_timer(0.25).timeout
	_check(_hero.is_attacking and _hero.attack_sm.get_current_node() == "attack_up_swing", "上戳刺主段")
	await _shot("PoleHigh", Vector3(4.8, 1.7, -3.1), 1.32)
	var mid := false
	for i in 90:
		await physics_frame
		if _hero.is_recovering and _hero.attack_sm.get_current_node() == "attack_up_recover":
			_hero.mouse_move_delta = Vector2(-21, 0)
			mid = _hero._start_combo_mid_from_recover()
			break
	_check(mid and _hero._charge_clip == "fd_pole_attack_combo_raise_up_to_up_mid", "收势横移保持上戳刺")
	_hero._release_attack()
	await create_timer(1.48).timeout
	_check(_hero.kit_ready(), "长杆收势结束")
	_kit.equip(["w_spear_t1", OFF], "w_spear_t1", "", "", "waist", false)
	_hero.mouse_move_delta = Vector2(-23, 6)
	_check(not _kit.shield and _kit.thrust_only() and _hero._select_attack_dir() == _hero.AttackDir.THRUST, "收盾仍是两向")
	_check(_hero._judge_mouse_dir(Vector2.LEFT * 15) == _hero.AttackDir.LEFT and _kit.clip_for("block_left") == "fd_pole_block_left", "无盾仍能向左格挡")
	_hero.mouse_move_delta = Vector2.ZERO


func _exercise_hit(label: String) -> void:
	# 角色、碰撞形状、命中时机、敌人扣血均走实际场景。固定接触点，消除 AI 走位的随机性。
	var before := float(_dummy.health)
	_hero._begin_charge("left")
	await create_timer(0.30).timeout
	_hero._release_attack()
	var aligned := false
	for i in 80:
		await physics_frame
		var blade: CollisionShape3D = _hero.weapon_hitbox
		if not blade.disabled and _hero.weapon_area.damage > 0 and not aligned:
			var body := _dummy.get_node("BodyCollision") as CollisionShape3D
			_dummy.global_position += blade.global_position - body.global_position
			aligned = true
		if _dummy.health < before:
			break
	await create_timer(0.15).timeout
	print("[剑盾] ", label, " ", before, " → ", _dummy.health, " 判定=", aligned)
	_check(aligned and is_equal_approx(before - float(_dummy.health), 25.0), label + "单手命中只扣一次")
	_dummy.global_position = Vector3(40,0,40)
	await create_timer(1.07).timeout
	_check(_hero.kit_ready() and _hero.weapon_hitbox.disabled, label + "真实接触后回到可切换状态")


func _check_mount_copy() -> void:
	var source := Animation.new()
	source.loop_mode = Animation.LOOP_LINEAR
	var library := AnimationLibrary.new()
	library.add_animation(&"mount", source)
	Motion.CharacterMotion.prepare_mount(library, &"mount")
	_check(source.loop_mode == Animation.LOOP_LINEAR, "上马处理不改共享原件")
	_check(library.get_animation(&"mount").loop_mode == Animation.LOOP_NONE and library.has_animation(&"mount_rev"), "上下马各播放一次")


func _check_midpoints() -> void:
	var library := _kit._ap.get_animation_library(&"")
	var groups := {}
	for key: String in library.get_animation_list():
		if not key.contains("_attack_combo_raise_") or key.ends_with("_mid"):
			continue
		groups[key.get_slice("_attack_combo_raise_", 0)] = true
		if not library.has_animation(key + "_mid"):
			_check(false, "缺少连招中段 " + key)
			continue
		var src := library.get_animation(key)
		var clip := library.get_animation(key + "_mid")
		var t := float(_hero.combo_mid_start_ratio) * src.length
		var ok := clip.get_track_count() == src.get_track_count() and is_equal_approx(clip.length, src.length - t)
		for track in clip.get_track_count():
			if clip.track_get_key_count(track) == 0 or clip.track_get_key_time(track,0) > 0.0001:
				ok = false
				continue
			if src.track_get_type(track) == Animation.TYPE_POSITION_3D:
				ok = ok and clip.position_track_interpolate(track,0).distance_to(src.position_track_interpolate(track,t)) < 0.0001
			else:
				ok = ok and absf(clip.rotation_track_interpolate(track,0).dot(src.rotation_track_interpolate(track,t))) > 0.99999
		_check(ok, "中段时长和各轨起始姿态正确 " + key)
	for style in ["s", "dsj", "fd_pole", "fd_polearm", "fd_lance", "fd_fist"]:
		_check(groups.has(style), "已检查连招动作组 " + style)


func _exercise_guard(guard: String, matched: bool) -> void:
	_hero.last_mouse_relative = Vector2.ZERO
	_hero.block_dir_keep = guard
	_hero._set_blocking(true)
	await create_timer(0.3).timeout
	var before := float(_hero.health)
	var previous := _practice.count("盾防")
	_dummy.test_stationary = true
	_dummy.test_force_aggro = false
	_dummy.test_no_block = true
	_dummy.test_force_attack_dir = "thrust"
	_dummy.target = _hero
	_dummy._think_timer = 30.0
	_dummy._aggro = true
	_dummy.can_attack = true
	_dummy.global_position = _hero.global_position + Vector3(0,0,-6)
	_dummy.set_physics_process(true)
	_dummy._start_attack()
	var serial := int(_dummy._attack_serial)
	var aligned := false
	for i in 190:
		await physics_frame
		if _dummy.is_in_block_window() and not aligned:
			_dummy.global_position += _hero.global_position + Vector3.UP - _dummy.weapon_hitbox.global_position
			aligned = true
		if _dummy._blocked_attack_serial == serial or _hero.health < before:
			break
	var stopped: bool = _dummy._blocked_attack_serial == serial
	var feedback := _practice.count("盾防") - previous
	_dummy.global_position = Vector3(40,0,40)
	_dummy.set_physics_process(false)
	print("[剑盾] 盾挡 ", guard, " 命中窗口=", aligned, " 拦下=", stopped," 生命 ", before, " → ", _hero.health," 历练=", feedback)
	_check(aligned and stopped == matched and feedback == int(matched), "按实际方向判定、有且只有一次反馈")
	_check(is_equal_approx(before - float(_hero.health), 0.0 if matched else float(_dummy.attack_damage)), "方向不合时实际受击")
	if _hero.is_blocking:
		_hero._set_blocking(false)
	await create_timer(1.25).timeout
	_check(_hero.kit_ready() and _hero.weapon_hitbox.disabled, "拦截或受击后可操作")


func _repeat_direction() -> void:
	_hero._begin_charge("left")
	await create_timer(0.36).timeout
	_hero._release_attack()
	var success := false
	for i in 110:
		await physics_frame
		if _hero.is_recovering and _hero.attack_sm.get_current_node() == "attack_left_recover":
			_hero.mouse_move_delta = Vector2.LEFT * 14.0
			_hero.lmb_held = true
			success = _hero._start_combo_mid_from_recover()
			break
	_check(success and _hero._charge_clip == "dsj_attack_combo_raise_left_to_left_mid", "同向收势衔接单手中段")
	_hero.lmb_held = false
	_hero._release_attack()
	var saw_swing := false
	for i in 110:
		await physics_frame
		saw_swing = saw_swing or (_hero.is_attacking and _hero.attack_sm.get_current_node()=="attack_left_swing")
		if saw_swing and _hero.kit_ready():
			break
	_check(saw_swing and _hero.kit_ready() and _hero.weapon_hitbox.disabled, "同向连招确实挥出第二次")
