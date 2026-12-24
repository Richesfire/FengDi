extends "res://tests/gameplay/menu_layout_test.gd"

func mouse(expected: int, where: String) -> void:
	print("[mouse] ",where," mode=",Input.mouse_mode, " display=",DisplayServer.get_name())
	if DisplayServer.get_name() != "headless":
		check(Input.mouse_mode == expected,where)

func _run() -> void:
	if not "--fresh" in OS.get_cmdline_user_args():
		quit(2)
		return
	var world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	for i in 450:
		if is_instance_valid(world.menu_box) and world.boot_layer == null:
			break
		await process_frame
	await frames(8)
	title = world.menu_box
	mouse(Input.MOUSE_MODE_VISIBLE, "main menu")
	var prefs = world.settings_menu
	prefs.fov = 81.0
	prefs.mouse_sens = 1.25
	prefs.invert_y = true
	var waiting = world.get_node("Player")
	check(not waiting.can_process(), "后台角色不活动")
	title._preview()
	await frames(8)
	gallery = title._gallery
	gallery.select(5,"w_greatsword_t1")
	await frames(3)
	gallery._enter_trial()
	await frames(18)
	var yard = gallery._trial
	var actor = yard.hero
	mouse(Input.MOUSE_MODE_CAPTURED,"sword, 18 frames after entry")
	check(actor.camera_pivot.scene_file_path == waiting.camera_pivot.scene_file_path, "共用相机")
	for n in ["CamDefault","CamHold","RideCam","RideCamHold","RideCamRight","RideCamHoldRight"]:
		check(actor.camera_pivot.get_node(n).transform.is_equal_approx(waiting.camera_pivot.get_node(n).transform), n)
	check(actor.camera_3d.position.is_equal_approx(waiting.camera_3d.position), "机位")
	check(is_equal_approx(actor.camera_3d.fov,81.0), "视野设置")
	var before := Vector2(actor.cam_yaw,actor.cam_pitch)
	await move_to(Vector2(root.size)*.5, Vector2(28,12))
	var change := Vector2(actor.cam_yaw,actor.cam_pitch) - before
	print("[view] delta=",change," camera=",actor.camera_3d.position," fov=",actor.camera_3d.fov)
	check(change.is_equal_approx(Vector2(-.07,.03)), "预览层只接收一次鼠标增量，并使用反转和灵敏度设置")
	await key(KEY_HOME)
	await frames(10)
	mouse(Input.MOUSE_MODE_CAPTURED,"Home")
	await key(KEY_T)
	await frames(10)
	mouse(Input.MOUSE_MODE_CAPTURED,"T")
	yard.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(4)
	mouse(Input.MOUSE_MODE_VISIBLE,"focus out")
	check(yard._suspended and not yard.hero.can_process(), "失焦暂停")
	yard.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await frames(5)
	mouse(Input.MOUSE_MODE_CAPTURED,"focus restored")
	check(not yard._suspended and yard.hero.can_process(),"重新聚焦")
	await key(KEY_ESCAPE)
	await frames(4)
	mouse(Input.MOUSE_MODE_VISIBLE,"Esc to gallery")
	check(not is_instance_valid(gallery._trial), "退出释放校场")
	await key(KEY_ESCAPE)
	await frames(5)
	mouse(Input.MOUSE_MODE_VISIBLE,"Esc to menu")
	check(not is_instance_valid(title._gallery), "回到主菜单")
	if "--world-view" in OS.get_cmdline_user_args():
		await world._start_game()
		await frames(10)
		var live = world.player
		check(live.can_process() and live.is_processing_input(), "主世界角色已经恢复活动")
		check(is_equal_approx(live.camera_3d.fov,81.0), "实战视野设置")
		var prior := Vector2(live.cam_yaw,live.cam_pitch)
		await move_to(Vector2(root.size)*.5, Vector2(28,12))
		var actual := Vector2(live.cam_yaw,live.cam_pitch) - prior
		print("[world] delta=", actual, " camera=",live.camera_3d.position, " fov=",live.camera_3d.fov)
		check(actual.is_equal_approx(change),"同一鼠标移动在两边产生相同转角")
	print("[parity] ",checks," checks, ", errors," errors")
	quit(0 if errors == 0 else 1)
