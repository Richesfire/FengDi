extends "res://tests/gameplay/loadout_test.gd"
## 临时新局，使用实价、正式武器格、试装和玩家状态机。不会修改主存档。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Trade := preload("res://scripts/items/market_trade.gd")
const Fitting := preload("res://scripts/ui/character/attire_preview.gd")
const ONE := "w_spear_t1"
const TWO := "w_polearm_t1"
const LONG_SPEAR := "w_lance_t1"
const RACK := [ONE, TWO, LONG_SPEAR, OFF]


func _purchase() -> void:
	var clock := Clock.new()
	var army := Armies.new(clock)
	var rules := Rules.new(clock, army)
	var regions := Regions.new()
	regions.load_world(clock, true)
	var game := Campaign.new(clock, army, rules, regions)
	_check(army.load_catalog() and rules.setup() and game.setup(), "正式价格与武器表")
	_check(game.choose_origin("poor", "tianshi") and game.money.gold == 300, "寒门开局")
	if regions._places.is_empty():
		_check(false, "缺少出售地点")
		return
	var city := str(regions._places.keys()[0])
	var trade := Trade.new(game, city, "market")
	for id in [ONE, TWO, LONG_SPEAR]:
		_check(id in trade.goods() and trade.change(id, 1), "上架 " + id)
	_check(trade.quote().net == -300 and game.money.gold == 300, "付款预览")
	_check(trade.complete(city).ok and game.money.gold == 0 and not trade.complete(city).ok, "仅结算一次")
	var gear := game.gear
	for id in [ONE, TWO, LONG_SPEAR]:
		_check(gear.put_on(id), "入格 " + id)
	_check(gear.add(OFF) and gear.put_on(OFF), "另加测试盾")
	gear.draw(ONE)
	_check(gear.shield_ready(), "单手持盾")
	for pair in [[TWO, LONG_SPEAR], [LONG_SPEAR, ONE]]:
		_check(gear.draw(pair[0]) and not gear.shield_ready(), "双手收盾 " + pair[0])
		_check(gear.switch_shield() and gear.drawn == "empty" and gear.shield_ready(), "换盾让出右手")
		_check(gear.restore(JSON.parse_string(JSON.stringify(gear.snapshot()))) and gear.next_main() == pair[1], "存读后顺位 " + pair[1])


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	_purchase()
	await _prepare_scene()
	# 此用例自行喂入鼠标方向，窗口外的真实鼠标不参与判向。
	_hero.set_process_input(false)
	_hero.set_process_unhandled_input(false)
	var fitting := Fitting.new()
	root.add_child(fitting)
	fitting.size = Vector2(430, 600)
	fitting.visible = false
	await _frame(2)
	for spec in [[TWO, "polearm", 41], [LONG_SPEAR, "lance", 23], [ONE, "pole", 23], [TWO, "polearm", 41]]:
		var id: String = spec[0]
		var style: String = spec[1]
		var prefix := "fd_" + style + "_"
		var lib: AnimationLibrary = Motion.POLE_LIBRARIES[style]
		var four := id == TWO
		var one := id == ONE
		_kit.equip(RACK, id, OFF, "", "waist", false)
		await _frame(6)
		_check(_kit.single() == one and _kit.shield == one and _kit.thrust_only() != four, "手数与攻击方式 " + style)
		_check(_kit.rig.socket_for(id) == "RightHand" and _kit.rig.reach(id) > 1.60, "实物挂接与长度")
		_check(_kit.rig.socket_for(OFF) == ("LeftUpperArm" if one else "UpperChest"), "盾位 " + style)
		_check(_kit._moves.get_node("idle_weapon").animation == prefix + "idle_weapon", "待机 " + style)
		_check(lib.get_animation_list().size() == spec[2], "独立库 " + style)
		for clip in lib.get_animation_list():
			_check(clip.begins_with(prefix), "组内无其他动作 " + clip)
			if not four and clip.begins_with(prefix + "attack_"):
				_check("left" not in clip and "right" not in clip, "不含横劈 " + clip)
		for state in _kit._nodes:
			var resolved := _kit.clip_for(state)
			_check(_kit._ap.has_animation(resolved), style + " 不缺状态 " + state)
			for node in _kit._nodes[state]:
				_check(node.animation == resolved, style + " 没有遗留动作 " + state)
		fitting.fit({"武1":id, "武2":OFF}, id, OFF)
		_check(fitting._anim.assigned_animation == "fitting/" + style, "行囊独立试装 " + style)
		_check(fitting.rig.socket_for(OFF) == ("LeftUpperArm" if one else "UpperChest"), "试装盾位 " + style)
		_hero.attack_dir = _hero.AttackDir.RIGHT
		_hero.mouse_move_delta = Vector2(35, 0)
		_check(_hero._select_attack_dir() == (_hero.AttackDir.RIGHT if four else _hero.AttackDir.THRUST), "横向切入 " + style)
		for direction in ["left", "right", "up", "thrust"]:
			for phase in ["raise", "swing", "recover"]:
				var mapped: String = "thrust" if not four and direction in ["left", "right"] else direction
				var state := "attack_%s_%s" % [direction, phase]
				_check(_kit._attacks.get_node(state).animation == prefix + "attack_" + mapped + "_" + phase, "方向 " + style + state)
		var hit_dir := "left" if four else "up"
		_hero._begin_charge(hit_dir)
		await create_timer(0.46).timeout
		_check(_hero.is_charging and _hero._charge_clip == "attack_" + hit_dir + "_raise" and _kit._attacks.get_node(_hero.attack_sm.get_current_node()).animation == prefix + _hero._charge_clip, "真实蓄力 " + style)
		await _shot(style + "_ready", Vector3(3.8, 1.7, -3.2), 1.32)
		_hero._release_attack()
		# 物理步与画面帧率不同。逐步核对实际挥击窗口，不能拿截图耗时当作蓄力时间。
		var landed := false
		var active_samples := 0
		var strike_name := "attack_" + hit_dir + "_swing"
		for step in 100:
			await physics_frame
			if _hero.is_attacking and _hero._strike_live() and not _hero.weapon_hitbox.disabled:
				active_samples += 1
				if active_samples == 3:
					landed = _hero.weapon_area.damage > 0.0 and _kit._attacks.get_node(_hero.attack_sm.get_current_node()).animation == prefix + strike_name
					# 在第 3 个有效物理帧提交下一击，避免截图读回跨过连击窗口。
					_hero.lmb_held = true
					_hero.attack_buffered = true
					_hero.mouse_move_delta = Vector2(26, 8)
					await _shot(style + "_strike", Vector3(4.8, 1.75, -3.1), 1.23)
					break
			if _hero.is_recovering:
				break
		_check(landed, "有效帧与武器伤害 " + style)
		for step in 90:
			await physics_frame
			if _hero.is_charging and _hero._charge_clip != "" and _hero.attack_sm.get_current_node() == StringName(_hero._charge_clip):
				break
		_check(_hero.weapon_hitbox.disabled and not _hero._strike_live(), "连招蓄力期间关闭判定 " + style)
		var expected := "right" if four else "thrust"
		_check(_hero.is_charging and _hero.current_attack == expected and _hero._charge_clip == "attack_combo_raise_" + hit_dir + "_to_" + expected and _kit._attacks.get_node(_hero.attack_sm.get_current_node()).animation == prefix + _hero._charge_clip, "真实连击 %s：预期 %s → %s，实际 %s / %s" % [style, hit_dir, expected, _hero._charge_clip, _hero.attack_sm.get_current_node()])
		_hero.lmb_held = false
		_hero._release_attack()
		var recovery_limit := Time.get_ticks_msec() + 2600
		while not _hero.kit_ready() and Time.get_ticks_msec() < recovery_limit:
			await physics_frame
		_check(_hero.kit_ready() and _hero.weapon_hitbox.disabled, "收势 " + style)
		_hero.mouse_move_delta = Vector2.ZERO
	await _pole_grip()
	fitting.queue_free()
	print("[长杆] 检查 ", _checks, " 项，失败 ", _errors)
	print("[长杆] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)



## 检查真正挂在右手上的实物。只比手骨无法发现参考矛被固定挂点取代。
func _pole_grip() -> void:
	var preview := preload("res://scripts/ui/character/practice_model.gd").new()
	root.add_child(preview)
	if not preview.prepare():
		_check(false, "演武人物初始化")
		preview.queue_free()
		return
	preview.choose(1, false, ONE)
	var lib := Motion.POLE_SET
	var axis := Vector3.RIGHT * preview.carry.reach(ONE)
	for label in lib.get_animation_list():
		var anim := lib.get_animation(label)
		var p := anim.find_track(^"ren/Skeleton3D/PoleGrip", Animation.TYPE_POSITION_3D)
		var q := anim.find_track(^"ren/Skeleton3D/PoleGrip", Animation.TYPE_ROTATION_3D)
		_check(p >= 0 and q >= 0, "单手矛握位轨道 " + label)
		if p < 0 or q < 0:
			continue
		var peak := 0.0
		for i in anim.track_get_key_count(p):
			var t := anim.track_get_key_time(p, i)
			preview.sample(label, t)
			var ref := Transform3D(Basis(anim.rotation_track_interpolate(q, t)), anim.position_track_interpolate(p, t))
			var part: Transform3D = preview.carry.parts[ONE].transform
			peak = maxf(peak, maxf(part.origin.distance_to(ref.origin), (part * axis).distance_to(ref * axis)))
		_check(peak < .0001, "演武矛尖跟随握位 " + label)
		if label in [&"fd_pole_block_left", &"fd_pole_block_right"]:
			var sk := preview.skeleton
			var hand := sk.get_bone_global_pose(sk.find_bone("RightHand"))
			var shaft: Transform3D = hand * preview.carry.parts[ONE].transform
			# 人物面向 +Z，从背面观察时，角色左手侧是模型的 +X。
			_check(shaft.origin.x * (1.0 if label == &"fd_pole_block_left" else -1.0) > 0.0, "左右挡方向 " + label)
	preview.queue_free()
