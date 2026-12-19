extends SceneTree
## godot --headless --path game --script res://tests/world/world_life_test.gd -- --start --fresh --at=108.71,34.33
## 在默认主场景使用内存快照。测试关系和人物仅存在于本次运行。
const Clock := preload("res://scripts/world/world_time.gd")
const Location := preload("res://scripts/world/world_location.gd")
var _failures := 0
var _signals := 0
var _world: Node
var _hero: CharacterBody3D
var _screen: CanvasLayer
var _clock: Clock


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		print("[世界实测] FAIL ", label)


func _input_key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		Input.parse_input_event(key)
		await process_frame


func _click(down: bool, point := Vector2.ZERO) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = point
	event.global_position = point
	Input.parse_input_event(event)


func _snapshot() -> Dictionary:
	return JSON.parse_string(JSON.stringify(_world.call("_save_snapshot"), "", true, true))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for flag in ["--fresh", "--start", "--at=108.71,34.33"]:
		if not args.has(flag):
			quit(2)
			return
	# 无窗口模式默认只有 64×64，真实鼠标坐标会落在视口外。
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 110000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var tiles: Node = _world.get("_stream_tiles")
		if tiles != null and tiles.get("_near_done") >= 0 and _world.get("boot_layer") == null:
			_hero = _world.get("player")
			break
	if _hero == null:
		print("[世界实测] FAIL 未就绪")
		quit(1)
		return
	_clock = _world.get("world_time")
	# 临时新局跳过出身页，不自带武器。只在演练中提供一把实物供苏醒后出招。
	var gear = _world.campaign.gear
	_check(gear.add("w_sword_t1") and gear.put_on("w_sword_t1"), "临时佩剑")
	_world.journey.apply_origin()
	_screen = _world.get("defeat_screen")
	_hero.connect("defeated", func(): _signals += 1)
	_check(_clock.country == "秦", "咸阳归属 " + _clock.country)
	_check(_world.call("_sheet_char_text").contains("步行"), "人物页步行")
	# 逐帧实测倍率，加载和暂停都不计入。
	var t := _clock.minute
	var passed := 0.0
	for i in 12:
		passed += _world.get_process_delta_time()
		await process_frame
	_check(absf(_clock.minute - t - passed / 3.0) < 0.0001, "实时时钟")
	print("[世界实测] 起点 ", _clock.country, " 场景秒=", passed, " 游戏分钟=", _clock.minute - t)
	# 正式开局秦赵接壤。此例要检查两跳冻结，显式构造秦 → 测试邻国 → 赵，保留已累计时间。
	_clock.set_border("秦", "赵",false)
	var zhao_at_start := _clock.country_minutes("赵")
	_clock.set_border("秦", "测试邻国")
	_clock.set_border("测试邻国", "赵")
	_clock.meet("test_person", 20)
	_clock.schedule("test_person", _clock.minute + 60, "ill")
	_clock.schedule("test_person", _clock.minute + 400, "well")
	t = _clock.minute
	_world.call("_do_wait", 6)
	var neighbor := _clock.country_minutes("测试邻国")
	print("[世界实测] 等待分钟=", _clock.minute - t, " 邻国=", neighbor, " 远国=", _clock.country_minutes("赵"))
	_check(absf(_clock.minute - t - 360.0) < 0.0000001 and absf(neighbor - 360.0) < 0.0000001, "等待六小时")
	_check(_clock.country_minutes("赵") == zhao_at_start and _clock.person("test_person").ill, "远国冻结和人物事件")
	for v in [0, 1]:
		var migrated: Dictionary = _world.call("_migrate_save", {"t": 90.0, "x": 19.5}, v)
		_check(migrated.v == 5 and migrated.armies.groups.player.units.is_empty() and migrated.t == 90.0 and migrated.x == 19.5
				and migrated.world_time.is_empty() and not migrated.defeated, "迁移 v%d" % v)
	_hero.call("take_damage", 7.0)
	var hurt := _snapshot()
	_hero.set("health", 1.0)
	_world.call("_restore_hero", hurt)
	_check(_hero.get("health") == hurt.hero_health and hurt.hero_health == _hero.get("max_health") - 7.0, "伤后读档")
	_world.call("_open_wait")
	_check(not _world.get("wait_menu").visible, "受击硬直结束前不能等待")
	await create_timer(0.5).timeout
	_world.call("_open_wait")
	_check(_world.get("wait_menu").visible and paused, "等待面板停表")
	var fallen := await _defeat()
	_check(not _world.get("wait_menu").visible, "战败收起等待")
	for arg in args:
		if arg.begins_with("--defeat-shot=") and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var result := root.get_texture().get_image().save_png(arg.trim_prefix("--defeat-shot="))
			_check(result == OK, "截图")
	await _wake(false)
	await _combat_after_wake()
	_clock.restore(fallen.t, fallen.world_time)
	_world.call("_restore_hero", fallen)
	await process_frame
	await process_frame
	_check(paused and _screen.visible and _hero.call("is_defeated") and _clock.person("test_person").history.size() == 1,
			"读回战败，人生事件不重放")
	await _wake(true)
	print("[世界实测] 徒步苏醒与战败存档 生命=", _hero.get("health"), " 失败数=", _failures)
	var horse := _world.find_child("Horse*", false, false) as CharacterBody3D
	if horse == null:
		_check(false, "没有坐骑")
	else:
		await _riding(horse)
	var dest := Vector2(114.49, 36.60)
	var days := Location.distance_km(_world.call("_player_lonlat"), dest) / float(_world.call("_march_km_per_day"))
	t = _clock.minute
	await _world.call("_travel_ll", dest)
	var charged := (_clock.minute - t) / Clock.DAY
	_check(absf(charged - days) < 0.001 and _clock.country == "赵", "旅行天数和邯郸归属")
	_check(absf(_clock.country_minutes("赵") - zhao_at_start) < 1 and _clock.person("test_person").history.size() == 2
			and not _clock.person("test_person").ill, "旅行不补远国时间，熟人照常结算")
	var frozen := _clock.country_minutes("秦")
	_world.call("_do_wait", 24)
	_check(_clock.country_minutes("秦") == frozen and absf(_clock.country_minutes("赵") - zhao_at_start - Clock.DAY) < 1.0, "换国后原地等待")
	print("[世界实测] 终点 ", _clock.country, " 旅行天数=", charged, " 预期=", days,
			" 再等一天后赵国累计分钟=", _clock.country_minutes("赵"))
	print("[世界实测] PASS" if _failures == 0 else "[世界实测] FAIL 共 %d 项" % _failures)
	quit(0 if _failures == 0 else 1)


func _defeat() -> Dictionary:
	var count := _signals
	_hero.call("take_damage", 500.0)
	_hero.call("take_damage", 500.0)
	await process_frame
	await process_frame
	var fallen := _snapshot()
	_check(_signals == count + 1 and paused and _screen.visible and _hero.call("is_defeated")
			and not _hero.call("is_dead") and fallen.hero_health == 0 and fallen.defeated, "战败只触发一次")
	var stopped := _clock.minute
	await _input_key(KEY_ESCAPE)
	print("[世界实测] 战败暂停=", paused, " 时间变化=", _clock.minute - stopped, " 存档误差=", fallen.t - stopped)
	_check(paused and _clock.minute == stopped and absf(stopped - fallen.t) < 0.000001 and _screen.visible and not _world.get("pause_menu").visible, "战败时世界停表")
	return fallen


func _wake(click: bool) -> void:
	if click:
		var button := _screen.find_child("Wake", true, false) as Button
		var point := button.get_global_rect().get_center()
		_click(true, point)
		await process_frame
		_click(false, point)
		await process_frame
	else:
		await _input_key(KEY_ENTER)
	await process_frame
	_check(not paused and not _screen.visible and not _hero.call("is_defeated")
			and _hero.get("health") == 1 and _hero.is_processing_input()
			and not _hero.call("recover_from_defeat"), "点击苏醒" if click else "回车苏醒")
	if paused:
		_world.call("_wake_player")
		paused = false


func _combat_after_wake() -> void:
	_click(true)
	await create_timer(0.45).timeout
	_click(false)
	var active := false
	for i in 150:
		await physics_frame
		if _hero.get("is_attacking") and _hero.get("weapon_area").damage > 0 and not _hero.get("weapon_hitbox").disabled:
			active = true
			break
	_check(active, "苏醒后重新出招")
	await create_timer(0.9).timeout


func _riding(horse: CharacterBody3D) -> void:
	var layer := _hero.collision_layer
	var mask := _hero.collision_mask
	await _hero.call("_mount", horse, 0)
	_check(_hero.get("riding") and _world.call("_sheet_char_text").contains("骑乘"), "上马")
	horse.set("speed", 3.0)
	await _defeat()
	_check(horse.get("speed") == 0 and horse.get("rider") == _hero and _hero.get("mount_horse") == horse, "战败时坐骑停下")
	await _wake(false)
	Input.action_press("move_forward")
	await create_timer(0.5).timeout
	Input.action_release("move_forward")
	_check(horse.get("speed") > 0 and _hero.get("riding"), "苏醒后骑行")
	horse.set("speed", 0.0)
	await _hero.call("_dismount")
	_check(not _hero.get("riding") and not horse.get("has_rider") and _hero.collision_layer == layer
			and _hero.collision_mask == mask, "苏醒后下马与碰撞还原")
	print("[世界实测] 骑乘战败后继续骑行并下马 失败数=", _failures)
