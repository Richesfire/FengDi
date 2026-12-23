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
	check(_game.gear.active_set=="civil" and _game.gear.worn("qin_body_t1") and _hero.loadout.current_id=="","新局入城只穿独立便服")
	# 复现从城外带追兵进城。保持该状态，验收战装在行囊和地面间转移。
	check(_game.cross_gate("",false) and not _game.cross_gate(_ctl.town().id,true),"追兵入城保留战装")
	_ctl._apply(false,true)
	check(_game.money.gold == 1000 and _hero.loadout.shield and _hero.loadout.single() and _game.gear.worn("qin_body_t2"), "军户开局轻甲剑盾和一千钱")
	var g := _game.gear
	var ground := _world.ground_items
	check(g.add("qin_helm_t3") and g.add("w_spear_t2") and g.add("w_arrow_t1", 7)
			and g.add("w_arrow_t1", 15) and g.add("qin_body_t2"), "测试同名与开封散件")
	await _tap(KEY_I)
	await create_timer(.36).timeout
	check(_book._slots.size() == 10 and not _book._slots.has("马甲") and not _book.find_child("Tab_worn", true, false), "步行只显示六处衣甲和四携行位")
	for slot in _book._slots:
		var tile := _book._slots[slot] as Button
		var rect := tile.get_global_rect()
		check(tile.is_visible_in_tree() and rect.position.x > _book._list.get_global_rect().end.x
				and rect.end.y < root.size.y and rect.end.x < root.size.x, "格位在左栏外可见 " + slot)
	await _shot("KitAll")
	await _test_barding()
	var dry := g.snapshot()
	await _drag_item("Item_qin_helm_t3", "SlotBody")
	await _drag_item("Item_w_spear_t2", "SlotShoulders")
	check(g.snapshot() == dry and _game.ground.pieces.is_empty(), "头盔不能入身甲位，长矛不能入披膊位")
	await _drag_item("Item_qin_helm_t3", "SlotHead", "KitHead")
	check(g.worn("qin_helm_t3") and g.bag.count("qin_helm_t3") == 0, "指定头盔格装备")
	check(g.add("qin_helm_t2"), "添加不同阶头盔")
	_book._rebuild(true)
	await _frames(4)
	await _drag_item("Item_qin_helm_t2", "SlotHead")
	check(g.worn("qin_helm_t2") and g.bag.count("qin_helm_t2") == 0 and not g.worn("qin_helm_t3")
			and g.bag.count("qin_helm_t3") == 1, "同部位替换，旧件退回行囊")
	await _drag_item("SlotHead", "Rows")
	check(not g.worn("qin_helm_t2") and g.bag.count("qin_helm_t2") == 1, "专用衣甲格拖回卸下")
	check(g.take_loose("qin_helm_t2"), "移走测试头盔")
	_book._rebuild(true)
	await _frames(3)
	await _drag_item("Item_qin_helm_t3", "Fitting")
	check(g.worn("qin_helm_t3") and g.bag.count("qin_helm_t3") == 0, "拖人物穿头盔")
	await _drag_item("Item_w_spear_t2", "Carry3")
	check(g.equipped_slot("w_spear_t2") == "武3", "指定格装备矛")
	await _shot("KitEquipped")
	await _drag_item("Carry3", "Rows")
	check(not g.worn("w_spear_t2") and g.bag.count("w_spear_t2") == 1, "拖回左栏卸下")
	await _drag_item("SlotHead", "DropSpace", "", true)
	check(_book.visible and g.worn("qin_helm_t3") and _game.ground.pieces.is_empty(), "Esc 只取消拖动")
	await _drag_item("Item_w_arrow_t1", "Carry3")
	check(g.arrow_count("w_arrow_t1")==7 and g.loose_arrows("w_arrow_t1")==15, "先拿开封余量少的箭袋")
	await _drag_item("Item_w_arrow_t1", "Carry3")
	check(g.arrow_count("w_arrow_t1")==15 and g.loose_arrows("w_arrow_t1")==7
			and g.bag.count("w_arrow_t1")==1, "同款箭袋直接互换，余箭不增减")
	await _drag_item("Carry3", "Rows")
	check(g.bag.count("w_arrow_t1")==2 and g.loose_arrows("w_arrow_t1")==22, "卸回合并只计两袋")
	await _drag_item("Item_w_arrow_t1", "DropSpace", "KitDrop")
	check(g.bag.count("w_arrow_t1") == 1 and g.arrow_count("w_arrow_t1", false) == 15 and ground.models.size()==1, "仅丢指定箭袋")
	await _drag_item("Item_qin_body_t2", "DropSpace")
	check(g.worn("qin_body_t2") and g.bag.count("qin_body_t2") == 0, "丢同名散件不卸下身甲")
	await _drag_item("SlotHead", "DropSpace")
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
	check(not g.worn("qin_helm_t3") and g.bag.count("qin_helm_t3") == 1, "拾回不自动穿戴")
	check(g.arrow_count("w_arrow_t1", false)==7 and g.arrow_count("w_arrow_t1",false,1)==15 and g.bag.count("w_arrow_t1")==2, "拾回箭数与叠放")
	check(g.bag.count("qin_body_t2")==1 and g.worn("qin_body_t2"), "穿戴与散件各算一件")
	var held := str(_hero.loadout.current_id)
	var shield := str(_hero.loadout.current_off)
	check(held != "" and shield != "", "实测仍持剑盾")
	await _tap(KEY_G)
	await _frames(6)
	check(not g.worn(held) and g.worn(shield) and _hero.loadout.current_id == "" and _hero.loadout.current_off == shield
			and _game.ground.pieces.size() == 1, "G 只丢主手实物")
	await _tap(KEY_F)
	check(g.bag.count(held) == 1 and not g.worn(held) and _game.ground.pieces.is_empty(), "丢下的主手 F 拾回只入库一次")
	var j := "w_javelin_t1"
	check(g.add(j,2) and g.add(j) and g.add("misc_linen"),"标枪两袋七支与一捆麻布")
	await _tap(KEY_I)
	await create_timer(.3).timeout
	await _drag_item("Item_"+j, "Carry3")
	await _drag_item("Item_"+j, "Carry4")
	check(g.ready_count()==7 and g.slot_count("武3")==2 and g.slot_count("武4")==5 and g.choices().count(j)==1,"实拖两格，同款合并成七支")
	await _click("Carry4")
	var cap := _book.find_child("PieceQuantity",true,false) as Label
	check(cap!=null and cap.text.contains("7 / 10") and _book._preview.rig.cases.size()==2,"选中第二格显示合并数量，预览双袋")
	await _shot("TwoPouches")
	await _drag_item("Carry4","DropSpace")
	check(g.ready_count()==2 and _game.ground.pieces.size()==1 and _game.ground.pieces.values()[0].left==5,"丢掉第二袋，第一袋仍有两支")
	var material := _book.FILTERS.keys().find("material")
	check(material>=0 and _book.FILTERS.material=="材料","行囊可按材料查找麻布")
	await _click("Filter"+str(material))
	await _click("Item_misc_linen")
	check(_book._detail.find_child("Wear",true,false)==null and not g.worn("misc_linen"),"材料详情无穿戴入口")
	await _drag_item("Item_misc_linen","DropSpace")
	check(ground.models.size()==2 and g.bag.count("misc_linen")==0,"麻布与标枪袋均有地面实物")
	await _tap(KEY_TAB)
	await create_timer(1.32).timeout
	for i in 2:
		await _frames(6)
		await _tap(KEY_F)
	check(_game.ground.pieces.is_empty() and g.ready_count()==2 and g.loose_arrows(j)==5 and g.bag.count("misc_linen")==1,"按 F 捡回原袋和麻布，背包不自动并入战斗数量")
	print("[拾取] 核对 ", _checks, " 项，失败 ", _errors)
	print("[拾取] ", "PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _test_barding() -> void:
	var g := _game.gear
	var before := g.snapshot()
	var light := "ma_bard_t2"
	var heavy := "ma_bard_t4"
	var worn := "Model/ma/Skeleton3D/HorseBarding"
	var horse := _world.get_node_or_null("Horse")
	if not check(horse != null, "玩家坐骑已就绪"):
		return
	check(not _book.find_child("TurnMount",true,false),"步行隐藏人马切换")
	await _tap(KEY_ESCAPE)
	await _hero._mount(horse)
	await _frames(6)
	await _tap(KEY_I)
	await create_timer(.29).timeout
	check(_hero.riding and _book._slots.has("马甲") and _book.find_child("TurnMount",true,false)!=null,"骑乘增加马甲及人马切换")
	var base := g.weight()
	var defense := g.incoming()
	var weapon := g.primary()
	check(g.add(light) and g.add(heavy), "行囊接收两套测试马甲")
	await _click("SlotBarding")
	check(_book._filter=="mount" and _book._items.has(light) and _book._items.has(heavy), "空马甲位筛选车马鞍具")
	await _click("Item_"+heavy)
	check(not _book._preview.shows_mount() and not horse.has_node(worn),"单击只改说明，不自动试戴马甲")
	await _click("TurnMount")
	check(_book._preview.shows_mount() and not _book._preview._actor.visible and not horse.has_node(worn),"主动切换显示现有坐骑")
	await _shot("BardingBag")
	await _drag_item("Item_"+heavy,"SlotBody")
	check(not g.worn(heavy) and g.worn("qin_body_t2"), "马甲不能拖到身甲格")
	await _drag_item("Item_"+heavy,"SlotBarding")
	check(g.worn(heavy) and g.barding().get("body")==48 and is_equal_approx(g.weight(),base+g.piece_weight(light))
			and is_equal_approx(g.incoming(),defense) and g.primary()==weapon, "马甲由马承重，不影响人物防护与武器")
	check(horse.has_node(worn) and horse.get_node(worn).get_meta("horse_barding_id","")==heavy, "实景坐骑同步重甲")
	await _drag_item("Item_"+light,"Fitting")
	check(g.worn(light) and g.bag.count(heavy)==1 and not g.worn(heavy) and horse.has_node(worn)
			and horse.get_node(worn).get_meta("horse_barding_id","")==light,"替换马甲，旧甲归包")
	await _drag_item("SlotBarding","Rows")
	check(not g.worn(light) and g.bag.count(light)==1 and not horse.has_node(worn),"马甲拖回行囊，坐骑卸甲")
	check(g.take_loose(light) and g.take_loose(heavy) and g.snapshot()==before,"测试后行囊完全复原")
	await _tap(KEY_ESCAPE)
	await _hero._dismount()
	await _frames(6)
	await _tap(KEY_I)
	await create_timer(.26).timeout
	check(not _hero.riding and not _book._slots.has("马甲"),"下马隐藏格位且行囊不变")
