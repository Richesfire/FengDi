extends Node
## 仅由显式调试参数创建。测试从宿主读取实际节点，不另建游戏状态。
const WorldTravel := preload("res://scripts/world/world_travel.gd")
const CityScript := preload("res://scripts/settlements/city.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
var world


## 骑乘+灵魂自检：马在灵魂期间不能动，退出后人还在马上
func _debug_soul_ride_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var horse: Node3D = null
	for n in world.get_children():
		if String(n.name).begins_with("Horse"):
			horse = n as Node3D
			break
	if horse == null:
		print("[灵魂·骑乘] 没有 Horse，跳过")
		get_tree().quit()
		return
	world.player.global_position = horse.global_position + Vector3(0.0, 0.0, 1.2)
	for _i in 6:
		await get_tree().physics_frame
	var key := InputEventKey.new()
	key.keycode = KEY_F
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.12).timeout
	key.pressed = false
	Input.parse_input_event(key)
	await get_tree().create_timer(1.8).timeout
	var riding0: bool = bool(world.player.get("riding"))
	var hp0: Vector3 = horse.global_position
	world._enter_soul()
	var cam0: Vector3 = world._cam.global_position
	var wk := InputEventKey.new()
	wk.keycode = KEY_W
	wk.physical_keycode = KEY_W
	wk.pressed = true
	Input.parse_input_event(wk)
	var max_gap := 0.0
	for _k in 10:
		await get_tree().create_timer(0.1).timeout
		max_gap = maxf(max_gap, world.player.global_position.distance_to(horse.global_position))
	wk.pressed = false
	Input.parse_input_event(wk)
	var horse_moved: float = hp0.distance_to(horse.global_position)
	var cam_moved: float = cam0.distance_to(world._cam.global_position)
	world._exit_soul()
	await get_tree().create_timer(0.3).timeout
	var riding1: bool = bool(world.player.get("riding"))
	var gap: float = world.player.global_position.distance_to(horse.global_position)
	print("[灵魂·骑乘] 上马=%s 灵魂镜头位移=%.1f m 马位移=%.2f m（应≈0） 人马最大距=%.1f m 退出后骑马=%s → %s"
			% [str(riding0), cam_moved, horse_moved, max_gap, str(riding1),
			"PASS" if riding0 and cam_moved > 5.0 and horse_moved < 1.0 and max_gap < 5.0 and riding1 and gap < 5.0 else "FAIL"])
	get_tree().quit()


## 等待功能自检：T 打开 → 选 6 小时 → 时间应 +360 分钟
func _debug_wait_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var key := InputEventKey.new()
	key.keycode = KEY_T
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.2).timeout
	var opened: bool = world.wait_menu.visible
	var t0: float = world.clock_min
	world._do_wait(6)
	await get_tree().create_timer(0.1).timeout
	var adv: float = world.clock_min - t0
	print("[等待] 面板=%s  +%.0f 分钟（应 360）→ %s"
			% [str(opened), adv, "PASS" if opened and absf(adv - 360.0) < 1.0 else "FAIL"])
	get_tree().quit()


## 灵魂模式自检：进入 → 前进/转视角 → 相机应移动、玩家不动 → 退出恢复
func _debug_soul_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var rot_before: Vector3 = world._cam.global_rotation
	world._enter_soul()
	await get_tree().create_timer(0.1).timeout
	var c0: Vector3 = world._cam.global_position
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(120, 0)
	Input.parse_input_event(mm)
	var wk := InputEventKey.new()
	wk.keycode = KEY_W
	wk.physical_keycode = KEY_W
	wk.pressed = true
	Input.parse_input_event(wk)
	await get_tree().create_timer(0.8).timeout
	wk.pressed = false
	Input.parse_input_event(wk)
	var c1: Vector3 = world._cam.global_position
	var moved_cam: float = c0.distance_to(c1)
	# Shift：只加速、不变焦
	var sk := InputEventKey.new()
	sk.keycode = KEY_SHIFT
	sk.physical_keycode = KEY_SHIFT
	sk.pressed = true
	Input.parse_input_event(sk)
	wk.pressed = true
	Input.parse_input_event(wk)
	var c_fast0: Vector3 = world._cam.global_position
	await get_tree().create_timer(0.35).timeout
	var fast_dist: float = c_fast0.distance_to(world._cam.global_position)
	var fov_shift: float = world._cam.fov
	sk.pressed = false
	Input.parse_input_event(sk)
	print("[灵魂] Shift 时 FOV=%.1f（应 75）  0.35 s 位移 %.1f m" % [fov_shift, fast_dist])
	print("[灵魂] 相机位移 %.1f m，身体 physics=%s → %s"
			% [moved_cam, str(world.player.is_physics_processing()),
			"PASS" if moved_cam > 3.0 and world.player.is_physics_processing() else "FAIL"])
	world._exit_soul()
	await get_tree().create_timer(0.2).timeout
	var ok_exit: bool = not world._soul and not world._cam.top_level and world.player.is_physics_processing()
	var view_err: float = rad_to_deg(rot_before.angle_to(world._cam.global_rotation))
	print("[灵魂] 退出恢复 → %s（视角偏差 %.2f°）"
			% ["PASS" if ok_exit and view_err < 3.0 else "FAIL", view_err])
	get_tree().quit()


## 旅行压测使用实际安装的地面、碰撞和城台。解析高程不能证明落点地块已装好。
func _travel_ground() -> float:
	var p: Vector3 = world.player.global_position
	var local: Vector3 = p - world._stream_tiles.global_position
	var key: Vector2i = world._stream_tiles._tile_key(local.x, local.z)
	if not world._stream_tiles._tiles.has(key) or not world._stream_tiles._bodies.has(key):
		return NAN
	return world._stream_tiles.walk_y(p.x, p.z)


## 连续快速旅行压力测试：每次落地都应站在地形上、地形网格存在
func _debug_travel_torture() -> void:
	await get_tree().create_timer(1.0).timeout
	var pts := [Vector2(108.7, 34.33), Vector2(114.0, 36.2), Vector2(103.8, 36.0),
			Vector2(121.5, 31.2), Vector2(116.4, 39.9), Vector2(110.0, 30.0)]
	var fails := 0
	var mounted_stops := 0
	for i in pts.size():
		await world._travel_ll(pts[i])
		await get_tree().create_timer(0.3).timeout
		var gh := _travel_ground()
		var mesh_ok := is_finite(gh)
		var dy: float = world.player.global_position.y - gh
		var ok: bool = mesh_ok and absf(dy) < 6.0
		if not ok:
			fails += 1
		print("[旅行压测] 第 %d 站 %.2f,%.2f  地形网格=%s  离地高差=%.1f m  → %s"
				% [i + 1, pts[i].x, pts[i].y, str(mesh_ok), dy, "OK" if ok else "FAIL"])
	# 再来一轮：旅行到具体城址（走"从地名前往"的分支，会触发贴海吸附 + 城内落点）
	var city_pts: Array = []
	var cf := FileAccess.open(GP.d("generated/settlements.json"), FileAccess.READ)
	if cf != null:
		var cjs: Variant = JSON.parse_string(cf.get_as_text())
		cf.close()
		if typeof(cjs) == TYPE_DICTIONARY:
			for c in cjs.get("settlements", []):
				var k2 := String(c.get("kind", ""))
				if (k2 == "都" or k2 == "城") and city_pts.size() < 6:
					city_pts.append(Vector2(float(c["lon"]), float(c["lat"])))
	for i in city_pts.size():
		await world._travel_ll(city_pts[i], true)
		await get_tree().create_timer(0.3).timeout
		var gh2 := _travel_ground()
		var mesh_ok2 := is_finite(gh2)
		var dy2: float = world.player.global_position.y - gh2
		var ok2: bool = mesh_ok2 and absf(dy2) < 8.0
		if not ok2:
			fails += 1
		print("[旅行压测·城] 第 %d 站 %.2f,%.2f  网格=%s  高差=%.1f m  平台数=%d  → %s"
				% [i + 1, city_pts[i].x, city_pts[i].y, str(mesh_ok2), dy2,
				CityScript.platforms.size(), "OK" if ok2 else "FAIL"])
	# 第三轮：骑马旅行（人会被马钳住，曾经就是这里出虚空）
	var horse: Node3D = get_node_or_null("Horse") as Node3D
	if horse == null:
		for n in world.get_children():
			if String(n.name).begins_with("Horse"):
				horse = n as Node3D
				break
	if horse != null and world.player.has_method("_mount"):
		world.player.call("_mount", horse, 0)
		await get_tree().create_timer(0.6).timeout
		var mounts := [Vector2(112.9, 28.2), Vector2(117.2, 39.1), Vector2(104.1, 30.6)]
		for i in mounts.size():
			mounted_stops += 1
			await world._travel_ll(mounts[i])
			await get_tree().create_timer(0.4).timeout
			var gh3 := _travel_ground()
			var mesh_ok3 := is_finite(gh3)
			var dy3: float = world.player.global_position.y - gh3
			var hoff: float = (horse.global_position - world.player.global_position).length()
			var ok3: bool = mesh_ok3 and world.player.get("riding") and absf(dy3) < 8.0 and hoff < 5.0
			if not ok3:
				fails += 1
			print("[旅行压测·骑乘] 第 %d 站 网格=%s 高差=%.1f m 人马距=%.1f m → %s"
					% [i + 1, str(mesh_ok3), dy3, hoff, "OK" if ok3 else "FAIL"])

	print("[旅行压测] 结果：%s（失败 %d / %d）" % ["全部通过" if fails == 0 else "有失败项", fails, pts.size() + city_pts.size() + mounted_stops])
	get_tree().quit(0 if fails == 0 else 1)


# =====================================================================
#  T6 取证：骑马高速转弯抖动（用户："旅行一次好、再旅行一次又抖"）
#  只测量、不改行为。三个数各自指一种病：
#    ① 玩家变换变了多少次 / 物理帧数  → >1 表示有东西在渲染帧动玩家
#    ② 渲染帧里"没动"的比例           → 越高说明画面按物理节拍跳（时间基准不一致）
#    ③ 相机-玩家距的摆动 + 节点数     → 涨了就是每次旅行多叠了一层
#  日志同时写 user://t6.log（print 在管道里是块缓冲，会看不到进度）
# =====================================================================
const T6_POINTS := [Vector2(112.9, 28.2), Vector2(117.2, 39.1), Vector2(104.1, 30.6)]

func _t6_log(s: String) -> void:
	print(s)
	var f := FileAccess.open("user://t6.log", FileAccess.READ_WRITE)
	if f != null:
		f.seek_end()
		f.store_line(s)
		f.close()

func _t6_sample(tag: String) -> void:
	if world.player == null or world._cam == null:
		_t6_log("[T6] %s｜没有玩家/相机，跳过" % tag)
		return
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var p_chg := 0
	var c_chg := 0
	var p_max_step := 0.0
	var gap_min := 1e9
	var gap_max := -1e9
	var gap_jump := 0.0
	var last_gap := -1.0
	# 「人物相对马」的鞍座偏移：骑马时理论上恒定，它一摆就是用户说的"人物抖"
	var rel_min := Vector3(1e9, 1e9, 1e9)
	var rel_max := Vector3(-1e9, -1e9, -1e9)
	# 「相机相对马」：相机抖动时这里也会摆
	var crel_min := Vector3(1e9, 1e9, 1e9)
	var crel_max := Vector3(-1e9, -1e9, -1e9)
	var phys0 := Engine.get_physics_frames()
	var frac_min := 2.0
	var frac_max := -1.0
	var mount: Node3D = world.player.get("mount_horse")
	# 抖动的触发条件：先加速到疾驰（>16 m/s），再按住转向
	Input.action_press("move_forward", 1.0)
	var waited := 0
	while mount != null and absf(float(mount.get("speed"))) < 16.0 and waited < 8000:
		await get_tree().process_frame
		waited = Time.get_ticks_msec() - t0
	Input.action_press("move_right", 1.0)
	var t1 := Time.get_ticks_msec()
	var prev_p: Vector3 = world.player.global_position
	var prev_c: Vector3 = world._cam.global_position
	while Time.get_ticks_msec() - t1 < 2000:
		await get_tree().process_frame
		frames += 1
		var p: Vector3 = world.player.global_position
		var c: Vector3 = world._cam.global_position
		var moved: float = p.distance_to(prev_p)
		if moved > 0.000001:
			p_chg += 1
			p_max_step = maxf(p_max_step, moved)
		if c.distance_to(prev_c) > 0.000001:
			c_chg += 1
		prev_p = p
		prev_c = c
		var gap: float = p.distance_to(c)
		var fr := Engine.get_physics_interpolation_fraction()
		frac_min = minf(frac_min, fr)
		frac_max = maxf(frac_max, fr)
		gap_min = minf(gap_min, gap)
		gap_max = maxf(gap_max, gap)
		if last_gap >= 0.0:
			gap_jump = maxf(gap_jump, absf(gap - last_gap))
		last_gap = gap
		if mount != null and is_instance_valid(mount):
			var inv: Transform3D = mount.global_transform.affine_inverse()
			var rel: Vector3 = inv * p
			rel_min = Vector3(minf(rel_min.x, rel.x), minf(rel_min.y, rel.y), minf(rel_min.z, rel.z))
			rel_max = Vector3(maxf(rel_max.x, rel.x), maxf(rel_max.y, rel.y), maxf(rel_max.z, rel.z))
			var crel: Vector3 = inv * c
			crel_min = Vector3(minf(crel_min.x, crel.x), minf(crel_min.y, crel.y), minf(crel_min.z, crel.z))
			crel_max = Vector3(maxf(crel_max.x, crel.x), maxf(crel_max.y, crel.y), maxf(crel_max.z, crel.z))
	Input.action_release("move_forward")
	Input.action_release("move_right")
	var ms := Time.get_ticks_msec() - t1
	var phys := Engine.get_physics_frames() - phys0
	var horses := get_tree().get_nodes_in_group("horse").size()
	var cams := 0
	var pivots := 0
	var pscripts := 0
	for n in get_tree().root.find_children("*", "Camera3D", true, false):
		cams += 1
	for n in get_tree().root.find_children("CameraPivot", "Node3D", true, false):
		pivots += 1
	for n in get_tree().root.find_children("*", "Node3D", true, false):
		var s = n.get_script()
		if s != null and String(s.resource_path).ends_with("action/scripts/player.gd"):
			pscripts += 1
	_t6_log("[T6] %s｜%.0f ms：渲染帧 %d（%.0f fps）/ 物理帧 %d｜物理 %.2f ms｜玩家每物理帧变了 %.2f 次（单步最大 %.2f m）｜静止帧占 %.0f%%"
			% [tag, float(ms), frames, 1000.0 * float(frames) / maxf(float(ms), 1.0), phys,
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0,
			float(p_chg) / maxf(float(phys), 1.0), p_max_step,
			100.0 * float(frames - p_chg) / maxf(float(frames), 1.0)])
	_t6_log("[T6] %s｜相机变了 %d 次｜相机-玩家距 %.2f~%.2f（摆动 %.2f，单帧最大跳 %.3f）"
			% [tag, c_chg, gap_min, gap_max, gap_max - gap_min, gap_jump])
	_t6_log("[T6] %s｜人物相对马(鞍座偏移) 摆幅 x%.3f y%.3f z%.3f｜相机相对马 摆幅 x%.3f y%.3f z%.3f"
			% [tag, rel_max.x - rel_min.x, rel_max.y - rel_min.y, rel_max.z - rel_min.z,
			crel_max.x - crel_min.x, crel_max.y - crel_min.y, crel_max.z - crel_min.z])
	_t6_log("[T6] %s｜物理插值进度 fraction %.2f~%.2f" % [tag, frac_min, frac_max])
	_t6_log("[T6] %s｜对象数：Object %d / Node %d / Resource %d / 本帧渲染物件 %d / 3D 活跃物理体 %d / 内存 %.0f MB"
			% [tag, int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
			float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0])
	_t6_log("[T6] %s｜节点：主场景子 %d / 玩家子 %d / Pivot 子 %d / Camera3D %d / Pivot %d / horse 组 %d / player.gd 实例 %d｜physics_priority=%d cam.top_level=%s riding=%s 马速=%.1f"
			% [tag, get_child_count(), world.player.get_child_count(), world.cam_pivot.get_child_count() if world.cam_pivot else -1,
			cams, pivots, horses, pscripts, world.player.process_physics_priority, str(world._cam.top_level),
			str(world.player.get("riding")),
			absf(float(world.player.get("mount_horse").get("speed"))) if world.player.get("mount_horse") else 0.0])

## 只数 6 个数（T6 诊断口径）：节点总数 / 对象总数 / Camera3D / CameraPivot / 玩家子节点 / 玩家 incoming 连接
func _t6_counts(tag: String) -> void:
	var cams := 0
	for n in get_tree().root.find_children("*", "Camera3D", true, false):
		cams += 1
	var pivots := 0
	for n in get_tree().root.find_children("CameraPivot", "Node3D", true, false):
		pivots += 1
	var kids := -1
	var conns := -1
	if world.player != null:
		kids = world.player.get_child_count()
		conns = world.player.get_incoming_connections().size()
	_t6_log("[T6] %s｜node_count %d｜object %d｜Camera3D %d｜CameraPivot %d｜玩家子 %d｜玩家连接 %d｜fps %.0f｜物理 %.2f ms"
			% [tag, get_tree().get_node_count(), int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			cams, pivots, kids, conns, Engine.get_frames_per_second(),
			float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0])

## 物理开销：按 600 个渲染帧平均 TIME_PHYSICS_PROCESS（单帧读数抖动太大，不算数）
func _t6_physms(tag: String, frames := 600) -> void:
	var acc := 0.0
	var n := 0
	for i in frames:
		await get_tree().process_frame
		acc += float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
		n += 1
	_t6_log("[T6] 物理开销 %s｜%d 帧平均 %.3f ms/帧｜tick=%d｜fps %.0f"
			% [tag, n, 1000.0 * acc / maxf(float(n), 1.0),
			Engine.physics_ticks_per_second, Engine.get_frames_per_second()])

func _debug_t6() -> void:
	var n_travel := T6_POINTS.size()
	for a in world._argv:
		if str(a).begins_with("--t6n="):
			n_travel = clampi(int(str(a).substr(6)), 0, T6_POINTS.size())
		if str(a).begins_with("--t6fps="):
			Engine.max_fps = int(str(a).substr(8))   # 0=不限；用来模拟"渲染帧率 ≠ 物理 60"
	_t6_log("[T6] 设置：physics_ticks=%d max_fps=%d vsync=%d 日志=%s"
			% [Engine.physics_ticks_per_second, Engine.max_fps,
			DisplayServer.window_get_vsync_mode() if DisplayServer.get_name() != "headless" else -1,
			ProjectSettings.globalize_path("user://t6.log")])
	await get_tree().create_timer(1.2).timeout
	if world.player == null:
		_t6_log("[T6] 没有玩家，退出")
		get_tree().quit()
		return
	var horse: Node3D = null
	for n in world.get_children():
		if String(n.name).begins_with("Horse"):
			horse = n as Node3D
			break
	if horse == null or not world.player.has_method("_mount"):
		_t6_log("[T6] 没有马，退出")
		get_tree().quit()
		return
	world.player.call("_mount", horse, 0)
	await get_tree().create_timer(0.8).timeout
	_t6_log("[T6] 已上马 riding=%s" % str(world.player.get("riding")))
	# 物理开销 A/B：锁 60 fps，只改步频，这样「每帧几个物理步」= 1 vs 2，ms/帧 可直接比
	if world._flags.has("--t6physms"):
		Engine.max_fps = 60
		for tk in [60, 120, 60]:
			Engine.physics_ticks_per_second = tk
			await get_tree().create_timer(0.5).timeout
			await _t6_physms("tick %d" % tk)
		_t6_log("[T6] 物理开销 A/B 结束")
		get_tree().quit()
		return
	# 原地 A/B：同一地点、同一段「疾驰 + 右转」，只改物理步频，看 fps / 物理毫秒 / 静止帧占比
	if world._flags.has("--t6ab"):
		for tk in [60, 120, 60]:
			Engine.physics_ticks_per_second = tk
			await get_tree().create_timer(0.8).timeout
			await _t6_sample("步频 %d" % tk)
		_t6_log("[T6] A/B 结束")
		get_tree().quit()
		return
	await get_tree().create_timer(2.5).timeout      # 给新地块和植被留出相同的观察时间
	_t6_counts("旅前")
	for i in n_travel:
		var tt := Time.get_ticks_msec()
		await world._travel_ll(T6_POINTS[i])
		_t6_log("[T6] 第 %d 次旅行耗时 %d ms" % [i + 1, Time.get_ticks_msec() - tt])
		await get_tree().create_timer(2.5).timeout  # 各站采样使用同一时间窗
		_t6_counts("旅 %d 次后" % (i + 1))
	_t6_log("[T6] 采样结束")
	get_tree().quit()


## 菜单自检：ESC 打开暂停 → 设置面板能建起来 → 继续游戏恢复
func _debug_menutest() -> void:
	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(1.2).timeout
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().create_timer(0.2).timeout
	var paused_ok: bool = get_tree().paused and world.pause_menu.visible
	print("[菜单] ESC → 暂停: ", "PASS" if paused_ok else "FAIL",
			"  paused=", get_tree().paused, " visible=", world.pause_menu.visible)

	world._open_settings()
	await get_tree().create_timer(0.1).timeout
	var vp := get_viewport().get_visible_rect().size
	var set_ok: bool = world.settings_menu.visible and world.settings_menu.size.distance_to(vp) < 2.0
	print("[菜单] 设置页铺满视口: ", "PASS" if set_ok else "FAIL",
			"  尺寸=", world.settings_menu.size, " 视口=", vp)
	var surface: Rect2 = world.settings_menu._page.get_global_rect()
	var matches := surface.position.length() < 2.0 and surface.size.distance_to(vp) < 2.0
	print("[菜单] 设置内容铺满四边: ", "PASS" if matches else "FAIL", "  内容=", surface)
	world.settings_menu._choose_tab(2, true)
	await get_tree().process_frame
	var audio_ok: bool = world.settings_menu._rows.size() == 2 and world.settings_menu._tab == 2
	print("[菜单] 切换选项: ", "PASS" if audio_ok else "FAIL")
	world.settings_menu.close()
	await get_tree().create_timer(0.25).timeout
	var pctr: Vector2 = world.pause_menu._panel.get_global_rect().get_center()
	print("[菜单] 暂停面板居中: ", "PASS" if pctr.distance_to(vp * 0.5) < 4.0 else "FAIL",
			"  中心=", pctr, " 期望=", vp * 0.5)

	# 暂停 → 设置 → 返回：应回到暂停菜单
	world.pause_menu.visible = true
	world._open_settings()
	await get_tree().process_frame
	var dismiss := InputEventKey.new()
	dismiss.keycode = KEY_ESCAPE
	dismiss.pressed = true
	Input.parse_input_event(dismiss)
	await get_tree().process_frame
	print("[菜单] 设置→返回(暂停中): ", "PASS" if world.pause_menu.visible and get_tree().paused else "FAIL",
			"  pause=", world.pause_menu.visible, " paused=", get_tree().paused)

	world._resume_game()
	await get_tree().create_timer(0.2).timeout
	print("[菜单] 继续游戏: ", "PASS" if (not get_tree().paused) else "FAIL",
			"  paused=", get_tree().paused)

	# 方位尺/小地图跟相机而不是人物
	if world.cam_pivot != null and world.player != null:
		world.cam_pivot.rotation.y = 1.234
		var cy: float = world._cam_yaw()
		var old_body: float = float(world.player.rotation.y)
		world.player.rotation.y = old_body + 1.0
		var cy2: float = world._cam_yaw()
		world.player.rotation.y = old_body
		print("[菜单] 方位跟相机: ", "PASS" if absf(cy - 1.234) < 0.001 and absf(cy2 - 1.234) < 0.001 else "FAIL",
				"  相机=", cy, "  人物转后=", cy2)

	# 方位尺朝向 = 相机（不是人物）
	if world.cam_pivot != null and world.player != null:
		world.cam_pivot.rotation.y = 0.0
		var h0: float = world._compass_heading()
		var ob: float = float(world.player.rotation.y)
		world.player.rotation.y = ob + 1.0
		var h1: float = world._compass_heading()
		world.player.rotation.y = ob
		world.cam_pivot.rotation.y = PI * 0.5
		var h2: float = world._compass_heading()
		print("[菜单] 方位尺跟相机: ",
				"PASS" if absf(h1 - h0) < 0.01 and absf(h2 - 270.0) < 0.5 else "FAIL",
				"  人物转h=", h1, "  相机90°→h=", h2)

	# 存档迁移：旧档（无 v）能被补上版本号
	var mig: Dictionary = world._migrate_save({"lon": 1.0, "lat": 2.0}, 0)
	print("[菜单] 存档迁移: ", "PASS" if int(mig.get("v", -1)) == world.SAVE_VERSION and mig.has("lon") else "FAIL",
			"  v=", mig.get("v"))

	# 主菜单打开设置：菜单背景仍在
	world.settings_menu.visible = false
	world.state = world.St.MENU
	world.menu_box.visible = true
	world._open_settings()
	await get_tree().process_frame
	print("[菜单] 设置保留菜单背景: ", "PASS" if world.menu_box.visible and world.settings_menu.visible else "FAIL",
			"  menu_box=", world.menu_box.visible, " settings=", world.settings_menu.visible)
	world.settings_menu.visible = false
	world.state = world.St.GAME

	get_tree().quit()


## 调试：--worldstats 打印域外定居点（坐标/高程/地貌/落水/同点），查数据用
func _world_stats() -> void:
	TG.ensure_loaded()
	var list := TG.world_settlements()
	var t1 := 0
	var t2 := 0
	var t3 := 0
	var wet := 0
	var dup := 0
	var seen := {}
	print("======== 域外定居点 %d 处 ========" % list.size())
	for w in list:
		var ll: Vector2 = w["ll"]
		var h: float = TG.dem_at(ll.x, ll.y)
		var lf: int = TG.landform_kind(ll.x, ll.y, h)
		var is_wet: bool = (h < 0.5 and TG.is_water(ll.x, ll.y)) or h < -8.0
		var tier := int(w.get("tier", 1))
		if tier <= 1:
			t1 += 1
		elif tier == 2:
			t2 += 1
		else:
			t3 += 1
		if is_wet:
			wet += 1
		var key := "%.2f,%.2f" % [ll.x, ll.y]
		if seen.has(key):
			dup += 1
			print("  [同点] %s 与 %s" % [String(w["name"]), String(seen[key])])
		else:
			seen[key] = w["name"]
		var par := String(w.get("parent", ""))
		var extra := ""
		if is_wet:
			var sn: Vector2 = WorldTravel.snap_to_land(ll)
			extra = "  ← 落水，旅行会吸附到 %.3f,%.3f（%s）" % [
					sn.x, sn.y, "已上岸" if not TG.is_water(sn.x, sn.y) else "仍是水"]
		print("  T%d %-10s %8.2f,%7.2f h=%5.0f %-6s %-5s%s%s"
				% [tier, String(w["name"]), ll.x, ll.y, h, TG.LF_NAMES[lf],
				String(w.get("region", "")), "（属%s）" % par if par != "" else "", extra])
	print("[统计] 城 %d / 镇 %d / 邑 %d；落水 %d；同点 %d" % [t1, t2, t3, wet, dup])
	get_tree().quit()


func open_map_probes() -> void:
	var atlas = world.atlas
	if world._flags.has("--hitcenter"):
		# 调试：直接打开离地图中心最近的聚落面板
		var best: Dictionary = {}
		var bd := 9.0
		for v in atlas.places.sites_in(atlas.map_center.x - 3.0, atlas.map_center.y - 3.0,
				atlas.map_center.x + 3.0, atlas.map_center.y + 3.0, 4):
			if v["type"] not in ["town", "village"]:
				continue
			var d: float = (v["ll"] as Vector2).distance_to(atlas.map_center)
			if d < bd:
				bd = d
				best = v
		if not best.is_empty():
			atlas.destination.open_village({"ll": best["ll"], "name": best["name"], "kind": "village"})
	if world._flags.has("--panelopen"):
		var f := TG.cities()
		if f.size() > 0:
			atlas.destination.open_city(f[0])
	for fl in world._flags:
		if str(fl).begins_with("--settlepanel="):
			var want := str(fl).substr("--settlepanel=".length())
			atlas.places.refresh()
			for rr in atlas.places.rows:
				if str(rr.get("name", "")) == want:
					atlas.destination.open_settle(rr)
					print("[调试] 打开聚落面板:", want)
					break
	if world._flags.has("--pickcenter"):
		# 调试：打印"屏幕中心点到了什么"，用来校验 _poi_pick 的优先级和半径
		atlas._pick_probe()
	if world.options.citypanel != "":
		var idx := int(world.options.citypanel)
		var cs := TG.cities()
		if idx >= 0 and idx < cs.size():
			atlas.destination.open_city(cs[idx])
	if world.options.sitepanel != "":
		var si := int(world.options.sitepanel)
		var ss := TG.sites()
		if si >= 0 and si < ss.size():
			atlas.destination.open_site({"ll": Vector2(float(ss[si]["lon"]), float(ss[si]["lat"])),
					"site": ss[si]})
	if world.options.countypanel != "":
		var ci := int(world.options.countypanel)
		var cl := TG.counties()
		if ci >= 0 and ci < cl.size():
			atlas.destination.open_county({"ll": cl[ci]["ll"], "county": cl[ci]})


func run_shots(shots: Array) -> void:
	var last := -1.0
	for s in shots:
		last = maxf(last, float(s[1]))
	for s in shots:
		take_shot(String(s[0]), float(s[1]), absf(float(s[1]) - last) < 0.01)


func take_shot(path: String, delay: float = 3.0, do_quit: bool = true) -> void:
	await get_tree().create_timer(delay).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("[截图] %s err=%d" % [path, err])
	if do_quit:
		get_tree().quit()
