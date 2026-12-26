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

	await _check_gaits(h)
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


func _check_gaits(h) -> void:
	var start: Transform3D = h.global_transform
	var ap: AnimationPlayer = h._ap
	var rig: Skeleton3D = h._skel
	var seat := rig.find_bone("spine.005")
	_check(rig.get_bone_count() == 61 and seat >= 0, "裸马与马甲共用原 61 骨")
	for clip in [&"idle", &"walk", &"walk_back", &"trot", &"canter", &"gallop",
			&"turn_in_place_left", &"turn_in_place_right", &"fd_horse_breathe", &"fd_horse_rest",
			&"fd_horse_watch", &"fd_horse_shake"]:
		_check(ap.has_animation(clip) and ap.get_animation(clip).loop_mode == Animation.LOOP_LINEAR, "循环 " + str(clip))
	for clip in [&"rear", &"jump", &"land", &"land_run", &"stop", &"kick"]:
		_check(ap.has_animation(clip) and ap.get_animation(clip).loop_mode == Animation.LOOP_NONE, "单次 " + str(clip))
	# Godot 默认导入会把 60 Hz 降到 30 Hz，也会在弯折过程中删掉几乎共线的关节关键帧。
	for key in [&"canter", &"gallop", &"jump"]:
		var clip := ap.get_animation(key)
		var complete := 0
		for track in clip.get_track_count():
			if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D and clip.track_get_path(track).get_concatenated_subnames() in ["upper_arm.R", "forearm.R", "forefoot.R", "f_toe.R"]:
				if clip.track_get_key_count(track) >= roundi(clip.length * 60.0):
					complete += 1
		_check(complete == 4, "保留前肢 60 Hz 采样 " + str(key))
	_check(h.get_node_or_null("TurnPlayer") == null and h._look._indices.size() == 4, "四节颈椎叠加转头")
	_check(h._look._left[0].sample(1.0).angle_to(h._look._right[0].sample(1.0)) > 0.05, "两侧转头使用不同姿态")
	h.global_position = Vector3(0, 0.01, 23)
	h.rotation.y = 0.0
	h.apply_barding("ma_bard_t4")
	await _frame(5)
	Input.action_press("move_left")
	await _frame(24)
	_check(h._last_gait == "turn_in_place_left" and h._look.active, "左转踏步并转头")
	Input.action_release("move_left")
	await _frame(24)
	_check(not h._look.active, "松开后回正")
	h.rotation.y = 0.0
	Input.action_press("jump")
	await _frame(2)
	Input.action_release("jump")
	await _frame(56)
	_check(h._last_gait == "land", "原地跳后缓冲")
	await _frame(24)
	_check(h._last_gait == "idle", "着地后待机")
	Input.action_press("move_forward")
	var seen := {}
	var low := INF
	var high := -INF
	var max_error := 0.0
	for i in 195:
		await physics_frame
		var name_key := StringName(h._last_gait)
		if h._motion.STRIDE.has(name_key):
			seen[name_key] = true
			var mps: float = h._motion.STRIDE[name_key] * ap.get_playing_speed() / ap.current_animation_length
			max_error = maxf(max_error, absf(mps - h.speed))
		var height := rig.get_bone_global_pose(seat).origin.y
		low = minf(low, height)
		high = maxf(high, height)
	_check(seen.keys() == [&"walk", &"trot", &"canter", &"gallop"], "加速按顺序经过四种步态")
	_check(max_error < 0.09, "步频匹配真实行程，最大误差 " + str(max_error))
	_check(high-low > 0.04 and high-low < 0.24, "鞍座随背部起伏")
	Input.action_press("jump")
	var ground_y: float = h.global_position.y
	var apex := 0.0
	var running_land := false
	var jump := false
	for i in 86:
		await physics_frame
		if i == 2:
			Input.action_release("jump")
		jump = jump or h._last_gait == "jump"
		running_land = running_land or h._last_gait == "land_run"
		apex = maxf(apex, h.global_position.y - ground_y)
	_check(jump and running_land and h._last_gait == "gallop", "跑跳落地接续疾驰")
	_check(absf(apex - h.jump_velocity * h.jump_velocity / (2.0*h.gravity)) < 0.09, "高度仅由物理解算")
	_check(_hero.riding and h._barding_id == "ma_bard_t4", "跳跃不丢骑手或马甲")
	Input.action_release("move_forward")
	h.global_transform = start
	h.speed = 0.0
	h.velocity = Vector3.ZERO
	h.apply_barding("")
	await _frame(33)
