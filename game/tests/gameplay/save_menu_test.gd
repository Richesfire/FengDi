extends SceneTree
## 仅在 --fresh 下运行。每次换场景都先指向独立的临时目录，绝不读取或写入玩家存档。
const Origins := preload("res://scripts/settlements/recruitment.gd")
const Main := preload("res://scripts/core/main.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
var home: String
var world: Main
var failures := 0
var count := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, label: String) -> bool:
	count += 1
	if not value:
		failures += 1
		print("[存读档] FAIL ", label)
	return value


func _isolate(node: Node) -> void:
	if node is Main:
		world = node
		world._saves.folder = home
		world._saves.legacy_path = home.path_join("save.json")
		node.ready.connect(func(): node.options.fresh = false, CONNECT_ONE_SHOT)


func frames(n := 2) -> void:
	for i in n:
		await process_frame


func ready_world(playing: bool) -> bool:
	var until := Time.get_ticks_msec() + 75000
	while Time.get_ticks_msec() < until:
		await process_frame
		if is_instance_valid(world) and world.is_inside_tree() and world.boot_layer == null and world.menu_box != null:
			if playing and world.journey != null or not playing and world.state == Main.St.MENU:
				await frames(2)
				return true
	return check(false, "世界未完成初始化")


func tap(key: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.pressed = down
		e.keycode = key
		e.physical_keycode = key
		Input.parse_input_event(e)
		await frames()


func click(button: Control) -> void:
	var pos := button.get_global_transform_with_canvas() * (button.size * .5)
	var move := InputEventMouseMotion.new()
	move.position = pos
	move.global_position = pos
	Input.parse_input_event(move)
	await frames()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.global_position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		Input.parse_input_event(e)
		await frames()


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	home = "user://slot_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.dir_exists_absolute(home):
		quit(2)
		return
	node_added.connect(_isolate)
	root.size = Vector2i(1280,720)
	var initial := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(initial)
	current_scene = initial
	await exercise()
	if is_instance_valid(world):
		world.options.fresh = true
	if DirAccess.dir_exists_absolute(home):
		for leaf in DirAccess.get_files_at(home):
			DirAccess.remove_absolute(home.path_join(leaf))
		DirAccess.remove_absolute(home)
	print("[存读档] 核对 %d 项，失败 %d" % [count, failures])
	print("[存读档] ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func exercise() -> void:
	if not await ready_world(false):
		return
	Ink.reduced_motion = true
	if not check(world._saves.folder == home and not world.options.fresh and not world._saves.has_saves(), "临时目录与空白首页"):
		return
	world.menu_box.nav.items[1].pressed.emit()
	await frames()
	check(world.save_menu.visible and world.save_menu._rows.is_empty(), "空存档提示")
	await tap(KEY_ESCAPE)
	check(not world.save_menu.visible and world.menu_box.nav.is_visible_in_tree(), "Esc 关闭列表")
	world.menu_box.nav.items[0].pressed.emit()
	if not await ready_world(true):
		return
	if not check(world.recruit_dialog.visible and not world._saves.has_saves(), "新游戏先选出身，尚未写档"):
		return
	world.recruit_dialog.root_id = "ziwei"
	world._select_origin("merchant")
	await frames()
	var store := world._saves
	var first := store.active
	if not check(not paused and first.begins_with("auto_") and store.catalog().size() == 1, "选择出身后建立独立自动档"):
		return
	var start_gold: int = world.campaign.money.gold
	check(start_gold == Origins.MERCHANT_START_GOLD, "开局钱款")
	await tap(KEY_ESCAPE)
	if not check(paused and world.pause_menu.visible, "进入暂停"):
		return
	await click(world.pause_menu.nav.items[1])
	var panel := world.save_menu
	if not check(panel.visible and panel._rows.size() == 1 and panel._saving, "保存页只列手动档和新建"):
		return
	panel._name.text = "渡口之前"
	await click(panel._ok)
	var records := store.catalog(true)
	if not check(records.size() == 1 and records[0].name == "渡口之前", "命名存档"):
		return
	var manual: String = records[0].id
	var path := home.path_join(manual)
	var original := FileAccess.get_file_as_bytes(path)
	world.campaign.money.gold -= 77
	world._save_game()
	check(FileAccess.get_file_as_bytes(path) == original and store.prepare(first).get("recruitment",{}).get("gold") == start_gold - 77, "自动档独立更新")
	check(not store.manual(first, "覆盖") and not store.remove(first) and not store.remove("../save.json"), "保护当前自动档和目录边界")
	await click(panel._list.get_child(1))
	await click(panel._ok)
	check(panel._pending == "save", "覆盖需确认")
	await tap(KEY_ESCAPE)
	check(panel.visible and FileAccess.get_file_as_bytes(path) == original, "取消覆盖不改文件")
	await click(panel._ok)
	await click(panel._ok)
	check(store.prepare(manual).get("recruitment",{}).get("gold") == start_gold-77 and store.catalog(true).size() == 1, "确认覆盖，读回钱款")
	world.campaign.money.gold -= 100
	await tap(KEY_ESCAPE)
	check(world.pause_menu.visible and paused, "退回暂停")
	await click(world.pause_menu.nav.items[2])
	if not check(panel.visible and not panel._saving and panel._rows.size() == 2, "暂停读档列表"):
		return
	for i in panel._rows.size():
		if panel._rows[i].id == manual:
			await click(panel._list.get_child(i))
	await click(panel._ok)
	if not check(panel._pending == "load", "切换进度前确认"):
		return
	await click(panel._ok)
	if not await ready_world(true):
		return
	if not check(world._saves != store and not paused and world.campaign.money.gold == start_gold-77 and world.recruitment.origin == "merchant", "从暂停换场景，钱款和出身恢复"):
		return
	store = world._saves
	world.campaign.money.gold -= 51
	world._save_game()
	check(store.active != first and store.active != manual and store.catalog().size() == 3, "从手动档继续拥有独立的自动保存")
	var recent := store.active
	world._open_pause()
	world._back_to_menu()
	if not await ready_world(false):
		return
	check(world.menu_box.nav.items[0].text == "继续游戏" and world.menu_box.nav.items[1].text == "新游戏", "返回首页可继续或另开新局")
	world.menu_box.nav.items[0].pressed.emit()
	if not await ready_world(true):
		return
	check(world._saves.active == recent and world.campaign.money.gold == start_gold-128, "继续最新自动档")
	world._open_pause()
	world._back_to_menu()
	if not await ready_world(false):
		return
	world.menu_box.nav.items[1].pressed.emit()
	if not await ready_world(true):
		return
	if not check(world.recruit_dialog.visible and world.recruitment.origin == "", "有旧档仍能重新选出身"):
		return
	world.recruit_dialog.root_id = "ziwei"
	world._select_origin("poor")
	await frames()
	store = world._saves
	check(world.campaign.money.gold == 300 and store.active not in [first, recent, manual] and store.prepare(recent).get("recruitment",{}).get("gold") == start_gold-128, "新局不覆盖前局")
	check(DirAccess.rename_absolute(path, path + ".bak") == OK and not store.prepare(manual).is_empty(), "写入中断可恢复")
	DirAccess.rename_absolute(path + ".bak", path)
	var f := FileAccess.open(store.legacy_path, FileAccess.WRITE)
	f.store_string('{"lon":108.71,"lat":34.33,"t":555}')
	f.close()
	var old := store.prepare("save.json")
	check(old.get("v") == 5 and old.get("t") == 555 and not store.remove("save.json"), "旧版单档可读不覆盖")
	var bad := "manual_4.json"
	f = FileAccess.open(home.path_join(bad), FileAccess.WRITE)
	f.store_string("broken")
	f.close()
	check(store.prepare(bad).is_empty() and not store.error.is_empty(), "损坏提示")
	f = FileAccess.open(home.path_join(bad), FileAccess.WRITE)
	f.store_string('{"world":{"v":999,"lon":108,"lat":34}}')
	f.close()
	check(store.prepare(bad).is_empty() and store.error.contains("版本"), "拒绝过新存档")
	var invalid := world._save_snapshot()
	invalid.campaign.morale = -5
	f = FileAccess.open(home.path_join(bad), FileAccess.WRITE)
	f.store_string(JSON.stringify({"world":invalid}, "", true, true))
	f.close()
	world._open_pause()
	world._open_saves(false)
	world._load_slot(bad)
	check(paused and world.save_menu.visible and world.campaign.money.gold == 300 and world._saves == store, "战役校验失败保留当前游戏")
	panel = world.save_menu
	for i in panel._rows.size():
		if panel._rows[i].id == bad:
			panel._select(i)
	panel._remove.pressed.emit()
	check(panel._pending == "delete" and FileAccess.file_exists(home.path_join(bad)), "删除待确认")
	panel._ok.pressed.emit()
	check(not FileAccess.file_exists(home.path_join(bad)) and FileAccess.file_exists(path), "只移除选择的档位")
	world.options.fresh = true
	check(store.catalog().is_empty() and not store.manual("", "测试") and not store.remove(manual), "临时新局禁用存档访问")
