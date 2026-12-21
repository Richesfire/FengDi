extends SceneTree
## godot --headless --path game --script res://tests/world/army_scene_test.gd -- --start --fresh
## 载入有在场兵员的内存样本，演练读档、行军、名册与结算。测试人物不进入正式开局。
const Armies := preload("res://scripts/world/world_armies.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Location := preload("res://scripts/world/world_location.gd")
var _world: Node
var _army: Armies
var _clock: Clock
var _sheet: Control
var _hero: CharacterBody3D
var _fail := 0


class SampleWorld extends "res://scripts/core/main.gd":
	func _load_game() -> Dictionary:
		var clock := WorldTime.new()
		var demo := WorldArmies.new(clock)
		clock.set_country("秦")
		if not demo.load_catalog():
			return {}
		for row in [["qin_t1_01", 120], ["qin_t2_01", 60], ["qin_t2_02", 36],
				["qin_t2_03", 20], ["qin_t3_03", 12], ["qin_t6_01", 8]]:
			demo.add_troops("player", row[0], row[1])
		demo.register("a", "杜衡", "general", 37, "player")
		demo.register("b", "陆昭", "hero", 28, "player")
		demo.register("c", "卫岚", "hero", 24, "player")
		clock.schedule("b", clock.minute, "ill")
		clock.schedule("b", clock.minute + 60, "well")
		demo.begin_battle("player", {"qin_t1_01": 100}, ["a", "c"])
		var data := {"v": 3, "lon": 108.71, "lat": 34.33, "x": 0, "z": 0,
				"y": 0, "yaw": 0.0, "soul": false, "t": clock.minute, "defeated": false,
				"hero_health": 80, "world_time": clock.snapshot(), "armies": demo.snapshot()}
		return JSON.parse_string(JSON.stringify(data, "", true, true))

	func _save_game() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_fail += 1
		print("[军队实测] FAIL ", label)


func _key(code: Key, down: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = down
	Input.parse_input_event(key)
	await process_frame
	await process_frame


func _tap(code: Key) -> void:
	await _key(code, true)
	await _key(code, false)


func _labels() -> Array:
	var visible_text := []
	for node in _sheet.find_children("*", "Label", true, false):
		if node.is_visible_in_tree():
			visible_text.append(node.text)
	return visible_text


func _shot(prefix: String) -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix) and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png(arg.trim_prefix(prefix)) == OK, "截图")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh")):
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_world.set_script(SampleWorld)
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 110000
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		var tiles: Node = _world.get("_stream_tiles")
		if tiles != null and tiles.get("_near_done") >= 0 and _world.get("boot_layer") == null:
			_hero = _world.get("player")
			break
	if _hero == null:
		print("[军队实测] FAIL 主场景未就绪")
		quit(1)
		return
	_army = _world.get("armies")
	_clock = _world.get("world_time")
	_sheet = _world.get("army_sheet")
	var ticket := _army.pending_battle("player")
	if ticket.is_empty():
		print("[军队实测] FAIL 未恢复待结算记录")
		quit(1)
		return
	_check(not _world.get("_save_read_only") and _army.soldier_count() == 256
			and _army.roster().members.size() == 3 and _world.call("_march_km_per_day") == 30, "冷启动恢复队伍")
	await _tap(KEY_P)
	var rows := _labels()
	_check(not _world.get("ui_layer").visible and not _hero.get_node("PlayerHUD").visible, "名册遮住主界面")
	_check(_sheet.is_visible_in_tree() and not _hero.is_processing_input() and "256" in rows and "杜衡" in rows
			and "秦戍卒" in rows and "患病" in rows and "30" in rows, "按 P 查看真实编制")
	print("[军队实测] 冷启动 士兵=", _army.soldier_count(), " 将领与英雄=", _army.roster().members.size(),
			" 里程/日=", _world.call("_march_km_per_day"), " 出战序号=", ticket.serial)
	await _shot("--army-shot=")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await process_frame
	_check(not _hero.get("is_charging") and not _hero.get("lmb_held"), "浏览名册不触发角色动作")
	click.pressed = false
	Input.parse_input_event(click)
	await _tap(KEY_P)
	_check(not _world.get("sheet_open") and _hero.is_processing_input() and _world.get("ui_layer").visible
			and _hero.get_node("PlayerHUD").visible, "再次按 P 恢复控制与界面")
	var horse := _world.find_child("Horse*", false, false) as CharacterBody3D
	if horse != null:
		_hero.global_position = horse.global_position + Vector3(0.0, 0.0, 1.2)
		for i in 12:
			await physics_frame
		_check(not _hero.call("_find_mount_target").is_empty(), "轮盘演练站在可上马处")
		await _key(KEY_TAB, true)
		await create_timer(0.4).timeout
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(160, 0)
		Input.parse_input_event(motion)
		await process_frame
		await _key(KEY_TAB, false)
		_check(_world.sheet_open and _world.sheet_panel.page == "forces" and not _hero.get("riding"), "长按 Tab 右划进入信息，不误上马")
		_world.sheet_panel.find_child("Info_troops",true,false).pressed.emit()
		await process_frame
		_check(_sheet.is_visible_in_tree() and _world.sheet_panel.page == "troops", "信息内切换部队")
		await _tap(KEY_RIGHT)
		_world.sheet_panel.find_child("Info_people",true,false).pressed.emit()
		await process_frame
		_check(_world.sheet_panel.page == "people" and _world.sheet_panel._rows.get_child_count() == 3, "故交只显示已认识人物")
		await _tap(KEY_F)
		_check(not _hero.get("riding") and not _world.get("sheet_open"), "F 关闭不触发交互")
		await _tap(KEY_F)
		_check(_hero.get("riding"), "短按 F 仍能上马")
		await create_timer(2.5).timeout
		if _hero.get("riding"):
			await _hero.call("_dismount")
	else:
		_check(false, "缺少坐骑")
	await _tap(KEY_P)
	_check(_army.settle("player", ticket.serial, {"qin_t1_01": 23}, ["c"]), "结算出场人员")
	_check(not _army.settle("player", ticket.serial, {"qin_t1_01": 23}, ["c"]), "重发无效")
	_clock.advance(60)
	await process_frame
	await process_frame
	rows = _labels()
	_check("233" in rows and "卫岚" not in rows and "患病" not in rows and "陆昭" in rows, "打开时同步人数和健康")
	await _tap(KEY_ESCAPE)
	_check(not _world.get("sheet_open") and _hero.is_processing_input() and not paused, "Esc 关闭不打开暂停菜单")
	var snap: Dictionary = JSON.parse_string(JSON.stringify(_world.call("_save_snapshot"), "", true, true))
	var read_clock := Clock.new()
	read_clock.restore(snap.t, snap.world_time)
	var read_army := Armies.new(read_clock)
	_check(snap.v == 5 and read_army.load_catalog() and read_army.restore(snap.armies)
			and read_army.soldier_count() == 233 and read_army.roster().members.size() == 2
			and not read_army.profile("c").alive and not read_army.settle("player", ticket.serial, {"qin_t1_01": 23}),
			"主场景快照往返不重复扣人")
	var dest := Vector2(114.49, 36.60)
	var expected := Location.distance_km(_world.call("_player_lonlat"), dest) / 30.0
	var t := _clock.minute
	await _world.call("_travel_ll", dest)
	var days := (_clock.minute - t) / Clock.DAY
	_check(absf(days - expected) < 0.001 and _army.soldier_count() == 233 and _army.roster().members.size() == 2,
			"带队旅行按行军速度推进且不丢失队伍")
	print("[军队实测] 结算后 兵员=", _army.soldier_count(), " 独立人物=", _army.roster().members.size(),
			" 行军天数=", days, " 预期=", expected)
	_army.create_army("reserve", "秦")
	for row in _army.roster().units:
		_check(_army.transfer("player", "reserve", row.id, row.count), "调走士兵")
	for row in _army.roster().members:
		_check(_army.assign(row.id, "reserve"), "调离人物")
	_check(_world.call("_march_km_per_day") == 70 and _clock.knows("a") and _clock.knows("b"), "恢复单人速度并保留熟人")
	await _tap(KEY_P)
	_check("独自行军" in _labels() and "70" in _labels(), "空名册")
	await _shot("--solo-shot=")
	await _tap(KEY_ESCAPE)
	print("[军队实测] ", "PASS" if _fail == 0 else "FAIL 共 %d 项" % _fail)
	quit(0 if _fail == 0 else 1)
