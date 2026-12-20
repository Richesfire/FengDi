extends "res://tests/gameplay/campaign_scene_test.gd"
## 真实鼠标事件验证试装、转移、落地、读档和 F 拾取。只能在隔离新局运行。


func _drag_item(source: String, destination: String, shot := "", cancel := false) -> void:
	var src := _book.find_child(source, true, false) as Control
	var dst := _book.find_child(destination, true, false) as Control
	if not check(src != null and dst != null and src.is_visible_in_tree(), "拖放目标 " + source + " / " + destination):
		return
	if _book._list.is_ancestor_of(src):
		_book._list.ensure_control_visible(src)
	await _frames(3)
	var start := src.get_global_transform_with_canvas() * (src.size * .5)
	var end := dst.get_global_transform_with_canvas() * (dst.size * .5)
	for i in 8:
		var e := InputEventMouseMotion.new()
		e.global_position = start.lerp(end, i / 7.0)
		e.position = e.global_position
		if i > 0:
			e.relative = (end-start) / 7.0
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(e)
		await _frames(2)
		if i == 7:
			check(root.gui_is_dragging(), "拖动 " + source)
			if shot != "":
				await _shot(shot)
			if cancel:
				await _tap(KEY_ESCAPE)
		if i in [0,7]:
			var click := InputEventMouseButton.new()
			click.position = e.position
			click.global_position = e.position
			click.pressed = i == 0
			click.button_index = MOUSE_BUTTON_LEFT
			click.button_mask = MOUSE_BUTTON_MASK_LEFT if i==0 else 0
			Input.parse_input_event(click)
			await _frames(4)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 100000
	while Time.get_ticks_msec() < deadline and (_world.boot_layer != null or _world.journey == null or not _world.recruit_dialog.visible):
		await process_frame
	if not check(_world.journey != null and _world.recruit_dialog.visible, "完整新局"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	await _click("Origin1",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await create_timer(0.9).timeout
	check(_game.money.gold == 1000 and _hero.loadout.shield and _hero.loadout.single() and _game.gear.worn("qin_body_t2"), "军户开局轻甲剑盾和一千钱")
	var g := _game.gear
	var ground := _world.ground_items
	check(g.add("qin_helm_t3", 86) and g.add("w_spear_t2", 74) and g.add("w_arrow_t1", 87, 7)
			and g.add("w_arrow_t1", 96, 15) and g.add("qin_body_t2", 33), "测试同名与开封散件")
	await _tap(KEY_I)
	await create_timer(.36).timeout
	check(_book._slots.size() == 10 and not _book.find_child("Tab_worn", true, false), "六处衣甲和四个携行位同屏")
	for slot in _book._slots:
		var tile := _book._slots[slot] as Button
		var rect := tile.get_global_rect()
		check(tile.is_visible_in_tree() and rect.position.x > _book._list.get_global_rect().end.x
				and rect.end.y < root.size.y and rect.end.x < root.size.x, "格位在左栏外可见 " + slot)
	await _shot("KitAll")
	var dry := g.snapshot()
	await _drag_item("Item_qin_helm_t3", "SlotBody")
	await _drag_item("Item_w_spear_t2", "SlotShoulders")
	check(g.snapshot() == dry and _game.ground.pieces.is_empty(), "头盔不能入身甲位，长矛不能入披膊位")
	await _drag_item("Item_qin_helm_t3", "SlotHead", "KitHead")
	check(g.worn("qin_helm_t3") and g.condition("qin_helm_t3") == 86, "指定头盔格装备")
	check(g.add("qin_helm_t2", 78), "添加不同阶头盔")
	_book._rebuild(true)
	await _frames(4)
	await _drag_item("Item_qin_helm_t2", "SlotHead")
	check(g.worn("qin_helm_t2") and g.condition("qin_helm_t2") == 78 and not g.worn("qin_helm_t3")
			and g.condition("qin_helm_t3",false) == 86, "同部位替换，旧件保留耐久退回行囊")
	await _drag_item("SlotHead", "Rows")
	check(not g.worn("qin_helm_t2") and g.condition("qin_helm_t2",false) == 78, "专用衣甲格拖回卸下")
	check(g.take_loose("qin_helm_t2") == 78, "移走测试头盔")
	_book._rebuild(true)
	await _frames(3)
	await _drag_item("Item_qin_helm_t3", "Fitting")
	check(g.worn("qin_helm_t3") and g.condition("qin_helm_t3") == 86, "拖人物穿头盔")
	await _drag_item("Item_w_spear_t2", "Carry3")
	check(g.equipped_slot("w_spear_t2") == "武3", "指定格装备矛")
	await _shot("KitEquipped")
	await _drag_item("Carry3", "Rows")
	check(not g.worn("w_spear_t2") and g.condition("w_spear_t2", false) == 74, "拖回左栏卸下")
	await _drag_item("Item_qin_helm_t3", "DropSpace", "", true)
	check(_book.visible and g.worn("qin_helm_t3") and _game.ground.pieces.is_empty(), "Esc 只取消拖动")
	await _drag_item("Item_w_arrow_t1", "DropSpace", "KitDrop")
	check(g.bag.count("w_arrow_t1") == 1 and g.arrow_count("w_arrow_t1", false) == 15 and ground.models.size()==1, "仅丢指定箭袋")
	await _drag_item("Loose_qin_body_t2", "DropSpace")
	check(g.worn("qin_body_t2") and g.bag.count("qin_body_t2") == 0, "丢同名散件不卸下身甲")
	await _drag_item("Item_qin_helm_t3", "DropSpace")
	check(not g.worn("qin_helm_t3") and _game.ground.pieces.size() == 3, "丢弃穿戴件")
	await _tap(KEY_TAB)
	await create_timer(.65).timeout
	print("[拾取] ", _hero.global_position, " ", _hero.world_interact_hint, " ", _game.ground.pieces)
	await _shot("GroundReal")
	var points := []
	for item: Node3D in ground.models.values():
		for prev: Vector3 in points:
			check(item.global_position.distance_to(prev) > .31, "连续落地避让")
		points.append(item.global_position)
	var here: Vector3 = _hero.global_position
	var saved := _world._save_snapshot()
	var data: Dictionary = JSON.parse_string(JSON.stringify(saved))
	check(_game.restore(data.campaign), "地面实物读档")
	ground.reset()
	ground.tick(.3, true)
	check(ground.models.size() == 3 and ground.target() > 0, "恢复原处物品与互动")
	_hero.global_position += Vector3(6,0,0)
	check(ground.target()==0, "远处不能取回")
	_hero.global_position = here
	for n in 3:
		await _frames()
		check(ground.target()>0 and _hero.world_interact_hint.contains("捡回"), "拾取提示 " + str(n))
		await _tap(KEY_F)
		check(_game.ground.pieces.size()==2-n and not _hero.is_mounting, "F 只收一件 " + str(n))
	check(not g.worn("qin_helm_t3") and g.condition("qin_helm_t3",false)==86 and g.bag.count("qin_helm_t3")==1, "拾回不自动穿戴")
	check(g.arrow_count("w_arrow_t1", false)==7 and g.arrow_count("w_arrow_t1",false,1)==15 and g.condition("w_arrow_t1",false)==87, "拾回箭数与耐久")
	check(g.condition("qin_body_t2",false)==33 and g.condition("qin_body_t2")==100, "穿戴与散件各自磨损")
	var held := str(_hero.loadout.current_id)
	var shield := str(_hero.loadout.current_off)
	var condition := g.condition(held)
	check(held != "" and shield != "", "实测仍持剑盾")
	await _tap(KEY_G)
	await _frames(6)
	check(not g.worn(held) and g.worn(shield) and _hero.loadout.current_id == "" and _game.ground.pieces.size() == 1, "G 只丢主手实物")
	await _tap(KEY_F)
	check(g.bag.count(held) == 1 and not g.worn(held) and g.condition(held,false)==condition and _game.ground.pieces.is_empty(), "丢下的主手 F 拾回保留磨损")
	print("[拾取] 核对 ", _checks, " 项，失败 ", _errors)
	print("[拾取] ", "PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)
