extends "res://tests/gameplay/combat_scene_test.gd"

## 用实际输入、动画树和静态墙重复检查操作衔接。
func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	await _frame(24)
	_kit.equip(KIT, BACK, "", "", "waist", false)
	for row in [["left", Vector2.LEFT], ["up", Vector2.UP], ["down", Vector2.DOWN], ["right", Vector2.RIGHT]]:
		var motion := InputEventMouseMotion.new()
		motion.relative = row[1] * 40
		_hero._input(motion)
		_button(true, MOUSE_BUTTON_RIGHT)
		await _frame(23)
		motion.relative *= -1.0
		_hero._input(motion)
		await _frame(11)
		_check(_hero.block_dir == row[0] and _hero.melee.guarding(), "锁向 " + row[0])
		var pose: float = _hero.attack_sm.get_current_play_position()
		_button(false, MOUSE_BUTTON_RIGHT)
		await _frame(58)
		_check(_hero.melee.guarding() and _hero.block_dir == row[0] and is_equal_approx(pose, _hero.attack_sm.get_current_play_position()), "末帧停留 " + row[0])
		await _frame(5)
		_check(_hero.is_block_recovering, "一秒后收势 " + row[0])
		await _frame(14)
		_check(_hero.kit_ready(), "回闲置 " + row[0])

	var look := InputEventMouseMotion.new()
	look.relative = Vector2.LEFT * 40
	_hero._input(look)
	_button(true, MOUSE_BUTTON_RIGHT)
	await _frame(21)
	_button(false, MOUSE_BUTTON_RIGHT)
	await _frame(35)
	look.relative = Vector2.RIGHT * 40
	_hero._input(look)
	_button(true, MOUSE_BUTTON_RIGHT)
	await _frame(41)
	_check(_hero.melee.guarding() and _hero.block_dir == "right", "再次右键可换方向，旧计时不收防")
	_button(false, MOUSE_BUTTON_RIGHT)
	await _frame(79)
	_check(_hero.kit_ready(), "第二次松开后正常结束")

	_hero.cam_yaw = 0
	_hero.cam_pitch = -.15
	_hero.camera_pivot.rotation = Vector3(-.15, 0, 0)
	var h = _scene.get_node("Horse")
	_hero.global_position = h.global_position + Vector3.BACK * 1.2
	await _frame(8)
	_check(_hero._find_mount_target().get("horse") == h, "对准马身")
	_hero.camera_pivot.rotation.y = 1.45
	await _frame(6)
	_check(_hero._find_mount_target().is_empty(), "看向侧面不能上马")
	_hero.camera_pivot.rotation.y = 0
	_hero.global_position = h.global_position + Vector3.BACK * 1.98
	await _frame(6)
	_check(_hero._find_mount_target().is_empty(), "较远无提示")
	_hero.global_position = h.global_position + Vector3.BACK * 1.2
	await _frame(6)
	_button(true, MOUSE_BUTTON_RIGHT)
	await _frame(22)
	_button(false, MOUSE_BUTTON_RIGHT)
	await _frame(6)
	_check(_hero.melee.guarding(), "停留期间准备上马")
	_hero.interact_mount()
	await _frame(142)
	_check(_hero.kit_ready() and not _hero.is_blocking, "上马完成不残留格挡")
	_check(_hero.riding and not _hero.is_mounting, "骑上")
	for pitch: float in [-.32, -.66, -.96, -1.1, -1.35, -1.52]:
		_hero.cam_pitch = pitch
		_hero.camera_pivot.rotation.x = pitch
		await _frame(5)
		_check(_hero._can_dismount() == (pitch <= -.96), "明显向下看马 " + str(pitch))

	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(18, 5, .5)
	wall.add_child(col)
	_scene.add_child(wall)
	wall.global_position = h.global_position + Vector3(0, 2, -4.0)
	h.rotation.y = 0.0
	Input.action_press("move_forward")
	for i in 151:
		await physics_frame
		if h.is_rearing():
			break
	_check(h.is_rearing() and h._last_gait == "rear" and is_zero_approx(h.speed), "撞墙停步")
	var here: Vector3 = h.global_position
	await _frame(68)
	_check(h.is_rearing() and h._ap.current_animation == &"rear" and h._ap.current_animation_position > .9 and not _hero._can_dismount(), "完整后立")
	await _frame(94)
	_check(not h.is_rearing() and h._last_gait == "idle" and absf(h.speed) < .1 and absf(h.global_position.z-here.z) < .05, "按住前进不会循环撞墙")
	Input.action_release("move_forward")
	Input.action_press("move_back")
	await _frame(36)
	Input.action_release("move_back")
	_check(h.global_position.z > here.z + .25, "倒退离墙")
	await _frame(40)
	_hero.interact_mount()
	await _frame(154)
	_check(not _hero.riding and not _hero.is_dismounting, "下马")
	print("[格挡骑乘] 核对 ", _checks, " 项，失败 ", _errors)
	print("[格挡骑乘] ", "FAIL" if _errors else "PASS")
	quit(1 if _errors else 0)
