extends "res://tests/gameplay/combat_scene_test.gd"

func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	await _frame(48)
	_kit.equip(KIT, SWORD, OFF, "", "waist", false)
	await _frame(20)
	_front(16)
	for dir: String in ["left", "right"]:
		var key := "move_" + dir
		Input.action_press(key)
		_hero._begin_charge(dir)
		await _frame(20)
		_hero._release_attack()
		var walked := 0
		var turned := false
		var step_error := 0.0
		var old: float = _hero.body_target_yaw
		var max_jump := 0.0
		for i in 130:
			await physics_frame
			if _hero.is_attacking or _hero.is_recovering:
				walked += 1
				turned = turned or "_back_" in _hero.last_anim_state
				var side := angle_difference(_hero.head_world_yaw, _hero.body_target_yaw)
				step_error = maxf(step_error, absf(absf(side + _hero._step_yaw) - PI / 2.0))
				max_jump = maxf(max_jump, absf(angle_difference(old, _hero.body_target_yaw)))
				old = _hero.body_target_yaw
			if walked > 0 and _hero.kit_ready():
				break
		print("[横移] ", dir, " 采样 ", walked, " 后退 ", turned, " 误差 ", step_error, " 突变 ", max_jump)
		_check(walked > 0 and not turned and step_error < .01 and max_jump < 1.0, "挥击横移稳定 " + dir)
		Input.action_release(key)
		await _frame(25)
	_key(KEY_CTRL)
	await _frame(18)
	Input.action_press("move_back")
	await _frame(10)
	_check(_hero.technique.crouch > .95 and _hero.last_anim_state.begins_with("walk_back_"), "蹲退使用慢步")
	Input.action_release("move_back")
	_key(KEY_CTRL, false)
	for row in [[0,"mount_left","mount_left"], [1,"mount_left","ride_walk"], [2,"ride_walk","ride_trot"], [3,"ride_trot","ride_gallop"], [0,"ride_gallop","ride_walk"]]:
		_check(_hero.rider_state(row[0], row[1]) == row[2], "骑乘切换 " + str(row))
	print("[步态] ", "PASS" if _errors == 0 else "FAIL", " 核对 ", _checks, " 项，失败 ", _errors)
	quit(0 if _errors == 0 else 1)
