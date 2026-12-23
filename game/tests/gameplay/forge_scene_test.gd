extends "res://tests/gameplay/campaign_scene_test.gd"
## 使用新局里的真实货物和士兵。试装、支付和配发分别核对库存与钱袋。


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
	if not check(_world.journey != null and not _world._save_read_only and _world.recruit_dialog.visible, "启动并接入主场景"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player

	await _click("Origin2",_world.recruit_dialog)
	await _click("Root0",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await _frames(12)
	_game.money.gold = 4300
	var base := _game.gear
	for id in ["qin_body_t3","qin_boot_t2","qin_arm_t2","qin_cloth_t2","w_spear_t1","w_shield_t1","ma_bard_t2","misc_linen"]:
		check(base.add(id),"备好 "+id)
	var original := base.snapshot()
	await _town_option("forge")
	await create_timer(.32).timeout
	if not check(_book.visible and _book.page=="forge" and _book._expanded and _book._tab_key=="forge","全屏铁匠铺"):
		quit(1)
		return
	check(_book._paper.size.y==720 and _book._nav.is_visible_in_tree() and _book._paper.size.x>=1280,"占满逻辑画布")
	var forge := _book._forge
	check(not _book._slots.has("马甲") and not _book._items.has("ma_bard_t2") and not _book._items.has("misc_linen"),"步行场景不混入马甲和杂物")
	check(forge._trial!=base and forge._trial.snapshot()==original,"试装用独立副本")
	await _click("Filter2")
	var armor := "qin_body_t3"
	await _click("Item_"+armor)
	check(_book.selected==armor and not forge._trial.worn(armor) and _book._preview._equipped.get("身")=="qin_body_t1","单击查看属性，不改预览")
	await _fit_drag("Item_"+armor,"SlotArms")
	check(not forge._trial.worn(armor),"错位拖放无效")
	await _fit_drag("Item_"+armor,"SlotBody")
	check(forge._trial.worn(armor) and _book._preview._equipped.get("身")==armor and base.snapshot()==original,"对位拖动只改试装")
	await _fit_drag("Item_qin_boot_t2","SlotFeet")
	check(forge._trial.worn(armor) and forge._trial.worn("qin_boot_t2"),"连续试装备")
	await _shot("ForgeFitting")
	await _click("ResetFit")
	check(forge._trial.snapshot()==original,"撤销还原原套")
	await _click("Outfit_war")
	check(forge._trial.active_set=="war" and _book._preview._equipped.get("武1")=="w_sword_t1" and base.snapshot()==original,"战时查看不改平民装")
	await _tap(KEY_RIGHT)
	check(_book._tab_key=="smith" and not _book._preview.is_visible_in_tree(),"无兵时提供招募路线")
	await _tap(KEY_ESCAPE)
	check(_game.money.gold==4300 and original==base.snapshot(),"关闭不扣款不改实物")
	var army := _game.armies
	check(army.add_troops("player","qin_t1_01",5),"五名应募者")
	army.train("qin_t1_01",army.requirement("qin_t1_01")*3)
	var code := "qin_t1_01_qin_t2_01"
	await _town_option("forge")
	await _click("Tab_smith")
	await create_timer(.21).timeout
	if not check(_book._tab_key=="smith" and _book._items.has(code),"选择晋升路线"):
		quit(1)
		return
	await _click("ForgeRoute_"+code)
	check(forge._counts.craft.limit==5 and forge._counts.issue.limit==0 and forge._counts.issue.accept.disabled,"有历练无装备不能配发")
	await _click("craftMore")
	await _click("craftMore")
	check(forge._craft==3 and forge._counts.craft.accept.text.contains("1200") and _game.money.gold==4300,"增减只更新总价")
	await _shot("ForgeOrder")
	await _click("Craft_"+code)
	check(_game.money.gold==3100 and _game.uniforms.get("qin_t2_01")==3 and army.available("qin_t1_01")==5,"钱已结清，尚未晋升")
	check(forge._counts.craft.limit==2 and forge._counts.issue.limit==3,"同步军装缺额和可发套数")
	await _click("issueMax")
	check(forge._issue==3,"批量换装选择人数")
	await _shot("ForgeIssue")
	await _click("Promote_"+code)
	check(army.available("qin_t2_01")==3 and army.available("qin_t1_01")==2 and _game.money.gold==3100 and not _game.uniforms.has("qin_t2_01"),"三套配发一次，不重复收钱")
	if DisplayServer.get_name()=="headless":
		root.size = Vector2i(1024,768)
		await _frames(4)
		check(_book._paper.size==Vector2(1280,720) and _book._paper.position.y>0,"窄屏保留完整订单")
		root.size = Vector2i(1920,810)
		await _frames(4)
		check(_book._paper.size.x>1600 and forge._right.get_global_rect().end.x<1920,"宽屏重新布置")
	await _tap(KEY_ESCAPE)
	check(not _book.visible and not paused and base.snapshot()==original,"返回街道，装备保持")
	print("[铁匠铺] 核对 ",_checks," 项，失败 ",_errors)
	print("[铁匠铺] ","PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _fit_drag(from: String, to: String) -> void:
	var panel := _book._body
	var row := panel.find_child(from,true,false) as Control
	var dst := panel.find_child(to,true,false) as Control
	if not check(row != null and dst != null,"拖动 "+from+" → "+to):
		return
	for scroll: ScrollContainer in [_book._list]:
		if scroll.is_ancestor_of(row):
			scroll.ensure_control_visible(row)
	await _frames(4)
	var start := row.get_global_transform_with_canvas()*(row.size*0.5)
	var end := dst.get_global_transform_with_canvas()*(dst.size*0.5)
	for i in 7:
		var mm := InputEventMouseMotion.new()
		mm.position = start.lerp(end,i/6.0)
		mm.global_position = mm.position
		if i>0:
			mm.relative=(end-start)/6.0
			mm.button_mask=MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mm)
		await _frames(2)
		if i==0 or i==6:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = i==0
			click.position = mm.position
			click.global_position = mm.position
			click.button_mask = MOUSE_BUTTON_MASK_LEFT if i==0 else 0
			Input.parse_input_event(click)
			await _frames(4)
